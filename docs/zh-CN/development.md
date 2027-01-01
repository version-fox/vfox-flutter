# 开发

[中文](development.md) | [English](../development.md)

## 目录布局

```
metadata.lua              插件名、版本、最老的 vfox，以及 `vfox add` 打印的提示
hooks/available.lua       vfox search：所有名字的列表
hooks/pre_install.lua     vfox install：把名字解析成一个包；还有 PostInstall
hooks/pre_use.lua         vfox use：vfox 老于 1.1.0 时的漂移检查
hooks/fingerprint.lua     vfox 1.1.0 及更新的版本上，`vfox use` / `doctor` 用的 git HEAD 事实
hooks/detect.lua          vfox 1.1.0 及更新的版本上，`vfox link --detect` 找机器上已有的 SDK
hooks/parse_legacy_file.lua  选择 .fvmrc 指定的已安装 Flutter 版本
hooks/env_keys.lua        PATH
lib/util.lua              镜像、平台、版本名及其顺序，还有 vfox 版本的判断
lib/git.lua               git 命令和 GitHub 镜像
lib/gitinstall.lua        源码安装和 OpenHarmony 构建版本：PreInstall 里计划，PostInstall 里完成
lib/source.lua            Linux ARM64 和 Windows ARM64 的源码安装
lib/ohos.lua              OpenHarmony 发布版本
lib/manifest.lua          Fingerprint 的 HEAD 读取、旧的 `.vfox-manifest`，以及 pubspec.lock 的修正
lib/detect_sdk.lua        给 Detect 用的知名安装位置和 SDK 判定
lib/shell.lua             把路径写成命令行上的一个词，以及列目录
tests/hooks_test.lua      离线的 hook 测试
tests/e2e/                容器测试，见 e2e.md
Injection.lua             vfox 注入内容的类型提示，从不加载
.luarc.json, stylua.toml  Lua 语言服务器和格式化工具的设置（Lua 5.1，120 列，4 个空格）
.devcontainer/            Linux 开发容器，见 e2e.md
.github/workflows/        lint、许可证头、hook 测试、e2e 和发布工作流
```

vfox 加载 `metadata.lua`，在命令需要时调用 hook，并把 `PLUGIN` 和 `RUNTIME`（`osType`、`archType`、`version`）放进作用域。`osType` 和 `archType` 是 vfox 二进制的 Go `GOOS` 和 `GOARCH`。这些 hook 运行在 gopher-lua 里，这是一个用 Go 写的 Lua 5.1 解释器，带有 vfox 的 `http` 和 `json` 模块。`lib` 里的文件用 `require` 加载，`lib/util.lua` 定义的是全局变量。

## 一条命令会运行什么

| 你执行 | 用到的 hook |
| --- | --- |
| `vfox search flutter` | `Available` |
| `vfox install flutter@3.47.4` | `PreInstall` 返回包，它在 `PLUGIN:releases` 里找这个包，也就是 `Available` 返回的那份列表。vfox 下载、验证并解压，然后调用 `PostInstall`，源码安装和 OpenHarmony 构建版本在这一步检出。vfox 1.1.0 及更新的版本随后把 `Fingerprint` 事实记进收据 |
| `vfox use flutter@3.47.4` | `PreUse` 什么也不返回，于是 vfox 0.4.2 及更新的版本自己找已安装的名字，给开头部分也行。vfox 老于 1.1.0 时它会先检查 SDK。vfox 1.1.0 及更新的版本则比对 `Fingerprint` 事实并报告 `sdk.drift`。`EnvKeys` 提供 `PATH` |
| `vfox uninstall flutter@3.47.4` | 没有，名字必须准确 |

## 容易踩坑的约定

