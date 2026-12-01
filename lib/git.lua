-- Copyright 2026 Han Li and contributors
--
-- Licensed under the Apache License, Version 2.0 (the "License");
-- you may not use this file except in compliance with the License.
-- You may obtain a copy of the License at
--
--   http://www.apache.org/licenses/LICENSE-2.0
--
-- Unless required by applicable law or agreed to in writing, software
-- distributed under the License is distributed on an "AS IS" BASIS,
-- WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
-- See the License for the specific language governing permissions and
-- limitations under the License.

local shell = require("shell")

local HOME_ENV = "VFOX_HOME"
local VFOX_DIR = ".vfox"
local TMP_DIR = "tmp"
local ENGINE_PIN = "bin/internal/engine.version"
local FETCH_ATTEMPTS = 3
-- A stalled connection never fails on its own, which would leave the retries
-- above unused: abort a fetch that moves under 1 KB/s for a minute, so the next
-- attempt reconnects. GIT_HTTP_LOW_SPEED_LIMIT and GIT_HTTP_LOW_SPEED_TIME
-- still override both values.
local FETCH_STALL_GUARD = "-c http.lowSpeedLimit=1000 -c http.lowSpeedTime=60"
local GITHUB_MIRROR_ENV = "VFOX_FLUTTER_GITHUB_MIRROR"
local GH_BASE = "https://github.com/"

-- The variables with which a git hook, among others, names a repository to git. They win over
-- `-C` and over the directory of `git init`, so a command of the plugin would write into that
-- repository instead of its own. The last one would make a checkout whose refs only git can read.
local REPOSITORY_VARIABLES = {
    "GIT_DIR",
    "GIT_WORK_TREE",
    "GIT_INDEX_FILE",
    "GIT_OBJECT_DIRECTORY",
    "GIT_COMMON_DIR",
    "GIT_DEFAULT_REF_FORMAT",
}

local M = {}

-- `git <args>` as a command line, without the variables above where they are set.
function M.command(args)
    local set = {}
    for _, name in ipairs(REPOSITORY_VARIABLES) do
        if os.getenv(name) ~= nil then
            table.insert(set, name)
        end
    end
    if #set == 0 then
        return "git " .. args
    end
    if RUNTIME.osType == "windows" then
        -- `&`, not `&&`: `set NAME=` reports a failure for a variable that is already gone.
        return "set " .. table.concat(set, "=& set ") .. "=& git " .. args
    end
    return "unset " .. table.concat(set, " ") .. "; git " .. args
end

local function exec(command)
    local result = os.execute(command)
    return result == 0 or result == true
end

local function git(root, args)
    local dir = shell.quote(root)
    return dir ~= nil and exec(M.command("-C " .. dir .. " " .. args))
end

local function sep()
    if RUNTIME.osType == "windows" then
        return "\\"
    end
    return "/"
end

local function localPath(path)
    return path:gsub("/", sep())
end

-- Rewrite a GitHub URL to use the configured mirror, if any. The mirror
-- value is a URL prefix (e.g. https://gh-proxy.org/) that is prepended
-- to the original URL. Non-GitHub URLs are returned unchanged.
function M.mirrorUrl(url)
    if type(url) ~= "string" or url:sub(1, #GH_BASE) ~= GH_BASE then
        return url
    end
    local prefix = os.getenv(GITHUB_MIRROR_ENV)
    if prefix == nil or prefix == "" then
        return url
    end
    if prefix:sub(-1) ~= "/" then
        prefix = prefix .. "/"
    end
    return prefix .. url
end

function M.removeDir(path)
    local quoted = shell.quote(path)
    if quoted == nil then
        return
    end
    if RUNTIME.osType == "windows" then
        exec('if exist "' .. path .. '" rmdir /s /q "' .. path .. '"')
    else
        exec("rm -rf " .. quoted)
    end
end

-- vfox moves the checkout from below this home into its own, which fails across drives: the
-- home is the one vfox takes, USERPROFILE on Windows and HOME elsewhere.
local function vfoxHome()
    local home = os.getenv(HOME_ENV)
    if home == nil or home == "" then
        local names = RUNTIME.osType == "windows" and { "USERPROFILE", "HOME" } or { "HOME", "USERPROFILE" }
        for _, name in ipairs(names) do
            home = os.getenv(name)
            if home ~= nil and home ~= "" then
                break
            end
        end
    end
    if home == nil or home == "" then
        return nil
    end
    return localPath(home .. "/" .. VFOX_DIR)
end

function M.workDir(version)
    local home = vfoxHome()
    if home == nil then
        return nil
    end
    return localPath(home .. "/" .. TMP_DIR .. "/" .. version)
end

local function parentDir(dir)
    return dir:match("^(.+)[" .. sep() .. "][^" .. sep() .. "]+$")
end

local function makeParentDir(dir)
    if RUNTIME.osType == "windows" then
        return
    end
    local parent = parentDir(dir)
    if parent == nil then
        return
    end
    exec("mkdir -p " .. shell.quote(parent))
end

function M.resetDir(dir)
    M.removeDir(dir)
    makeParentDir(dir)
end

function M.init(root)
    local dir = shell.quote(root)
    if dir == nil then
        error('cmd.exe cannot take a path with %, " or a control character: ' .. root)
    end
    -- Refs in files, which the Fingerprint hook reads without git: git 3.0 defaults to reftable,
    -- and older ones ignore the setting.
    if not exec(M.command("-c init.defaultRefFormat=files init -q " .. dir)) then
        return false
    end
    -- core.autocrlf: the checkout takes the user's git configuration, and a global
    -- `core.autocrlf=true` (what the Git for Windows installer proposes) writes Flutter's shell
    -- scripts with CRLF line endings, because its .gitattributes forces LF only for bin/flutter,
    -- bin/flutter-dev and bin/dart. Then `flutter` dies on Linux with
    -- `$'\r': command not found`. With `false` core.eol decides, which is LF on Linux. On
    -- Windows it is native, so CRLF, and `false` writes the same files `true` does there.
    return git(root, "config core.longpaths true") and git(root, "config core.autocrlf false")
end

-- Fetches the ref, or commit hash, `ref` from the repository at `remote`.
function M.fetch(root, remote, ref)
    local from = shell.address(remote)
    -- Refs and hashes go on the command line as they are: nothing a shell reads as syntax.
    if from == nil or not ref:find("^[%w._+/:%-]+$") then
        return false
    end
    for _ = 1, FETCH_ATTEMPTS do
        if git(root, FETCH_STALL_GUARD .. " fetch -q --depth 1 " .. from .. " " .. ref) then
            return true
        end
    end
    return false
end

-- Checks out what was fetched last, on a branch named `branch` when one is given.
function M.checkoutHead(root, branch)
    if branch ~= nil then
        return git(root, "checkout -q -B " .. branch .. " FETCH_HEAD")
    end
    return git(root, "checkout -q FETCH_HEAD")
end

-- Tags what was fetched last as `name`, in the checkout only. `name` goes on the command line
-- as it is: the characters of release names, which neither sh nor cmd.exe reads as syntax.
function M.tagHead(root, name)
    return name:find("^[%w%._+%-]+$") ~= nil and git(root, "tag " .. name .. " FETCH_HEAD")
end

function M.hasEnginePin(root)
    local pin = io.open(localPath(root .. "/" .. ENGINE_PIN), "r")
    if pin == nil then
        return false
    end
    pin:close()
    return true
end

return M
