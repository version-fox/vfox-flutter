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

local gitinstall = require("gitinstall")
local manifest = require("manifest")
local ohos = require("ohos")
local source = require("source")

require("util")

-- The entries of `channel` first: a release can be in two channels at once, such as stable and
-- beta, with an entry in each, and a request for one of them is for its own.
local function inChannelFirst(entries, channel)
    local first, rest = {}, {}
    for _, info in ipairs(entries) do
        table.insert(info.note == channel and first or rest, info)
    end
    for _, info in ipairs(rest) do
        table.insert(first, info)
    end
    return first
end

local function hasLoader(path)
    local file = io.open(path, "r")
    if not file then
        return false
    end
    file:close()
    return true
end

-- Dart needs the glibc loader even when Flutter itself comes from a checkout.
-- Some systems (Alpine with gcompat, for example) have both loaders.
local function checkLinuxLoader()
    if RUNTIME.osType ~= "linux" then
        return
    end
    local loaders = {
        amd64 = { musl = "/lib/ld-musl-x86_64.so.1", glibc = "/lib64/ld-linux-x86-64.so.2" },
        arm64 = { musl = "/lib/ld-musl-aarch64.so.1", glibc = "/lib/ld-linux-aarch64.so.1" },
    }
    local arch = loaders[RUNTIME.archType]
    if arch and hasLoader(arch.musl) and not hasLoader(arch.glibc) then
        error("Flutter needs glibc. This Linux system uses musl and has no glibc loader.", 0)
    end
end

function PLUGIN:PreInstall(ctx)
    -- An install of an archive plans no checkout, and must not take one an earlier call planned.
    gitinstall.take()
    checkLinuxLoader()
    local arg, requestedArch = splitVersionAndArch(ctx.version)
    if ohos.isOhosVersion(arg) then
        return ohos.checkout(arg, requestedArch)
    end
    local platform = getOsTypeAndArch()
    local targetArch = requestedArch or platform.archType
    local channelKey
    -- releases_<os>.json still publishes current_release.dev, but Flutter
    -- retired the dev channel and it stays at 2.13.0-0.1.pre.
    if arg == "beta" or arg == "stable" then
        channelKey = getReleaseIndex(platform.osType).current_release[arg]
        if channelKey == nil then
            return nil
        end
    end

    local function package(info, version)
        -- The name as it was asked for: x64 machines list a release that the index names no
        -- architecture for without one, and still install it as `-x64` when asked for that.
        local versionName = requestedArch and (version .. "-" .. requestedArch) or version
        if info.source then
            return source.checkout(version, versionName, info.note, info.key)
        end
        return {
            version = versionName,
            url = info.url,
            sha256 = info.sha256,
        }
    end

    -- Official releases only: gitcode.com has nothing to say about them, and rate-limits its API.
    local entries = self:releases({ officialOnly = true })
    if channelKey ~= nil then
        entries = inChannelFirst(entries, arg)
    end
    local x64Only
    for _, info in ipairs(entries) do
        local version, arch = splitVersionAndArch(info.version)
        local matches = channelKey and info.key == channelKey or (channelKey == nil and version == arg)
        if matches then
            -- A name without an architecture, on x64 machines only, is an x64 build.
            if (arch or "x64") == targetArch then
                return package(info, version)
            end
            if arch == "x64" then
                x64Only = version
            end
        end
    end
    if x64Only ~= nil and requestedArch == nil then
        error(
            "flutter "
                .. x64Only
                .. " has an x64 build only, which needs emulation on "
                .. targetArch
                .. ": install flutter@"
                .. x64Only
                .. "-x64 for it"
        )
    end
    return nil
end

local function hasFlutterTool(path)
    for _, name in ipairs({ "flutter", "flutter.bat" }) do
        local file = io.open(path .. "/bin/" .. name, "r")
        if file ~= nil then
            file:close()
            return true
        end
    end
    return false
end

function PLUGIN:PostInstall(ctx)
    local checkout = gitinstall.take()
    local sdk = ctx.sdkInfo and ctx.sdkInfo[PLUGIN.name]
    local path = sdk and sdk.path
    if path == nil or path == "" then
        if checkout ~= nil then
            error("vfox gave PostInstall no directory to check flutter " .. checkout.tag .. " out in")
        end
        return
    end
    if checkout ~= nil then
        gitinstall.make(checkout, path)
    elseif not hasFlutterTool(path) then
        error("vfox installed no files into " .. path)
    end
    -- vfox 1.1.0 records the Fingerprint fact in the version's receipt, so
    -- the `.vfox-manifest` file is only written for older vfox which never
    -- loads `hooks/fingerprint.lua` and still needs it for `PreUse`.
    if not supportsFingerprint(ctx and ctx.runtimeVersion) then
        pcall(manifest.write, path, sdk)
    end
    pcall(manifest.touchPubspecLock, path)
end
