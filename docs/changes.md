# Changes

[中文](zh-CN/changes.md) | [English](changes.md)

What changed in each release, as a user notices it. GitHub's release pages and the pull requests linked below have the rest. The newest release is 0.2.9. When `main` is ahead of it, the changes it has are listed first, under "Unreleased", and [install-from-source.md](install-from-source.md) gets you those now.

## Unreleased

- In FVM projects, vfox can now select an installed Flutter release from the `flutter` field of `.fvmrc`. Enable legacy version files and leave the strategy unset or set it to `specified`. See [versions.md](versions.md).
- On Linux with musl and no glibc loader, `vfox install` now explains that Flutter needs glibc before downloading the SDK. See [platforms.md](platforms.md).
- On Windows, `vfox link --detect flutter` now looks under `USERPROFILE` even when `HOME` is unset. It no longer prints an error for each missing directory it checks.

## 0.2.9 (2026-12-05)

- `vfox link --detect flutter` finds a Flutter that Homebrew's `flutter` cask installed on Linux, and one in the prefix that `HOMEBREW_PREFIX` names, on macOS too ([#64](https://github.com/version-fox/vfox-flutter/pull/64)). Release 0.2.8 looks at Homebrew only on macOS, in `/opt/homebrew` and `/usr/local`.

## 0.2.8 (2026-12-04)

- When Flutter's release index cannot be read, `get version failed:` names the address that was asked, and says when it comes from `FLUTTER_STORAGE_BASE_URL` ([#61](https://github.com/version-fox/vfox-flutter/pull/61)). Release 0.2.7 says only `nil (status 404)` for a mirror that does not serve Flutter, such as TUNA's, which has been removed, or CERNET's on 2026-12-03. A user name, a password and a query in the address are shown as `***`. See [troubleshooting.md](troubleshooting.md#get-version-failed-) and [mirror.md](mirror.md).

## 0.2.7 (2026-12-02)

