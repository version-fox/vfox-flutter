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

-- The installs that are git checkouts: source installs on Linux ARM64 and Windows ARM64, and
-- OpenHarmony builds. PreInstall plans a checkout, and PostInstall makes it in the directory
-- vfox made for the install. A checkout made anywhere else would have to be moved there,
-- which vfox does by renaming, and a rename does not cross file systems. It also leaves
-- nothing behind: vfox removes the directory of an install that fails.

local git = require("git")

local M = {}

-- vfox runs the two hooks of an install in one Lua state.
local planned

-- Plans the checkout of an install:
--   remote  where to fetch from, and `shown`, that address as output may show it
--   ref     the commit, or the ref, to fetch
--   tag     the release, which is tagged in the checkout
--   branch  the branch of the release's channel, or nil
function M.plan(checkout)
    -- vfox removes a version that it installs again before PostInstall runs, so a repository
    -- that does not answer has to stop the install here.
    if not git.reaches(checkout.remote) then
        error("cannot reach " .. checkout.shown .. " (is git installed?)")
    end
    planned = checkout
end

-- Returns the planned checkout and forgets it; nil where nothing was planned.
function M.take()
    local checkout = planned
    planned = nil
    return checkout
end

-- Makes `checkout` in the empty directory `dir`. git checks what it fetches by a commit hash
-- against that hash, so the repository can only hand out the code of that commit.
function M.make(checkout, dir)
    if not git.init(dir) then
        error("failed to initialize git in " .. dir .. " (is git installed?)")
    end
    if not git.fetch(dir, checkout.remote, checkout.ref) then
        error("failed to fetch " .. checkout.ref .. " from " .. checkout.shown)
    end
    if not git.checkoutHead(dir, checkout.branch) then
        error("failed to check out " .. checkout.ref .. " in " .. dir)
    end
    -- Flutter takes its version from the tags of the checkout. Without one it reports
    -- 0.0.0-unknown, and `flutter pub get` fails for every app that asks for a Flutter version.
    if not git.tagHead(dir, checkout.tag) then
        error("failed to tag " .. checkout.ref .. " as " .. checkout.tag .. " in " .. dir)
    end
    if not git.hasEnginePin(dir) then
        error("the checkout at " .. checkout.ref .. " has no engine version pin")
    end
end

return M
