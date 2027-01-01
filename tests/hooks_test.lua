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

package.path = "./lib/?.lua;" .. package.path

local fixture, requests, mirror, sleeps
-- What gitcode.com answers, when a test wants it to answer anything but the fixture: a function
-- of the request that returns what http.get returns, and the releases that its 200 carries.
local gitcode, gitcodeReleases
-- What the release index answers; "fixture" decodes to `fixture`.
local indexBody
-- A function of the request that returns what http.get returns for the release index, when a
-- test wants it to answer anything but 200 with `indexBody`.
local indexAnswer
local originalGetenv = os.getenv
-- A test sets testEnvOverrides to run with a scratch environment instead of
-- the real one: lookups hit the table first, and anything it does not name
-- reads as absent.
local testEnvOverrides = nil
-- Variables of the plugin that the host must not set for the tests.
local HOST_VARIABLES = {
    VFOX_FLUTTER_GITHUB_MIRROR = true,
    VFOX_FLUTTER_OHOS_REPOSITORY = true,
    HOMEBREW_PREFIX = true,
    GIT_DIR = true,
    GIT_WORK_TREE = true,
    GIT_INDEX_FILE = true,
    GIT_OBJECT_DIRECTORY = true,
    GIT_COMMON_DIR = true,
    GIT_DEFAULT_REF_FORMAT = true,
}
os.getenv = function(name)
    if testEnvOverrides ~= nil then
        return testEnvOverrides[name]
    end
    if name == "FLUTTER_STORAGE_BASE_URL" then
        return mirror
    end
    if HOST_VARIABLES[name] then
        return nil
    end
    return originalGetenv(name)
