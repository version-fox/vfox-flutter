# Troubleshooting

[中文](zh-CN/troubleshooting.md) | [English](troubleshooting.md)

## Messages

The messages that vfox prints itself are the ones of vfox 1.0.12 and 1.0.13; other versions may word them differently.

### `no installable runtime provided`

```
$ vfox install flutter@dev
no installable runtime provided
failed to install flutter
```

The plugin found nothing for the name you typed. The usual reasons:

- The name is not a release. `flutter@3.47` and `flutter@3` are not completed to the newest 3.47.x or 3.x, and names are case sensitive (`flutter@Stable`). Look the name up in `vfox search flutter`, see [versions.md](versions.md).
- `dev`: Flutter retired the channel, see [channels.md](channels.md#dev).
- The architecture suffix does not exist for the machine: `-arm64` on Linux x64 and Windows x64, or on a release that has an x64 build only. See [arm64.md](arm64.md).
- The `-arm64` name of a release that is older than the first that runs with a native Dart SDK, on Linux ARM64 (`flutter@1.20.0-arm64`) or Windows ARM64 (`flutter@3.43.0-0.3.pre-arm64`), see [arm64.md](arm64.md#releases-that-run-natively). The `-x64` name installs the archive.
- Release 0.2.6 also fails like this for a name without a suffix that has an x64 build only on ARM64 (`flutter@2.10.5` on Apple silicon), which release 0.2.7 [answers with the name to use](#flutter-2105-has-an-x64-build-only), and for any suffix on a release without architecture metadata (`1.22.6-x64`), which release 0.2.7 installs. Update the plugin.
- An OpenHarmony name with `+ohos-` (`3.41.9+ohos-1.0.2`), when the plugin is older than 0.2.5 and does not know `+ohos-`. Update the plugin, see [ohos.md](ohos.md#names-and-releases).

### `flutter 2.10.5 has an x64 build only`

```
plugin [PreInstall] method error: ~/.vfox/plugin/flutter/hooks/pre_install.lua:88: flutter 2.10.5 has an x64 build only, which needs emulation on arm64: install flutter@2.10.5-x64 for it
stack traceback:
	...
failed to install flutter
```

The machine is ARM64 and Flutter published only an x64 build of the release, which a name without a suffix does not install. Ask for it with `-x64`: macOS runs it through Rosetta, Windows through its x64 emulation, and Linux only where something emulates x64. See [arm64.md](arm64.md).

### An install succeeds and has no files

```
$ vfox install flutter@3.47.4
Preinstalling flutter@3.47.4...
Install flutter@3.47.4 success!
Please use vfox use flutter@3.47.4 to use it.
```

vfox 0.5.0 and 0.5.1 with release 0.2.6 or older, within 12 hours of a `vfox search flutter` or of an earlier install: nothing is downloaded and the version is an empty directory, and `stable` and `beta` fail with `no information about the current version`. These two vfox versions answer the plugin's own request for the list of releases from a cache that holds no download addresses. Release 0.2.7 takes its list another way, so installs work with them. With release 0.2.6 or older, update the plugin, or vfox to 0.5.2 or later. In both cases remove the empty version first, with `vfox uninstall flutter@3.47.4`, since `vfox install` answers `flutter@3.47.4 is already installed`.

With vfox 0.5.0 to 0.6.6 and release 0.2.6 or older, an install can also leave `vfox search flutter` without OpenHarmony builds for 12 hours, because vfox keeps the list that the install asked for. Since release 0.2.7 an install no longer does that. `vfox config cache.availableHookDuration 0` turns the cache off.

### `flutter@stable is not installed`

`vfox use` and `vfox uninstall` only know installed names, and a channel is replaced by a release while it installs. `vfox list flutter` shows the names, see [channels.md](channels.md#use-the-version-not-the-channel). `vfox exec flutter@stable` ends with `failed to get runtime package for flutter@stable: open .../cache/flutter/v-stable: no such file or directory` for the same reason. The start of an installed name, such as `flutter@3.47`, ends the same way with release 0.2.6 and older, and with vfox older than 0.4.2: they take whole names only, see [versions.md](versions.md#using).

### `flutter@3.47.4 is already installed`

The name is installed. vfox does not download again. To replace it with a fresh copy, for example after `flutter upgrade` moved it in place, run `vfox install --reinstall flutter@3.47.4`, see [flutter-upgrade.md](flutter-upgrade.md#recovering-a-drifted-sdk).

### `get version failed: ...`

```
plugin [PreInstall] method error: ~/.vfox/plugin/flutter/lib/util.lua:81: get version failed: <address of the index> answered with status 404
stack traceback:
	...
failed to install flutter
```

The plugin could not read Flutter's release index, and it tried three times, five seconds apart, so an install whose requests fail at once fails ten seconds after it started. After `get version failed:` comes the reason of the last attempt:

- `<address of the index> answered with status 404`, or another number, means the server answered and refused. Unreleased: release 0.2.7 says `nil (status 404)`, without the address. The address is `<mirror>/flutter_infra_release/releases/releases_linux.json` (`releases_macos.json`, `releases_windows.json`), with `https://storage.googleapis.com` as the mirror when none is set. With a mirror, a 404 means a wrong address, or a mirror that does not serve Flutter, for good or for now. TUNA removed its Flutter mirror on 2026-08-09. CERNET's `https://mirrors.cernet.edu.cn/flutter` answers `404 No mirror sites are available for this repository` while none of its member mirrors has a recent copy: on 2026-12-04 the only public one, Nanjing University's, was more than 48 hours behind ([mirrorz-org/mirrorz#213](https://github.com/mirrorz-org/mirrorz/issues/213)). Use another mirror, such as CFUG's, see [mirror.md](mirror.md), or unset `FLUTTER_STORAGE_BASE_URL`.
- `Get "<address of the index>": <error> (status nil)` means no HTTP answer came: DNS, connection, TLS or proxy problems. A refused connection reads `dial tcp 127.0.0.1:1: connect: connection refused`, and a proxy that does not answer `proxyconnect tcp: dial tcp 127.0.0.1:9: connect: connection refused`.
- `<address of the index> did not answer with Flutter's release index` means the server answered 200 with something else, such as a login page or the front page of a mirror.

Unreleased: with `FLUTTER_STORAGE_BASE_URL` set, the message goes on with `The address comes from FLUTTER_STORAGE_BASE_URL: check that this mirror still serves Flutter` and a link to [mirror.md](mirror.md), and a user name, a password and a query in the address are shown as `***`.

See [Network](#network) and [mirror.md](mirror.md). Release 0.2.6 and older name `hooks/available.lua` or `hooks/pre_install.lua` in the message instead, read the index once, without retrying, for a channel, and fail on an answer that is not the index with a Lua error, such as `attempt to index a non-table object(nil) with key 'releases'`.

### `checksum error`

```
Verifying checksum c53c8aeff17d13c4c0b47bff2c54a293e48286e03dd089f37d561737e41a8c2c...
Checksum error, file: ~/.vfox/cache/flutter/flutter_linux_3.13.3-stable.tar.xz
checksum error
failed to install flutter
```

vfox downloaded the archive and its SHA-256 differs from the one in Flutter's release index. For a mirror, check that it serves the files of the index it serves. Without a mirror this was the data of the index itself: it lists `3.13.3`, `3.9.0-0.1.pre` and `3.17.0-0.0.pre` twice or three times for one file, with a different checksum for each entry. Flutter uploaded the file again and kept the old entries. The checksum of the newest entry is the right one (checked on Linux by downloading the three archives).

The plugin lists only the newest entry of such a file, so these three install. Releases before 0.2.5 list every entry and install the one that sorts first. In release 0.2.4 that is arbitrary for entries that are equal, and it also depends on the rest of the list, such as how many OpenHarmony releases it holds. On 2026-10-21 it took an old entry for all three on Linux x64, and for some of them on macOS and Windows, and the install ended as above. Update the plugin, or install a release next to it (`3.13.2` or `3.13.4` instead of `3.13.3`). There is no switch to skip the check.

### `flutter@3.47.4 has changed since vfox installed it`

`flutter upgrade`, `flutter channel` or a `git` command moved the SDK. `vfox use` still selects it. Restore it with `vfox install --reinstall flutter@3.47.4`. See [flutter-upgrade.md](flutter-upgrade.md).

### `flutter --version` says `0.0.0-unknown`

A source install (Linux ARM64 or Windows ARM64) or an OpenHarmony build made by release 0.2.6 or older has no git tag, so Flutter cannot tell its version. `flutter pub get` then fails for an app that asks for a Flutter version, with `The current Flutter SDK version is 0.0.0-unknown.` and `version solving failed`. Since release 0.2.7 new installs carry the tag. Update the plugin and reinstall the version with `vfox install --reinstall flutter@<name>`, or, before vfox 1.1.0, `vfox uninstall flutter@<name>` and `vfox install flutter@<name>`.

### `flutter does not support the 386 architecture`

The plugin runs on x64 and ARM64 only. vfox tells it the CPU of its own binary (`386`, `arm`, `riscv64`, `loong64`, ...) and the message names it, as in `flutter does not support the arm architecture`. It stops `vfox search` and the install of an official release. See [platforms.md](platforms.md). Releases before 0.2.5 print it without the spaces: `flutter does not support386architecture`.

### Source installs: Linux ARM64 and Windows ARM64

The messages come from the plugin and name the step that failed, see [arm64.md](arm64.md#how-a-source-install-works).

| Message | Meaning |
| --- | --- |
| `cannot reach <address> (is git installed?)` | `git ls-remote` failed three times, before vfox changed anything: `git` is missing, or the repository does not answer. `git` printed its own error above the message. Check that GitHub answers, or set `VFOX_FLUTTER_GITHUB_MIRROR`, see [mirror.md](mirror.md#github-mirror-for-source-installs) |
| `cmd.exe cannot take a path with %, " or a control character: <dir>` | Windows: the install directory `<dir>` holds one of these, for example a `%` from your user name, which cmd.exe would expand even in quotes. Set `VFOX_HOME` or `storage.sdkPath` to a directory without it |
| `failed to initialize git in <dir> (is git installed?)` | `git init` failed: `git` is missing, or the directory cannot be written. On Windows with vfox 1.0.12 or older, also a `<dir>` with a space or a character such as `&`: update vfox, or set `VFOX_HOME` or `storage.sdkPath` to a directory without them |
| `failed to fetch <commit> from <address>` | The repository answered, but three fetches of the release's commit failed: a mirror that does not have it, or a connection that broke off |
| `failed to check out <commit> in <dir>` | `git checkout` of what was fetched failed |
| `the checkout at <commit> has no engine version pin` | The checkout has no `bin/internal/engine.version`, so it is not a Flutter SDK |
| `failed to tag <commit> as <name> in <dir>` | `git tag` failed, or the release's name holds characters a tag of the plugin does not |
| `vfox installed no files into <dir>` | vfox ran the plugin's last step without the checkout that the first one planned. Please [report it](#reporting-a-problem) |
| `Using GitHub mirror https://gh-proxy.org/https://github.com/flutter/flutter.git` | Not an error: `VFOX_FLUTTER_GITHUB_MIRROR` is in use |
| `cannot resolve the vfox home directory` | Release 0.2.6 and older: neither `VFOX_HOME`, `HOME` nor `USERPROFILE` is set |
| `failed to fetch tag 3.47.4 from <address>` | Release 0.2.6 and older: all three fetches of the release's tag failed |
| `failed to move file, err:rename ...: invalid cross-device link` (Windows: `... to a different disk drive.`) | Release 0.2.6 and older, also for OpenHarmony builds: they check out below `.vfox/tmp`, and vfox cannot move that to a `storage.sdkPath` on another file system or drive ([vfox#878](https://github.com/version-fox/vfox/issues/878)). Update the plugin, or remove the setting, set `VFOX_HOME` to a directory on that disk instead and run `vfox add flutter` again |

The messages of the checkout come as `plugin [PostInstall] method error:`, and vfox removes the directory of the install, so nothing is left. Release 0.2.6 and older leave `.vfox/tmp/<name>` under `$VFOX_HOME`, or under your home directory, behind: delete it.

A transfer under 1 KB/s for a minute is abandoned and counts as a failed attempt, which is how a stalled connection ends up in one of these messages.

### OpenHarmony builds

| Message | Meaning |
| --- | --- |
| `OpenHarmony releases are unavailable from https://gitcode.com/api/v5/...: HTTP 429` | Installing an OpenHarmony build: five attempts to read the releases failed. The text after the colon is the last error, here gitcode.com's rate limit, see [below](#gitcodecom-is-rate-limited). Listing versions never prints this message, it prints the warning below and goes on without the OpenHarmony ones |
| `Warning: the OpenHarmony releases could not be read from gitcode.com (<error>), so only the official releases are listed.` | Printed on stderr by `vfox search`, and by the `latest` of `vfox install`, when two attempts did not get the list. The official releases are listed as usual, and an OpenHarmony build still installs by its name. |
| `flutter 3.47.7-ohos-1.0.0 is not an OpenHarmony release` | The name has `-ohos-` in it, and gitcode.com has no release by that name |
| `flutter 3.41.10-ohos-1.0.0 has no architecture variants` | The name had `-x64` or `-arm64` after it |
| `cannot reach <address> (is git installed?)` | `git ls-remote` of gitcode.com, or of `VFOX_FLUTTER_OHOS_REPOSITORY`, failed three times, before vfox changed anything |
| `failed to fetch <commit> from https://gitcode.com/CPF-Flutter/flutter_flutter.git` | All three fetches failed. With `VFOX_FLUTTER_OHOS_REPOSITORY` the address is that repository, which has to hold the commit, see [mirror.md](mirror.md#openharmony-repository). For a release without a commit hash the message names its tag, `refs/tags/<name>`. The other messages of a checkout are the ones of [source installs](#source-installs-linux-arm64-and-windows-arm64) |
| `Using OpenHarmony repository <address>` | Not an error: `VFOX_FLUTTER_OHOS_REPOSITORY` is in use |
| `VFOX_FLUTTER_OHOS_REPOSITORY needs the release to name a commit hash, and gitcode.com names <name>` | gitcode.com gave a branch name for the release, which another repository could point at any code. Unset the variable to install it |
| `VFOX_FLUTTER_OHOS_REPOSITORY needs a URL or an absolute path, not <address>` | The value is a relative path, which `git` would look for inside the checkout |
| `cmd.exe cannot take the address in VFOX_FLUTTER_OHOS_REPOSITORY: <address>` | Windows: the address holds a double quote or a control character, or a `%` together with a character that a plain URL does not have, such as a `\` or a `?` |

See [ohos.md](ohos.md).

### `bin/internal/shared.sh: line 5: $'\r': command not found`

A source install on Linux (Linux ARM64, or an OpenHarmony build) whose first `flutter` run fails like this was checked out with CRLF line endings, because of `core.autocrlf=true` in your git configuration. Since 0.2.5 the plugin sets `core.autocrlf=false` in the checkout, and older releases took your setting. Update the plugin or run `git config --global core.autocrlf input`, and uninstall the version and install it again: the install you have keeps its CRLF line endings. See [arm64.md](arm64.md#limits).

### `Building flutter tool...` and `It appears that the downloaded file is corrupt`

The first `flutter` run of a source install builds the Flutter tool and downloads the Dart SDK, so it is slow and needs the network. An install from an archive does not build the tool on its first run: the plugin touches `packages/flutter_tools/pubspec.lock` after unpacking for that, see [development.md](development.md#contracts-that-cost-time).

`It appears that the downloaded file is corrupt; please try again.` is what the Flutter tool says when the Dart SDK it downloaded is not a valid zip file, which is what a missing file (HTTP 404) gives. That happens for OpenHarmony builds on ARM64.

## Network

The plugin reaches `storage.googleapis.com` (or your mirror), `gitcode.com` and, for source installs, `github.com`, see [platforms.md](platforms.md#where-the-plugin-connects). It repeats a request that fails:

| Request | Attempts | Waits between attempts |
| --- | --- | --- |
| The release index, when listing or installing a version | 3 | 5 seconds |
| The release index, once more before that for a channel | 3, and 1 in release 0.2.6 and older | 5 seconds |
| OpenHarmony releases from gitcode.com, to install an OpenHarmony build | 5 | 10 seconds, but 30, 60, 120 and 180 seconds after HTTP 429 |
| OpenHarmony releases from gitcode.com, to list versions | 2 | 2 seconds. HTTP 429 ends the attempts |
| `git ls-remote` before a source install or an OpenHarmony build | 3 | none. A transfer under 1 KB/s for a minute counts as failed |
| `git fetch` of a source install or an OpenHarmony build | 3 | the same |

vfox's own proxy setting covers the plugin's requests and the archive download:

```bash
vfox config proxy.enable true
vfox config proxy.url http://127.0.0.1:7890
```

While `proxy.enable` is `false`, the usual `HTTP_PROXY`, `HTTPS_PROXY` and `NO_PROXY` environment variables apply. `git`, which source installs and OpenHarmony builds run, does not read vfox's setting. It reads its own: `HTTPS_PROXY` or `git config --global http.proxy`.

### gitcode.com is rate-limited

The plugin asks gitcode.com for the OpenHarmony releases in two cases. Installing an OpenHarmony build needs them, and waits for them. `vfox search flutter` (vfox answers from its cache for 12 hours, so only the first one asks), and the `latest` of `vfox install`, list them, and do not wait. Installing an official release does not ask gitcode.com at all.

gitcode.com limits what anonymous clients may ask. Over the limit it answers HTTP 429:

```
{"error_code":429,"error_code_name":"UN_KNOW","error_message":"429 The number of times the user invokes this API is too large. Threshold: 10W times per user per hour. Limited account:p_repoRobot.", ...}
```

This is gitcode.com's limit for requests without a login, not a limit of yours: the message names the account the request is counted against, `p_repoRobot`. What the plugin does with it:

- A listing makes two attempts, two seconds apart, and HTTP 429 ends them at once. When it gets no list it prints one line on stderr and goes on with the official releases:

  ```
  Warning: the OpenHarmony releases could not be read from gitcode.com (HTTP 429), so only the official releases are listed.
  ```

  An unreachable gitcode.com costs the same two attempts, so about 2 seconds with a connection that fails at once (measured through a proxy that refused it: 2.1 seconds). `vfox search flutter` is then cached without the OpenHarmony names for 12 hours, and `vfox config cache.availableHookDuration 0` turns the cache off.
- Installing an OpenHarmony build makes up to five attempts and waits 30, 60, 120 and 180 seconds between them after a 429, so it can wait for 6.5 minutes and print nothing. Release 0.2.6 and older do not wait on Windows when the input of vfox is not a console, as in CI, and the attempts follow each other at once.

Release 0.2.4 waits like that for every command that lists versions, and for every install, official releases included. Measured on 2026-10-21, while gitcode.com was answering 429:

| Command | Took | Result |
| --- | --- | --- |
| `vfox search flutter` | 392 seconds | 434 official releases, no OpenHarmony ones, exit status 0 |
| `vfox install flutter@3.47.4` | 212 seconds | installed. The fourth attempt got through |

Minutes later the same API answered in a second. Without a 429 a failing request cost 10 seconds per retry, so 40 seconds in all.

## Things that look wrong and are not

- **`vfox install flutter@latest` installs `3.47.7-x64`, not `3.47.7`.** `latest` is the first line of `vfox search flutter`, the newest stable release, and it carries the architecture suffix, so the same Flutter installs twice if you also install `stable`, see [versions.md](versions.md#searching). Release 0.2.4 installed the newest beta.
- **A version appears more than once in `vfox search flutter`.** Flutter's index lists it in more than one channel, see [versions.md](versions.md#searching).
- **Installing an OpenHarmony build waits for minutes and prints nothing.** The plugin waits for gitcode.com when it limits its API, see [gitcode.com is rate-limited](#gitcodecom-is-rate-limited). The command finishes by itself. Release 0.2.4 does the same for `vfox search flutter` and for every install.
- **`(installed)` is missing for a version you installed.** The mark follows listed names, such as `3.47.4-x64`, and not the bare name you installed. `vfox list flutter` is the truth.
- **A release you expect is missing from `vfox search`.** vfox keeps the result for 12 hours. `vfox config cache.availableHookDuration 0` turns the cache off. Flutter's index may not have it yet either, or your mirror's copy may not.
- **`3.47.4` and `3.47.4-x64` are two installs.** On an x64 machine they are the same Flutter, see [versions.md](versions.md#installed-names).
- **Uninstalling a version switched the global one.** vfox selects the first entry left in `vfox list flutter` when you uninstall the version in use, and that can be a beta.
- **`flutter` is a different Flutter than `vfox use` says.** Another Flutter earlier in your `PATH` wins, such as a manual install in `~/develop/flutter` or one from a package manager (Homebrew, mise, asdf, FVM). `command -v flutter` shows which one runs, and its path should start with `~/.vfox/sdks/flutter/bin` or, in a project, `.vfox/sdks/flutter/bin`. To use that SDK through vfox instead, run `vfox link --detect flutter` (or `vfox link flutter@<name> <path>` for a custom location), see [flutter-upgrade.md](flutter-upgrade.md#an-sdk-installed-by-another-manager). A project's choice applies only in the directory that holds its `.vfox.toml`, not in the subdirectories, and vfox changes `PATH` when the prompt is shown, so `cd project && flutter run` on one line still runs the Flutter of the directory you came from, see [use-cases.md](use-cases.md#projects-on-different-flutter-versions).
- **Flutter says "A new version of Flutter is available!" and suggests `flutter upgrade`.** Ignore it: `flutter upgrade` moves the SDK under vfox, see [flutter-upgrade.md](flutter-upgrade.md). `vfox install flutter@stable` is the upgrade. `flutter --no-version-check` leaves the banner out.
- **`FLUTTER_ROOT` is not set.** The plugin sets only `PATH`. The `flutter` script finds its own directory.
- **`dart` is there without a Dart plugin.** The Flutter SDK includes the Dart SDK, and `dart` is in its `bin`. There is no need to add the [vfox-dart](https://github.com/version-fox/vfox-dart) plugin next to it.
- **`.vfox-manifest` is untracked in the SDK's git.** With vfox older than 1.1.0 the plugin writes the file, and `vfox use` compares the SDK with it. vfox 1.1.0 and later need none: a file that is there is left from before, and can be deleted. See [flutter-upgrade.md](flutter-upgrade.md#how-the-check-works).
- **`flutter pub get` is slow or fails in China.** Packages come from `PUB_HOSTED_URL`, which the plugin does not touch, see [mirror.md](mirror.md#which-installs-use-which-mirror).
- **The first `flutter` command downloads a lot.** The Flutter tool fetches what it needs the first time you build for a platform, and it reads `FLUTTER_STORAGE_BASE_URL` for it, so keep the mirror variable set, see [mirror.md](mirror.md#what-the-variable-does).

## Where Flutter is

Each install is a directory of its own in the vfox home, `~/.vfox` unless `VFOX_HOME` is set (`storage.sdkPath` moves the SDKs elsewhere, see vfox's [configuration](https://vfox.dev/guides/configuration.html)). `vfox info flutter@3.47.4` prints the directory above the SDK, and the SDK is the `flutter-3.47.4` directory inside it:

```
$ vfox info flutter@3.47.4
/home/user/.vfox/cache/flutter/v-3.47.4
$ ls /home/user/.vfox/cache/flutter/v-3.47.4
flutter-3.47.4
```

`vfox use` also makes a link to the SDK you chose, which is the same path whichever version it points at:

| Scope | Link |
| --- | --- |
| `--global` | `~/.vfox/sdks/flutter` (`%USERPROFILE%\.vfox\sdks\flutter` on Windows) |
| `--project` | `.vfox/sdks/flutter` in the project directory |
| `--session` | `flutter` in a directory under `~/.vfox/tmp` |

`PATH` holds the `bin` directory of that link, so `flutter` and `dart` come from it. An IDE or a build tool that should follow your global choice can use the link as its Flutter SDK path (Android Studio's *Flutter SDK path*, the `dart.flutterSdkPath` setting of VS Code), and then needs no change when you switch versions. For a fixed version use the directory `vfox info` prints and its `flutter-<version>` directory. Where there is no shell hook, `vfox exec flutter@3.47.4 -- <command>` runs a command with that Flutter, see [versions.md](versions.md#using).

## Reporting a problem

Open an issue at [version-fox/vfox-flutter](https://github.com/version-fox/vfox-flutter/issues) with the output of `vfox --version` and `vfox info flutter`, the operating system and CPU, the command, and everything it printed. `vfox --debug <command>` prints more. A problem of Flutter itself belongs with [flutter/flutter](https://github.com/flutter/flutter/issues), and one of the OpenHarmony fork with [CPF-Flutter/flutter_flutter](https://gitcode.com/CPF-Flutter/flutter_flutter).
