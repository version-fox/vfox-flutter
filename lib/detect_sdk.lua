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

-- Find Flutter SDKs that are already on this machine for `vfox link --detect`.
-- A candidate is a directory whose `bin` holds `flutter` (or `flutter.bat`)
-- and which records its release, see `sdkVersion`. Google ships a full `.git`
-- checkout in every release archive no matter who downloads it, so the same
-- directories work no matter which manager put them there. Only fixed,
-- well-known locations are scanned; anything elsewhere is for
-- `vfox link flutter@<name> <path>`.
--
-- NOTE: this file is not called `detect.lua`: vfox searches `hooks/` before
-- `lib/`, so `require("detect")` would load `hooks/detect.lua` instead and
-- loop.
local json = require("json")
local shell = require("shell")

local M = {}

local function sep()
    if RUNTIME.osType == "windows" then
        return "\\"
    end
    return "/"
end

local function p(...)
    return table.concat({ ... }, sep())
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

local function readable(path)
    local f = io.open(path, "rb")
    if f == nil then
        return false
    end
    f:close()
    return true
end

local function readTrimmed(path)
    local f = io.open(path, "rb")
    if f == nil then
        return nil
    end
    -- Reading a directory raises an error.
    local ok, content = pcall(f.read, f, "*a")
    f:close()
    return ok and trim(content) or nil
end

-- Names vfox accepts for a linked version: the same rule as core's
-- ValidVersionName (letters, digits, `.`, `_`, `+` and `-`, never `latest`).
function M.validName(name)
    if type(name) ~= "string" or name == "" or name == "latest" then
        return false
    end
    return name:match("^[A-Za-z0-9][A-Za-z0-9._%+%-]*$") ~= nil
end

local function isSdkDir(dir)
    if type(dir) ~= "string" or dir == "" then
        return false
    end
    local bin = p(dir, "bin")
    return readable(p(bin, "flutter")) or readable(p(bin, "flutter.bat"))
end

-- What the Flutter tool records for a checkout whose release it cannot tell, such as one
-- without a release tag.
local UNKNOWN_VERSION = "0.0.0-unknown"

local function releaseName(v)
    if v ~= UNKNOWN_VERSION and M.validName(v) then
        return v
    end
    return nil
end

-- The release of the SDK: as the Flutter tool records it in `bin/cache/flutter.version.json`,
-- or else in the root `version` file, which newer releases do not write (the archive of 3.47.4
-- has none, that of 3.29.0 has one). Nil when neither names a release vfox could link under.
local function sdkVersion(dir)
    local recorded = readTrimmed(p(dir, "bin", "cache", "flutter.version.json"))
    if recorded ~= nil then
        local ok, info = pcall(json.decode, recorded)
        if ok and type(info) == "table" and releaseName(info.frameworkVersion) then
            return info.frameworkVersion
        end
    end
    return releaseName(readTrimmed(p(dir, "version")))
end

local function homes()
    local out, seen = {}, {}
    -- Iterate over the names: a missing HOME would stop ipairs before USERPROFILE.
    for _, name in ipairs({ "HOME", "USERPROFILE" }) do
        local v = os.getenv(name)
        if type(v) == "string" and v ~= "" and not seen[v] then
            seen[v] = true
            table.insert(out, v)
        end
    end
    return out
end

local function envDir(name)
    local v = os.getenv(name)
    if type(v) == "string" and v ~= "" then
        return v
    end
    return nil
end

local function probe(dir, label, out, seen)
    if type(dir) ~= "string" or dir == "" or seen[dir] then
        return
    end
    seen[dir] = true
    if not isSdkDir(dir) then
        return
    end
    local version = sdkVersion(dir)
    if version == nil then
        return
    end
    table.insert(out, { version = version, path = dir, note = label })
end