end
-- The SDKs and Linux loaders on the test host need not match the simulated machine.
local loaders = {}
local originalOpen = io.open
rawset(io, "open", function(file, mode)
    local name = tostring(file)
    if name:match("^/lib%d*/ld%-") then
        if loaders[name] then
            return { close = function() end }
        end
        return nil
    end
    local roots = { "/opt/flutter", "/usr/local/flutter", "/opt/homebrew/", "/usr/local/Caskroom/", "/home/linuxbrew/" }
    for _, root in ipairs(roots) do
        if name:sub(1, #root) == root then
            return nil
        end
    end
    return originalOpen(file, mode)
end)
package.preload.http = function()
    return {
        get = function(request)
            table.insert(requests, request.url)
            if request.url:find("gitcode.com", 1, true) then
                if gitcode ~= nil then
                    return gitcode(request)
                end
                return { status_code = 200, body = "gitcode releases" }, nil
            end
            if indexAnswer ~= nil then
                return indexAnswer(request)
            end
            return { status_code = 200, body = indexBody }, nil
        end,
    }
end
package.preload.json = function()
    return {
        decode = function(body)
            if body == "gitcode releases" then
                return gitcodeReleases
            end
            if body == "<html>" or tostring(body):sub(1, 3) == "\239\187\191" then
                return nil, "invalid character"
            end
            if body == "gitcode error" then
                return { error_code = 429 }
            end
            -- bin/cache/flutter.version.json of an SDK
            local recorded = tostring(body):match('"frameworkVersion"%s*:%s*"([^"]*)"')
            if recorded ~= nil then
                return { frameworkVersion = recorded }
            end
            return fixture
        end,
    }
end

local function equal(actual, expected)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

-- Everything the plugin writes to stderr while fn runs.
local function captureStderr(fn)
    local written = {}
    local original = io.stderr
    rawset(io, "stderr", {
        write = function(_, text)
            table.insert(written, text)
            return true
        end,
    })
    local ok, err = pcall(fn)
    rawset(io, "stderr", original)
    assert(ok, err)
    return table.concat(written)
end

-- Runs fn with every shell command succeeding, and the engine version pin of a checkout present:
-- the checkout code of the plugin runs, git does not. Returns what fn returned and the commands.
local function withoutGit(fn)
    local execute, open = os.execute, io.open
    local commands = {}
    os.execute = function(command)
        table.insert(commands, command)
        return 0
    end
    rawset(io, "open", function(path, mode)
        if type(path) == "string" and path:find("engine.version", 1, true) then
            return { close = function() end }
        end
        return open(path, mode)
    end)
    local ok, result = pcall(fn)
    os.execute = execute
    rawset(io, "open", open)
    assert(ok, result)
    return result, commands
end

-- An install of `version` as vfox runs it: PreInstall, then PostInstall in the directory it
-- made for the install, `path`.
local function runInstall(version, path)
    local result = assert(PLUGIN:PreInstall({ version = version }), "no package selected for " .. version)
    PLUGIN:PostInstall({
        runtimeVersion = "1.1.0",
        sdkInfo = { flutter = { path = path, version = result.version } },
    })
    return result
end

-- runInstall with every command succeeding and no git running. Returns what PreInstall
-- returned and the commands.
local function installWithoutGit(version)
    local manifest = require("manifest")
    local touch = manifest.touchPubspecLock
    manifest.touchPubspecLock = function() end
    local result, commands = withoutGit(function()
        return runInstall(version, "/sdk")
    end)
    manifest.touchPubspecLock = touch
    return result, commands
end

local function release(version, arch, channel, hash)
    return {
        version = version,
        dart_sdk_arch = arch,
        channel = channel,
        hash = hash,
        archive = "sdk/" .. version .. "-" .. (arch or "legacy") .. ".zip",
        sha256 = version .. ":" .. (arch or "legacy"),
        dart_sdk_version = "3.12.0",
    }
end

local function setup(osType, archType, storage)
    loaders = {}
    mirror, requests, sleeps = storage, {}, {}
    gitcode, gitcodeReleases = nil, {}
    indexBody, indexAnswer = "fixture", nil
    RUNTIME = { osType = osType, archType = archType }
    -- Both architectures share the same Flutter commit. Put x64 first to catch
    -- channel selection that relies on the upstream array's order.
    fixture = {
        current_release = { stable = "stable", beta = "beta", dev = "dev" },
        base_url = "https://upstream.example/releases",
        releases = {
            release("3.44.0", "x64", "stable", "stable"),
            release("3.44.0", "arm64", "stable", "stable"),
            release("3.44.0-0.1.pre", "x64", "beta", "beta"),
            release("3.44.0-0.1.pre", "arm64", "beta", "beta"),
            release("3.43.0-0.1.pre", "x64", "dev", "dev"),
            release("3.43.0-0.1.pre", "arm64", "dev", "dev"),
            release("2.10.0", nil, "stable", "legacy"),
        },
    }
    package.loaded.util = nil
    dofile("metadata.lua")
    dofile("hooks/available.lua")
    dofile("hooks/pre_install.lua")
    -- util.lua defines sleep: replace it once it is loaded, and record instead of waiting.
    sleep = function(seconds)
        table.insert(sleeps, seconds)
    end
end

local function installed(request, version, arch)
    local result = PLUGIN:PreInstall({ version = request })
    assert(result, "no package selected for " .. request)
    equal(result.version, version)
    assert(result.url:find("-" .. arch .. ".zip", 1, true), result.url)
    assert(result.sha256:find(":" .. arch, 1, true), result.sha256)
    return result
end

local tests = {}
tests[#tests + 1] = {
    "musl without a glibc loader stops before the first release request",
    function()
        for arch, musl in pairs({ amd64 = "/lib/ld-musl-x86_64.so.1", arm64 = "/lib/ld-musl-aarch64.so.1" }) do
            setup("linux", arch)
            loaders[musl] = true
            local ok, err = pcall(PLUGIN.PreInstall, PLUGIN, { version = "3.44.0" })
            assert(not ok and tostring(err):find("glibc", 1, true), tostring(err))
            equal(#requests, 0)
        end
    end,
}
tests[#tests + 1] = {
    "a glibc loader alongside musl still allows an install",
    function()
        setup("linux", "amd64")
        loaders["/lib/ld-musl-x86_64.so.1"] = true
        loaders["/lib64/ld-linux-x86-64.so.2"] = true
        installed("3.44.0", "3.44.0", "x64")

        setup("linux", "arm64")
        loaders["/lib/ld-musl-aarch64.so.1"] = true
        loaders["/lib/ld-linux-aarch64.so.1"] = true
        installed("3.44.0", "3.44.0", "arm64")
    end,
}
tests[#tests + 1] = {
    "all variants are listed with native architecture first",
    function()
        for _, arch in ipairs({ "arm64", "amd64" }) do
            setup("darwin", arch)
            local versions = PLUGIN:Available({})
            equal(#versions, 7)
            equal(versions[1].version, "3.44.0-" .. (arch == "amd64" and "x64" or arch))
            local found = {}
            for _, version in ipairs(versions) do
                found[version.version] = true
            end
            assert(found["3.44.0-x64"] and found["3.44.0-arm64"])
            assert(found[arch == "amd64" and "2.10.0" or "2.10.0-x64"], "the release without metadata")
            equal(versions[1].addition[1].version, "3.12.0")
        end
    end,
}
tests[#tests + 1] = {
    "explicit architectures select matching archives",
    function()
        setup("darwin", "arm64")
        installed("3.44.0-x64", "3.44.0-x64", "x64")
        installed("3.44.0-arm64", "3.44.0-arm64", "arm64")
    end,
}
tests[#tests + 1] = {
    "latest keeps the default architecture when a foreign build is newer",
    function()
        setup("darwin", "arm64")
        table.insert(fixture.releases, 1, release("3.45.0", "x64", "beta", "newer"))
        local versions = PLUGIN:Available({})
        equal(versions[1].version, "3.44.0-arm64")
        installed(versions[1].version, "3.44.0-arm64", "arm64")
    end,
}
tests[#tests + 1] = {
    "existing version commands retain native selection and version names",
    function()
        for _, platform in ipairs({ "darwin", "linux", "windows" }) do
            for _, arch in ipairs({ "arm64", "amd64" }) do
                setup(platform, arch)
                installed("3.44.0", "3.44.0", arch == "amd64" and "x64" or arch)
            end
        end
    end,
}
tests[#tests + 1] = {
    "channels use the native architecture even when hashes are shared",
    function()
        for _, arch in ipairs({ "arm64", "amd64" }) do
            setup("darwin", arch)
            for channel, version in pairs({ stable = "3.44.0", beta = "3.44.0-0.1.pre" }) do
                installed(channel, version, arch == "amd64" and "x64" or arch)
                installed(channel .. "-x64", version .. "-x64", "x64")
                installed(channel .. "-arm64", version .. "-arm64", "arm64")
            end
        end
    end,
}
tests[#tests + 1] = {
    "the retired dev channel is not resolved",
    function()
        setup("darwin", "arm64")
        equal(PLUGIN:PreInstall({ version = "dev" }), nil)
        equal(PLUGIN:PreInstall({ version = "dev-x64" }), nil)
    end,
}
tests[#tests + 1] = {
    "pre-release versions retain their full version strings",
    function()
        setup("darwin", "arm64")
        installed("3.44.0-0.1.pre", "3.44.0-0.1.pre", "arm64")
        installed("3.44.0-0.1.pre-x64", "3.44.0-0.1.pre-x64", "x64")
    end,
}
tests[#tests + 1] = {
    "architecture suffixes do not change version ordering",
    function()
        setup("darwin", "arm64")
        equal(compare_versions("3.44.0-arm64", "3.44.0-x64"), 0)
        equal(compare_versions("3.44.0", "3.44.0-arm64"), 0)
        assert(compare_versions("3.44.0-arm64", "3.44.0-0.1.pre-x64") > 0)
        assert(compare_versions("3.44.0-0.2.pre-x64", "3.44.0-0.1.pre-arm64") > 0)
    end,
}
tests[#tests + 1] = {
    "mirror is used for index and every architecture's archive",
    function()
        setup("darwin", "arm64", "https://mirror.example/flutter/")
        local result = installed("3.44.0-x64", "3.44.0-x64", "x64")
        equal(requests[1], "https://mirror.example/flutter/flutter_infra_release/releases/releases_macos.json")
        equal(result.url, "https://mirror.example/flutter/flutter_infra_release/releases/sdk/3.44.0-x64.zip")
    end,
}
tests[#tests + 1] = {
    "a release without architecture metadata is an x64 build",
    function()
        for _, platform in ipairs({ "darwin", "linux", "windows" }) do
            setup(platform, "amd64")
            installed("2.10.0", "2.10.0", "legacy")
            installed("2.10.0-x64", "2.10.0-x64", "legacy")
            equal(PLUGIN:PreInstall({ version = "2.10.0-arm64" }), nil)
        end
        for _, platform in ipairs({ "darwin", "windows" }) do
            setup(platform, "arm64")
            local names = {}
            for _, info in ipairs(PLUGIN:Available({ officialOnly = true })) do
                names[info.version] = true
            end
            assert(names["2.10.0-x64"] and not names["2.10.0"], "not listed as the x64 build it is")
            installed("2.10.0-x64", "2.10.0-x64", "legacy")
            equal(PLUGIN:PreInstall({ version = "2.10.0-arm64" }), nil)
            local ok, err = pcall(PLUGIN.PreInstall, PLUGIN, { version = "2.10.0" })
            assert(not ok and tostring(err):find("install flutter@2.10.0-x64 for it", 1, true), tostring(err))
        end
    end,
}
tests[#tests + 1] = {
    "missing architecture never falls back to an incompatible archive",
    function()
        setup("darwin", "arm64")
        fixture.releases = { release("3.44.0", "x64", "stable", "stable") }
        for _, request in ipairs({ "3.44.0", "stable" }) do
            local ok, err = pcall(PLUGIN.PreInstall, PLUGIN, { version = request })
            assert(not ok and tostring(err):find("install flutter@3.44.0-x64 for it", 1, true), tostring(err))
        end
        equal(PLUGIN:PreInstall({ version = "stable-arm64" }), nil)
        equal(PLUGIN:PreInstall({ version = "3.45.0" }), nil)
        installed("stable-x64", "3.44.0-x64", "x64")
    end,
}
tests[#tests + 1] = {
    "fetch gives up on a stalled transfer and retries",
    function()
        RUNTIME = { osType = "linux", archType = "amd64" }
        local git = require("git")
        local commands, exits = {}, { 1, 1, 0, 1, 1, 1 }
        local execute = os.execute
        os.execute = function(command)
            table.insert(commands, command)
            return table.remove(exits, 1)
        end
        local first = git.fetch("/sdk", "https://example.invalid/flutter.git", "refs/tags/3.44.0")
        local second = git.fetch("/sdk", "https://example.invalid/flutter.git", "refs/tags/3.44.0")
        -- asking whether the repository answers is tried as often
        exits = { 1, 1, 0, 1, 1, 1 }
        local reached = git.reaches("https://example.invalid/flutter.git")
        local unreached = git.reaches("https://example.invalid/flutter.git")
        os.execute = execute
        equal(first, true)
        equal(second, false)
        equal(reached, true)
        equal(unreached, false)
        equal(#commands, 12)
        assert(commands[7]:find("ls-remote https://example.invalid/flutter.git HEAD >/dev/null", 1, true), commands[7])
        local guard = "git -C '/sdk' -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=60 fetch "
        assert(commands[1]:find(guard, 1, true), commands[1])
    end,
}
tests[#tests + 1] = {
    "a wait on Windows needs no console",
    function()
        package.loaded.util = nil
        require("util")
        local commands = {}
        local execute = os.execute
        os.execute = function(command)
            table.insert(commands, command)
            return 0
        end
        RUNTIME = { osType = "windows", archType = "amd64" }
        sleep(10)
        RUNTIME = { osType = "linux", archType = "amd64" }
        sleep(10)
        os.execute = execute
        equal(table.concat(commands, "\n"), "ping -n 11 127.0.0.1 >NUL\nsleep 10")
    end,
}
tests[#tests + 1] = {
    "installing an official release never asks gitcode.com",
    function()
        setup("linux", "amd64")
        installed("3.44.0", "3.44.0", "x64")
        installed("stable", "3.44.0", "x64")
        installed("3.44.0-0.1.pre-x64", "3.44.0-0.1.pre-x64", "x64")
        for _, url in ipairs(requests) do
            assert(not url:find("gitcode.com", 1, true), "asked " .. url)
        end
        -- `vfox search`, and the `latest` of `vfox install`, list the OpenHarmony releases too
        requests = {}
        PLUGIN:Available({})
        local asked = 0
        for _, url in ipairs(requests) do
            if url:find("gitcode.com", 1, true) then
                asked = asked + 1
            end
        end
        equal(asked, 1)
    end,
}
tests[#tests + 1] = {
    "a rate-limited gitcode.com costs a listing no wait, and the listing says what is missing",
    function()
        setup("linux", "amd64")
        gitcode = function()
            return { status_code = 429, body = "limited" }, nil
        end
        local versions
        local warning = captureStderr(function()
            versions = PLUGIN:Available({})
        end)
        equal(#versions, 7)
        equal(#sleeps, 0)
        assert(warning:find("OpenHarmony releases could not be read from gitcode.com (HTTP 429)", 1, true), warning)
        assert(warning:find("only the official releases are listed", 1, true), warning)
    end,
}
tests[#tests + 1] = {
    "a listing tries a failed gitcode.com request once more",
    function()
        setup("linux", "amd64")
        local calls = 0
        gitcode = function()
            calls = calls + 1
            return nil, "connection refused"
        end
        local warning = captureStderr(function()
            PLUGIN:Available({})
        end)
        equal(calls, 2)
        equal(tostring(table.concat(sleeps, ",")), "2")
        assert(warning:find("connection refused", 1, true), warning)
    end,
}
tests[#tests + 1] = {
    "installing an OpenHarmony build waits out a rate-limited gitcode.com",
    function()
        setup("linux", "amd64")
        gitcodeReleases = { { tag_name = "3.41.10-ohos-1.0.0", target_commitish = string.rep("c", 40) } }
        local calls = 0
        gitcode = function()
            calls = calls + 1
            if calls <= 4 then
                return { status_code = 429, body = "limited" }, nil
            end
            return { status_code = 200, body = "gitcode releases" }, nil
        end
        local result, commands = installWithoutGit("3.41.10-ohos-1.0.0")
        equal(result.version, "3.41.10-ohos-1.0.0")
        equal(result.url, nil)
        equal(calls, 5)
        equal(table.concat(sleeps, ","), "30,60,120,180")
        local fetch = "fetch -q --depth 1 https://gitcode.com/CPF-Flutter/flutter_flutter.git " .. string.rep("c", 40)
        local fetched = false
        for _, command in ipairs(commands) do
            fetched = fetched or command:find(fetch, 1, true) ~= nil
        end
        assert(fetched, "the commit was not fetched")
    end,
}
tests[#tests + 1] = {
    "OpenHarmony releases tagged with +ohos- are listed and installable",
    function()
        setup("linux", "amd64")
        gitcodeReleases = {
            { tag_name = "3.41.10-ohos-1.0.0", target_commitish = "aaa111" },
            { tag_name = "3.41.9+ohos-1.0.2", target_commitish = string.rep("b", 40) },
            { tag_name = "v0.0.1", target_commitish = "ccc333" },
        }
        gitcode = function()
            return { status_code = 200, body = "gitcode releases" }, nil
        end
        local names = {}
        for _, info in ipairs(PLUGIN:Available({})) do
            table.insert(names, info.version)
        end
        -- after the seven official releases, newest first, and without the tag that is neither
        equal(#names, 9)
        equal(names[8], "3.41.10-ohos-1.0.0")
        equal(names[9], "3.41.9+ohos-1.0.2")
        local result, commands = installWithoutGit("3.41.9+ohos-1.0.2")
        equal(result.version, "3.41.9+ohos-1.0.2")
        local fetched = false
        for _, command in ipairs(commands) do
            fetched = fetched or command:find(" " .. string.rep("b", 40), 1, true) ~= nil
        end
        assert(fetched, "the commit was not fetched")
        local ok, err = pcall(PLUGIN.PreInstall, PLUGIN, { version = "3.41.9+ohos-1.0.2-x64" })
        assert(not ok and tostring(err):find("has no architecture variants", 1, true), tostring(err))
    end,
}
tests[#tests + 1] = {
    "VFOX_FLUTTER_OHOS_REPOSITORY names where an OpenHarmony build is fetched from",
    function()
        local hash = string.rep("ab", 20)
        -- Installs with the variable set to `address`, git not running. Returns whether it
        -- worked, the error, the git commands, and what was printed.
        local function install(osType, address, commit)
            setup(osType, "amd64")
            gitcodeReleases = { { tag_name = "3.41.10-ohos-1.0.0", target_commitish = commit or hash } }
            gitcode = function()
                return { status_code = 200, body = "gitcode releases" }, nil
            end
            testEnvOverrides = {
                HOME = osType == "windows" and "C:\\Users\\tester" or "/home/tester",
                VFOX_FLUTTER_OHOS_REPOSITORY = address,
            }
            local write, printed = io.write, {}
            rawset(io, "write", function(text)
                table.insert(printed, text)
            end)
            -- Returned, not assigned to a local of this function: gopher-lua detaches the
            -- locals that closures share when an error is raised.
            local manifest = require("manifest")
            local touch = manifest.touchPubspecLock
            manifest.touchPubspecLock = function() end
            local failure, commands = withoutGit(function()
                local ok, err = pcall(runInstall, "3.41.10-ohos-1.0.0", "/sdk")
                return not ok and tostring(err) or nil
            end)
            manifest.touchPubspecLock = touch
            rawset(io, "write", write)
            testEnvOverrides = nil
            return failure == nil, failure, table.concat(commands, "\n"), table.concat(printed)
        end
        local function fetches(commands, remote)
            return commands:find(" fetch -q --depth 1 " .. remote .. " " .. hash, 1, true) ~= nil
        end
        for _, address in ipairs({ false, "" }) do
            local ok, err, commands, printed = install("linux", address or nil)
            assert(ok, err)
            assert(fetches(commands, "https://gitcode.com/CPF-Flutter/flutter_flutter.git"), commands)
            equal(printed, "")
        end
        local ok, err, commands, printed = install("linux", "https://git.example.com/mirrors/flutter_flutter.git")
        assert(ok, err)
        assert(fetches(commands, "https://git.example.com/mirrors/flutter_flutter.git"), commands)
        assert(not commands:find("gitcode.com", 1, true), commands)
        equal(printed, "Using OpenHarmony repository https://git.example.com/mirrors/flutter_flutter.git\n")
        -- A password and a token go to git, not to the output.
        local private = "https://me:p@ss@git.example.com/flutter.git?private_token=secret"
        ok, err, commands, printed = install("linux", private)
        assert(ok, err)
        assert(fetches(commands, "'" .. private .. "'"), commands)
        equal(printed, "Using OpenHarmony repository https://***@git.example.com/flutter.git?***\n")
        -- Paths are quoted where a shell would read them otherwise, and URLs stay bare on
        -- Windows too, where vfox 1.0.12 and older cannot pass quotes on.
        for _, case in ipairs({
            { "linux", "/srv/my mirrors/flutter.git", "'/srv/my mirrors/flutter.git'" },
            { "windows", "D:\\mirrors\\flutter.git", "D:\\mirrors\\flutter.git" },
            { "windows", "D:\\R&D\\flutter.git", '"D:\\R&D\\flutter.git"' },
            { "windows", "ssh://git@git.example.com/flutter.git", "ssh://git@git.example.com/flutter.git" },
            { "windows", "https://git.example.com/a%20b/flutter.git", "https://git.example.com/a%20b/flutter.git" },
            { "linux", "git@git.example.com:mirrors/flutter.git", "git@git.example.com:mirrors/flutter.git" },
        }) do
            ok, err, commands = install(case[1], case[2])
            assert(ok, err)
            assert(fetches(commands, case[3]), commands)
        end
        ok, err, commands = install("windows", "D:\\100%\\flutter.git")
        assert(not ok and err:find("cmd.exe cannot take the address", 1, true), tostring(err))
        equal(commands, "")
        -- git runs in the checkout: a relative path would point inside it.
        for _, address in ipairs({ "mirrors/flutter.git", "~/my mirrors/flutter.git" }) do
            ok, err, commands = install("linux", address)
            assert(not ok and err:find("needs a URL or an absolute path", 1, true), tostring(err))
            equal(commands, "")
        end
        -- Only a commit hash pins the code: a branch of another repository could be anything.
        ok, err, commands = install("linux", "https://git.example.com/flutter.git", "oh-3.41.9-release")
        assert(not ok and err:find("needs the release to name a commit hash", 1, true), tostring(err))
        equal(commands, "")
        -- From gitcode.com itself, a release that names a branch is fetched by its tag.
        ok, err, commands = install("linux", nil, "oh-3.41.9-release")
        assert(ok, err)
        local tag = "flutter_flutter.git refs/tags/3.41.10-ohos-1.0.0"
        assert(commands:find(tag, 1, true), commands)
    end,
}
-- Real git for the tests of whole installs, away from your git configuration, or nil (and a
-- SKIP line for `name`) without git and a POSIX shell.
local function realGit(name)
    local execute = os.execute
    local function succeeded(status)
        return status == 0 or status == true
    end
    if originalGetenv("OS") == "Windows_NT" or not succeeded(execute("git --version >/dev/null 2>&1")) then
        print("SKIP " .. name .. ": needs git and a POSIX shell")
        return nil
    end
    local base = os.tmpname()
    os.remove(base)
    local environment = "export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1; "
    local self = { base = base }
    function self.run(command)
        return succeeded(execute(environment .. command))
    end
    function self.output(command)
        assert(self.run(command .. " >'" .. base .. "/output'"), command)
        local file = assert(io.open(base .. "/output", "rb"))
        local text = file:read("*a")
        file:close()
        return (text:gsub("%s+$", ""))
    end
    -- A repository with one commit that holds an engine pin and says `text`.
    function self.repository(dirName, text)
        local dir = base .. "/" .. dirName
        assert(self.run("mkdir -p '" .. dir .. "/bin/internal'"))
        for path, content in pairs({ ["bin/internal/engine.version"] = "e\n", marker = text }) do
            local file = assert(io.open(dir .. "/" .. path, "wb"))
            file:write(content)
            file:close()
        end
        local git = "git -C '" .. dir .. "' -c user.name=t -c user.email=t@t "
        assert(self.run("git init -q '" .. dir .. "'"))
        assert(self.run(git .. "add ."))
        assert(self.run(git .. "commit -q -m c"))
        return dir, self.output(git .. "rev-parse HEAD")
    end
    local installs = 0
    -- An install with the plugin's commands run for real, quietly, in the scratch home, and
    -- with `variables` set for the plugin and for its commands: PreInstall, then PostInstall in
    -- an empty directory, as vfox makes it. Returns whether it worked, what PreInstall returned
    -- or the error, and the directory.
    function self.install(version, variables)
        installs = installs + 1
        local dir = base .. "/sdks/" .. installs
        assert(self.run("mkdir -p '" .. dir .. "'"))
        local exported = environment
        for name, value in pairs(variables) do
            exported = exported .. "export " .. name .. "='" .. value .. "'; "
        end
        variables.HOME = base .. "/home"
        testEnvOverrides = variables
        local write = io.write
        rawset(io, "write", function() end)
        rawset(os, "execute", function(command)
            return execute(exported .. command)
        end)
        local ok, result = pcall(runInstall, version, dir)
        rawset(os, "execute", execute)
        rawset(io, "write", write)
        testEnvOverrides = nil
        return ok, result, dir
    end
    function self.remove()
        execute("rm -rf '" .. base .. "'")
    end
    return self
end
tests[#tests + 1] = {
    "a build from another repository is the commit gitcode.com names",
    function()
        local git = realGit("a build from another repository")
        if git == nil then
            return
        end
        setup("linux", "amd64")
        local mirror, commit = git.repository("mirror", "the release")
        local other = git.repository("other", "something else")
        gitcodeReleases = { { tag_name = "3.41.9+ohos-1.0.2", target_commitish = commit } }
        gitcode = function()
            return { status_code = 200, body = "gitcode releases" }, nil
        end
        local function install(from)
            return git.install("3.41.9+ohos-1.0.2", { VFOX_FLUTTER_OHOS_REPOSITORY = "file://" .. from })
        end
        local ok, result, dir = install(mirror)
        local text, tags = "", ""
        if ok then
            text = git.output("cat '" .. dir .. "/marker'")
            -- Flutter reads its version from the tags at HEAD.
            tags = git.output("git -C '" .. dir .. "' tag --points-at HEAD")
        end
        -- The other repository does not have the commit, so nothing of it is installed.
        local otherOk, otherResult = install(other)
        git.remove()
        assert(ok, tostring(result))
        equal(text, "the release")
        equal(tags, "3.41.9+ohos-1.0.2")
        assert(not otherOk and tostring(otherResult):find("failed to fetch " .. commit, 1, true), tostring(otherResult))
    end,
}
tests[#tests + 1] = {
    "a source install is the commit the release index names, tagged, on its channel's branch",
    function()
        local git = realGit("a source install")
        if git == nil then
            return
        end
        setup("linux", "arm64")
        local source = require("source")
        local origin, commit = git.repository("origin", "the release")
        -- Flutter's tag can have moved on from the commit the index names, as that of 3.13.3.
        assert(git.run("git -C '" .. origin .. "' -c user.name=t -c user.email=t@t commit -q --allow-empty -m later"))
        assert(git.run("git -C '" .. origin .. "' tag 3.44.0-0.1.pre"))
        local other = git.repository("other", "something else")
        assert(git.run("git -C '" .. other .. "' tag 3.44.0-0.1.pre"))
        fixture.releases = { release("3.44.0-0.1.pre", "x64", "beta", commit) }
        fixture.current_release = { beta = commit }
        local repoUrl = source.repoUrl
        local function install(from)
            source.repoUrl = function()
                return "file://" .. from
            end
            return git.install("beta", {})
        end
        local ok, result, dir = install(origin)
        local state = ""
        if ok then
            local at = "git -C '" .. dir .. "' "
            state = git.output(at .. "rev-parse HEAD")
                .. " "
                .. git.output(at .. "tag --points-at HEAD")
                .. " "
                .. git.output(at .. "symbolic-ref --short HEAD")
                .. " ["
                .. git.output(at .. "remote")
                .. "]"
        end
        -- A repository that lacks the commit hands out nothing in its place, and one that does
        -- not answer stops the install in PreInstall, before vfox removes what it replaces.
        local otherOk, otherError = install(other)
        source.repoUrl = function()
            return "file://" .. git.base .. "/nothing"
        end
        local goneOk, goneError = pcall(PLUGIN.PreInstall, PLUGIN, { version = "beta" })
        source.repoUrl = repoUrl
        git.remove()
        assert(ok and result, tostring(result))
        equal(result.version, "3.44.0-0.1.pre")
        equal(result.url, nil)
        equal(state, commit .. " 3.44.0-0.1.pre beta []")
        assert(not otherOk and tostring(otherError):find("failed to fetch " .. commit, 1, true), tostring(otherError))
        assert(not goneOk and tostring(goneError):find("cannot reach file://", 1, true), tostring(goneError))
    end,
}
tests[#tests + 1] = {
    "PostInstall makes the checkout PreInstall planned, once, and expects files otherwise",
    function()
        setup("linux", "amd64")
        gitcodeReleases = { { tag_name = "3.41.10-ohos-1.0.0", target_commitish = string.rep("a", 40) } }
        local manifest = require("manifest")
        local touch = manifest.touchPubspecLock
        manifest.touchPubspecLock = function() end
        local base = os.tmpname()
        os.remove(base)
        os.execute("mkdir -p '" .. base .. "/archive/bin' '" .. base .. "/empty'")
        assert(io.open(base .. "/archive/bin/flutter", "wb")):close()
        local function post(sdkInfo)
            local ok, err = pcall(PLUGIN.PostInstall, PLUGIN, { runtimeVersion = "1.1.0", sdkInfo = sdkInfo })
            return ok and "ok" or tostring(err)
        end
        local results, commands = withoutGit(function()
            PLUGIN:PreInstall({ version = "3.41.10-ohos-1.0.0" })
            -- An archive install after it takes nothing of that plan.
            PLUGIN:PreInstall({ version = "3.44.0" })
            local archive = post({ flutter = { path = base .. "/archive", version = "3.44.0" } })
            local empty = post({ flutter = { path = base .. "/empty", version = "3.44.0" } })
            PLUGIN:PreInstall({ version = "3.41.10-ohos-1.0.0" })
            local nowhere = post({})
            local again = post({ flutter = { path = base .. "/empty", version = "3.41.10-ohos-1.0.0" } })
            return { archive = archive, empty = empty, nowhere = nowhere, again = again }
        end)
        manifest.touchPubspecLock = touch
        os.execute("rm -rf '" .. base .. "'")
        equal(results.archive, "ok")
        assert(results.empty:find("vfox installed no files into", 1, true), results.empty)
        assert(
            results.nowhere:find("no directory to check flutter 3.41.10-ohos-1.0.0 out in", 1, true),
            results.nowhere
        )
        assert(results.again:find("vfox installed no files into", 1, true), results.again)
        -- Only asking the repository ran git, once for each of the two OpenHarmony requests.
        equal(#commands, 2)
        for _, command in ipairs(commands) do
            assert(command:find("ls-remote", 1, true), command)
        end
    end,
}
tests[#tests + 1] = {
    "stable releases come before pre-releases, so latest is the newest stable release",
    function()
        for _, arch in ipairs({ "arm64", "amd64" }) do
            local native = arch == "amd64" and "x64" or arch
            setup("darwin", arch)
            table.insert(fixture.releases, 1, release("3.45.0-0.1.pre", "x64", "beta", "newer"))
            table.insert(fixture.releases, 2, release("3.45.0-0.1.pre", "arm64", "beta", "newer"))
            local versions = PLUGIN:Available({})
            equal(versions[1].version, "3.44.0-" .. native)
            -- of the native architecture, every stable release is before every pre-release
            local pre = false
            for _, info in ipairs(versions) do
                local _, infoArch = splitVersionAndArch(info.version)
                if infoArch == nil or infoArch == native then
                    if info.note == "stable" then
                        assert(not pre, info.version .. " is listed after a pre-release")
                    else
                        pre = true
                    end
                end
            end
            assert(pre, "no pre-release was listed")
            -- and a pre-release still installs by its name
            installed("3.45.0-0.1.pre", "3.45.0-0.1.pre", native)
        end
    end,
}
tests[#tests + 1] = {
    "an archive published again keeps the entry with the newest checksum",
    function()
        local old = release("3.43.1", "x64", "stable", "oldcommit")
        old.release_date, old.sha256 = "2026-01-01T10:00:00Z", "old:x64"
        local new = release("3.43.1", "x64", "stable", "newcommit")
        new.release_date, new.sha256 = "2026-01-01T12:00:00Z", "new:x64"
        -- whichever comes first in the index
        for _, entries in ipairs({ { old, new }, { new, old } }) do
            setup("linux", "amd64")
            for _, entry in ipairs(entries) do
                table.insert(fixture.releases, entry)
            end
            local listed = 0
            for _, info in ipairs(PLUGIN:Available({})) do
                if info.version == "3.43.1-x64" then
                    listed = listed + 1
                    equal(info.sha256, "new:x64")
                end
            end
            equal(listed, 1)
            equal(PLUGIN:PreInstall({ version = "3.43.1" }).sha256, "new:x64")
        end
        -- a release promoted to another channel has an archive in each, and keeps both entries
        setup("linux", "amd64")
        local beta = release("3.42.0-0.1.pre", "x64", "beta", "promoted")
        local dev = release("3.42.0-0.1.pre", "x64", "dev", "promoted")
        dev.archive, dev.sha256 = "sdk/dev/3.42.0-0.1.pre-x64.zip", "dev:x64"
        table.insert(fixture.releases, dev)
        table.insert(fixture.releases, beta)
        local notes = {}
        for _, info in ipairs(PLUGIN:Available({})) do
            if info.version == "3.42.0-0.1.pre-x64" then
                table.insert(notes, info.note)
            end
        end
        equal(table.concat(notes, ","), "beta,dev")
        -- different versions never merge, even when a mirror gives them one archive
        setup("linux", "amd64")
        local first = release("3.42.5", "x64", "stable", "first")
        local second = release("3.42.6", "x64", "stable", "second")
        second.archive = first.archive
        table.insert(fixture.releases, first)
        table.insert(fixture.releases, second)
        local found = {}
        for _, info in ipairs(PLUGIN:Available({})) do
            found[info.version] = true
        end
        assert(found["3.42.5-x64"] and found["3.42.6-x64"], "versions that share an archive were merged")
    end,
}
tests[#tests + 1] = {
    "ARM64 source installs start at the first release that runs with a native Dart SDK",
    function()
        local function names()
            local found = {}
            for _, info in ipairs(PLUGIN:Available({})) do
                found[info.version] = true
            end
            return found
        end
        setup("linux", "arm64")
        fixture.releases = {
            release("3.44.0", "x64", "stable", "c3"),
            release("2.2.0", "x64", "stable", "c2"),
            release("2.0.6", "x64", "stable", "c1"),
        }
        local linux = names()
        assert(linux["3.44.0-arm64"] and linux["2.2.0-arm64"], "native releases are not offered")
        assert(not linux["2.0.6-arm64"], "the tool of 2.0.6 takes the x64 Dart SDK on Linux")
        assert(linux["2.0.6-x64"], "the x64 archive is still listed")
        local ok, err = pcall(PLUGIN.PreInstall, PLUGIN, { version = "2.0.6" })
        assert(not ok and tostring(err):find("install flutter@2.0.6-x64 for it", 1, true), tostring(err))
        equal(PLUGIN:PreInstall({ version = "2.0.6-arm64" }), nil)
        installed("2.0.6-x64", "2.0.6-x64", "x64")
        setup("windows", "arm64")
        fixture.releases = {
            release("3.44.0", "x64", "stable", "c4"),
            release("3.44.0-0.1.pre", "x64", "beta", "c3"),
            release("3.43.0-0.3.pre", "x64", "beta", "c2"),
            release("3.11.0-0.0.pre", "x64", "beta", "c1"),
        }
        local windows = names()
        assert(windows["3.44.0-arm64"] and windows["3.44.0-0.1.pre-arm64"], "native releases are not offered")
        assert(not windows["3.43.0-0.3.pre-arm64"], "3.43.0-0.3.pre falls back to the x64 Dart SDK on Windows")
        assert(not windows["3.11.0-0.0.pre-arm64"], "older betas are left out")
        assert(windows["3.43.0-0.3.pre-x64"], "the x64 archive is still listed")
        -- releases that the index names no architecture for
        local unnamed = {
            release("2.10.0-0.3.pre", nil, "beta", string.rep("c", 40)),
            release("1.27.0-4.0.pre", nil, "dev", string.rep("b", 40)),
            release("1.27.0-1.0.pre", nil, "dev", string.rep("a", 40)),
        }
        setup("linux", "arm64")
        fixture.releases = unnamed
        local native = names()
        assert(native["2.10.0-0.3.pre-arm64"] and native["1.27.0-4.0.pre-arm64"], "native releases are not offered")
        assert(not native["1.27.0-1.0.pre-arm64"], "the tool of 1.27.0-1.0.pre takes the x64 Dart SDK on Linux")
        assert(native["1.27.0-1.0.pre-x64"] and native["2.10.0-0.3.pre-x64"] and not native["2.10.0-0.3.pre"])
        local result, commands = installWithoutGit("1.27.0-4.0.pre")
        equal(result.version, "1.27.0-4.0.pre")
        equal(result.url, nil)
        assert(table.concat(commands, "\n"):find(" " .. string.rep("b", 40), 1, true), "not from source")
        setup("windows", "arm64")
        fixture.releases = unnamed
        local emulated = names()
        assert(emulated["2.10.0-0.3.pre-x64"] and not emulated["2.10.0-0.3.pre-arm64"])
        setup("linux", "amd64")
        fixture.releases = unnamed
        local plain = names()
        assert(plain["2.10.0-0.3.pre"] and not plain["2.10.0-0.3.pre-x64"] and not plain["2.10.0-0.3.pre-arm64"])
    end,
}
tests[#tests + 1] = {
    "git checkouts ignore core.autocrlf in your git configuration",
    function()
        local function succeeded(status)
            return status == 0 or status == true
        end
        local execute = os.execute
        if originalGetenv("OS") == "Windows_NT" or not succeeded(execute("git --version >/dev/null 2>&1")) then
            print("SKIP git checkouts ignore core.autocrlf: needs git and a POSIX shell")
            return
        end
        RUNTIME = { osType = "linux", archType = "amd64" }
        local git = require("git")
        local base = os.tmpname()
        os.remove(base)
        local origin, plain, checkout, config =
            base .. "/origin", base .. "/plain", base .. "/checkout", base .. "/config"
        -- as a user whose git configuration says core.autocrlf=true
        local function asUser(command)
            return execute("GIT_CONFIG_GLOBAL='" .. config .. "' GIT_CONFIG_NOSYSTEM=1 " .. command)
        end
        local function write(path, text)
            local file = assert(io.open(path, "wb"))
            file:write(text)
            file:close()
        end
        local function read(path)
            local file = assert(io.open(path, "rb"))
            local text = file:read("*a")
            file:close()
            return text
        end
        assert(succeeded(execute("mkdir -p '" .. origin .. "'")))
        write(config, "[core]\n\tautocrlf = true\n")
        write(origin .. "/.gitattributes", "*.sh text\n")
        write(origin .. "/run.sh", "echo hi\n")
        assert(succeeded(asUser("git init -q '" .. origin .. "'")))
        local commit = "git -C '" .. origin .. "' -c core.autocrlf=false -c user.name=t -c user.email=t@t "
        assert(succeeded(asUser(commit .. "add .")))
        assert(succeeded(asUser(commit .. "commit -q -m c")))
        assert(succeeded(asUser(commit .. "tag t1")))
        -- the control: with that configuration a plain checkout has CRLF line endings
        local fetch = " fetch -q --depth 1 file://" .. origin .. " refs/tags/t1"
        assert(succeeded(asUser("git init -q '" .. plain .. "'")))
        assert(succeeded(asUser("git -C '" .. plain .. "'" .. fetch)))
        assert(succeeded(asUser("git -C '" .. plain .. "' checkout -q FETCH_HEAD")))
        assert(read(plain .. "/run.sh"):find("\r", 1, true), "the control checkout has no CRLF")
        -- the plugin's checkout does not
        rawset(os, "execute", function(command)
            return asUser(command)
        end)
        local ok, err = pcall(function()
            assert(git.init(checkout), "git init failed")
            assert(git.fetch(checkout, "file://" .. origin, "refs/tags/t1"), "git fetch failed")
            assert(git.checkoutHead(checkout), "git checkout failed")
        end)
        rawset(os, "execute", execute)
        local text = ok and read(checkout .. "/run.sh") or ""
        execute("rm -rf '" .. base .. "'")
        assert(ok, err)
        assert(not text:find("\r", 1, true), "the checkout has CRLF line endings")
        equal(text, "echo hi\n")
    end,
}
tests[#tests + 1] = {
    "an unsupported CPU is named in the message",
    function()
        setup("linux", "amd64")
        for _, cpu in ipairs({ "386", "arm", "riscv64" }) do
            RUNTIME = { osType = "linux", archType = cpu }
            local ok, err = pcall(getOsTypeAndArch)
            assert(
                not ok and tostring(err):find("flutter does not support the " .. cpu .. " architecture", 1, true),
                tostring(err)
            )
        end
    end,
}
tests[#tests + 1] = {
    "the running vfox is recognised as new enough for Fingerprint",
    function()
        setup("linux", "amd64")
        assert(supportsFingerprint("1.1.0") == true)
        assert(supportsFingerprint("v1.1.0") == true)
        assert(supportsFingerprint("2.0.0") == true)
        assert(supportsFingerprint("1.0.13") == false)
        assert(supportsFingerprint("0.6.0") == false)
        assert(supportsFingerprint("1.0.0") == false)
        RUNTIME.version = "1.1.0"
        assert(supportsFingerprint(nil) == true)
        assert(supportsFingerprint("") == true)
        RUNTIME.version = "1.0.13"
        assert(supportsFingerprint(nil) == false)
        RUNTIME.version = nil
        assert(supportsFingerprint(nil) == false)
        assert(supportsFingerprint("") == false)
    end,
}
tests[#tests + 1] = {
    "Fingerprint reads the git HEAD from files only",
    function()
        setup("linux", "amd64")
        local manifest = require("manifest")
        local base = os.tmpname()
        os.remove(base)
        local function write(path, text)
            local dir = path:match("^(.+)/[^/]+$")
            os.execute("mkdir -p '" .. dir .. "'")
            local f = assert(io.open(path, "wb"))
            f:write(text)
            f:close()
        end
        local function head(path, version)
            return manifest.fingerprintHead(path, version)
        end
        -- detached HEAD in the SDK root
        write(base .. "/sdk/.git/HEAD", "abc123def456abc123def456abc123def456abcd\n")
        equal(head(base .. "/sdk", "3.47.4"), "abc123def456abc123def456abc123def456abcd")
        -- a ref that lives in its own file
        write(base .. "/ref/.git/HEAD", "ref: refs/heads/beta\n")
        write(base .. "/ref/.git/refs/heads/beta", "cafecafecafecafecafecafecafecafecafecafe\n")
        equal(head(base .. "/ref", "3.47.4"), "cafecafecafecafecafecafecafecafecafecafe")
        -- a ref that only lives in packed-refs
        write(base .. "/packed/.git/HEAD", "ref: refs/heads/stable\n")
        write(
            base .. "/packed/.git/packed-refs",
            "# pack-refs\ndeadbeefdeadbeefdeadbeefdeadbeefdeadbeef refs/heads/stable\n"
        )
        equal(head(base .. "/packed", "3.47.4"), "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef")
        -- the older layout where the hook is given the version directory
        write(base .. "/ver/flutter-1.0/.git/HEAD", "1111111111111111111111111111111111111111\n")
        equal(head(base .. "/ver", "1.0"), "1111111111111111111111111111111111111111")
        -- nothing to check is silent: no .git, no HEAD, empty path
        equal(head(base .. "/nosuch", "1.0"), nil)
        equal(head("", "1.0"), nil)
        equal(head(base .. "/sdk", nil), "abc123def456abc123def456abc123def456abcd")
        -- a damaged checkout, with a .git directory but no HEAD, in it or in a directory below
        os.execute("mkdir -p '" .. base .. "/damaged/.git' '" .. base .. "/damaged/below/.git'")
        equal(head(base .. "/damaged", "1.0"), nil)
        equal(manifest.gitRoot(base .. "/damaged"), nil)
        equal(manifest.checkDrift(base .. "/damaged"), false)
        os.execute("rm -rf '" .. base .. "'")
    end,
}
tests[#tests + 1] = {
    "Fingerprint returns the head fact and is silent without git",
    function()
        setup("linux", "amd64")
        dofile("hooks/fingerprint.lua")
        local base = os.tmpname()
        os.remove(base)
        os.execute("mkdir -p '" .. base .. "/sdk/.git'")
        local f = assert(io.open(base .. "/sdk/.git/HEAD", "wb"))
        f:write("abc123def456abc123def456abc123def456abcd\n")
        f:close()
        local r = PLUGIN:Fingerprint({ path = base .. "/sdk", version = "3.47.4", sdkInfo = {} })
        assert(r ~= nil and r.facts ~= nil, "Fingerprint must report facts")
        equal(r.facts.head, "abc123def456abc123def456abc123def456abcd")
        assert(PLUGIN:Fingerprint({ path = base .. "/nosuch", version = "1.0", sdkInfo = {} }) == nil)
        -- the main SDK info is a fallback when ctx.path is not the SDK
        local r2 = PLUGIN:Fingerprint({
            path = base .. "/nosuch",
            version = "3.47.4",
            sdkInfo = { flutter = { path = base .. "/sdk", version = "3.47.4" } },
        })
        assert(r2 ~= nil and r2.facts.head == "abc123def456abc123def456abc123def456abcd")
        os.execute("rm -rf '" .. base .. "'")
    end,
}
tests[#tests + 1] = {
    "PreUse leaves the name to vfox, and checks drift itself only before Fingerprint",
    function()
        setup("linux", "amd64")
        dofile("hooks/fingerprint.lua")
        dofile("hooks/pre_use.lua")
        local manifest = require("manifest")
        local checkDrift, read, currentHead = manifest.checkDrift, manifest.read, manifest.currentHead
        local checked, printed = {}, {}
        manifest.checkDrift = function(sdkPath)
            table.insert(checked, sdkPath)
            return true, "head-drifted"
        end
        manifest.read = function()
            return nil
        end
        manifest.currentHead = function()
            return "abc"
        end
        local write = io.write
        rawset(io, "write", function(line)
            table.insert(printed, line)
        end)
        local base = os.tmpname()
        os.remove(base)
        os.execute("mkdir -p '" .. base .. "/v-3.44.0' '" .. base .. "/v-3.47.4'")
        local ok, results = pcall(function()
            local function preUse(version, runtime, installedSdks)
                return PLUGIN:PreUse({ version = version, runtimeVersion = runtime, installedSdks = installedSdks })
            end
            return {
                preUse("3.47.4", "1.1.0", { ["3.47.4"] = { path = "/new" } }),
                preUse("3.47.4", "1.0.13", { ["3.47.4"] = { path = "/old" } }),
                -- vfox 1.0.0 to 1.0.3 list one version, under the plugin's name
                preUse("3.44.0", "1.0.3", { flutter = { version = "3.47.4", path = base .. "/v-3.47.4" } }),
                -- a prefix is vfox's to complete
                preUse("3.47", "1.0.13", {}),
            }
        end)
        rawset(io, "write", write)
        manifest.checkDrift, manifest.read, manifest.currentHead = checkDrift, read, currentHead
        assert(ok, tostring(results))
        equal(next(results), nil)
        os.execute("rm -rf '" .. base .. "'")
        equal(table.concat(checked, " "), "/old " .. base .. "/v-3.44.0")
        equal(#printed, 2)
    end,
}
tests[#tests + 1] = {
    "before vfox 1.1.0 PreUse checks the version that a prefix selects",
    function()
        setup("linux", "amd64")
        dofile("hooks/fingerprint.lua")
        dofile("hooks/pre_use.lua")
        local manifest = require("manifest")
        local checkDrift, read, currentHead = manifest.checkDrift, manifest.read, manifest.currentHead
        local checked, printed = {}, {}
        manifest.checkDrift = function(sdkPath)
            table.insert(checked, sdkPath)
            return true, "head-drifted"
        end
        manifest.read = function()
            return nil
        end
        manifest.currentHead = function()
            return "abc"
        end
        local write = io.write
        rawset(io, "write", function(line)
            table.insert(printed, line)
        end)
        local base = os.tmpname()
        os.remove(base)
        for _, name in ipairs({ "3.46.0", "3.47.1", "3.47.4-x64" }) do
            os.execute("mkdir -p '" .. base .. "/v-" .. name .. "'")
        end
        local ok, err = pcall(function()
            local function preUse(version, names)
                local installed = {}
                for _, name in ipairs(names) do
                    installed[name] = { path = "/" .. name, version = name }
                end
                PLUGIN:PreUse({ version = version, runtimeVersion = "1.0.13", installedSdks = installed })
            end
            -- the highest number: a part such as 4-x64 counts as 0, and 3.470 is not 3.47
            preUse("3.47", { "3.46.9", "3.47.1", "3.47.4-x64", "3.470.0" })
            -- the same numbers: the name that sorts last
            preUse("3.47", { "3.47.4-x64", "3.47.6-x64", "3.47.5-x64" })
            -- a whole name comes before the names it starts
            preUse("3.47.0", { "3.47.0-0.4.pre", "3.47.0", "3.47.0.1" })
            -- no name starts with it and a dot
            preUse("3.4", { "3.47.1" })
            -- vfox 1.0.0 to 1.0.3 list one version: the others are the directories next to it
            for _, requested in ipairs({ "3.47", "3.46.0", "3.4" }) do
                PLUGIN:PreUse({
                    version = requested,
                    runtimeVersion = "1.0.0",
                    installedSdks = { flutter = { version = "3.46.0", path = base .. "/v-3.46.0" } },
                })
            end
        end)
        os.execute("rm -rf '" .. base .. "'")
        rawset(io, "write", write)
        manifest.checkDrift, manifest.read, manifest.currentHead = checkDrift, read, currentHead
        assert(ok, tostring(err))
        equal(table.concat(checked, " "), "/3.47.1 /3.47.6-x64 /3.47.0 " .. base .. "/v-3.47.1 " .. base .. "/v-3.46.0")
        assert(printed[1]:find("vfox use      flutter@3.47.1\n", 1, true), printed[1])
    end,
}
tests[#tests + 1] = {
    "vfox before 0.4.2 gets the name back, and a drift check of whole names only",
    function()
        setup("linux", "amd64")
        dofile("hooks/fingerprint.lua")
        dofile("hooks/pre_use.lua")
        local manifest = require("manifest")
        local checkDrift = manifest.checkDrift
        local checked = {}
        manifest.checkDrift = function(sdkPath)
            table.insert(checked, sdkPath)
            return false
        end
        local ok, results = pcall(function()
            local function preUse(version, runtime)
                local out = PLUGIN:PreUse({
                    version = version,
                    runtimeVersion = runtime,
                    installedSdks = { ["3.47.4"] = { path = "/" .. tostring(runtime) } },
                })
                return out and out.version or "nothing"
            end
            local answers = {}
            for _, runtime in ipairs({ "0.3.0", "0.4.0", "0.4.1", "0.4.2" }) do
                table.insert(answers, preUse("3.47.4", runtime))
                table.insert(answers, preUse("3.47", runtime))
            end
            -- without ctx.runtimeVersion, as these versions call it
            RUNTIME.version = "0.4.0"
            table.insert(answers, preUse("3.47.4", nil))
            return answers
        end)
        manifest.checkDrift = checkDrift
        assert(ok, tostring(results))
        equal(table.concat(results, " "), "3.47.4 3.47 3.47.4 3.47 3.47.4 3.47 nothing nothing 3.47.4")
        equal(table.concat(checked, " "), "/0.3.0 /0.4.0 /0.4.1 /0.4.2 /0.4.2 /nil")
    end,
}
tests[#tests + 1] = {
    "Detect only names versions vfox could link",
    function()
        setup("linux", "amd64")
        local detect = require("detect_sdk")
        assert(detect.validName("3.47.4") == true)
        assert(detect.validName("3.50.0-0.1.pre") == true)
        assert(detect.validName("3.41.10-ohos-1.0.0") == true)
        assert(detect.validName("latest") == false)
        assert(detect.validName("") == false)
        assert(detect.validName(nil) == false)
        assert(detect.validName("../escape") == false)
        assert(detect.validName("a/b") == false)
        assert(detect.validName("a b") == false)
        assert(detect.validName(".hidden") == false)
        assert(detect.validName("-x") == false)
    end,
}
tests[#tests + 1] = {
    "Detect finds manager and manual installs by their version file",
    function()
        setup("linux", "amd64")
        dofile("hooks/detect.lua")
        local base = os.tmpname()
        os.remove(base)
        local function write(path, text)
            local dir = path:match("^(.+)/[^/]+$")
            os.execute("mkdir -p '" .. dir .. "'")
            local f = assert(io.open(path, "wb"))
            f:write(text or "")
            f:close()
        end
        local function sdk(root, version)
            write(root .. "/bin/flutter", "#!/bin/sh\n")
            os.execute("chmod +x '" .. root .. "/bin/flutter'")
            if version ~= nil then
                write(root .. "/version", version .. "\n")
            end
        end
        -- a mise-style versioned install, an asdf-style one, an FVM one and
        -- a manual one, plus three directories that are not SDKs
        sdk(base .. "/mise/installs/flutter/3.47.4", "3.47.4")
        sdk(base .. "/mise/installs/flutter/junk-no-bin", nil)
        sdk(base .. "/asdf/installs/flutter/3.44.0", "3.44.0")
        sdk(base .. "/fvm/versions/3.50.0-0.1.pre", "3.50.0-0.1.pre")
        sdk(base .. "/manual/flutter", "2.10.0")
        sdk(base .. "/stripped/flutter", nil)
        write(base .. "/asdf/installs/flutter/empty/version", "latest\n")
        testEnvOverrides = {
            HOME = base .. "/home",
            MISE_DATA_DIR = base .. "/mise",
            ASDF_DATA_DIR = base .. "/asdf",
        }
        -- $HOME only holds the FVM and manual installs here
        os.execute("mkdir -p '" .. base .. "/home/fvm/versions'")
        os.execute("cp -r '" .. base .. "/fvm/versions/3.50.0-0.1.pre' '" .. base .. "/home/fvm/versions/'")
        os.execute("cp -r '" .. base .. "/manual/flutter' '" .. base .. "/home/flutter'")
        local found = PLUGIN:Detect({})
        testEnvOverrides = nil
        assert(found ~= nil and #found == 4, "expected 4 SDKs, got " .. tostring(found and #found))
        local byVersion = {}
        for _, info in ipairs(found) do
            byVersion[info.version] = info
        end
        equal(byVersion["3.47.4"].note, "mise")
        assert(byVersion["3.47.4"].path == base .. "/mise/installs/flutter/3.47.4", byVersion["3.47.4"].path)
        equal(byVersion["3.44.0"].note, "asdf")
        equal(byVersion["3.50.0-0.1.pre"].note, "FVM")
        equal(byVersion["2.10.0"].note, "manual install")
        -- nothing to find reads as nothing found
        testEnvOverrides = { HOME = base .. "/nosuch" }
        assert(PLUGIN:Detect({}) == nil)
        testEnvOverrides = nil
        os.execute("rm -rf '" .. base .. "'")
    end,
}
tests[#tests + 1] = {
    "Detect reads the release the Flutter tool records, and the version file of older SDKs",
    function()
        setup("linux", "amd64")
        dofile("hooks/detect.lua")
        local base = os.tmpname()
        os.remove(base)
        local function write(path, text)
            local dir = path:match("^(.+)/[^/]+$")
            os.execute("mkdir -p '" .. dir .. "'")
            local f = assert(io.open(path, "wb"))
            f:write(text)
            f:close()
        end
        local function sdk(name, recorded, versionFile)
            local root = base .. "/fvm/versions/" .. name
            write(root .. "/bin/flutter", "#!/bin/sh\n")
            if recorded ~= nil then
                write(root .. "/bin/cache/flutter.version.json", '{\n  "frameworkVersion": "' .. recorded .. '"\n}\n')
            end
            if versionFile ~= nil then
                write(root .. "/version", versionFile)
            end
        end
        -- 3.38.0 and newer archives: only the record of the tool
        sdk("new", "3.50.1")
        -- both: the record is what the tool writes now
        sdk("both", "3.47.4", "3.44.0")
        -- a checkout without a release tag
        sdk("untagged", "0.0.0-unknown")
        sdk("untagged-but-versioned", "0.0.0-unknown", "3.29.0")
        -- directories where the files would be
        sdk("directories")
        local odd = base .. "/fvm/versions/directories"
        os.execute("mkdir -p '" .. odd .. "/bin/cache/flutter.version.json' '" .. odd .. "/version'")
        testEnvOverrides = { HOME = base }
        local found = PLUGIN:Detect({}) or {}
        testEnvOverrides = nil
        os.execute("rm -rf '" .. base .. "'")
        local versions = {}
        for _, info in ipairs(found) do
            table.insert(versions, info.version)
        end
        table.sort(versions)
        equal(table.concat(versions, " "), "3.29.0 3.47.4 3.50.1")
    end,
}
tests[#tests + 1] = {
    "Detect lists directories the Windows way there",
    function()
        setup("linux", "amd64")
        dofile("hooks/detect.lua")
        local seen = {}
        local popen = io.popen
        rawset(io, "popen", function(cmd)
            table.insert(seen, cmd)
            return nil
        end)
        RUNTIME = { osType = "windows", archType = "amd64" }
        testEnvOverrides = { HOME = "C:\\Users\\tester" }
        assert(PLUGIN:Detect({}) == nil)
        testEnvOverrides = nil
        rawset(io, "popen", popen)
        RUNTIME = { osType = "linux", archType = "amd64" }
        local listed = false
        for _, cmd in ipairs(seen) do
            listed = listed or cmd:find("dir /b", 1, true) ~= nil
        end
        assert(listed, "Detect must list directories with dir on Windows")
    end,
}

-- Runs fn on `osType` with os.execute and io.popen recording instead of running: a command
-- succeeds, and a listing prints `listing`. Returns the commands.
local function commandsOn(osType, listing, fn)
    local execute, popen = os.execute, io.popen
    local commands = {}
    os.execute = function(command)
        table.insert(commands, command)
        return 0
    end
    rawset(io, "popen", function(command)
        table.insert(commands, command)
        return {
            read = function()
                return listing
            end,
            close = function() end,
        }
    end)
    local runtime = RUNTIME
    RUNTIME = { osType = osType, archType = "amd64" }
    local ok, err = pcall(fn)
    RUNTIME = runtime
    os.execute = execute
    rawset(io, "popen", popen)
    assert(ok, err)
    return commands
end
tests[#tests + 1] = {
    "a Windows path is one literal word on the command line",
    function()
        local shell = require("shell")
        commandsOn("windows", "", function()
            -- Ordinary paths stay bare: vfox 1.0.12 and older cannot pass quotes on.
            for _, path in ipairs({
                "C:\\Users\\tester\\.vfox\\tmp\\3.22.3+ohos-1.1.6",
                "D:\\SDKs\\flutter_3",
                "C:\\Users\\O'Brien\\FLUTTE~1",
                "C:\\Users\\\229\188\160\228\184\137",
            }) do
                equal(shell.quote(path), path)
            end
            for _, path in ipairs({
                "C:\\Users\\John Doe",
                "C:\\dev\\R&D",
                "C:\\dev\\a|b",
                "C:\\dev\\a^b",
                "C:\\dev\\a<b",
                "C:\\dev\\a>b",
                "C:\\dev\\a,b",
                "C:\\dev\\a;b",
                "C:\\dev\\a=b",
                "C:\\dev\\(x86)",
                "C:\\dev\\a!b",
                "C:/dev/flutter",
                "",
            }) do
                equal(shell.quote(path), '"' .. path .. '"')
            end
            for _, path in ipairs({ "C:\\dev\\%CD%", "C:\\dev\\100%", 'C:\\dev\\a"b', "C:\\dev\\a\nb" }) do
                equal(shell.quote(path), nil)
            end
        end)
        commandsOn("linux", "", function()
            equal(shell.quote('/opt/a&b "100%"'), "'/opt/a&b \"100%\"'")
            equal(shell.quote("/opt/it's"), "'/opt/it'\\''s'")
        end)
    end,
}
tests[#tests + 1] = {
    "Detect finds Windows SDKs below USERPROFILE without HOME",
    function()
        PLUGIN = {}
        dofile("hooks/detect.lua")
        local profile = "D:\\Dev"
        local expected = {
            { path = profile .. "\\fvm\\versions\\3.44.0", version = "3.44.0", note = "FVM" },
            { path = profile .. "\\flutter", version = "3.41.0", note = "manual install" },
            { path = profile .. "\\scoop\\apps\\flutter\\current", version = "3.42.0", note = "Scoop" },
        }
        local files = {}
        for _, sdk in ipairs(expected) do
            files[sdk.path .. "\\bin\\flutter.bat"] = ""
            files[sdk.path .. "\\bin\\cache\\flutter.version.json"] = '{"frameworkVersion":"' .. sdk.version .. '"}'
        end
        local open = io.open
        rawset(io, "open", function(path)
            if files[path] == nil then
                return nil
            end
            return {
                read = function()
                    return files[path]
                end,
                close = function() end,
            }
        end)
        testEnvOverrides = { USERPROFILE = profile }
        local ok, commands = pcall(commandsOn, "windows", "3.44.0\r\n", function()
            local found = PLUGIN:Detect({}) or {}
            equal(#found, #expected)
            for i, sdk in ipairs(expected) do
                equal(found[i].path, sdk.path)
                equal(found[i].version, sdk.version)
                equal(found[i].note, sdk.note)
            end
        end)
        testEnvOverrides = nil
        rawset(io, "open", open)
        assert(ok, commands)
        equal(commands[1], "dir /b /ad-l D:\\Dev\\.local\\share\\mise\\installs\\flutter 2>nul")
        equal(commands[2], "dir /b /ad D:\\Dev\\.asdf\\installs\\flutter 2>nul")
        equal(commands[3], "dir /b /ad D:\\Dev\\fvm\\versions 2>nul")
    end,
}
tests[#tests + 1] = {
    "Detect quotes a Windows directory with a & and leaves out one with a %",
    function()
        PLUGIN = {}
        dofile("hooks/detect.lua")
        testEnvOverrides = { MISE_DATA_DIR = "C:\\R&D", ASDF_DATA_DIR = "C:\\%CD%" }
        local commands = commandsOn("windows", "", function()
            assert(PLUGIN:Detect({}) == nil)
        end)
        testEnvOverrides = nil
        equal(table.concat(commands, "\n"), 'dir /b /ad-l "C:\\R&D\\installs\\flutter" 2>nul')
    end,
}
tests[#tests + 1] = {
    "installs quote a Windows directory, and stop at one cmd.exe cannot take",
    function()
        local git = require("git")
        local commands = commandsOn("windows", "", function()
            assert(git.init("C:\\Tom&Jerry\\tmp"))
            assert(git.fetch("C:\\Tom&Jerry\\tmp", "https://github.com/flutter/flutter.git", "refs/tags/3.47.4"))
            assert(git.checkoutHead("C:\\Tom&Jerry\\tmp"))
        end)
        equal(#commands, 5)
        equal(commands[1], 'git -c init.defaultRefFormat=files init -q "C:\\Tom&Jerry\\tmp"')
        for i = 2, #commands do
            equal(commands[i]:sub(1, 26), 'git -C "C:\\Tom&Jerry\\tmp" ')
        end
        commands = commandsOn("windows", "", function()
            local ok, err = pcall(git.init, "C:\\%CD%\\tmp")
            assert(not ok and tostring(err):find("cmd.exe cannot take a path", 1, true), tostring(err))
            assert(not git.checkoutHead("C:\\%CD%\\tmp"))
        end)
        equal(#commands, 0)
        commands = commandsOn("windows", "", function()
            assert(git.reaches("https://github.com/flutter/flutter.git"))
        end)
        assert(commands[1]:find("ls-remote https://github.com/flutter/flutter.git HEAD >NUL", 1, true), commands[1])
    end,
}
tests[#tests + 1] = {
    "the legacy drift check quotes a directory name with a &",
    function()
        local manifest = require("manifest")
        local open = io.open
        -- Only the subdirectory holds a checkout, so its name comes from the listing.
        rawset(io, "open", function(path)
            if path == "C:\\sdk\\R&D\\.git\\HEAD" then
                return { close = function() end }
            end
            return nil
        end)
        local ok, commands = pcall(commandsOn, "windows", "R&D\r\n", function()
            manifest.currentHead("C:\\sdk")
        end)
        rawset(io, "open", open)
        assert(ok, commands)
        equal(table.concat(commands, "\n"), 'dir /b /ad C:\\sdk\ngit -C "C:\\sdk\\R&D" rev-parse HEAD')
    end,
}

tests[#tests + 1] = {
    "an answer that is not the release index or a list of releases is reported as such",
    function()
        setup("linux", "amd64")
        indexBody = "<html>"
        local ok, err = pcall(PLUGIN.Available, PLUGIN, {})
        assert(not ok and tostring(err):find("did not answer with Flutter's release index", 1, true), tostring(err))
        equal(table.concat(sleeps, ","), "5,5")
        local channelOk, channelErr = pcall(PLUGIN.PreInstall, PLUGIN, { version = "stable" })
        assert(
            not channelOk and tostring(channelErr):find("did not answer with Flutter's release index", 1, true),
            tostring(channelErr)
        )
        setup("linux", "amd64")
        gitcode = function()
            return { status_code = 200, body = "gitcode error" }, nil
        end
        local ohosOk, ohosErr = pcall(PLUGIN.PreInstall, PLUGIN, { version = "3.41.10-ohos-1.0.0" })
        assert(
            not ohosOk and tostring(ohosErr):find("the releases response is not a JSON array", 1, true),
            tostring(ohosErr)
        )
    end,
}
tests[#tests + 1] = {
    "a release index that the server refuses is reported with its address and the mirror variable",
    function()
        local address = "https://mirror.example/flutter/flutter_infra_release/releases/releases_windows.json"
        local refused = function()
            return { status_code = 404, body = "No mirror sites are available for this repository" }, nil
        end
        -- `vfox search`, the install of a channel, and the install of a version
        local commands = {
            function()
                return PLUGIN:Available({})
            end,
            function()
                return PLUGIN:PreInstall({ version = "stable" })
            end,
            function()
                return PLUGIN:PreInstall({ version = "3.44.0" })
            end,
        }
        for _, command in ipairs(commands) do
            setup("windows", "amd64", "https://mirror.example/flutter/")
            indexAnswer = refused
            local ok, err = pcall(command)
            local message = tostring(err)
            assert(not ok, "succeeded without a release index")
            assert(message:find("get version failed: " .. address .. " answered with status 404", 1, true), message)
            assert(message:find("The address comes from FLUTTER_STORAGE_BASE_URL", 1, true), message)
            assert(message:find("/docs/mirror.md", 1, true), message)
            equal(#requests, 3)
            equal(table.concat(sleeps, ","), "5,5")
        end
        -- Without a mirror the message does not blame the variable.
        setup("linux", "amd64")
        indexAnswer = function()
            return { status_code = 503, body = "" }, nil
        end
        local ok, err = pcall(commands[1])
        local message = tostring(err)
        local google = "https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json"
        assert(not ok and message:find(google .. " answered with status 503", 1, true), message)
        assert(not message:find("FLUTTER_STORAGE_BASE_URL", 1, true), message)
    end,
}
tests[#tests + 1] = {
    "a mirror's password stays out of the messages about its release index",
    function()
        local answers = {
            function()
                return { status_code = 401, body = "" }, nil
            end,
            function()
                return { status_code = 200, body = "<html>" }, nil
            end,
            -- Go leaves a user name without a password, which may be a token, in its error.
            function(request)
                return nil, 'Get "' .. request.url .. '": dial tcp: lookup mirror.example: no such host'
            end,
        }
        for _, mirrorAddress in ipairs({ "https://me:secret@mirror.example", "https://secret@mirror.example" }) do
            for _, answer in ipairs(answers) do
                setup("linux", "amd64", mirrorAddress)
                indexAnswer = answer
                local ok, err = pcall(PLUGIN.Available, PLUGIN, {})
                local message = tostring(err)
                assert(not ok and message:find("https://***@mirror.example/flutter_infra_release/", 1, true), message)
                assert(not message:find("secret", 1, true), message)
            end
        end
    end,
}
tests[#tests + 1] = {
    "a channel takes its own entry of a release that another channel has too",
    function()
        setup("linux", "amd64")
        fixture.releases = {
            release("3.45.0", "x64", "stable", "same"),
            release("3.44.0-0.9.pre", "x64", "beta", "same"),
        }
        fixture.current_release = { stable = "same", beta = "same" }
        installed("beta", "3.44.0-0.9.pre", "x64")
        installed("stable", "3.45.0", "x64")
    end,
}
tests[#tests + 1] = {
    "PreInstall does not take the list from Available, which vfox 0.5 can cache",
    function()
        setup("linux", "amd64")
        -- vfox 0.5.0 and 0.5.1 replace Available, for the plugin's own calls too, with a cached
        -- copy that holds the version, the note and the addition of each entry only.
        local calls = 0
        rawset(PLUGIN, "Available", function()
            calls = calls + 1
            return { { version = "3.44.0-x64", note = "stable" } }
        end)
        installed("3.44.0", "3.44.0", "x64")
        installed("stable", "3.44.0", "x64")
        equal(calls, 0)
    end,
}
tests[#tests + 1] = {
    "git fetch takes the remote and the ref as one word each",
    function()
        local git = require("git")
        local commands = commandsOn("linux", "", function()
            assert(git.fetch("/sdk", "https://mirror.example/?a=1&b/flutter.git", "refs/tags/3.44.0"))
            assert(not git.fetch("/sdk", "https://github.com/flutter/flutter.git", "3.44.0;touch x"))
        end)
        equal(#commands, 1)
        assert(commands[1]:find(" 'https://mirror.example/?a=1&b/flutter.git' refs/tags/3.44.0", 1, true), commands[1])
    end,
}
tests[#tests + 1] = {
    "git works on its own checkout where the environment names a repository",
    function()
        local git = require("git")
        testEnvOverrides = { GIT_DIR = "C:\\app\\.git", GIT_INDEX_FILE = "x" }
        local windows = commandsOn("windows", "", function()
            git.checkoutHead("C:\\sdk")
        end)
        local linux = commandsOn("linux", "", function()
            git.checkoutHead("/sdk")
        end)
        testEnvOverrides = nil
        equal(windows[1], "set GIT_DIR=& set GIT_INDEX_FILE=& git -C C:\\sdk checkout -q FETCH_HEAD")
        equal(linux[1], "unset GIT_DIR GIT_INDEX_FILE; git -C '/sdk' checkout -q FETCH_HEAD")
        local real = realGit("git away from your repository")
        if real == nil then
            return
        end
        setup("linux", "amd64")
        local origin, commit = real.repository("origin", "the release")
        local app = real.repository("app", "my app")
        gitcodeReleases = { { tag_name = "3.41.10-ohos-1.0.0", target_commitish = commit } }
        local ok, result, dir = real.install("3.41.10-ohos-1.0.0", {
            VFOX_FLUTTER_OHOS_REPOSITORY = "file://" .. origin,
            GIT_DIR = app .. "/.git",
            GIT_INDEX_FILE = app .. "/.git/index",
            GIT_DEFAULT_REF_FORMAT = "reftable",
        })
        local sdkHead, fingerprint = "", nil
        if ok then
            sdkHead = real.output("git -C '" .. dir .. "' rev-parse HEAD")
            fingerprint = require("manifest").fingerprintHead(dir)
        end
        local appState =
            real.output("(git -C '" .. app .. "' log --format=%s && git -C '" .. app .. "' status --short)")
        real.remove()
        assert(ok, tostring(result))
        equal(sdkHead, commit)
        -- The refs are files, which Fingerprint reads.
        equal(fingerprint, commit)
        equal(appState, "c")
    end,
}
tests[#tests + 1] = {
    "Fingerprint follows the .git file of a worktree, and finds an SDK a directory below",
    function()
        local real = realGit("a worktree")
        if real == nil then
            return
        end
        setup("linux", "amd64")
        local manifest = require("manifest")
        local origin = real.repository("origin", "sdk")
        local git = "git -C '" .. origin .. "' -c user.name=t -c user.email=t@t "
        local worktree = real.base .. "/worktree"
        assert(real.run(git .. "worktree add -q '" .. worktree .. "' -b feature"))
        assert(real.run("git -C '" .. worktree .. "' -c user.name=t -c user.email=t@t commit -q --allow-empty -m n"))
        local expected = real.output("git -C '" .. worktree .. "' rev-parse HEAD")
        local head = manifest.fingerprintHead(worktree)
        -- The legacy drift check looks one directory down, with the find of any system.
        local parent = real.base .. "/parent"
        assert(real.run("mkdir -p '" .. parent .. "' && cp -r '" .. origin .. "' '" .. parent .. "/flutter-1'"))
        RUNTIME = { osType = "darwin", archType = "arm64" }
        local root = manifest.gitRoot(parent)
        real.remove()
        equal(head, expected)
        equal(root, parent .. "/flutter-1")
    end,
}
tests[#tests + 1] = {
    "Detect leaves mise's links out and follows FVM_CACHE_PATH and XDG_DATA_HOME",
    function()
        setup("linux", "amd64")
        dofile("hooks/detect.lua")
        local base = os.tmpname()
        os.remove(base)
        local function sdk(root, version)
            os.execute("mkdir -p '" .. root .. "/bin'")
            for path, text in pairs({ ["/bin/flutter"] = "#!/bin/sh\n", ["/version"] = version }) do
                local f = assert(io.open(root .. path, "wb"))
                f:write(text)
                f:close()
            end
        end
        -- mise's directory for Flutter is a link here, as one to another disk would be
        local mise = base .. "/xdg/mise/installs/flutter"
        sdk(base .. "/disk/3.35.6-stable", "3.35.6")
        os.execute("mkdir -p '" .. base .. "/xdg/mise/installs' && ln -s '" .. base .. "/disk' '" .. mise .. "'")
        sdk(base .. "/cache/versions/3.44.0", "3.44.0")
        sdk(base .. "/fvm2/versions/3.29.0", "3.29.0")
        for _, link in ipairs({ "3", "3.35", "latest" }) do
            os.execute("ln -s 3.35.6-stable '" .. mise .. "/" .. link .. "'")
        end
        testEnvOverrides = {
            HOME = base .. "/home",
            XDG_DATA_HOME = base .. "/xdg",
            FVM_CACHE_PATH = base .. "/cache",
            FVM_HOME = base .. "/fvm2",
        }
        local found = PLUGIN:Detect({}) or {}
        testEnvOverrides = nil
        os.execute("rm -rf '" .. base .. "'")
        local paths = {}
        for _, info in ipairs(found) do
            table.insert(paths, (info.path:sub(#base + 2)))
        end
        table.sort(paths)
        equal(
            table.concat(paths, " "),
            "cache/versions/3.44.0 fvm2/versions/3.29.0 xdg/mise/installs/flutter/3.35.6-stable"
        )
    end,
}

tests[#tests + 1] = {
    "releases listed after the first v release stay listed",
    function()
        setup("linux", "amd64")
        fixture.releases = {
            release("3.44.0", "x64", "stable", "stable"),
            release("v1.15.17", nil, "beta", "v"),
            release("1.16.0-1.0.pre", nil, "dev", "late"),
        }
        local names = {}
        for _, info in ipairs(PLUGIN:Available({ officialOnly = true })) do
            table.insert(names, info.version)
        end
        equal(table.concat(names, " "), "3.44.0-x64 1.16.0-1.0.pre")
    end,
}
tests[#tests + 1] = {
    "every page of the OpenHarmony releases is read",
    function()
        setup("linux", "amd64")
        local first, second = {}, {}
        for i = 1, 100 do
            first[i] = { tag_name = "3.7.12-ohos-0.0." .. i, target_commitish = string.rep("a", 40) }
        end
        second[1] = { tag_name = "3.41.10-ohos-1.0.0", target_commitish = string.rep("b", 40) }
        gitcode = function(request)
            gitcodeReleases = request.url:find("&page=2", 1, true) and second or first
            return { status_code = 200, body = "gitcode releases" }, nil
        end
        local result, commands = installWithoutGit("3.41.10-ohos-1.0.0")
        equal(result.version, "3.41.10-ohos-1.0.0")
        assert(table.concat(commands, "\n"):find(string.rep("b", 40), 1, true), "the commit was not fetched")
        equal(#requests, 2)
    end,
}
tests[#tests + 1] = {
    "a GitHub mirror's password stays out of the output",
    function()
        setup("linux", "arm64")
        fixture.releases = { release("3.44.0", "x64", "stable", string.rep("d", 40)) }
        testEnvOverrides = {
            HOME = "/home/tester",
            VFOX_FLUTTER_GITHUB_MIRROR = "https://me:secret@mirror.example/",
        }
        local write, printed = io.write, {}
        rawset(io, "write", function(line)
            table.insert(printed, line)
        end)
        local ok, result, commands = pcall(installWithoutGit, "3.44.0")
        -- A mirror that does not answer, and one that does not have the commit.
        local execute = os.execute
        os.execute = function()
            return 1
        end
        local unreached, unreachedError = pcall(PLUGIN.PreInstall, PLUGIN, { version = "3.44.0" })
        os.execute = function(command)
            return command:find(" fetch ", 1, true) and 1 or 0
        end
        local fetched, fetchError = pcall(runInstall, "3.44.0", "/sdk")
        os.execute = execute
        rawset(io, "write", write)
        testEnvOverrides = nil
        assert(ok, tostring(result))
        assert(table.concat(commands, "\n"):find("https://me:secret@mirror.example/", 1, true), "not the mirror")
        local shown = "https://***@mirror.example/https://github.com/"
        assert(
            not unreached and tostring(unreachedError):find("cannot reach " .. shown, 1, true),
            tostring(unreachedError)
        )
        assert(not fetched and tostring(fetchError):find("from " .. shown, 1, true), tostring(fetchError))
        local output = table.concat(printed) .. tostring(unreachedError) .. tostring(fetchError)
        assert(output:find(shown, 1, true), output)
        assert(not output:find("secret", 1, true), output)
    end,
}

tests[#tests + 1] = {
    "Detect finds the cask of Homebrew on Linux, also below HOMEBREW_PREFIX",
    function()
        setup("linux", "amd64")
        dofile("hooks/detect.lua")
        local base = os.tmpname()
        os.remove(base)
        -- The cask keeps the SDK in share/flutter of its prefix, and its Caskroom links it.
        local function cask(prefix, version)
            local sdk = prefix .. "/share/flutter"
            local release = prefix .. "/Caskroom/flutter/" .. version
            os.execute("mkdir -p '" .. sdk .. "/bin/cache' '" .. release .. "'")
            for path, text in pairs({
                ["/bin/flutter"] = "#!/bin/sh\n",
                ["/bin/cache/flutter.version.json"] = '{"frameworkVersion": "' .. version .. '"}\n',
            }) do
                local f = assert(io.open(sdk .. path, "wb"))
                f:write(text)
                f:close()
            end
            os.execute("ln -s '" .. sdk .. "' '" .. release .. "/flutter'")
        end
        cask(base .. "/home/.linuxbrew", "3.47.9")
        cask(base .. "/brew", "3.50.1")
        testEnvOverrides = { HOME = base .. "/home", HOMEBREW_PREFIX = base .. "/brew/" }
        local found = PLUGIN:Detect({}) or {}
        testEnvOverrides = nil
        os.execute("rm -rf '" .. base .. "'")
        local lines = {}
        for _, info in ipairs(found) do
            table.insert(lines, info.version .. " " .. info.note .. " " .. info.path:sub(#base + 2))
        end
        table.sort(lines)
        equal(
            table.concat(lines, "\n"),
            "3.47.9 Homebrew home/.linuxbrew/Caskroom/flutter/3.47.9/flutter\n"
                .. "3.50.1 Homebrew brew/Caskroom/flutter/3.50.1/flutter"
        )
        -- The default prefix of Linux is listed too, and Windows has no Homebrew.
        local function listings(osType)
            return table.concat(
                commandsOn(osType, "", function()
                    testEnvOverrides = { HOME = "/home/tester", HOMEBREW_PREFIX = "/home/tester/brew" }
                    PLUGIN:Detect({})
                    testEnvOverrides = nil
                end),
                "\n"
            )
        end
        local linux = listings("linux")
        for _, prefix in ipairs({ "/home/tester/brew", "/home/linuxbrew/.linuxbrew", "/home/tester/.linuxbrew" }) do
            assert(linux:find("'" .. prefix .. "/Caskroom/flutter'", 1, true), prefix .. " is not listed:\n" .. linux)
        end
        local windows = listings("windows")
        assert(not windows:find("Caskroom", 1, true), windows)
    end,
}

tests[#tests + 1] = {
    "FVM selects the release or its native build by name, independent of the installed order",
    function()
        setup("linux", "amd64")
        equal(PLUGIN.legacyFilenames[1], ".fvmrc")
        dofile("hooks/parse_legacy_file.lua")
        local path = os.tmpname()
        local file = assert(io.open(path, "w"))
        file:write("fixture")
        file:close()
        local names = { "3.44.0-0.1.pre", "3.44.0-arm64", "3.44.0-x64" }
        local ctx = {
            filename = ".fvmrc",
            filepath = path,
            strategy = "specified",
            getInstalledVersions = function(...)
                equal(select("#", ...), 0)
                return names
            end,
        }
        fixture = { flutter = "3.44.0" }
        equal(PLUGIN:ParseLegacyFile(ctx).version, "3.44.0-x64")
        ctx.strategy = nil
        equal(PLUGIN:ParseLegacyFile(ctx).version, "3.44.0-x64")
        ctx.strategy = ""
        equal(PLUGIN:ParseLegacyFile(ctx).version, "3.44.0-x64")

        ctx.strategy = "specified"
        file = assert(io.open(path, "wb"))
        file:write("\239\187\191fixture")
        file:close()
        RUNTIME.archType = "arm64"
        equal(PLUGIN:ParseLegacyFile(ctx).version, "3.44.0-arm64")
        table.insert(names, "3.44.0")
        equal(PLUGIN:ParseLegacyFile(ctx).version, "3.44.0")

        -- Leave a missing release to vfox to report. A pre-release or a different architecture cannot satisfy it.
        names = { "3.44.0-x64", "3.44.0-0.1.pre", "3.44.1-arm64" }
        equal(PLUGIN:ParseLegacyFile(ctx).version, "3.44.0")
        for _, value in ipairs({ "stable", "team/stable", "deadbeef", "3.44", "3.44.0-0.1.pre", false }) do
            fixture = { flutter = value }
            equal(PLUGIN:ParseLegacyFile(ctx), nil)
        end
        fixture = { flavors = { production = "3.44.0" } }
        equal(PLUGIN:ParseLegacyFile(ctx), nil)
        fixture = { flutter = "3.44.0" }
        for _, strategy in ipairs({ "latest_installed", "latest_available" }) do
            ctx.strategy = strategy
            equal(PLUGIN:ParseLegacyFile(ctx), nil)
        end
        ctx.strategy = "specified"
        os.remove(path)
        equal(PLUGIN:ParseLegacyFile(ctx), nil)
        equal(#requests, 0)
    end,
}

local failures = 0
for _, test in ipairs(tests) do
    local ok, err = pcall(test[2])
    if ok then
        print("PASS " .. test[1])
    else
        failures = failures + 1
        print("FAIL " .. test[1] .. ": " .. tostring(err))
    end
end
assert(failures == 0, tostring(failures) .. " test groups failed")
