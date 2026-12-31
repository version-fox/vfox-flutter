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

-- Paths on the command lines the plugin runs.
local M = {}

-- A path that cmd.exe takes as it is: letters and digits, the bytes of other scripts, and
-- some punctuation. A forward slash is not part of it, because `dir` reads it as a switch.
local PLAIN = "^[%w\128-\255\\:._~+'%-]+$"

-- A URL of these characters means the same to both shells without quotes. `%` is part of it
-- for the percent-encoding of URLs, which cmd.exe leaves as it is when no variable has that name.
local PLAIN_URL = "^[%w:/%%._~@+%-]+$"

-- An address that git fetches from, as one word of a command line: a plain URL stays bare, so
-- that it also reaches vfox 1.0.12 and older on Windows, which cannot pass quotes on, and
-- anything else is quoted as a path is. Nil where it cannot be one word.
---@param address string
---@return string?
function M.address(address)
    if address:find(PLAIN_URL) then
        return address
    end
    return M.quote(address)
end

-- `address` as output may show it: without the user name and the password of a URL, and
-- without its query, which is where tokens go.
---@param address string
---@return string
function M.redact(address)
    return (address:gsub("://[^/]*@", "://***@"):gsub("%?.*$", "?***"))
end

-- `path` as one word of a command line, or nil where it cannot be one.
--
-- On Windows the shell is cmd.exe. A path that is not PLAIN goes in double quotes, so that a
-- space does not split it and a & or | in a directory name does not end the command. vfox
-- 1.0.13 and newer pass the command line through verbatim (the fix for version-fox/vfox#712).
-- vfox 1.0.12 and older quote it again, and git gets the added quotes as part of the path:
-- there a quoted path fails, and what follows a & still does not run. A PLAIN path stays bare,
-- so that it keeps working on those versions. cmd expands %NAME% inside double quotes too, and
-- a double quote or a control character is not part of a Windows file name: such a path gets
-- nil, and the caller leaves its command out.
--
-- Elsewhere the shell is /bin/sh, and single quotes hold any name.
---@param path string
---@return string?
function M.quote(path)
    if RUNTIME.osType ~= "windows" then
        return "'" .. path:gsub("'", "'\\''") .. "'"
    end
    if path:find('[%%"%c]') then
        return nil
    end
    if path:find(PLAIN) then
        return path
    end
    return '"' .. path .. '"'
end

-- The names in the directory `dir`, sorted. Listing runs a process (`ls` or `find` on POSIX,
-- `dir` on Windows, where only directories are listed). A directory that is not there lists as
-- nothing, never as an error, and so does a path that `quote` refuses. With `realOnly`, only
-- directories are listed, and links to them are left out.
---@param dir string
---@param realOnly boolean?
---@return string[]
function M.list(dir, realOnly)
    if type(dir) ~= "string" or dir == "" then
        return {}
    end
    local quoted = M.quote(dir)
    if quoted == nil then
        return {}
    end
    local cmd
    if RUNTIME.osType == "windows" then
        cmd = (realOnly and "dir /b /ad-l " or "dir /b /ad ") .. quoted .. " 2>nul"
    elseif realOnly then
        -- -H: `dir` itself can be a link, to another disk for example.
        cmd = "find -H " .. quoted .. " -maxdepth 1 -mindepth 1 -type d"
    else
        cmd = "ls -1 " .. quoted
    end
    local ok, pipe = pcall(io.popen, cmd)
    if not ok or pipe == nil then
        return {}
    end
    local okRead, content = pcall(function()
        return pipe:read("*a")
    end)
    pcall(function()
        pipe:close()
    end)
    if not okRead or type(content) ~= "string" then
        return {}
    end
    local names = {}
    for line in (content .. "\n"):gmatch("(.-)\n") do
        line = line:match("^%s*(.-)%s*$")
        if line ~= "" then
            -- `find` prints paths: the name is the last part.
            table.insert(names, line:match("[^/\\]*$"))
        end
    end
    table.sort(names)
    return names
end

return M
