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

local json = require("json")
require("util")

function PLUGIN:ParseLegacyFile(ctx)
    -- Older vfox omits strategy. A config with only enable can also send an empty string.
    if ctx.strategy == "latest_installed" or ctx.strategy == "latest_available" then
        return nil
    end
    local file = io.open(ctx.filepath, "r")
    if not file then
        return nil
    end
    local text = file:read("*a")
    file:close()
    -- Windows PowerShell 5.1 writes a UTF-8 byte order mark with -Encoding utf8.
    text = (text or ""):gsub("^\239\187\191", "")
    local ok, config = pcall(json.decode, text)
    if not ok or type(config) ~= "table" then
        return nil
    end
    local release = config.flutter
    if type(release) ~= "string" or not release:match("^%d+%.%d+%.%d+$") then
        return nil
    end

    -- Prefer the exact name, then the native build. Leave a missing release for vfox to report.
    local native = release .. "-" .. getOsTypeAndArch().archType
    local selected = release
    for _, name in ipairs(ctx.getInstalledVersions()) do
        if name == release then
            return { version = name }
        elseif name == native then
            selected = name
        end
    end
    return { version = selected }
end