- `Available` 为每个名字返回一个表，里面有 `version`、`url`、`sha256`、`key`、`note` 和 `addition`。`key` 是这个版本的 git 提交，渠道就是靠它找到自己的版本：索引里的 `current_release.stable` 是一个提交，`PreInstall` 取 `key` 等于这个提交的条目。`note` 是渠道，显示在圆括号里。`addition` 是 Dart 版本，显示在方括号里。`source = true` 是插件自己给 `-arm64` 源码安装做的标记。
- `PreInstall` 返回 `version`、`url` 和 `sha256`。`version` 会成为安装的名字。除非请求带了架构后缀，名字里就不带后缀（`3.47.4` 还是 `3.47.4`，`3.47.4-x64` 还是 `3.47.4-x64`），渠道则换成它代表的版本。
- 源码安装和 OpenHarmony 构建版本不返回 `url`：vfox 建一个空的安装目录，`PostInstall` 在里面检出（`lib/gitinstall.lua`）。如果在别处检出，就得把它作为本地 `url` 返回，vfox 用改名的方式移动它，而改名不能跨文件系统（[vfox#878](https://github.com/version-fox/vfox/issues/878)）。插件能加载的每个 vfox 版本都会删掉失败或被中断的安装的目录。vfox 1.1.0 会在 `PostInstall` 之前删掉它要重装的版本，所以 `PreInstall` 先向仓库请求它的 ref，连不上的安装就停在那里。vfox 在同一个 Lua 状态里运行这两个 hook：`PreInstall` 计划检出，`PostInstall` 取走一次计划，没有计划时期望看到压缩包解出的文件。
- `PreInstall` 调用的是 `self:releases({ officialOnly = true })` 而不是 `Available`，所以用不到 vfox 对列表的 12 小时缓存：每次安装都要读索引。vfox 0.5.0 到 0.6.6 把 `PLUGIN.Available` 换成一个带缓存的函数，插件自己调用时也一样。0.5.0 和 0.5.1 只返回 `version`、`note` 和 `addition`，安装因此拿不到下载地址；之后的版本把安装时请求的那份列表当作 `vfox search` 的列表缓存下来。`officialOnly` 会略去 OpenHarmony 发布版本：官方版本的安装用不着它们，而且它们来自的 API 被 gitcode.com 限流。vfox 用它自己的上下文调用 `Available`（`vfox search`，以及 `vfox install` 的 `latest`），那样的列表里有它们。
- `PreInstall` 对解析不了的名字返回 `nil`，vfox 会把它报告成 `no installable runtime provided`。失败时，以及在 ARM64 上不带后缀的名字只有 x64 构建、需要指出 `-x64` 名字时，它会抛出错误：`error()` 的内容会出现在 `plugin [PreInstall] method error:` 那一行里。
- 索引里有些版本不止列了一次。`hooks/available.lua` 里的 `newestPublications` 对一个版本的每个压缩包只保留最新（`release_date`）的那条，因为重新上传过的文件，只有最新那条的校验和才是对的（见 [troubleshooting.md](troubleshooting.md#checksum-error)）。不同的版本绝不会合并，在两个渠道里的版本各有一个压缩包，两条都保留。`table.sort` 不是稳定排序，所以比较函数必须能区分任意两个条目，否则相等的条目出来的顺序取决于整个输入，而 `PreInstall` 取第一个匹配的。为此比较函数最后还比较版本和渠道。
- `PostInstall` 读取 `ctx.sdkInfo[PLUGIN.name]`，在它的 `path` 里完成计划好的检出。`pubspec.lock` 的修正放在 `pcall` 里，所以那里的失败永远不会让安装失败。旧的 `.vfox-manifest` 只在运行的 vfox 老于 1.1.0 时才写（`lib/util.lua` 里的 `supportsFingerprint`）：新版 vfox 把 `Fingerprint` 事实记在版本的收据里。
- `Fingerprint` 把 SDK 检出所在的提交作为 `facts.head` 报告，只从文件读 `.git/HEAD`（以及它指向的 ref 或 `packed-refs`）：不跑进程，不访问网络，远快于 hook 要求的 50 毫秒。没有可检查的东西（没有 `.git`）时返回 nil，vfox 就保持安静。压缩包安装、源码安装和 OpenHarmony 构建版本都会报告，还带着 `.git` 的登记副本（Homebrew、mise、asdf、FVM、手动安装）也一样。`PreUse` 在 vfox 1.1.0 及更新的版本上跳过自己的漂移检查（`supportsFingerprint(ctx.runtimeVersion)`），以免同一处漂移报两次；更老的 vfox 保留插件自己的 `.vfox-manifest` 警告。`PreUse` 运行时 vfox 还没有补全 `3.47` 这样的前缀，所以插件按 vfox 的办法挑出已安装的名字来检查。vfox 1.0.0 到 1.0.3 只把一个已安装版本以插件名交给 `PreUse`，插件列出它旁边的版本目录。`PreUse` 什么也不返回时，vfox 0.4.2 及更新的版本会补全名字；对更老的版本，`PreUse` 原样返回名字，因为 0.4.0 这时连完整的名字都会失败，0.4.1 会把 `3.4` 补成 `3.47.4`。
- `Detect` 给 `vfox link --detect` 扫描那些人都知道的安装位置：Homebrew 的 Caskroom（macOS 与 Linux 上各自适用的前缀 `/opt/homebrew`、`/usr/local`、`/home/linuxbrew/.linuxbrew` 和 `~/.linuxbrew`，以及 `$HOMEBREW_PREFIX`）、mise（`$MISE_DATA_DIR`，没有它时用 `$XDG_DATA_HOME/mise`，以及 `~/.local/share/mise`）和 asdf（`$ASDF_DATA_DIR` 和 `~/.asdf`）的安装目录、FVM 的 versions（`$FVM_CACHE_PATH`、`$FVM_HOME` 和 `~/fvm`），以及几个手动安装的目录（Windows 上还有 `C:\src\flutter`）。mise 的目录只取真正的目录：`latest` 和 `3.47` 这样的前缀是 mise 会挪到更新版本上的链接。`bin` 里有 `flutter`（或 `flutter.bat`）、记录的版本是 vfox 能拿来登记的名字，才算一个 SDK：先读 Flutter 工具写的 `bin/cache/flutter.version.json` 里的 `frameworkVersion`，否则读根目录的 `version` 文件，较新的版本没有它（3.47.4 的压缩包里就没有）。`0.0.0-unknown` 不算版本。备注里写它是在哪里找到的。`lib` 里的模块不能和 hook 同名：vfox 先搜 `hooks/` 再搜 `lib/`，所以 `require("detect")` 会载入 `hooks/detect.lua` 自己，造成循环，这就是模块放在 `lib/detect_sdk.lua` 的原因。
- vfox 用 Go 的 `archive/tar` 解压 `.tar.xz`，它给文件打上的是解压时的时间，而不是压缩包里存的时间。官方的 `tar -xf` 流程会保留那些时间，于是 `packages/flutter_tools/pubspec.lock` 比 `pubspec.yaml` 新。vfox 安装之后，两者共用解压的时间，谁最后写入谁就显得更新，所以 `bin/internal/shared.sh` 可能发现 `pubspec.yaml` 比 `pubspec.lock` 新，在第一次运行时重新构建工具（`Building flutter tool...`）。`manifest.touchPubspecLock` 在所有平台上重写 `pubspec.lock`，把顺序恢复过来（[#37](https://github.com/version-fox/vfox-flutter/issues/37)）。源码安装按设计就要在第一次运行时构建工具。
- Windows 上的命令行，在 vfox 1.0.13 及更新的版本里原样交给 `cmd.exe`（[vfox#712](https://github.com/version-fox/vfox/pull/712)），更老的版本会再加一层引号，于是加了引号的路径到 `git` 手里会带着引号。命令行上的每个路径都经过 `lib/shell.lua` 里的 `quote`。只由字母、数字、非 ASCII 字符和 `\ : . _ ~ + ' -` 组成的路径保持原样，两种版本上都能用。其他路径加双引号，让空格不会把它拆开，目录名里的 `&` 也不会结束命令；在更老的版本上这样的路径会失败，带空格的路径一直如此。cmd 在双引号里也会展开 `%NAME%`，所以带 `%`、双引号或控制字符的路径，`quote` 返回 `nil`，对应的命令不执行：`Detect` 和旧的漂移检查跳过这个目录，源码安装打印一条提示后停下。
- `os.execute` 报告成功的方式，视所用的 Lua 而定，可能是 `0`，也可能是 `true`，`lib/git.lua` 里的 `exec` 两者都接受。插件在 `Fingerprint` 之外读取 `git` 的输出靠的是 `io.popen`（旧的漂移检查，以及它用来对照的 `.vfox-manifest`），`shell.list` 为 `Detect` 和 `PreUse` 列目录也靠它；没有输出或失败的命令读出来是 `nil`，所以 `lib/manifest.lua` 里缺少 `git` 时不会有任何察觉。`Fingerprint` 本身从不用 `io.popen` 或 `os.execute`。
- git hook 之类会用 `GIT_DIR` 等变量把某个仓库指给它运行的命令，这些变量的优先级高于 `-C`。设置了它们时，`git.command` 会在自己的命令行上去掉。`git init` 还要求把 ref 存成文件（`init.defaultRefFormat=files`），因为 `Fingerprint` 不靠 git 读它们，而 git 3.0 默认用 reftable。
- `git` 用的是你的配置，只有 `git.init` 写进检出里的两项设置例外：`core.longpaths=true`，以及 `core.autocrlf=false`，因为全局的 `true` 会让 Flutter 的 shell 脚本带上 CRLF（见 [arm64.md](arm64.md#限制)）。在 Windows 上 `false` 写出的 CRLF 文件和 `true` 一样，因为那里的 `core.eol` 是 native。这是 git 本身的工作方式，我们在 Linux 上用 `core.eol=crlf` 和 Flutter 的 `.gitattributes`（第一条是 `* text=auto`）检查过：两种设置写出的文件同样是 CRLF，`bin/flutter` 则保持 LF。Windows ARM64 的容器测试装的就是这样的检出。`git ls-remote` 和 `git fetch` 会加上 `http.lowSpeedLimit=1000` 和 `http.lowSpeedTime=60`，`GIT_HTTP_LOW_SPEED_LIMIT` 和 `GIT_HTTP_LOW_SPEED_TIME` 可以覆盖它们。
- 这个分支的发布版本从 gitcode.com 的接口按从旧到新返回，每页 100 个，`lib/ohos.lua` 读完所有页。不是 JSON 数组的回答算作请求失败，缺少 `releases` 和 `current_release` 的索引也一样（`lib/util.lua` 里的 `getReleaseIndex`）。
- `getReleaseIndex` 的错误信息写出它请求的地址（经过 `shell.redact`），地址来自 `FLUTTER_STORAGE_BASE_URL` 时也会说明：镜像可能不再提供 Flutter，而光有状态码看不出是谁回的。状态码不是 200 时，vfox 的 `http.get` 不返回 `err`。
- `lib/ohos.lua` 等 gitcode.com 有两种方式。安装构建版本需要发布版本列表，所以尝试五次：间隔 10 秒，遇到 HTTP 429 之后是 30、60、120 和 180 秒。列出它们只是给 `vfox search` 帮个忙，所以 `ohos.list()` 只尝试两次，间隔 2 秒，遇到 HTTP 429 就停，并返回 `nil` 和原因。然后 `Available` 往 stderr 写一行警告，再列出官方版本。
- `VFOX_FLUTTER_OHOS_REPOSITORY` 替换的是 `lib/ohos.lua` 拉取代码的仓库，不是发布版本接口。提交号仍然来自 gitcode.com，而且必须是哈希值：git 会按它校验拉到的内容，所以另一个仓库换不进别的代码，换成分支名就能换。没有哈希值的发布版本只按标签从 gitcode.com 拉取。相对路径会被拒绝，因为 `git` 在检出目录里运行。普通 URL 原样放上命令行，这样在 Windows 上的 vfox 1.0.12 里也能用；其他的值经过 `shell.quote`。输出里的地址去掉了用户名、密码和查询参数（`shell.redact`），GitHub 镜像的地址也一样。
- Flutter 从 `HEAD` 上的 git 标签读版本号，从分支读渠道。所以两种检出都给拉到的提交打上以版本命名的标签，源码安装还在以渠道命名的分支上检出。源码安装拉取的是发布索引写明的提交（`Available` 里的 `key`），而不是标签：它是官方压缩包所用的提交，git 按它校验收到的内容，而少数版本的标签指向别的提交，见 [arm64.md](arm64.md#源码安装如何进行)。两者都不加 `origin` 远端：有了远端，Flutter 检查新版本时会执行 `git fetch --tags`，把完整历史拉进浅克隆（2026-12-01 实测超过 400 MB）。
- 标签名里含有 `-ohos-` 或 `+ohos-`，就是一个 OpenHarmony 发布版本（`ohos.isOhosVersion`）。
- `source.list` 只对不早于 `OLDEST_NATIVE` 的版本提供 `-arm64` 源码安装，那是 Flutter 工具在这台机器上第一个用原生 Dart SDK 运行的版本；没有 `dart_sdk_arch` 的版本则从 `OLDEST_NATIVE_UNNAMED` 起提供，见[刷新 Dart SDK 表](#刷新-dart-sdk-表)。在 ARM64 上，`Available` 把没有 `dart_sdk_arch` 的版本列为 `-x64`。
- `EnvKeys` 只设置 `PATH`，不设置 `FLUTTER_ROOT`。
- Lua 没有 sleep，所以 `lib/util.lua` 里的 `sleep` 是 `os.execute("sleep N")`，Windows 上是 `ping -n N+1 127.0.0.1`，它每秒发一个包。那里不能用 `timeout /t`：输入不是控制台时（比如 CI），它会立刻退出。`lib/util.lua` 和 `lib/ohos.lua` 里的重试靠 `sleep` 来等待。

## 名称与排序

`lib/util.lua` 里的 `splitVersionAndArch` 把 `3.47.4-x64` 拆成 `3.47.4` 和 `x64`，只有 `x64` 和 `arm64` 算后缀：`3.50.0-0.1.pre` 就没有后缀。`compare_versions` 忽略后缀，逐个比较版本里的数字。数字少的版本，排在在相同数字后面还有数字的版本之前，所以 `3.47.0` 在 `3.47.0-0.4.pre` 之前。

`Available` 按下面的规则依次排序：

1. OpenHarmony 的名字排在所有其他名字之后（`ohos.isOhosVersion`）。
2. 本机架构，以及没有后缀的名字，排在另一个架构之前。
3. stable 渠道的条目（`note == "stable"`）排在其他条目之前，这样第一行 `@latest` 就是最新的稳定版，而不是数字更大的 beta。
4. `compare_versions`，新的在前。
5. 本机架构排在另一个之前，然后是普通的字符串顺序。
6. 渠道（`beta` 在 `dev` 之前），用于同一个名字在两个渠道里的情况。

规则 2 和 3 让 `@latest` 保持在本机架构和稳定版上。单元测试检查了这两点。

## 解析一个名称

`PreInstall` 把请求拆成名字和架构（`requestedArch`），然后：

1. OpenHarmony 的名字交给 `ohos.checkout`，它不接受后缀。
2. `beta` 和 `stable` 从索引读出 `current_release`，把它的提交作为 `channelKey`。索引里没有写明的渠道，查找以 `nil` 结束。`dev` 不再是渠道，所以它被当作版本名查找，哪里也找不到。
3. 它遍历这些发布版本（请求渠道时先看该渠道的条目，因为一个版本可能同时在两个渠道里），取第一个提交等于 `channelKey`、或者名字等于请求，并且架构是所请求的（或者本机的）那个条目。不带后缀的名字只有 x64 机器会列出，算作 x64。不带后缀的请求只匹配到 x64 构建时，它抛出错误，指出带 `-x64` 的名字。
4. 源码条目交给 `source.checkout`（它计划检出），其他的返回 `url` 和 `sha256`。

## 测试

hook 测试在 `gopher-lua` 下离线运行，它是 vfox 内嵌的 Lua 解释器：

```bash
go run github.com/yuin/gopher-lua/cmd/glua@v1.1.1 tests/hooks_test.lua
```

在仓库根目录运行。测试替换了 `http`、`json` 和 `os.getenv`，并在一张表里放了一份小索引：共用一个提交的两种架构、一个 beta、一个 dev 版本，以及一个没有架构元数据的版本。它检查：

- 每个变体都被列出，本机架构在前；
- 明确的后缀选中匹配的压缩包，不带后缀的名字保持本机架构；
- 另一个架构的版本更新时，`@latest` 也保持在本机架构上；
- 两个架构共用一个提交时，渠道依然选本机架构，`dev` 解析不到任何东西；
- 预发布版本的名字保持原样，后缀不改变顺序；
- 镜像同时提供索引和每个压缩包；
- 没有架构元数据的版本是 x64 构建，ARM64 机器只把它列为、装成 `-x64`；
- 缺少的架构绝不会退回到不兼容的压缩包；
- 拉取在传输卡住时放弃并重试；
- 安装官方版本永远不会访问 gitcode.com，而列出版本会访问一次；
- gitcode.com 限流时，列出版本不用等，只给一条警告，失败的请求会再试一次；
- 安装 OpenHarmony 构建版本时，会等过被限流的 gitcode.com（30、60、120 和 180 秒）；
- 在 Windows 上，等待靠 `ping`，它不需要控制台；
- 带 `+ohos-` 的 OpenHarmony 标签会被列出、排序并且可以安装，还会拒绝架构后缀；
- `VFOX_FLUTTER_OHOS_REPOSITORY` 改变 OpenHarmony 构建版本的拉取来源，且只接受提交哈希；
- 用真正的 `git`（没有就跳过）：OpenHarmony 构建版本是本地仓库里指定的提交，带着发布版本名的标签，从没有这个提交的仓库什么也拿不到；源码安装是索引写明的提交，打了标签，位于它渠道的分支上，没有远端，仓库没有响应时停在 `PreInstall`；
- `PostInstall` 完成 `PreInstall` 计划好的检出且只做一次，没有计划时期望看到文件；
- `PreInstall` 不从 `Available` 取列表，vfox 0.5 和 0.6 可能用缓存回答它；
- `Detect` 读取 Flutter 工具记录的版本，较老的 SDK 读 `version` 文件；
- `Detect` 在 Linux 上也能找到 Homebrew cask 装的 Flutter，包括 `HOMEBREW_PREFIX` 下的；
- 稳定版排在预发布版本之前，所以第一行是最新的稳定版；
- 重新发布过的压缩包保留它最新的条目，不同的版本或渠道绝不会合并；
- ARM64 的源码安装从第一个能用原生 Dart SDK 运行的版本开始，没有架构元数据的版本也一样；
- 检出不会采用你 git 配置里的 `core.autocrlf`（这一项运行真正的 `git`，没有它就跳过）；
- 不支持的 CPU 会在提示里点出名字；
- 在 Windows 上，`Detect`、源码安装和旧的漂移检查的命令行会给不普通的路径加引号，带 `%`、双引号或控制字符的路径不执行命令；
- `Fingerprint` 从文件读提交号，也能顺着 worktree 的 `.git` 文件或在下一层目录里读到；`PreUse` 把名字留给 vfox 0.4.2 及更新的版本、原样还给更老的版本，只在 vfox 1.1.0 之前检查漂移，前缀选中的版本也一样；
- `Detect` 认识各个管理器的目录结构和变量，跳过 mise 的链接，在 Windows 上按那里的方式列目录；
- 不是发布索引或发布版本列表的回答会按实报告，OpenHarmony 发布版本的每一页都会读到；
- 服务器拒绝给出发布索引时，提示会写出地址，设置了镜像时还会写出 `FLUTTER_STORAGE_BASE_URL`，但不带镜像的用户名和密码；
- 同一个版本在另一个渠道里也有时，渠道取它自己的条目；排在第一个 `v` 版本之后的版本仍然列出；
- `git` 拿到的远端和 ref 各是一个词，环境变量指向某个仓库时它仍然操作自己的检出；
- 镜像地址里的密码不会打印出来。

漂移由容器测试从头到尾覆盖，见 [e2e.md](e2e.md)。lint、许可证头和容器测试见 [e2e.md](e2e.md#本地检查)。

要单独调用一个 hook，vfox 1.0.13 及更新的版本有 `vfox plugin run`。它不会注册插件，`--os` 和 `--arch` 可以替另一个平台作答：

```bash
vfox plugin run . Available --os windows --arch arm64 --json
vfox plugin run . PreInstall --input '{"version":"stable"}' --os darwin --arch arm64 --json
```

两条命令都会访问真实的索引和 gitcode.com。源码安装（`--os linux --arch arm64`）会在 `PreInstall` 里运行真实的 `git ls-remote`，不管你自己在什么操作系统上，检出则由 `PostInstall` 完成。`vfox --debug <命令>` 会显示 vfox 对一个 hook 做了什么，这是发现被它吞掉的错误的办法。

### 不下载几个 GB 就试验改动

一个压缩包有 1.5 到 2.3 GB，所以试验解析方面的改动，用一个假镜像更省事：它是真实索引的副本，里面所有的压缩包都换成同一个很小的 SDK。这个 SDK 里有一个 `flutter/bin/flutter` 脚本和一个真正的 git 仓库，所以收据和漂移检查都是真的在运行。请在 Linux 上、仓库根目录里运行。它会把 `HOME` 和 `VFOX_HOME` 设成一个临时目录（vfox 需要这两个都设），所以你真正的 vfox 不会受影响。

```bash
work=$(mktemp -d)
python3 - "$work" <<'EOF'
import hashlib, io, json, os, subprocess, sys, tarfile, urllib.request

work = sys.argv[1]
base = "https://storage.googleapis.com/flutter_infra_release/releases/"
index = json.load(urllib.request.urlopen(base + "releases_linux.json"))

sdk = os.path.join(work, "sdk", "flutter")
os.makedirs(os.path.join(sdk, "bin"))
with open(os.path.join(sdk, "bin", "flutter"), "w") as f:
    f.write('#!/bin/sh\necho "fake flutter in $(cd "$(dirname "$0")/.." && pwd)"\n')
os.chmod(os.path.join(sdk, "bin", "flutter"), 0o755)
git = ["git", "-C", sdk, "-c", "user.name=x", "-c", "user.email=x@x", "-c", "core.autocrlf=false"]
subprocess.run(["git", "init", "-q", sdk], check=True)
subprocess.run(git + ["add", "."], check=True)
subprocess.run(git + ["commit", "-q", "-m", "fake"], check=True)

path = os.path.join(work, "flutter.tar.xz")
with tarfile.open(path, "w:xz") as tar:
    tar.add(sdk, arcname="flutter")
sha = hashlib.sha256(open(path, "rb").read()).hexdigest()

root = os.path.join(work, "mirror", "flutter_infra_release", "releases")
os.makedirs(os.path.join(root, "fake"))
os.rename(path, os.path.join(root, "fake", "flutter.tar.xz"))
for release in index["releases"]:
    release["archive"], release["sha256"] = "fake/flutter.tar.xz", sha
with open(os.path.join(root, "releases_linux.json"), "w") as f:
    json.dump(index, f)
EOF
```

临时目录里现在有了这个镜像。按 [install-from-source.md](install-from-source.md) 的办法构建插件：

```bash
zip -qr "$work/flutter.zip" metadata.lua hooks lib
```

在一个你会一直开着的 Shell 里，把镜像放到后台提供服务，再对着它运行 vfox：

```bash
python3 -m http.server 8000 --bind 127.0.0.1 --directory "$work/mirror" >/dev/null 2>&1 &
server=$!
export HOME="$work/home" VFOX_HOME="$work/vfox" FLUTTER_STORAGE_BASE_URL=http://127.0.0.1:8000
mkdir -p "$HOME" "$VFOX_HOME"
vfox add flutter --source "$work/flutter.zip"
vfox search flutter
vfox install flutter@stable
eval "$(vfox activate bash)"
vfox use --global flutter@3.50.2
flutter
```

用 `kill "$server"` 停掉服务，不要用带着它命令行的 `pkill -f`，那样会把你自己的 Shell 也匹配进去。要试验下一个改动，就在仓库里改插件，重复上面的 `zip` 那一行，再在重新 `vfox add` 之前执行 `vfox remove -y flutter`。`vfox search` 列出版本时，插件会向 gitcode.com 要 OpenHarmony 的发布版本，gitcode.com 无法访问时只会花两次尝试和一条警告。真实的索引在 2026-12-05 时 `stable` 是 `3.50.2`；以 `vfox install flutter@stable` 打印出的版本为准。

### 刷新 Dart SDK 表

`lib/source.lua` 里的 `OLDEST_NATIVE` 为每个 ARM64 平台记录了 Flutter 工具用原生 Dart SDK 运行的最老版本，`OLDEST_NATIVE_UNNAMED` 记录没有 `dart_sdk_arch` 的版本里的同一件事，其中有些版本号更老。更老的版本做源码安装，克隆没问题，但它的工具取的是 x64 的 Dart SDK，所以插件不给它们 `-arm64` 这个名字。一个版本要原生，得有两个条件：它的引导脚本会请求 ARM64 的 Dart SDK，Flutter 的存储里也有它。老版本不会变，所以这张表在有新平台加入时才需要看一眼，不用每个版本都看。要检查一个版本：

```bash
release=2.0.6
curl -fsSL "https://raw.githubusercontent.com/flutter/flutter/$release/bin/internal/update_dart_sdk.sh" | grep 'DART_ZIP_NAME="dart-sdk-linux'
curl -fsSL "https://raw.githubusercontent.com/flutter/flutter/$release/bin/internal/update_dart_sdk.ps1" | grep -c -i arm64
engine=$(curl -fsSL "https://raw.githubusercontent.com/flutter/flutter/$release/bin/internal/engine.version")
for platform in linux windows; do
  printf '%s ' "$platform"
  curl -s -o /dev/null -I -w '%{http_code}\n' "https://storage.googleapis.com/flutter_infra_release/flutter/$engine/dart-sdk-$platform-arm64.zip"
done
```

第一条命令打印 Linux 脚本请求的 zip：到 `2.0.6` 为止是 `dart-sdk-linux-x64.zip`，从 `2.2.0` 起是 `dart-sdk-linux-${ARCH}.zip`，其中 `ARCH` 由 `uname -m` 决定。第二条数出 Windows 脚本里提到 ARM64 的行数：到 `3.19.6` 为止是 `0`，从 `3.20.0-1.1.pre` 起是 `6`。循环向存储询问这个引擎的 ARM64 Dart SDK，`200` 表示有，`404` 表示没有。2026-10-21 时，`2.0.6` 打印的是 `linux 200` 和 `windows 404`，`3.43.0-0.3.pre` 也一样，`3.44.0-0.1.pre` 两个都是 `200`。

表里 Linux 一行是脚本开始请求的位置（存储里从 `2.0.0` 起就有 SDK），Windows 一行是存储开始有的位置（脚本从 `3.20.0-1.1.pre` 起请求，没有时回退到 x64 的 SDK）。这张表是对 `releases_linux.json` 里 300 个 `"dart_sdk_arch": "x64"` 的版本（也就是会得到 `-arm64` 源码安装的那些）逐个做上面的检查得到的，对其中每一个都成立：283 个版本的 Linux 脚本按 CPU 选 zip，最老的 17 个不是；148 个版本的 Windows 脚本提到 ARM64，最老的 152 个没有。Windows 上有七个更老的 beta 在存储里有这个 SDK，它们和其余的一起被略去（列在 `lib/source.lua` 里）。`1.20.0`、`1.22.4`、`2.0.0` 和 `2.0.6` 的 Linux 脚本还被当作 ARM64 机器运行过，用的是一个说 `aarch64` 的 `uname` 和一个只打印它被要求下载的地址的 `curl`，它们请求的是 `dart-sdk-linux-x64.zip`；`2.2.0`、`2.5.0`、`3.0.0` 和 `3.24.0` 请求的是 `dart-sdk-linux-arm64.zip`。

没有 `dart_sdk_arch` 的版本（2026-12-01 时 127 个，`1.17.0` 到 `2.10.0-0.3.pre`）用同样的办法在索引写明的提交上检查过。Linux 上从 `1.27.0-4.0.pre` 起的 37 个脚本按 CPU 选择，存储里都有对应的 ARM64 SDK；`1.26.0-8.0.pre` 到 `1.27.0-1.0.pre` 请求 x64 的 SDK（尽管存储里有 ARM64 的），更老的 82 个两样都没有。当作 ARM64 机器运行时，`1.27.0-1.0.pre` 的脚本请求 `dart-sdk-linux-x64.zip`，`1.27.0-4.0.pre`、`2.3.0-1.0.pre` 和 `2.10.0-0.3.pre` 的请求 `dart-sdk-linux-arm64.zip`。Windows 上从 `2.1.0-10.0.pre` 起的 35 个版本没有一个提到 ARM64。

## 给插件添加功能

- **新的命名或选择方式。** 改 `hooks/available.lua`（顺序）或 `hooks/pre_install.lua`（选择），在 `tests/hooks_test.lua` 里加一个用例，并更新 [versions.md](versions.md)、[channels.md](channels.md) 和 [arm64.md](arm64.md) 里描述它的地方。
- **新平台。** `lib/util.lua` 里的 `getOsTypeAndArch` 列出了支持的 CPU。从 git 安装的平台，要把自己加进 `lib/source.lua` 的 `SOURCE_INSTALL_PLATFORMS`、`OLDEST_NATIVE`，没有 `dart_sdk_arch` 的版本能在上面运行时还要加进 `OLDEST_NATIVE_UNNAMED`。更新 [platforms.md](platforms.md) 和 [arm64.md](arm64.md) 里的表，有运行器的话，还要把它加进容器测试（[e2e.md](e2e.md)）。
- **新的构建来源**，像 OpenHarmony 那样：在 `lib/` 里加一个列出名字、用 `lib/gitinstall.lua` 计划检出的模块，在 `Available` 和 `PreInstall` 里加一个分支，在 `tests/e2e/common/common.go` 里加一个版本类别（`DefaultFlavours`、`DefaultOhosVersion`），再在 `docs/` 里加一页。
- **某条提示。** 容器测试断言的是核心报出的漂移（`tests/e2e/linux/verify.go` 和 `tests/e2e/windows/verify.go`）。要把 Lua 和这两个文件一起改，还有 [flutter-upgrade.md](flutter-upgrade.md) 里的文字。它们还断言发布索引返回 404 时的提示（两个 `setup.go` 里的 `checkMissingIndexReported`），[troubleshooting.md](troubleshooting.md#get-version-failed-) 引用了它。

## 已知缺口

- 源码安装和 OpenHarmony 构建版本只按提交校验；gitcode.com 没给出提交的 OpenHarmony 版本按标签拉取。
- 只列出 Flutter 1.17 及以后的版本。
- `OLDEST_NATIVE` 和 `OLDEST_NATIVE_UNNAMED` 分别是 2026-10-21 和 2026-12-01 取得的数据，不会跟随 Flutter 的存储或脚本变化。它只管 Dart SDK：插件不检查老版本在 ARM64 上的其他方面。
- `vfox search` 只会把它打印出的名字标记为已安装，见 [versions.md](versions.md#搜索)。
- OpenHarmony 分支会改它的标签名（`-ohos-`，2026-10-15 起是 `+ohos-`）。带别的标记的名字不会被列出。

## 发布

维护者在默认分支上执行 **Actions → Plugin → Run workflow**，填入不带 `v` 的版本号。共享工作流做了什么，见 [README](../../README_CN.md#发布这个插件)。之后 [vfox-plugins](https://github.com/version-fox/vfox-plugins) 里的 `plugins/flutter.json` 会显示 `vfox add flutter` 提供的版本。这比发布晚几个小时：0.2.6 晚了 5 小时，0.2.7 晚了 11 小时，0.2.8 晚了 6 小时。然后把文档更新到位，两种语言都要：把 [changes.md](changes.md) 里“未发布”下的条目挪到新版本下面，标上发布当天的日期，在它的第一段里把新版本写成最新的发布版，并去掉其他页面里的“未发布”标记，见[编写文档](#编写文档)。

## 编写文档

英文页面在 `docs/`，中文页面在 `docs/zh-CN/`，文件名相同（中文的 README 是 `README_CN.md`），每页的开头都有指向另一种语言的链接。改了一边，两边都要改：中文页面是译文，其中的命令、路径，以及插件和 vfox 的提示信息都保持原样。README 是入口：每个主题几句话和一个链接。细节在 `docs/` 里，每个主题一页。引用外部数据（Flutter 的索引、gitcode.com、vfox）的页面，要写明取得数据的日期或 vfox 的版本。CI 不检查文档，所以你加的命令都要自己运行一遍。

某个平台的命令放在带平台名的标题下（`## Ubuntu 26.04.1`、`## Windows 11`），开头写 `在 Bash 中执行：` 或 `在 PowerShell 7 中执行：`（英文是 `Execute in Bash,` 或 `Execute in PowerShell 7,`），和现有的页面一样。示例安装的是 `3.47.4`，也就是容器测试的默认版本（`tests/e2e/common/common.go` 里的 `DefaultOfficialVersion`）；它变了，就一起改。

只在 `main` 上、还没进入最新发布版的行为，要标上“未发布”（英文是 "Unreleased"），并在 [changes.md](changes.md) 的“未发布”下写一条。发布之后，把这些条目挪到新版本下面，并去掉标记，两种语言都要：`grep -rn -i -e unreleased -e 未发布 docs README*`。