-- Where to look, in order. `multi` roots hold one SDK per sub directory
-- (optionally one level deeper via `sub`, like Homebrew's `<ver>/flutter`);
-- `single` entries are probed as SDKs themselves.
local function roots()
    local list = {}
    local function addMulti(path, sub, label, realOnly)
        table.insert(list, { multi = true, path = path, sub = sub, label = label, realOnly = realOnly })
    end
    local function addSingle(path, label)
        table.insert(list, { multi = false, path = path, label = label })
    end
    local hs = homes()
    -- Homebrew's cask, which installs on macOS and on Linux, keeps one directory per release in its Caskroom,
    -- with the SDK inside it. HOMEBREW_PREFIX, which `brew shellenv` sets, names a prefix of its own.
    local function addHomebrew(prefix)
        addMulti(p(prefix, "Caskroom", "flutter"), "flutter", "Homebrew")
    end
    local brew = envDir("HOMEBREW_PREFIX")
    if brew ~= nil and RUNTIME.osType ~= "windows" then
        addHomebrew((brew:gsub("/+$", "")))
    end
    if RUNTIME.osType == "darwin" then
        addHomebrew("/opt/homebrew")
        addHomebrew("/usr/local")
    elseif RUNTIME.osType == "linux" then
        addHomebrew("/home/linuxbrew/.linuxbrew")
        for _, h in ipairs(hs) do
            addHomebrew(p(h, ".linuxbrew"))
        end
    end
    -- mise and asdf keep one directory per installed version.
    local mise = envDir("MISE_DATA_DIR")
    if mise == nil and envDir("XDG_DATA_HOME") ~= nil then
        mise = p(envDir("XDG_DATA_HOME"), "mise")
    end
    if mise ~= nil then
        addMulti(p(mise, "installs", "flutter"), nil, "mise", true)
    end
    local asdf = envDir("ASDF_DATA_DIR")
    if asdf ~= nil then
        addMulti(p(asdf, "installs", "flutter"), nil, "asdf")
    end
    -- FVM's cache, where FVM_CACHE_PATH, or FVM_HOME of FVM 2, moves it.
    for _, name in ipairs({ "FVM_CACHE_PATH", "FVM_HOME" }) do
        local fvm = envDir(name)
        if fvm ~= nil then
            addMulti(p(fvm, "versions"), nil, "FVM")
        end
    end
    for _, h in ipairs(hs) do
        addMulti(p(h, ".local", "share", "mise", "installs", "flutter"), nil, "mise", true)
        addMulti(p(h, ".asdf", "installs", "flutter"), nil, "asdf")
        addMulti(p(h, "fvm", "versions"), nil, "FVM")
    end
    if RUNTIME.osType == "windows" then
        -- C:\src\flutter is the path Flutter's own install guide uses.
        addSingle("C:\\src\\flutter", "manual install")
        for _, h in ipairs(hs) do
            addSingle(p(h, "flutter"), "manual install")
            addSingle(p(h, "scoop", "apps", "flutter", "current"), "Scoop")
        end
    else
        for _, h in ipairs(hs) do
            addSingle(p(h, "development", "flutter"), "manual install")
            addSingle(p(h, "develop", "flutter"), "manual install")
            addSingle(p(h, "flutter"), "manual install")
        end
        addSingle("/opt/flutter", "manual install")
        addSingle("/usr/local/flutter", "manual install")
    end
    return list
end

-- Every Flutter SDK on this machine that lives in a well-known place, as
-- `{ version, path, note }` entries for `vfox link --detect`. vfox itself
-- skips what is already installed or linked. Nil when there is nothing.
function M.find()
    local out, seen = {}, {}
    for _, root in ipairs(roots()) do
        if root.multi then
            for _, name in ipairs(shell.list(root.path, root.realOnly)) do
                local cand = p(root.path, name)
                if root.sub ~= nil then
                    cand = p(cand, root.sub)
                end
                probe(cand, root.label, out, seen)
            end
        else
            probe(root.path, root.label, out, seen)
        end
    end
    if #out == 0 then
        return nil
    end
    return out
end

return M
