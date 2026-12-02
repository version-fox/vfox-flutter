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

local git = require("git")
local json = require("json")
local shell = require("shell")

local MARKER = ".vfox-manifest"

local function sep()
    if RUNTIME.osType == "windows" then
        return "\\"
    end
    return "/"
end

local function joinPath(a, b)
    return a .. sep() .. b
end

local function capture(command)
    local function run()
        local pipe = io.popen(command)
        if pipe == nil then
            return nil
        end
        local content = pipe:read("*a")
        pipe:close()
        if content == nil then
            return nil
        end
        content = content:match("^(.-)%s*$")
        if content == "" then
            return nil
        end
        return content
    end
    local ok, content = pcall(run)
    if not ok then
        return nil
    end
    return content
end

-- The commit `git` reports for the checkout at `root`, nil when it cannot say.
local function revParse(root)
    local dir = shell.quote(root)
    if dir == nil then
        return nil
    end
    return capture(git.command("-C " .. dir .. " rev-parse HEAD"))
end

local function isEmptyTable(table)
    return next(table) == nil
end

local function trim(s)
    if type(s) ~= "string" then
        return nil
    end
    local t = s:match("^(.-)%s*$")
    if t == "" then
        return nil
    end
    return t
end

local function readTrimmed(path)
    local f = io.open(path, "r")
    if f == nil then
        return nil
    end
    -- Reading a directory raises an error, as a `.git` without a HEAD does here.
    local ok, content = pcall(f.read, f, "*a")
    f:close()
    return ok and trim(content) or nil
end

local function isAbsolute(path)
    return path:match("^[/\\]") ~= nil or path:match("^%a:[/\\]") ~= nil
end

local function hasHead(gitDir)
    local f = io.open(joinPath(gitDir, "HEAD"), "r")
    if f == nil then
        return false
    end
    f:close()
    return true
end

-- The git directory of a checkout at `root`: `.git` itself, or the directory that the `.git`
-- file of a worktree or a submodule names. Nil where there is neither.
local function gitDirAt(root)
    local dotGit = joinPath(root, ".git")
    if hasHead(dotGit) then
        return dotGit
    end
    local named = (readTrimmed(dotGit) or ""):match("^gitdir:%s*(.+)$")
    if named == nil then
        return nil
    end
    if not isAbsolute(named) then
        named = joinPath(root, named)
    end
    if hasHead(named) then
        return named
    end
    return nil
end

-- The git directory of an SDK, without running any process. `sdkRoot` is the
-- SDK itself (what Fingerprint gets as `ctx.path`); `version` covers the older
-- layout where the hook was given the version directory that holds
-- `flutter-<version>`. Returns nil when there is no git HEAD to read.
local function gitDirFor(sdkRoot, version)
    if type(sdkRoot) ~= "string" or sdkRoot == "" then
        return nil
    end
    local gitDir = gitDirAt(sdkRoot)
    if gitDir == nil and type(version) == "string" and version ~= "" then
        gitDir = gitDirAt(joinPath(sdkRoot, "flutter-" .. version))
    end
    return gitDir
end

local function headFromPackedRefs(gitDir, ref)
    local packed = readTrimmed(joinPath(gitDir, "packed-refs"))
    if packed == nil then
        return nil
    end
    for line in (packed .. "\n"):gmatch("(.-)\n") do
        line = trim(line)
        if line ~= nil and line:sub(1, 1) ~= "#" and line:sub(1, 1) ~= "^" then
            local hash, name = line:match("^(%x+)%s+(%S+)$")
            if hash ~= nil and name == ref then
                return hash
            end
        end
    end
    return nil
end

local function headFromHeadFile(gitDir)
    local head = readTrimmed(joinPath(gitDir, "HEAD"))
    if head == nil then
        return nil
    end
    local ref = head:match("^ref:%s*(.+)$")
    if ref == nil then
        -- Detached HEAD: the file holds the commit itself.
        if head:match("^[0-9a-fA-F]+$") ~= nil then
            return head
        end
        return nil
    end
    ref = trim(ref)
    if ref == nil then
        return nil
    end
    -- A slash in a ref is a path separator inside `.git`, even on Windows. A worktree keeps
    -- the branches in the git directory its `commondir` file names.
    local hash = readTrimmed(gitDir .. "/" .. ref)
    if hash ~= nil then
        return hash
    end
    local common = readTrimmed(joinPath(gitDir, "commondir"))
    if common == nil then
        return headFromPackedRefs(gitDir, ref)
    end
    if not isAbsolute(common) then
        common = joinPath(gitDir, common)
    end
    return readTrimmed(common .. "/" .. ref) or headFromPackedRefs(common, ref)
end

local M = {}

