# 架构选择

[中文](arm64.md) | [English](../arm64.md)

可安装的版本里有带架构后缀的，比如 `3.47.4-arm64` 和 `3.47.4-x64`。两种构建可以都装上，再来回切换。以 Apple 芯片的 Mac 为例：

```bash
vfox install flutter@3.47.4-arm64
vfox install flutter@3.47.4-x64
vfox use --global flutter@3.47.4-x64
```

不带架构的命令，比如 `vfox install flutter@3.47.4` 或 `vfox install flutter@stable`，仍然选本机架构，安装后的版本名也和以前一样。渠道也可以带后缀，比如 `vfox install flutter@stable-x64`。版本列表先列默认架构，再列其他架构，每一组内部按版本号排序。这样 `@latest` 就会保持在默认架构上。

列表里只有 Flutter 为当前操作系统提供的架构。请求其他架构会报 `no installable runtime provided`。未发布：在 ARM64 上，对只有 x64 构建的版本写不带后缀的名字，会报错并指出带 `-x64` 的名字，见 [Apple 芯片](#apple-芯片)和[没有架构元数据的发布版本](#没有架构元数据的发布版本)。

## 各种机器分别得到什么

| 机器 | `3.47.4`、`stable` | `3.47.4-x64` | `3.47.4-arm64` |
| --- | --- | --- | --- |
| Linux x64 | Linux 压缩包 | 同一个压缩包，装成 `3.47.4-x64` | 不提供 |
| Linux ARM64 | 源码安装 | Linux x64 压缩包，在这里运行不了 | 源码安装，名字是 `3.47.4-arm64` |
| macOS Apple 芯片 | arm64 压缩包 | x64 压缩包，需要 Rosetta | arm64 压缩包，名字是 `3.47.4-arm64` |
| macOS Intel | x64 压缩包 | 同一个压缩包，名字是 `3.47.4-x64` | arm64 压缩包，在这里运行不了 |
| Windows x64 | Windows 压缩包 | 同一个压缩包，装成 `3.47.4-x64` | 不提供 |
| Windows ARM64 | 源码安装 | Windows x64 压缩包 | 源码安装，名字是 `3.47.4-arm64` |

最后两列里的名字是安装后的名字，见 [versions.md](versions.md#已安装的名称)。在 x64 机器上同时装 `3.47.4` 和 `3.47.4-x64`，得到的是同一个 Flutter 的两份安装。要么总是写后缀，要么总是不写。

## 没有架构元数据的发布版本

Flutter 的发布索引给大多数版本标了架构（`dart_sdk_arch`），有些老版本没有。2026-12-01 时，它们是稳定版 `1.17.0` 到 `1.17.5`、`1.22.5` 和 `1.22.6`，以及到 `2.10.0-0.3.pre` 为止的预发布版本，一共 127 个。Flutter 为每一个都发布过 x64 构建。在 x64 机器上，插件不带后缀地列出它们并安装这个构建；未发布：对它们也接受 `-x64`：

```bash
vfox install flutter@1.22.6
```

未发布：ARM64 机器把它们列为 `1.22.6-x64`，和其他外来架构的构建放在一起，这样不带后缀的名字永远不会装上别的 CPU 的构建。Linux ARM64 从 `1.27.0-4.0.pre` 起用源码安装它们，名字带 `-arm64` 或不带后缀都可以，见[能原生运行的发布版本](#能原生运行的发布版本)。其他版本写不带后缀的名字会失败，并指出哪个名字能装上 x64 构建：

```text
flutter 1.22.6 has an x64 build only, which needs emulation on arm64: install flutter@1.22.6-x64 for it
```

0.2.6 在所有机器上都不带后缀地列出它们，在 ARM64 上用不带后缀的名字装的也是 x64 压缩包，并且拒绝给它们加 `-x64` 或 `-arm64`。

## macOS

### Apple 芯片

运行 x64 构建需要 Rosetta。

Flutter 从 `2.12.0-4.1.pre`（预发布版本）和 `3.0.0`（稳定版）开始才有 arm64 构建。更老的版本只有 x64 构建，而且不带后缀的名字不会退回到它，所以要明确地要：

```bash
vfox install flutter@2.10.5-x64
```

未发布：`vfox install flutter@2.10.5` 以 `flutter 2.10.5 has an x64 build only, which needs emulation on arm64: install flutter@2.10.5-x64 for it` 失败。0.2.6 报 `no installable runtime provided`。

### Intel

macOS 的发布索引里不管是哪种 Mac 都带 arm64 构建，所以在 Intel 的 Mac 上也会列出它们，`vfox install flutter@3.47.4-arm64` 也能装上一个。它在 Intel 的 Mac 上运行不了。

## Linux ARM64

在 Linux ARM64 上，插件安装的是官方 `flutter/flutter` 仓库的检出，而不是预编译的包。Flutter 工具首次运行时会自己引导出对应的原生 `dart-sdk-linux-arm64`，所以得到的是原生 SDK。

明确写 `-x64` 的请求仍然解析到上游的压缩包，它在 Linux ARM64 上运行不了。

## Windows ARM64

在 Windows ARM64 上，插件同样安装官方 `flutter/flutter` 仓库的检出，而不是预编译的包，原因和 Linux ARM64 一样：上游没有发布 `windows-arm64` 的压缩包。Flutter 工具首次运行时会自己引导出对应的原生 `dart-sdk-windows-arm64`，所以得到的是原生 SDK。

明确写 `-x64` 的请求仍然解析到上游的 x64 压缩包。它不是原生构建，插件的测试也不会运行它。

## 源码安装如何进行

Linux ARM64 和 Windows ARM64 会为能用原生 Dart SDK 运行的版本列出一个 `-arm64` 源码安装，数据取自同一份发布索引，见[能原生运行的发布版本](#能原生运行的发布版本)。用未发布的插件，2026-12-01 时 Linux 上有 339 个（其中 37 个是没有架构元数据的版本），Windows 上有 46 个。安装其中一个的过程是（未发布，0.2.6 不同，见下文）：

1. 插件先向仓库请求它的 ref（`git ls-remote`，最多三次），这样连不上仓库的安装会在 vfox 改动任何东西之前停下，比如 `vfox install --reinstall` 要替换掉的版本。
2. vfox 建好安装目录，插件在里面执行 `git init`，并设置 `core.longpaths=true` 和 `core.autocrlf=false`。
3. 拉取发布索引里写明的该版本的提交：`git fetch --depth 1 https://github.com/flutter/flutter.git <提交>`，最多三次。
4. 在以该版本渠道命名的分支（`stable`、`beta` 或 `dev`）上检出这个提交，打上以版本命名的标签，并检查 `bin/internal/engine.version` 是否存在。任何一步失败，vfox 都会删掉这个目录。

git 会按这个提交号校验收到的代码，所以镜像换不进别的代码。这个提交就是制作该版本官方压缩包所用的提交。有五个版本的同名 Flutter 标签指向别的提交（2026-12-01 时）：`3.9.0-0.1.pre`、`3.13.3` 和 `3.17.0-0.0.pre` 被 Flutter 用更新的提交重新发布过，`3.11.0-0.0.pre` 和 `3.21.0-0.0.pre` 的提交则在标签之上还有 cherry-pick。

得到的是只含一个提交的浅克隆，带着该版本的标签，位于它渠道的分支上。它大约 225 MB，3.47.7 在网速很快时拉取用了 10 秒。`flutter --version` 会显示版本和渠道，比如 `Flutter 3.47.4 • channel stable`（很老的 `1.27.0-4.0.pre` 显示 `channel unknown`）。检出里没有 `origin` 远端，所以它同时显示 `unknown source`，`flutter doctor` 会警告 `Unknown upstream repository`：有了远端，Flutter 检查新版本时会执行 `git fetch --tags`，把完整历史拉进这个浅克隆（2026-12-01 实测超过 400 MB）。

0.2.6 及更早的版本把标签拉到你的主目录或 `$VFOX_HOME` 下的 `.vfox/tmp/<名称>` 里，再让 vfox 把它移到位。`storage.sdkPath` 在另一个文件系统上时移动会失败（[vfox#878](https://github.com/version-fox/vfox/issues/878)），失败的安装会把这个目录留下，也没有任何东西校验提交。它们还既不打标签也不检出分支，所以装出来的版本在 `channel [user-branch]` 上报告 `0.0.0-unknown`，要求 Flutter 版本的应用执行 `flutter pub get` 会失败，见 [troubleshooting.md](troubleshooting.md#flutter---version-显示-000-unknown)。

## 能原生运行的发布版本

`-arm64` 源码安装的意义，就是用上原生的 Dart SDK。Flutter 工具在第一次运行时，只有两个条件同时成立才会取 ARM64 的 Dart SDK：这个版本自己的引导脚本（`bin/internal/update_dart_sdk.sh`，Windows 上是 `update_dart_sdk.ps1`）要去请求它，Flutter 的存储里也要有它（该版本引擎修订号下的 `dart-sdk-<os>-arm64.zip`）。下表是这两个条件都成立的最老版本，2026-10-21 对 300 个有 x64 构建的版本逐个检查的结果：

| 机器 | 从哪个版本开始有原生 Dart SDK | 在它之前 |
| --- | --- | --- |
| Linux ARM64 | Flutter 2.2.0 | 脚本请求的是 x64 的 SDK，即 `1.20.0` 到 `2.0.6`（17 个版本）。存储里从 2.0.0 起就有 ARM64 的 SDK，只是这些脚本不去请求它，而 ARM64 的机器运行不了 x64 的 SDK |
| Windows ARM64 | Flutter 3.44.0-0.1.pre | 脚本从 `3.20.0-1.1.pre` 起会请求 ARM64 的 SDK，存储里没有时会说 `The current channel's Dart SDK does not support Windows Arm64, falling back to Windows x64...`，改用 x64 的 SDK，Windows 靠它的模拟层运行它。存储里有 ARM64 SDK 的更老版本只有七个 beta，其中三个工具会用上（`3.20.0-1.1.pre`、`3.21.0-0.0.pre` 和 `3.30.0-0.1.pre`） |

未发布：没有架构元数据的版本在 2026-12-01 用同样的办法检查过，127 个全部检查了。Linux 上从 `1.27.0-4.0.pre` 起脚本按 CPU 请求 SDK（这个预发布版本比稳定版 2.0 系列还老，而后者请求的是 x64 的 SDK），这 37 个版本的 ARM64 SDK 在存储里都有。Windows 上它们没有一个会请求 ARM64 的 SDK。

插件从这些版本开始提供 `-arm64` 源码安装。比它们更老的版本，Linux ARM64 上的 `vfox install flutter@1.20.0` 和 Windows ARM64 上的 `vfox install flutter@3.43.0-0.3.pre` 会失败并提示改用带 `-x64` 的名字（0.2.6 报 `no installable runtime provided`），它们带 `-arm64` 的名字则报 `no installable runtime provided`。更老版本的 x64 压缩包仍然在列表里：`vfox install flutter@3.43.0-0.3.pre-x64` 装的是其中一个，Windows ARM64 靠模拟运行它；Linux ARM64 上的 `flutter@1.20.0-x64` 适合能运行 x64 程序的环境。这张表是 `lib/source.lua` 里的数据，检查方法见 [development.md](development.md#刷新-dart-sdk-表)。

## 限制

### Linux ARM64 和 Windows ARM64

- **需要 `git`。** 插件对 `https://github.com/flutter/flutter.git` 执行 `git ls-remote` / `init` / `fetch` / `checkout`。传输卡住（一分钟内速度低于 1 KB/s）时会被放弃并重试，最多三次；`GIT_HTTP_LOW_SPEED_LIMIT` / `GIT_HTTP_LOW_SPEED_TIME` 可以改这个阈值。
- **第一次运行 `flutter` 很慢。** 它要下载原生的 Dart SDK 并构建 Flutter 工具，所以需要网络。
- **校验的是提交。** Flutter 工具自己下载 Dart SDK 和其他产物，校验它们是 Flutter 的事。
- **镜像对克隆不起作用。** `FLUTTER_STORAGE_BASE_URL`（见 [mirror.md](mirror.md)）只影响发布索引、x64 压缩包和 Flutter 工具自己的下载；源码安装从 GitHub 克隆。要给 GitHub 的源码安装用镜像，请设置 `VFOX_FLUTTER_GITHUB_MIRROR`（见 [mirror.md](mirror.md)）。
- **老版本不提供。** 它们用不上原生的 Dart SDK，见[能原生运行的发布版本](#能原生运行的发布版本)。
- **你的 git 配置同样生效。** 插件以你的身份运行 `git`，只有换行符例外：它会在检出里设置 `core.autocrlf=false`，这样全局的 `true`（Git for Windows 的安装程序默认建议这样设）就不会让 Flutter 的 shell 脚本带上 CRLF 换行。Flutter 的 `.gitattributes` 只对 `bin/flutter`、`bin/flutter-dev` 和 `bin/dart` 强制使用 LF，所以设成 `true` 时，Linux ARM64 的安装和 Linux 上的 OpenHarmony 构建版本，检出的 `bin/internal/shared.sh` 和 Flutter 其他 `.sh` 文件里都会是 CRLF，第一次运行 `flutter` 就会停在 `bin/internal/shared.sh: line 5: $'\r': command not found`。0.2.5 之前的版本用的是你自己的设置，见 [troubleshooting.md](troubleshooting.md#bininternalsharedsh-line-5-r-command-not-found)。
