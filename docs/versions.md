# Versions and names

[中文](zh-CN/versions.md) | [English](versions.md)

The part after `flutter@` in `vfox install`, `vfox use` and `vfox uninstall` is a version: the name of a release as `vfox search flutter` prints it, with or without an architecture suffix, or a channel.

```bash
vfox install flutter@3.47.4              # a stable release, for the architecture of this machine
vfox install flutter@3.47.4-x64          # the same release, as an x64 build
vfox install flutter@3.51.0-0.3.pre      # a beta release
vfox install flutter@stable              # the release the stable channel points to today
vfox install flutter@3.41.10-ohos-1.0.0  # an OpenHarmony build
```

`vfox install` matches a version as a whole. `flutter@3.47` and `flutter@3` do not install the newest 3.47.x or 3.x, they fail with `no installable runtime provided`. Names are case sensitive (`flutter@Stable` fails), and vfox itself drops a leading `v`, so `flutter@v3.47.4` is `flutter@3.47.4`. `vfox use` also takes the start of an installed name, see [Using](#using).

## Release names

A release is named after the Flutter version it contains, as Flutter's release index spells it. `vfox search` shows the channel it was published to next to it, see [Searching](#searching).

| Name | What it is |
| --- | --- |
| `3.50.2` | A stable release |
| `3.51.0-0.3.pre` | A beta release. Flutter's pre-releases end in `.pre` |
| `3.47.4-x64`, `3.47.4-arm64` | The same release as an x64 or an arm64 build, see [arm64.md](arm64.md) |
| `1.22.6` | An old release that Flutter's index names no architecture for, an x64 build. ARM64 machines list it as `1.22.6-x64`, see [arm64.md](arm64.md#releases-without-architecture-metadata) |
| `3.41.10-ohos-1.0.0` | An OpenHarmony build: release 1.0.0 of the fork's 3.41.10 line, see [ohos.md](ohos.md) |
| `stable`, `beta` | Channels, resolved to a release when you install, see [channels.md](channels.md) |

The plugin lists the releases from Flutter 1.17 (April 2020) on. Flutter published its older releases with a `v` prefix, such as `v1.12.13+hotfix.9`, and they are not offered.

## Installing

`vfox install` asks the plugin which package matches, then vfox downloads and unpacks it.

- The plugin reads Flutter's release index for the operating system: `releases_linux.json`, `releases_macos.json` or `releases_windows.json` under `https://storage.googleapis.com/flutter_infra_release/releases/`, or under the mirror that `FLUTTER_STORAGE_BASE_URL` names (see [mirror.md](mirror.md)). It asks up to three times, five seconds apart.
- The version has to equal a name in that index, see [Release names](#release-names). A release nobody published fails with `no installable runtime provided`.
- Without an architecture suffix the plugin looks for a native build. On ARM64 it fails if only an x64 build is available. A release that the index names no architecture for is an x64 build, which x64 machines install. ARM64 machines install it only as `-x64`, or from source on Linux ARM64 from `1.27.0-4.0.pre` on, see [arm64.md](arm64.md#releases-without-architecture-metadata).
- vfox verifies the archive against the SHA-256 checksum from the index and prints `Verifying checksum ...`. It removes the archive after unpacking.
- For native installs on Linux ARM64 and Windows ARM64 the plugin uses a git checkout, see [arm64.md](arm64.md). OpenHarmony builds are git checkouts as well, see [ohos.md](ohos.md). git checks each against the commit that the release index, or gitcode.com, names.
- Installing a name that is already there prints `flutter@3.47.4 is already installed` and downloads nothing.
- Installing an official release does not contact gitcode.com. Listing versions does: `vfox search`, and the `latest` of `vfox install`, ask it for the OpenHarmony releases, twice at most, and say so when it does not answer, see [troubleshooting.md](troubleshooting.md#gitcodecom-is-rate-limited).

An archive is large: 3.50.2 on 2026-12-05 was 1.5 GB for Linux x64, 1.9 GB for Windows x64 and 2.1 GB for macOS. The first `flutter` run downloads more, see [troubleshooting.md](troubleshooting.md#things-that-look-wrong-and-are-not).

## Installed names

The plugin names an install after the version you asked for, with the architecture suffix only if you wrote one. These are the Linux x64 results on 2026-12-05; a channel or `latest` is replaced by the release it stands for:

| You run | Installed name |
| --- | --- |
| `vfox install flutter@3.47.4` | `3.47.4` |
| `vfox install flutter@3.47.4-x64` | `3.47.4-x64` |
| `vfox install flutter@stable` | `3.50.2` |
| `vfox install flutter@stable-x64` | `3.50.2-x64` |
| `vfox install flutter@beta` | `3.51.0-0.3.pre` |
| `vfox install flutter@latest` | `3.50.2-x64`, the first line of `vfox search flutter`, including the local architecture suffix (see [Searching](#searching)) |
| `vfox install flutter@3.41.10-ohos-1.0.0` | `3.41.10-ohos-1.0.0` |

These are the names `vfox list flutter` shows and `vfox use` and `vfox uninstall` need:

```
$ vfox list flutter
-> 3.51.0-0.3.pre-x64
-> 3.47.4-x64
-> 3.47.4 <— current
```

`3.47.4` and `3.47.4-x64` are the same Flutter on an x64 machine, and vfox keeps them as two installs, each a full SDK. Write the suffix always or never. Uninstalling one leaves the other alone:

```bash
vfox uninstall flutter@3.47.4-x64
```

`vfox uninstall flutter@stable` answers `flutter@stable is not installed`; `vfox uninstall` takes the installed name, as `vfox use` does. When you uninstall the version in use, vfox switches to the first entry left in `vfox list flutter`, which can be a beta.

Each install lives in `cache/flutter/v-<name>/flutter-<name>/` under the vfox home (`~/.vfox` unless `VFOX_HOME` is set), see [troubleshooting.md](troubleshooting.md#where-flutter-is).

## Using

`vfox use` takes an installed name, or the start of one:

| You run | Result |
| --- | --- |
| `vfox use flutter@3.47.4` | selects `3.47.4` |
| `vfox use flutter@3.47.4-x64` | selects `3.47.4-x64` |
| `vfox use flutter@3.47` | selects an installed name that starts with `3.47.`, see below |
| `vfox use flutter@stable` | `flutter@stable is not installed`, see [channels.md](channels.md) |
| `vfox use flutter@latest` | selects the first name in `vfox search flutter`, including the architecture suffix. When that name is `3.50.2-x64` and only `3.50.2` is installed, it fails with `flutter@3.50.2-x64 is not installed` |

vfox completes names from 0.4.2 on, and older ones take whole names only. The start of a name ends at a dot, so `flutter@3.47.4` does not select an installed `3.47.4-x64`. With vfox 1.1.1 and later, of several names with that start vfox selects the newest by the numbers in the version, and a release before its own pre-release: with `3.47.1` and `3.47.4-x64` installed `flutter@3.47` selects `3.47.4-x64`, and with `3.47.0` and `3.47.0-0.4.pre` it selects `3.47.0`. Up to 1.1.0, vfox took the first name in its own order, comparing the numbers between the dots and reading a part such as `4-x64` as 0, which selected `3.47.1` and the pre-release in those examples. Write the whole name where it matters.

Pick the scope with `vfox use`'s flags: `--global`, `--project` or `--session`. Without a flag the scope is the session. That takes vfox's shell hook: without it, vfox on Windows switches to the global scope and says so, and on Linux and macOS it fails with `vfox requires hook support`. Where the choice is written:

| Scope | Written to | `flutter` comes from |
| --- | --- | --- |
| `--global` | `~/.vfox/.vfox.toml` | `~/.vfox/sdks/flutter/bin` |
| `--project` | `.vfox.toml` in the current directory | `.vfox/sdks/flutter/bin` in that directory |
| `--session` | the current shell only | a directory under `~/.vfox/tmp` |

`.vfox.toml` records the installed name. To share a project across architectures, choose a release that runs natively on every target platform and use its name without a suffix. Run `vfox install flutter@3.47.4` and then `vfox use --project flutter@3.47.4`. This writes `flutter = "3.47.4"` under `[tools]`.

On ARM64 the plugin rejects a plain name if only an x64 build is available. For example, `2.10.5` fails on a Mac with Apple silicon and `3.41.0` fails on Windows ARM64. To run those builds under emulation, request `2.10.5-x64` and `3.41.0-x64` respectively. See [arm64.md](arm64.md).

`flutter@latest` and the first entry in the `vfox search flutter` picker include the local architecture suffix. `vfox use --project` keeps that suffix. For example, if a Mac with Apple silicon records `3.47.4-arm64`, `vfox install --all` on x64 Linux or Windows fails with `no installable runtime provided`.

Commit `.vfox.toml` and keep `.vfox/` out of git. vfox 1.0.13 and 1.1.0 add it to the `.gitignore` of the project when there is one (they print `Added '.vfox/' to .gitignore`), and do not create a `.gitignore`. The choice applies in the directory that holds `.vfox.toml` and not in its subdirectories, where `flutter` comes from the session or the global choice, see [use-cases.md](use-cases.md#projects-on-different-flutter-versions). In a directory without a `.vfox.toml`, vfox also reads an asdf `.tool-versions` (`flutter 3.47.4`) and writes a `.vfox.toml` from it, which it reads from then on, so a later change of `.tool-versions` has no effect (vfox 1.0.13 and 1.1.0).

**Unreleased.** For projects that use FVM, the plugin reads the top-level `flutter` value in `.fvmrc` when vfox's legacy version files are enabled. Leave the strategy unset or use `specified`. For example, `{"flutter":"3.47.4"}` selects `3.47.4` if installed. Otherwise the plugin looks for `3.47.4-x64` on x64 or `3.47.4-arm64` on ARM64. If neither is installed, vfox reports the missing `3.47.4`. A project `.vfox.toml` takes precedence.

Only three-part release numbers are recognized. Channels, commits, fork names, `flavors` and the `.fvm` directory are ignored.

The plugin adds `<sdk>/bin` to `PATH`. That puts `flutter` and `dart` on it. It sets no `FLUTTER_ROOT`, and `~/.pub-cache/bin`, where `dart pub global activate` puts executables, stays yours to add.

To run one command with a Flutter without selecting it, or in a script, a container or an IDE task where the shell hook is not active, use `vfox exec` with an installed name:

```bash
vfox exec flutter@3.47.4 -- flutter --version
```

With vfox 1.1.1 and later, `vfox exec flutter@stable` installs the release the channel points to (or finds it installed) and runs the command. From 1.0.0 to 1.1.0 it fails with `failed to get runtime package for flutter@stable`, see [channels.md](channels.md#use-the-version-not-the-channel).

## Searching

```
$ vfox search flutter
Available versions:
 - 3.50.2-x64 (stable) [dart 3.14.2]
 - 3.50.1-x64 (stable) [dart 3.14.0]
 ...
 - 1.17.0 (stable) [dart ]
 - 3.51.0-0.3.pre-x64 (beta) [dart 3.15.0 (build 3.15.0-118.1.beta)]
 - 3.51.0-0.2.pre-x64 (beta) [dart 3.15.0 (build 3.15.0-118.1.beta)]
 ...
 - 1.17.0-dev.0.0 (dev) [dart ]
 - 3.44.9+ohos-1.0.0 (OpenHarmony)
 ...
```

Each line is a name that can follow `flutter@`, with the channel the release was published to in parentheses, and the Dart SDK that comes with it in brackets. A mark `(installed)` follows the names that are installed. Flutter's index has no Dart version for the releases up to `2.9.0-0.1.pre`, which leaves the brackets empty. OpenHarmony builds carry `(OpenHarmony)` and no Dart version.

The mark only follows names the list prints. On x64 Linux and Windows nearly every official release is listed as `3.47.4-x64`, so an install made with `vfox install flutter@3.47.4` (installed name `3.47.4`) shows no mark, while `vfox install flutter@3.47.4-x64` does. Check `vfox list flutter` for what is installed.

In an interactive terminal `vfox search flutter` lets you pick a version and installs it; elsewhere it prints the list. vfox keeps the answer for 12 hours (`vfox config cache.availableHookDuration`), so a release published a minute ago may be missing; `vfox config cache.availableHookDuration 0` turns the cache off.

The list is sorted as follows:

1. Official releases come before OpenHarmony builds.
2. The architecture of this machine comes before the others. A release without architecture metadata counts as the architecture of this machine on x64, and as x64 on ARM64 too.
3. Releases of the stable channel come before the pre-releases of the beta and dev channels.
4. The newest comes first, going by the numbers in the version. `3.47.0` sorts above `3.47.0-0.4.pre`.
5. Two builds of one version put the architecture of this machine first, and a version in two channels lists beta before dev.

So the first line is the newest stable release, and that is what `vfox install flutter@latest` installs, with the architecture suffix:

```
$ vfox install flutter@latest
Using latest version: 3.50.2-x64
```

`latest` keeps to the architecture of this machine, as [arm64.md](arm64.md) explains, and never selects an OpenHarmony build.

A few versions appear more than once. They are in Flutter's index more than once, because a release was promoted from one channel to another and has an archive in each (`2.13.0-0.1.pre` is listed for beta and for dev), and the lines install the same name. A release that was published again has the same archive under two checksums, and the plugin lists only the newest entry of it, the one whose checksum matches the file (`3.13.3`, `3.9.0-0.1.pre` and `3.17.0-0.0.pre` are the three that Flutter published again), see [troubleshooting.md](troubleshooting.md#checksum-error).

The length of the list depends on the machine. On 2026-12-05 it had 484 lines on Linux x64 (454 official releases and 30 OpenHarmony builds), 757 on macOS (727 and 30, with both architectures), 482 on Windows x64, and 825 and 530 on Linux ARM64 and Windows ARM64, which add 341 and 48 source installs. A list that is much shorter than that means the plugin could not read part of its sources, see [troubleshooting.md](troubleshooting.md#network).