function M.gitRoot(sdkRoot)
    if type(sdkRoot) ~= "string" or sdkRoot == "" then
        return nil
    end
    if gitDirAt(sdkRoot) ~= nil then
        return sdkRoot
    end
    local dir = shell.quote(sdkRoot)
    if dir == nil then
        return nil
    end
    local listCmd
    if RUNTIME.osType == "windows" then
        listCmd = "dir /b /ad " .. dir
    else
        -- Without GNU's -printf, which the find of macOS does not have.
        listCmd = "find " .. dir .. " -maxdepth 1 -mindepth 1 -type d"
    end
    local subdirs = capture(listCmd)
    if subdirs == nil then
        return nil
    end
    for line in (subdirs .. "\n"):gmatch("(.-)\n") do
        -- `dir` prints names, `find` paths.
        line = line:match("^(.-)%s*$"):match("[^/\\]*$")
        if line ~= "" then
            local candidate = joinPath(sdkRoot, line)
            if gitDirAt(candidate) ~= nil then
                return candidate
            end
        end
    end
    return nil
end

function M.currentHead(sdkRoot)
    local root = M.gitRoot(sdkRoot)
    if root == nil then
        return nil
    end
    return revParse(root)
end

function M.manifestPath(sdkRoot)
    local root = M.gitRoot(sdkRoot)
    if root == nil then
        return nil
    end
    return joinPath(root, MARKER)
end

function M.write(sdkRoot, info)
    local root = M.gitRoot(sdkRoot)
    if root == nil then
        return false
    end
    local head = revParse(root)
    local data = {
        plugin = "vfox-flutter",
        plugin_version = (PLUGIN and PLUGIN.version) or "unknown",
        version = (info and info.version) or "unknown",
        expected_head = head,
        installed_at = os.time(),
    }
    local f = io.open(joinPath(root, MARKER), "w")
    if f == nil then
        return false
    end
    local ok, encoded = pcall(json.encode, data)
    if not ok then
        f:close()
        return false
    end
    f:write(encoded)
    f:close()
    return true
end

function M.read(sdkRoot)
    local path = M.manifestPath(sdkRoot)
    if path == nil then
        return nil
    end
    local f = io.open(path, "r")
    if f == nil then
        return nil
    end
    local content = f:read("*a")
    f:close()
    local ok, data = pcall(json.decode, content)
    if not ok or type(data) ~= "table" or isEmptyTable(data) then
        return nil
    end
    return data
end

function M.checkDrift(sdkRoot)
    if type(sdkRoot) ~= "string" or sdkRoot == "" then
        return false, "no-path"
    end
    local m = M.read(sdkRoot)
    if m == nil then
        return false, "no-manifest"
    end
    if m.expected_head == nil or m.expected_head == "" then
        return false, "no-git-anchor"
    end
    local current = M.currentHead(sdkRoot)
    if current == nil then
        return true, "sdk-no-longer-git"
    end
    if current ~= m.expected_head then
        return true, "head-drifted"
    end
    return false, "ok"
end

-- The commit the SDK checkout is at, read from files only: no processes, no
-- network, fast enough for the Fingerprint hook which runs on every
-- `vfox use`. Returns nil when there is nothing to check (no `.git`, an
-- unreadable HEAD), so the caller returns no facts and vfox stays silent.
-- `version` is the installed name (`ctx.version`); it only covers the older
-- layout where the SDK lives in `flutter-<version>` below the given path.
function M.fingerprintHead(sdkRoot, version)
    local gitDir = gitDirFor(sdkRoot, version)
    if gitDir == nil then
        return nil
    end
    return headFromHeadFile(gitDir)
end

-- vfox extracts archives with Go's archive/tar (see
-- internal/shared/util/decompressor.go), which creates files with the
-- extraction time instead of the mtime stored in the archive. The official
-- `tar -xf` flow preserves mtimes, where
-- packages/flutter_tools/pubspec.lock is newer than pubspec.yaml. After a
-- vfox install the two files share the extraction time and whichever was
-- extracted last (currently pubspec.yaml) looks newer, so
-- bin/internal/shared.sh's `upgrade_flutter` sees
-- `pubspec.yaml -nt pubspec.lock` and rebuilds the Flutter tool on first
-- run (`Building flutter tool...`), deleting `version` and
-- `bin/cache/flutter.version.json` and forcing a `fetch --tags` version
-- lookup. Rewriting pubspec.lock bumps its mtime past pubspec.yaml and
-- restores the official first-run behavior (no rebuild).
function M.touchPubspecLock(sdkRoot)
    local root = M.gitRoot(sdkRoot)
    if root == nil then
        if type(sdkRoot) ~= "string" or sdkRoot == "" then
            return false
        end
        root = sdkRoot
    end
    local lockPath = joinPath(joinPath(joinPath(root, "packages"), "flutter_tools"), "pubspec.lock")
    local f = io.open(lockPath, "rb")
    if f == nil then
        return false
    end
    local content = f:read("*a")
    f:close()
    if content == nil then
        return false
    end
    local w = io.open(lockPath, "wb")
    if w == nil then
        return false
    end
    w:write(content)
    w:close()
    return true
end

return M