- Windows: a `&` in a folder name no longer ends the plugin's command there and runs the rest of the name as another command. Earlier releases quoted a path only when it had a space ([#57](https://github.com/version-fox/vfox-flutter/pull/57)). A path with any character that cmd.exe could read as more than a name is now quoted, so `vfox link --detect flutter` finds SDKs below a folder such as `C:\R&D`. A path with `%`, a double quote or a control character is left off the command line: `--detect` skips it, and a source install stops with a [message](troubleshooting.md#source-installs-linux-arm64-and-windows-arm64). vfox 1.0.12 and older cannot pass a quoted path on.
- Windows: the plugin waits between its retries when the input of vfox is not a console, as in CI ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). Release 0.2.6 waits with `timeout /t`, which exits at once there: an install of an OpenHarmony build fails as soon as gitcode.com limits its API, and the release index is asked three times in a row. See [troubleshooting.md](troubleshooting.md#gitcodecom-is-rate-limited).
- Source installs (Linux ARM64 and Windows ARM64) and OpenHarmony builds know their version ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). Release 0.2.6 makes no git tag for them, so `flutter --version` says `0.0.0-unknown` and `flutter pub get` fails for an app that asks for a Flutter version. A source install is also on the branch of its channel. Reinstall the versions you have with `vfox install --reinstall`, see [troubleshooting.md](troubleshooting.md#flutter---version-says-000-unknown).
- `vfox link --detect flutter` finds SDKs of Flutter 3.38.0 and newer ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). They have no root `version` file, which release 0.2.6 needs. It also looks where `XDG_DATA_HOME`, `FVM_CACHE_PATH` and `FVM_HOME` move the directories of mise and FVM, and no longer links mise's `latest` and other links, which move to newer versions.
- vfox 0.5.0 and 0.5.1: an install works after `vfox search flutter` or an earlier install ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). With release 0.2.6 and older it ends up there, for up to 12 hours, as an empty directory reported as installed, and `stable` and `beta` fail: these vfox versions answer the plugin's own request for the list from a cache without download addresses, see [troubleshooting.md](troubleshooting.md#an-install-succeeds-and-has-no-files). With vfox 0.5.0 to 0.6.6 an install also no longer hides the OpenHarmony builds from `vfox search` for 12 hours.
- `vfox use flutter@3.47` selects an installed name that starts with `3.47.`, with vfox 0.4.2 and later ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). Release 0.2.6 turns that off, see [versions.md](versions.md#using).
- `vfox install flutter@stable` and `flutter@beta` take the channel's own entry of a release that is in two channels, and ask for the release index up to three times like every other install ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). An answer that is not the index says so instead of failing with a Lua error.
- `vfox search flutter` lists 13 more builds of April 2020, such as `1.18.0-dev.5.0` ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). Flutter's index has them after its first release with a `v` prefix, where release 0.2.6 stops reading.
- The plugin reads every page of gitcode.com's OpenHarmony releases ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). They come oldest first, 100 to a page, and release 0.2.6 reads one page, so releases after the hundredth would be missing (there were 30 on 2026-12-01).
- Source installs and OpenHarmony builds leave other repositories alone where `GIT_DIR` and similar variables name one, as inside a git hook, and keep their refs in files where git defaults to the reftable format, so that vfox can check them for changes ([#58](https://github.com/version-fox/vfox-flutter/pull/58)).
- Source installs and OpenHarmony builds are checked out in the directory vfox installs them in ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). They no longer fail where `storage.sdkPath` is on another file system or drive ([vfox#878](https://github.com/version-fox/vfox/issues/878)), nor on Windows where `HOME` is on another drive than `USERPROFILE`, and a failed install leaves no directory behind. An install asks the repository first, so that `vfox install --reinstall` without a network keeps the installed version.
- Source installs check out the commit that Flutter's release index names for the release, and git checks what it receives against it, so a mirror cannot hand out other code ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). Release 0.2.6 takes the release's tag and checks nothing. For `3.9.0-0.1.pre`, `3.11.0-0.0.pre`, `3.13.3`, `3.17.0-0.0.pre` and `3.21.0-0.0.pre` the tag is another commit, and the install is the one of the official archive.
- ARM64: a name without a suffix no longer installs an x64 build ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). The releases that Flutter's index names no architecture for, up to `2.10.0-0.3.pre`, are listed as `-x64` there, and Linux ARM64 installs those from `1.27.0-4.0.pre` on from source. A plain name that has an x64 build only fails and says which name installs it. x64 machines take `-x64` for these releases too.
- `vfox doctor` also checks linked SDKs whose `.git` is a file, as in a git worktree ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). With vfox older than 1.1.0 `vfox use` warns about a changed SDK also for the start of a name, on 1.0.0 to 1.0.3 as well.
- A user name, a password and a query in `VFOX_FLUTTER_GITHUB_MIRROR` no longer appear in the plugin's output ([#58](https://github.com/version-fox/vfox-flutter/pull/58)).
- `VFOX_FLUTTER_OHOS_REPOSITORY` fetches an OpenHarmony build from another repository, such as a mirror you keep ([#58](https://github.com/version-fox/vfox-flutter/pull/58)). The release list and each release's commit still come from gitcode.com, and git checks the code against that commit. See [mirror.md](mirror.md#openharmony-repository).

## 0.2.6 (2026-11-10)

- Drift detection goes through vfox's `Fingerprint` hook ([#55](https://github.com/version-fox/vfox-flutter/pull/55)) (needs vfox 1.1.0 or later): the plugin reports the SDK checkout's git HEAD from files only, vfox records it in the version's receipt and reports `sdk.drift` after `vfox use` and in `vfox doctor`, fixed with `vfox install --reinstall`. Linked copies from other managers (Homebrew, mise, asdf, FVM, manual installs) are covered the same way when they still carry their `.git`, as an info-level notice that vfox does not own. The plugin no longer writes `.vfox-manifest` on new vfox and no longer prints its own warning there, so the same drift is not reported twice; vfox older than 1.1.0 keeps the old warning. See [flutter-upgrade.md](flutter-upgrade.md).
- `vfox link --detect flutter` finds the Flutter SDKs that are already on the machine, from Homebrew, mise, asdf, FVM and manual installs in their usual places, and links what it finds ([#55](https://github.com/version-fox/vfox-flutter/pull/55)) (needs vfox 1.1.0 or later). Anything elsewhere is for `vfox link flutter@<name> <path>`.

## 0.2.5 (2026-10-21)

- Installing an official release no longer asks gitcode.com ([#50](https://github.com/version-fox/vfox-flutter/pull/50)). Release 0.2.4 asked it for every install, and when gitcode.com rate-limited its API (HTTP 429) an install or a `vfox search` waited up to 6.5 minutes and printed nothing: 212 and 392 seconds on 2026-10-21. `vfox search` and the `latest` of `vfox install` still list the OpenHarmony releases, but they make two attempts, give up at HTTP 429, and print a warning on stderr when they get no list. Installing an OpenHarmony build waits as before. See [troubleshooting.md](troubleshooting.md#gitcodecom-is-rate-limited).
- `3.13.3`, `3.9.0-0.1.pre` and `3.17.0-0.0.pre` install ([#50](https://github.com/version-fox/vfox-flutter/pull/50)). Flutter uploaded their files again and left the old checksums in the index next to the new ones, and release 0.2.4 could take an old one and end with `checksum error`. The list keeps the newest entry of an archive now, which has the checksum of the file. See [troubleshooting.md](troubleshooting.md#checksum-error).
- OpenHarmony builds that are tagged `+ohos-` are listed and install ([#50](https://github.com/version-fox/vfox-flutter/pull/50)): `3.41.9+ohos-1.0.2`, `3.35.7+ohos-1.0.5`, `3.27.4+ohos-1.0.9` and `3.22.3+ohos-1.1.6`. See [ohos.md](ohos.md#names-and-releases).
- The checkout of a source install sets `core.autocrlf=false` ([#50](https://github.com/version-fox/vfox-flutter/pull/50)). With a global `core.autocrlf=true` release 0.2.4 wrote Flutter's shell scripts with CRLF line endings on Linux, for Linux ARM64 and for OpenHarmony builds, and `flutter` stopped with `bin/internal/shared.sh: line 5: $'\r': command not found`. See [arm64.md](arm64.md#limits).
- Linux ARM64 and Windows ARM64 offer a `-arm64` source install only from the first release that runs with a native Dart SDK there, Flutter 2.2.0 and 3.44.0-0.1.pre ([#50](https://github.com/version-fox/vfox-flutter/pull/50)). Release 0.2.4 offered older ones too, with the x64 Dart SDK: an ARM64 Linux machine does not run it, and Windows runs it through its emulation under a name that says arm64. The `-x64` archives of those releases are still listed. See [arm64.md](arm64.md#releases-that-run-natively).
- `vfox search` lists the stable releases before the pre-releases ([#50](https://github.com/version-fox/vfox-flutter/pull/50)), so `vfox install flutter@latest` installs the newest stable release (`3.47.7-x64` on 2026-10-21) and not the newest beta (`3.50.0-0.1.pre-x64`). See [versions.md](versions.md#searching).
- The message for a CPU the plugin does not support has its spaces: `flutter does not support the arm architecture` ([#50](https://github.com/version-fox/vfox-flutter/pull/50)).

## 0.2.4 (2026-10-17)

- The `dev` channel is gone. Flutter retired it (its last release is `2.13.0-0.1.pre` from April 2022), and `vfox install flutter@dev` no longer resolves. `stable` and `beta` are documented in [channels.md](channels.md) ([#47](https://github.com/version-fox/vfox-flutter/pull/47)).
- Windows accounts whose home directory contains a space, such as `C:\Users\John Doe`, work with vfox 1.0.13 or later ([#48](https://github.com/version-fox/vfox-flutter/pull/48)).
- A `git fetch` that stalls, under 1 KB/s for a minute, is abandoned and tried again, up to three times. It applies to the source installs of Linux ARM64 and Windows ARM64 and to OpenHarmony builds ([#49](https://github.com/version-fox/vfox-flutter/pull/49)).

## 0.2.3 (2026-10-10)

- Linux ARM64 ([#23](https://github.com/version-fox/vfox-flutter/pull/23)) and Windows ARM64 ([#24](https://github.com/version-fox/vfox-flutter/pull/24)) install the official `flutter/flutter` git tag, since Google publishes no archive for them. See [arm64.md](arm64.md).
- OpenHarmony builds from gitcode.com, such as `3.41.10-ohos-1.0.0` ([#16](https://github.com/version-fox/vfox-flutter/pull/16)). Fixes for installing them on Windows ([#17](https://github.com/version-fox/vfox-flutter/pull/17), [#18](https://github.com/version-fox/vfox-flutter/pull/18)), and a wait before the next attempt when gitcode.com answers with HTTP 429 ([#31](https://github.com/version-fox/vfox-flutter/pull/31)). See [ohos.md](ohos.md).
- `vfox use` warns when `flutter upgrade` or a similar command has moved a vfox-managed SDK to another commit, and shows the commands that restore it ([#27](https://github.com/version-fox/vfox-flutter/pull/27)). See [flutter-upgrade.md](flutter-upgrade.md).
- The first `flutter` run after an install from an archive no longer rebuilds the Flutter tool ([#39](https://github.com/version-fox/vfox-flutter/pull/39), [#37](https://github.com/version-fox/vfox-flutter/issues/37)).
- `VFOX_FLUTTER_GITHUB_MIRROR` mirrors the GitHub clone of the source installs ([#34](https://github.com/version-fox/vfox-flutter/pull/34), which replaced the automatic fallback of [#29](https://github.com/version-fox/vfox-flutter/pull/29)). A fetch that fails is tried up to three times. See [mirror.md](mirror.md).
- The release index is asked up to three times, five seconds apart, and the error names the HTTP status ([#24](https://github.com/version-fox/vfox-flutter/pull/24)).
- `vfox add flutter` prints a link to the README ([#30](https://github.com/version-fox/vfox-flutter/pull/30)).

## 0.2.2 (2026-09-12)

- Every architecture variant is listed, such as `3.47.4-x64` and `3.47.4-arm64`, so you can install either and switch between them. Plain names keep the architecture of the machine and their installed names ([#6](https://github.com/version-fox/vfox-flutter/pull/6)). See [arm64.md](arm64.md).

## 0.2.1 (2026-09-12)

- `FLUTTER_STORAGE_BASE_URL` selects a mirror for the release index and the archives ([#8](https://github.com/version-fox/vfox-flutter/pull/8)), and the list of mirrors is up to date ([#10](https://github.com/version-fox/vfox-flutter/pull/10)). See [mirror.md](mirror.md).

## 0.2.0 (2024-07-01)

- macOS gets the build for its architecture, Apple silicon or Intel, and the list is sorted with the newest release first ([#3](https://github.com/version-fox/vfox-flutter/pull/3)).

## 0.1.x (2024-04-01)

- 0.1.0 is the first release. It lists the releases of Flutter's index for the operating system, installs the archive and verifies its SHA-256 checksum, and knows the `stable`, `beta` and `dev` channels.
- 0.1.1 changes the version number only.
