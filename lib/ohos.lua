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
local git = require("git")
local shell = require("shell")

require("util")

-- The fork tags its releases `3.41.10-ohos-1.0.0`, and, since 2026-10-15, `3.41.9+ohos-1.0.2`.
local MARKERS = { "-ohos-", "+ohos-" }
local REPO = "CPF-Flutter/flutter_flutter"
local PAGE_SIZE = 100
local RELEASES_URL = "https://gitcode.com/api/v5/repos/%s/releases?per_page=" .. PAGE_SIZE
-- The releases come oldest first, a page at a time. Ten pages are far more than there are.
local MAX_PAGES = 10
local CLONE_URL = "https://gitcode.com/%s.git"
-- Another repository to fetch a build from, such as a mirror of your own.
local REPOSITORY_ENV = "VFOX_FLUTTER_OHOS_REPOSITORY"
local NOTE = "OpenHarmony"
-- Installing an OpenHarmony build cannot go on without the releases, so it waits for them:
-- five attempts, ten seconds apart. HTTP 429 (rate limited) waits progressively longer, so
-- installs can ride out short quota windows instead of failing immediately. Ordinary errors
-- keep the short delay: there is no window to wait out.
local INSTALL = { attempts = 5, delay = 10, rateLimited = { 30, 60, 120, 180 } }
-- Listing them only adds names to `vfox search`, and every command that lists versions would
-- wait along with it: two attempts, and HTTP 429 ends them, since a quota window lasts much
-- longer than a list is worth waiting for. The caller says the list is incomplete.
local LIST = { attempts = 2, delay = 2 }

local M = {}

function M.isOhosVersion(version)
    if type(version) ~= "string" then
        return false
    end
    for _, marker in ipairs(MARKERS) do
        if version:find(marker, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function isRateLimited(resp, err)
    return err == nil and resp ~= nil and resp.status_code == 429
end

local function releasesPage(policy, page)
    local url = RELEASES_URL:format(REPO)
    if page > 1 then
        url = url .. "&page=" .. page
    end
    local lastErr = "unknown error"
    for attempt = 1, policy.attempts do
        local resp, err = http.get({ url = url })
        if err == nil and resp ~= nil and resp.status_code == 200 then
            local ok, body = pcall(json.decode, resp.body)
            -- An array: an error object, which gitcode.com can send with a status of 200, is not.
            if ok and type(body) == "table" and (body[1] ~= nil or next(body) == nil) then
                return body
            end
            lastErr = "the releases response is not a JSON array"
        else
            lastErr = err or ("HTTP " .. tostring(resp and resp.status_code))
        end
        if attempt < policy.attempts then
            if isRateLimited(resp, err) then
                local waits = policy.rateLimited
                if waits == nil then
                    break
                end
                sleep(waits[attempt] or waits[#waits])
            else
                sleep(policy.delay)
            end
        end
    end
    return nil, lastErr
end

-- Every release, or nil and the reason when a page could not be read.
local function releases(policy)
    local all = {}
    for page = 1, MAX_PAGES do
        local body, err = releasesPage(policy, page)
        if body == nil then
            return nil, err
        end
        for _, info in ipairs(body) do
            table.insert(all, info)
        end
        if #body < PAGE_SIZE then
            break
        end
    end
    return all
end

-- The OpenHarmony releases as `Available` entries, or nil and the reason when gitcode.com
-- does not answer.
function M.list()
    local body, err = releases(LIST)
    if body == nil then
        return nil, err
    end
    local result = {}
    for _, info in ipairs(body) do
        local version = info.tag_name
        if M.isOhosVersion(version) then
            table.insert(result, {
                version = version,
                url = CLONE_URL:format(REPO),
                key = version,
                note = NOTE,
            })
        end
    end
    return result
end

-- A commit hash, which pins the code that git fetches. The API could name a branch instead.
local function isCommitHash(name)
    return name:match("^%x+$") ~= nil and (#name == 40 or #name == 64)
end

-- Where to fetch a release's code from, gitcode.com or the repository that
-- VFOX_FLUTTER_OHOS_REPOSITORY names, and that address as it is shown. git checks what it
-- receives against a commit hash, so another repository can only hand out the code of the
-- release gitcode.com names. A branch it could point anywhere, and is refused there.
local function repository(commit)
    local address = os.getenv(REPOSITORY_ENV)
    if address == nil or address == "" then
        local url = CLONE_URL:format(REPO)
        return url, url
    end
    local shown = shell.redact(address)
    if not isCommitHash(commit) then
        error(REPOSITORY_ENV .. " needs the release to name a commit hash, and gitcode.com names " .. commit)
    end
    -- git runs in the checkout, and would take a relative path as one inside it.
    -- A `~` the shell would not expand, as in quotes, is a directory of that name.
    if not (address:find("://", 1, true) or address:match("^[^/\\]+:") or address:match("^[/\\]")) then
        error(REPOSITORY_ENV .. " needs a URL or an absolute path, not " .. shown)
    end
    if shell.address(address) == nil then
        error("cmd.exe cannot take the address in " .. REPOSITORY_ENV .. ": " .. shown)
    end
    io.write(string.format("Using OpenHarmony repository %s\n", shown))
    io.flush()
    return address, shown
end

function M.checkout(version, requestedArch)
    if requestedArch ~= nil then
        error("flutter " .. version .. " has no architecture variants")
    end
    local commit
    local body, err = releases(INSTALL)
    if body == nil then
        error("OpenHarmony releases are unavailable from " .. RELEASES_URL:format(REPO) .. ": " .. tostring(err))
    end
    for _, info in ipairs(body) do
        if info.tag_name == version then
            commit = info.target_commitish
            break
        end
    end
    if commit == nil or commit == "" then
        error("flutter " .. version .. " is not an OpenHarmony release")
    end
    local dir = git.workDir(version)
    if dir == nil then
        error("cannot resolve the vfox home directory")
    end
    local address, shown = repository(commit)
    -- Without a commit hash, the release's own tag is what holds its code.
    local ref = isCommitHash(commit) and commit or "refs/tags/" .. version
    git.resetDir(dir)
    if not git.init(dir) then
        error("failed to initialize git in " .. dir .. " (is git installed?)")
    end
    if not git.fetch(dir, address, ref) then
        error("failed to fetch " .. ref .. " from " .. shown)
    end
    if not git.checkoutHead(dir) then
        error("failed to check out " .. commit .. " in " .. dir)
    end
    -- The tag of the release, made in the checkout: Flutter takes its version from the tags of
    -- the checkout, and without one reports 0.0.0-unknown, which fails `flutter pub get` for
    -- every app that asks for a Flutter version.
    if not git.tagHead(dir, version) then
        error("failed to tag " .. commit .. " as " .. version .. " in " .. dir)
    end
    if not git.hasEnginePin(dir) then
        error("the checkout at " .. commit .. " has no engine version pin")
    end
    return {
        version = version,
        url = dir,
        note = NOTE,
    }
end

function M.clean(version)
    local dir = git.workDir(version)
    if dir ~= nil then
        git.removeDir(dir)
    end
end

return M
