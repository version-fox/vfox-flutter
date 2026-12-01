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
local shell = require("shell")

require("util")

local REASON = {
    ["head-drifted"] = "the SDK's git HEAD no longer matches the commit vfox installed",
    ["sdk-no-longer-git"] = "vfox can no longer read the SDK's git HEAD (its .git may be broken)",
}

local function printDriftWarning(sdkPath, version, manifestInfo, currentHead, reason)
    local installedVersion = (manifestInfo and manifestInfo.version) or version
    local expectedHead = (manifestInfo and manifestInfo.expected_head) or "unknown"
    io.write(
        string.format(
            [[
Warning: flutter SDK at %s has drifted from the version vfox installed.
  vfox installed: flutter@%s (git HEAD %s)
  current git HEAD: %s
  reason: %s

This typically happens when `flutter upgrade` or a similar in-place command
is run inside a vfox-managed SDK. vfox manages SDK versions by directory and
does not track in-place mutations, so the version you get may differ from
the one you asked for.

To restore flutter@%s:
  vfox uninstall flutter@%s
  vfox install  flutter@%s
  vfox use      flutter@%s

To upgrade to a newer version, use vfox directly:
  vfox install flutter@<new-version>
  vfox use     flutter@<new-version>
]],
            sdkPath,
            installedVersion,
            expectedHead,
            currentHead or "unknown",
            REASON[reason] or reason,
            version,
            version,
            version,
            version
        )
    )
end

-- The numbers between the dots of an installed name, as vfox compares names when it completes
-- one: a part that is not a number counts as 0.
local function numbers(name)
    local result = {}
    for part in (name .. "."):gmatch("([^.]*)%.") do
        table.insert(result, part:match("^%d+$") and tonumber(part) or 0)
    end
    return result
end

-- Whether vfox takes `a` before `b`: the higher number first, and of two names with the same
-- numbers, such as 3.47.4-x64 and 3.47.6-x64, the one that sorts last.
local function comesFirst(a, b)
    local x, y = numbers(a), numbers(b)
    for i = 1, math.max(#x, #y) do
        local m, n = x[i] or 0, y[i] or 0
        if m ~= n then
            return m > n
        end
    end
    return a > b
end

-- The name vfox takes for `requested`: an installed name that is equal to it, or else, where
-- vfox completes names, one that starts with it and a dot. Nil when there is none.
local function resolve(installed, requested, completes)
    if installed[requested] ~= nil then
        return requested
    end
    if not completes then
        return nil
    end
    local prefix, best = requested .. ".", nil
    for name in pairs(installed) do
        if name:sub(1, #prefix) == prefix and (best == nil or comesFirst(name, best)) then
            best = name
        end
    end
    return best
end

-- The installed versions by name, as vfox 1.0.4 and later list them. vfox 1.0.0 to 1.0.3 list
-- a single version, under the plugin's name: the others are the `v-<name>` directories next to
-- its own.
local function byName(installed)
    local one = installed[PLUGIN.name]
    if one == nil or one.path == nil then
        return installed
    end
    local result = {}
    local parent = one.path:match("^(.*)[/\\]v%-[^/\\]*$")
    if parent ~= nil then
        local separator = RUNTIME.osType == "windows" and "\\" or "/"
        for _, entry in ipairs(shell.list(parent)) do
            local name = entry:match("^v%-(.+)$")
            if name ~= nil then
                result[name] = { path = parent .. separator .. entry }
            end
        end
    end
    return result
end

-- The name and the entry of the installed version that `vfox use` of `requested` selects.
local function installedSdk(installed, requested, completes)
    local versions = byName(installed)
    local name = resolve(versions, requested, completes)
    if name ~= nil then
        return name, versions[name]
    end
    return nil
end

-- Returns nothing, which leaves the name to vfox: it then also takes a prefix of an installed
-- name, such as `3.47`. Where vfox cannot complete names, returns the name as it is.
function PLUGIN:PreUse(ctx)
    local runtimeVersion = ctx and ctx.runtimeVersion
    -- vfox 1.1.0 records the Fingerprint fact in the version's receipt and
    -- reports drift itself (`sdk.drift` after `vfox use` and in `vfox doctor`,
    -- fixed with `vfox install --reinstall`). Printing the plugin's own
    -- warning as well would report the same problem twice, so the check below
    -- only runs on older vfox which never loads `hooks/fingerprint.lua`.
    if supportsFingerprint(runtimeVersion) then
        return
    end
    local completes = completesNames(runtimeVersion)
    local version, sdk = installedSdk(ctx.installedSdks or {}, ctx.version, completes)
    if sdk ~= nil and sdk.path ~= nil and sdk.path ~= "" then
        local drifted, reason = manifest.checkDrift(sdk.path)
        if drifted then
            printDriftWarning(sdk.path, version, manifest.read(sdk.path), manifest.currentHead(sdk.path), reason)
        end
    end
    if not completes then
        return { version = ctx.version }
    end
end
