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

local http = require("http")
local json = require("json")
local shell = require("shell")

local DEFAULT_STORAGE_BASE_URL = "https://storage.googleapis.com"
local MIRROR_PAGE = "https://github.com/version-fox/vfox-flutter/blob/main/docs/mirror.md"
local INDEX_ATTEMPTS = 3
local INDEX_RETRY_DELAY = 5

-- Waits `seconds`: Lua has no sleep of its own. `timeout /t` of Windows exits at once when
-- its input is not a console, as in CI. The wait there is a `ping` of this machine instead,
-- which sends a packet a second. The first goes at once, so it takes one packet more.
function sleep(seconds)
    if RUNTIME.osType == "windows" then
        os.execute("ping -n " .. (seconds + 1) .. " 127.0.0.1 >NUL")
    else
        os.execute("sleep " .. seconds)
    end
end

function getStorageBaseUrl()
    local envUrl = os.getenv("FLUTTER_STORAGE_BASE_URL")
    if envUrl ~= nil and envUrl ~= "" then
        return envUrl:gsub("/$", "")
    end
    return DEFAULT_STORAGE_BASE_URL
end

function getReleasesUrl(osType)
    return getStorageBaseUrl() .. "/flutter_infra_release/releases/releases_" .. osType .. ".json"
end

-- Flutter's release index for `osType`, asked for up to three times, five seconds apart. The
-- error names the address, and says when it is a mirror's: a mirror can stop serving Flutter.
function getReleaseIndex(osType)
    local url = getReleasesUrl(osType)
    local reason
    for attempt = 1, INDEX_ATTEMPTS do
        local resp, err = http.get({ url = url })
        if resp ~= nil and resp.status_code == 200 then
            -- A mirror or a login page can answer anything with a status of 200.
            local ok, body = pcall(json.decode, resp.body)
            if
                ok
                and type(body) == "table"
                and type(body.releases) == "table"
                and type(body.current_release) == "table"
            then
                return body
            end
            reason = shell.redact(url) .. " did not answer with Flutter's release index"
        elseif resp ~= nil then
            reason = shell.redact(url) .. " answered with status " .. tostring(resp.status_code)
        else
            -- vfox passes on Go's error, which names the address it asked.
            reason = shell.redact(tostring(err)) .. " (status nil)"
        end
        if attempt < INDEX_ATTEMPTS then
            sleep(INDEX_RETRY_DELAY)
        end
    end
    if getStorageBaseUrl() ~= DEFAULT_STORAGE_BASE_URL then
        reason = reason
            .. ". The address comes from FLUTTER_STORAGE_BASE_URL: check that this mirror still serves Flutter, see "
            .. MIRROR_PAGE
    end
    error("get version failed: " .. reason)
end

function getOsTypeAndArch()
    local osType = RUNTIME.osType
    local archType = RUNTIME.archType
    if osType == "darwin" then
        osType = "macos"
    end
    if archType == "amd64" then
        archType = "x64"
    elseif archType == "arm64" then
        archType = "arm64"
    else
        error("flutter does not support the " .. archType .. " architecture")
    end
    return {
        osType = osType,
        archType = archType,
    }
end

function splitVersionAndArch(version)
    local base, arch = version:match("^(.+)%-(%w+)$")
    if arch == "x64" or arch == "arm64" then
        return base, arch
    end
    return version, nil
end

function compare_versions(v1, v2)
    v1 = splitVersionAndArch(v1)
    v2 = splitVersionAndArch(v2)
    local v1_parts = {}
    for part in string.gmatch(v1, "%d+") do
        table.insert(v1_parts, tonumber(part))
    end

    local v2_parts = {}
    for part in string.gmatch(v2, "%d+") do
        table.insert(v2_parts, tonumber(part))
    end

    for i = 1, math.max(#v1_parts, #v2_parts) do
        local v1_part = v1_parts[i] or math.huge
        local v2_part = v2_parts[i] or math.huge
        if v1_part > v2_part then
            return 1
        elseif v1_part < v2_part then
            return -1
        end
    end

    return 0
end

-- Whether the running vfox is version `major`.`minor`.`patch` or later. `runtimeVersion` is
-- the `ctx.runtimeVersion` of the calling hook when it has one; otherwise the global
-- `RUNTIME.version` answers.
local function vfoxAtLeast(runtimeVersion, major, minor, patch)
    local v = runtimeVersion
    if v == nil or v == "" then
        v = (RUNTIME and RUNTIME.version) or ""
    end
    v = tostring(v):gsub("^v", "")
    local a, b, c = v:match("^(%d+)%.(%d+)%.?(%d*)")
    a, b, c = tonumber(a), tonumber(b), tonumber(c) or 0
    if a == nil or b == nil then
        return false
    end
    if a ~= major then
        return a > major
    end
    if b ~= minor then
        return b > minor
    end
    return c >= patch
end

-- Whether the running vfox knows the Fingerprint hook (added in vfox 1.1.0
-- with `vfox link`, `vfox doctor`, aliases and `path.mode`). Older vfox
-- versions never load a hook file they do not know, so the plugin keeps its
-- own drift check for them and lets the core report drift on newer ones.
function supportsFingerprint(runtimeVersion)
    return vfoxAtLeast(runtimeVersion, 1, 1, 0)
end

-- Whether the running vfox completes a name, such as `3.47`, to an installed one when PreUse
-- returns nothing. vfox 0.3 takes the name as it is. vfox 0.4.0 then fails even for a whole
-- name, and 0.4.1 completes `3.4` to `3.47.4`.
function completesNames(runtimeVersion)
    return vfoxAtLeast(runtimeVersion, 0, 4, 2)
end
