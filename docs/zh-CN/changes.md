# 变更记录

[中文](changes.md) | [English](../changes.md)

每个版本改了什么，写成用户能感受到的样子。其余的细节见 GitHub 的发布页面和下面链接的 pull request。最新的发布版是 0.2.9。`main` 领先于它时，多出来的改动列在最前面的“未发布”下，想现在就用上它们，见 [install-from-source.md](install-from-source.md)。

## 未发布

- 在 FVM 项目里，vfox 现在能根据 `.fvmrc` 的 `flutter` 字段选择已安装的 Flutter 版本。启用旧版本文件支持，策略留空或设为 `specified` 即可。见 [versions.md](versions.md)。
- 在使用 musl 且缺少 glibc 加载器的 Linux 系统上，`vfox install` 现在会在下载 SDK 前提示 Flutter 需要 glibc。见 [platforms.md](platforms.md)。
- 在 Windows 上，即使没有设置 `HOME`，`vfox link --detect flutter` 也会在 `USERPROFILE` 下查找 Flutter。检查的目录不存在时，不再打印错误信息。

## 0.2.9 (2026-12-05)

- `vfox link --detect flutter` 能找到 Linux 上 Homebrew 的 `flutter` cask 装的 Flutter，也能找到 `HOMEBREW_PREFIX` 指的前缀里的那一份，macOS 上同样如此（[#64](https://github.com/version-fox/vfox-flutter/pull/64)）。0.2.8 只在 macOS 上查 Homebrew 的 `/opt/homebrew` 和 `/usr/local`。

## 0.2.8 (2026-12-04)

- 读不到 Flutter 的发布索引时，`get version failed:` 会写出请求的地址，地址来自 `FLUTTER_STORAGE_BASE_URL` 时也会说明（[#61](https://github.com/version-fox/vfox-flutter/pull/61)）。对不提供 Flutter 的镜像（比如已经移除的 TUNA 镜像，或 2026-12-03 时的 CERNET 镜像），0.2.7 只显示 `nil (status 404)`。地址里的用户名、密码和查询参数显示为 `***`。见 [troubleshooting.md](troubleshooting.md#get-version-failed-) 和 [mirror.md](mirror.md)。

## 0.2.7 (2026-12-02)

- Windows：目录名里的 `&` 不会再让插件的命令在那里结束，名字的剩余部分也不会再被当成另一条命令执行。以前的版本只给带空格的路径加引号（[#57](https://github.com/version-fox/vfox-flutter/pull/57)）。现在，只要路径里有可能被 cmd.exe 当成名字以外东西的字符，就加引号，所以 `vfox link --detect flutter` 能找到 `C:\R&D` 这类目录下的 SDK。带 `%`、双引号或控制字符的路径不会放上命令行：`--detect` 跳过它，源码安装打印一条[提示](troubleshooting.md#源码安装linux-arm64-和-windows-arm64)后停下。vfox 1.0.12 及更老的版本无法传递加了引号的路径。
- Windows：vfox 的输入不是控制台时（比如 CI），插件在重试之间也会等待了（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。0.2.6 用 `timeout /t` 等待，它在那种情况下立刻退出：gitcode.com 一限流，安装 OpenHarmony 构建版本就失败，发布索引也会被接连请求三次。见 [troubleshooting.md](troubleshooting.md#gitcodecom-被限流)。
- 源码安装（Linux ARM64 和 Windows ARM64）和 OpenHarmony 构建版本能认出自己的版本了（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。0.2.6 不给它们打 git 标签，所以 `flutter --version` 显示 `0.0.0-unknown`，要求 Flutter 版本的应用执行 `flutter pub get` 会失败。源码安装现在还位于它渠道的分支上。已经装好的版本用 `vfox install --reinstall` 重装，见 [troubleshooting.md](troubleshooting.md#flutter---version-显示-000-unknown)。
- `vfox link --detect flutter` 能找到 Flutter 3.38.0 及更新版本的 SDK 了（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。它们没有根目录的 `version` 文件，而 0.2.6 需要它。它还会看 `XDG_DATA_HOME`、`FVM_CACHE_PATH` 和 `FVM_HOME` 把 mise 和 FVM 的目录挪到的位置，并且不再登记 mise 的 `latest` 等链接，它们会挪到更新的版本上。
- vfox 0.5.0 和 0.5.1：在 `vfox search flutter` 或之前某次安装之后，安装恢复正常（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。0.2.6 及更早的版本在那之后最长 12 小时内装出的是报告成功的空目录，`stable` 和 `beta` 则直接失败：这两个 vfox 版本用一份没有下载地址的缓存回答插件自己对发布列表的请求，见 [troubleshooting.md](troubleshooting.md#安装报告成功却没有任何文件)。在 vfox 0.5.0 到 0.6.6 上，一次安装也不再让 `vfox search` 在 12 小时内看不到 OpenHarmony 构建版本。
- 用 vfox 0.4.2 及更新的版本时，`vfox use flutter@3.47` 会选中一个以 `3.47.` 开头的已安装名字（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。0.2.6 把这个功能关掉了，见 [versions.md](versions.md#使用)。
- 一个版本同时在两个渠道里时，`vfox install flutter@stable` 和 `flutter@beta` 取该渠道自己的条目，读取发布索引也像其他安装一样最多尝试三次（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。收到的内容不是索引时会照实说明，而不是以 Lua 错误失败。
- `vfox search flutter` 多列出 13 个 2020 年 4 月的构建版本，比如 `1.18.0-dev.5.0`（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。Flutter 的索引把它们排在第一个带 `v` 前缀的版本之后，0.2.6 读到那里就停了。
- 插件会读完 gitcode.com 上 OpenHarmony 发布版本的所有页（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。它们按从旧到新返回，每页 100 个，0.2.6 只读一页，所以第 100 个之后的版本会缺失（2026-12-01 时有 30 个）。
- 在 `GIT_DIR` 等变量指向某个仓库时（比如 git hook 里），源码安装和 OpenHarmony 构建版本不会动那个仓库；git 默认使用 reftable 格式时，它们的 ref 仍存成文件，让 vfox 能检查改动（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。
- 源码安装和 OpenHarmony 构建版本直接在 vfox 的安装目录里检出（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。`storage.sdkPath` 在另一个文件系统或盘上时（[vfox#878](https://github.com/version-fox/vfox/issues/878)），以及 Windows 上 `HOME` 和 `USERPROFILE` 不在同一个盘时，不再安装失败；失败的安装也不再留下目录。安装前会先连一下仓库，所以没有网络时 `vfox install --reinstall` 会保留已安装的版本。
- 源码安装检出的是 Flutter 发布索引为该版本写明的提交，git 按提交号校验收到的内容，所以镜像换不进别的代码（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。0.2.6 取的是版本标签，什么都不校验。`3.9.0-0.1.pre`、`3.11.0-0.0.pre`、`3.13.3`、`3.17.0-0.0.pre` 和 `3.21.0-0.0.pre` 的标签指向别的提交，装到的是官方压缩包用的那个。
- ARM64：不带后缀的名字不再安装 x64 构建（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。Flutter 索引没有标架构的版本（到 `2.10.0-0.3.pre` 为止）在那里列为 `-x64`，其中从 `1.27.0-4.0.pre` 起的版本 Linux ARM64 用源码安装。只有 x64 构建的版本写不带后缀的名字会失败，并告诉你哪个名字能安装它。x64 机器对这些版本也接受 `-x64`。
- `vfox doctor` 也能检查 `.git` 是文件的登记 SDK（比如 git worktree）（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。在老于 1.1.0 的 vfox 上，用名字的开头部分时 `vfox use` 也会对改动过的 SDK 发出警告，1.0.0 到 1.0.3 也一样。
- `VFOX_FLUTTER_GITHUB_MIRROR` 里的用户名、密码和查询参数不再出现在插件的输出里（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。
- `VFOX_FLUTTER_OHOS_REPOSITORY` 可以从另一个仓库拉取 OpenHarmony 构建版本，比如你自己维护的镜像（[#58](https://github.com/version-fox/vfox-flutter/pull/58)）。发布版本列表和每个版本的提交号仍然来自 gitcode.com，git 按这个提交号校验代码。见 [mirror.md](mirror.md#openharmony-仓库)。

## 0.2.6 (2026-11-10)

- 漂移检查走 vfox 的 `Fingerprint` 钩子（[#55](https://github.com/version-fox/vfox-flutter/pull/55)）（需要 vfox 1.1.0 或更新的版本）：插件只从文件读取 SDK 检出的 git HEAD 并报告，vfox 把它记在版本的收据里，`vfox use` 之后和 `vfox doctor` 里报告 `sdk.drift`，用 `vfox install --reinstall` 恢复。其他管理器（Homebrew、mise、asdf、FVM、手动安装）装出来、登记给 vfox 的 SDK，只要还带着 `.git`，同样按 info 级别的提示覆盖（vfox 不拥有它）。新版 vfox 上插件不再写 `.vfox-manifest`，也不再打印自己的警告，以免同一处漂移报两次；老于 1.1.0 的 vfox 保留旧的警告。见 [flutter-upgrade.md](flutter-upgrade.md)。
- `vfox link --detect flutter` 会找出机器上已有的 Flutter SDK（Homebrew、mise、asdf、FVM 和手动安装在惯常位置的），找到就登记（[#55](https://github.com/version-fox/vfox-flutter/pull/55)）（需要 vfox 1.1.0 或更新的版本）。不在这些地方的，用 `vfox link flutter@<名字> <路径>`。

## 0.2.5 (2026-10-21)

- 安装官方版本不再访问 gitcode.com（[#50](https://github.com/version-fox/vfox-flutter/pull/50)）。0.2.4 每次安装都要问它，而 gitcode.com 对它的 API 限流（HTTP 429）时，一次安装或一次 `vfox search` 最多会等 6.5 分钟，什么也不打印：2026-10-21 测得 212 秒和 392 秒。`vfox search` 和 `vfox install` 的 `latest` 仍然会列出 OpenHarmony 的发布版本，但它们只尝试两次，遇到 HTTP 429 就放弃，拿不到列表时在 stderr 上打印一条警告。安装 OpenHarmony 构建版本还是和以前一样会等。见 [troubleshooting.md](troubleshooting.md#gitcodecom-被限流)。
- `3.13.3`、`3.9.0-0.1.pre` 和 `3.17.0-0.0.pre` 可以安装了（[#50](https://github.com/version-fox/vfox-flutter/pull/50)）。Flutter 重新上传了它们的文件，却把旧的校验和留在索引里，挨着新的，0.2.4 可能取到旧的，以 `checksum error` 结束。现在列表会保留一个压缩包最新的条目，它才有文件的校验和。见 [troubleshooting.md](troubleshooting.md#checksum-error)。
- 标签是 `+ohos-` 的 OpenHarmony 构建版本会被列出，也可以安装（[#50](https://github.com/version-fox/vfox-flutter/pull/50)）：`3.41.9+ohos-1.0.2`、`3.35.7+ohos-1.0.5`、`3.27.4+ohos-1.0.9` 和 `3.22.3+ohos-1.1.6`。见 [ohos.md](ohos.md#名称与发布版本)。
- 源码安装的检出会设置 `core.autocrlf=false`（[#50](https://github.com/version-fox/vfox-flutter/pull/50)）。全局 `core.autocrlf=true` 时，0.2.4 在 Linux 上（Linux ARM64 和 OpenHarmony 构建版本）会让 Flutter 的 shell 脚本带上 CRLF 换行，`flutter` 就会停在 `bin/internal/shared.sh: line 5: $'\r': command not found`。见 [arm64.md](arm64.md#限制)。
- Linux ARM64 和 Windows ARM64 只从第一个能用原生 Dart SDK 运行的版本起提供 `-arm64` 源码安装，分别是 Flutter 2.2.0 和 3.44.0-0.1.pre（[#50](https://github.com/version-fox/vfox-flutter/pull/50)）。0.2.4 也提供更老的版本，用的是 x64 的 Dart SDK：ARM64 的 Linux 机器运行不了它，Windows 靠模拟层运行它，名字却写着 arm64。这些版本的 `-x64` 压缩包仍然在列表里。见 [arm64.md](arm64.md#能原生运行的发布版本)。
- `vfox search` 把稳定版列在预发布版本之前（[#50](https://github.com/version-fox/vfox-flutter/pull/50)），所以 `vfox install flutter@latest` 装的是最新的稳定版（2026-10-21 是 `3.47.7-x64`），而不是最新的 beta（`3.50.0-0.1.pre-x64`）。见 [versions.md](versions.md#搜索)。
- 遇到插件不支持的 CPU 时，提示有了空格：`flutter does not support the arm architecture`（[#50](https://github.com/version-fox/vfox-flutter/pull/50)）。

## 0.2.4 (2026-10-17)

- `dev` 渠道没有了。Flutter 已经废弃它（最后一个版本是 2022 年 4 月的 `2.13.0-0.1.pre`），`vfox install flutter@dev` 不再能解析。`stable` 和 `beta` 的说明写在 [channels.md](channels.md) 里（[#47](https://github.com/version-fox/vfox-flutter/pull/47)）。
- 主目录带空格的 Windows 账户，比如 `C:\Users\John Doe`，在 vfox 1.0.13 或更新的版本上可以用了（[#48](https://github.com/version-fox/vfox-flutter/pull/48)）。
- 卡住的 `git fetch`（一分钟内速度低于 1 KB/s）会被放弃并重试，最多三次。它适用于 Linux ARM64 和 Windows ARM64 的源码安装，以及 OpenHarmony 构建版本（[#49](https://github.com/version-fox/vfox-flutter/pull/49)）。

## 0.2.3 (2026-10-10)

- Linux ARM64（[#23](https://github.com/version-fox/vfox-flutter/pull/23)）和 Windows ARM64（[#24](https://github.com/version-fox/vfox-flutter/pull/24)）安装官方 `flutter/flutter` 的 git 标签，因为 Google 没有为它们发布压缩包。见 [arm64.md](arm64.md)。
- 从 gitcode.com 安装 OpenHarmony 构建版本，比如 `3.41.10-ohos-1.0.0`（[#16](https://github.com/version-fox/vfox-flutter/pull/16)）。修复了在 Windows 上安装它们的问题（[#17](https://github.com/version-fox/vfox-flutter/pull/17)、[#18](https://github.com/version-fox/vfox-flutter/pull/18)），gitcode.com 回答 HTTP 429 时，会先等一会儿再试下一次（[#31](https://github.com/version-fox/vfox-flutter/pull/31)）。见 [ohos.md](ohos.md)。
- 当 `flutter upgrade` 或类似的命令把 vfox 管理的 SDK 移到了别的提交，`vfox use` 会发出警告，并给出恢复它的命令（[#27](https://github.com/version-fox/vfox-flutter/pull/27)）。见 [flutter-upgrade.md](flutter-upgrade.md)。
- 从压缩包安装之后第一次运行 `flutter`，不再重新构建 Flutter 工具（[#39](https://github.com/version-fox/vfox-flutter/pull/39)、[#37](https://github.com/version-fox/vfox-flutter/issues/37)）。
- `VFOX_FLUTTER_GITHUB_MIRROR` 为源码安装的 GitHub 克隆指定镜像（[#34](https://github.com/version-fox/vfox-flutter/pull/34)，它取代了 [#29](https://github.com/version-fox/vfox-flutter/pull/29) 的自动回退）。失败的拉取最多重试三次。见 [mirror.md](mirror.md)。
- 发布索引最多请求三次，每次间隔五秒，错误信息里会写出 HTTP 状态（[#24](https://github.com/version-fox/vfox-flutter/pull/24)）。
- `vfox add flutter` 会打印一个指向 README 的链接（[#30](https://github.com/version-fox/vfox-flutter/pull/30)）。

## 0.2.2 (2026-09-12)

- 列出每个架构的变体，比如 `3.47.4-x64` 和 `3.47.4-arm64`，这样你可以安装其中任何一个，并来回切换。不带后缀的名字仍然是本机架构，安装后的名字也不变（[#6](https://github.com/version-fox/vfox-flutter/pull/6)）。见 [arm64.md](arm64.md)。

## 0.2.1 (2026-09-12)

- `FLUTTER_STORAGE_BASE_URL` 为发布索引和压缩包指定镜像（[#8](https://github.com/version-fox/vfox-flutter/pull/8)），镜像列表也更新到了最新（[#10](https://github.com/version-fox/vfox-flutter/pull/10)）。见 [mirror.md](mirror.md)。

## 0.2.0 (2024-07-01)

- macOS 得到对应自己架构的构建，Apple 芯片或 Intel，列表也改为新版本在前（[#3](https://github.com/version-fox/vfox-flutter/pull/3)）。

## 0.1.x (2024-04-01)

- 0.1.0 是第一个发布版。它列出 Flutter 索引里适用于当前操作系统的版本，安装压缩包并验证它的 SHA-256 校验和，认得 `stable`、`beta` 和 `dev` 渠道。
- 0.1.1 只改了版本号。
