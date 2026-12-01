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

function PLUGIN:PreInstall(ctx)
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
        local versionName = requestedArch and info.version or version
        if info.source then
            return source.checkout(version, versionName, info.note)
        end
        return {
            version = versionName,
            url = info.url,
            sha256 = info.sha256,
        }
    end

    local legacy
    -- Official releases only: gitcode.com has nothing to say about them, and rate-limits its API.
    local entries = self:Available({ officialOnly = true })
    if channelKey ~= nil then
        entries = inChannelFirst(entries, arg)
    end
    for _, info in ipairs(entries) do
        local version, arch = splitVersionAndArch(info.version)
        local matches = channelKey and info.key == channelKey or (channelKey == nil and version == arg)
        if matches then
            if arch == targetArch then
                return package(info, version)
            elseif arch == nil and requestedArch == nil then
                -- Older releases have no architecture metadata. Preserve their
                -- existing behavior only for requests without an architecture.
                legacy = package(info, version)
            end
        end
    end
    return legacy
end

function PLUGIN:PostInstall(ctx)
    local sdk = ctx.sdkInfo and ctx.sdkInfo[PLUGIN.name]
    if sdk == nil then
        return
    end
    if sdk.path ~= nil and sdk.path ~= "" then
        -- vfox 1.1.0 records the Fingerprint fact in the version's receipt, so
        -- the `.vfox-manifest` file is only written for older vfox which never
        -- loads `hooks/fingerprint.lua` and still needs it for `PreUse`.
        if not supportsFingerprint(ctx and ctx.runtimeVersion) then
            pcall(manifest.write, sdk.path, sdk)
        end
        pcall(manifest.touchPubspecLock, sdk.path)
    end
    if ohos.isOhosVersion(sdk.version) then
        ohos.clean(sdk.version)
        return
    end
    pcall(source.clean, sdk.version)
end
