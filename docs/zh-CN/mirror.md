# 镜像

[中文](mirror.md) | [English](../mirror.md)

默认情况下，Flutter SDK 从 `https://storage.googleapis.com` 下载。如果访问它有困难，可以设置环境变量 `FLUTTER_STORAGE_BASE_URL` 来使用镜像。

常见的镜像：

| 镜像 | 地址 |
|------|------|
| CFUG（中国 Flutter 用户组） | `https://storage.flutter-io.cn` |
| SJTU（上海交通大学） | `https://mirror.sjtu.edu.cn` |

2026-12-03 时，`mirror.sjtu.edu.cn` 把发布索引重定向到 CFUG 的镜像，把压缩包重定向到它自己的存储。

以前设置过的镜像地址，可能已经不提供 Flutter 了。清华大学 TUNA 在 2026-08-09 [移除了它的 Flutter 镜像](https://mirrors.tuna.tsinghua.edu.cn/news/remove-multiple-mirrors/) `https://mirrors.tuna.tsinghua.edu.cn/flutter`；本页以前列出的 `https://mirrors.cernet.edu.cn/flutter` 在 2026-12-03 返回 404。用这两个地址时，`vfox search flutter` 和官方版本的安装都会[以状态码 404 失败](troubleshooting.md#get-version-failed-)。

MirrorZ 在 https://help.mirrors.cernet.edu.cn/flutter/ 有一份镜像列表。使用其中的地址之前，先按下面的方法检查一下。

## 这个变量的作用

`FLUTTER_STORAGE_BASE_URL` 是 Flutter 自己的变量，有三个地方用到它：

- **插件从它读取发布索引**：`<镜像>/flutter_infra_release/releases/releases_linux.json`（macOS 和 Windows 上是 `releases_macos.json` 和 `releases_windows.json`）。`vfox search flutter` 列出什么、渠道指向哪个版本，都由这份索引决定，见 [channels.md](channels.md)。
- **压缩包从它下载。** 插件用索引里的 `archive` 字段拼出 vfox 要下载的地址 `<镜像>/flutter_infra_release/releases/<archive>`，不用索引自己带的 `base_url`。校验和则是同一份索引里的那个。
- **`flutter` 工具自己也读它。** 工具自己发起的下载，比如源码安装的 Dart SDK（见 [arm64.md](arm64.md)）和引擎产物，都会走它。所以它要一直保持在你的 Shell 里，而不只是在执行 `vfox install` 的时候。

末尾的斜杠会被去掉，所以 `https://storage.flutter-io.cn/` 也可以用，空值等同于没设置。镜像必须保持 Google 在 `flutter_infra_release/` 下的目录结构，并且能同时提供索引和压缩包。镜像里的索引就是你能安装的版本的列表：它还没同步的版本就看不到，`stable` 指向哪里也以它那份为准。2026-12-03 时 Google、CFUG 和 SJTU 提供的索引是一样的。

使用镜像之前，可以先检查一下它能否提供你所在系统的索引：

```bash
curl --fail --silent --show-error --location --output /dev/null \
  https://storage.flutter-io.cn/flutter_infra_release/releases/releases_linux.json
```

测试套件在通过 `https://storage.flutter-io.cn` 安装之前，也会先发同样的请求。另外，[一个工作流](e2e.md#镜像)每天向上表中的每个镜像请求各系统的索引，以及它的 stable 版本的压缩包。

## 哪种安装用哪个镜像

| 安装方式 | 发布索引 | 下载 |
| --- | --- | --- |
| 压缩包：Linux x64、macOS、Windows x64，以及各处的 `-x64` | `FLUTTER_STORAGE_BASE_URL` | `FLUTTER_STORAGE_BASE_URL` |
| 源码：Linux ARM64 和 Windows ARM64 | `FLUTTER_STORAGE_BASE_URL` | GitHub，用 `VFOX_FLUTTER_GITHUB_MIRROR` |
| OpenHarmony | gitcode.com，没有镜像 | gitcode.com，或 `VFOX_FLUTTER_OHOS_REPOSITORY` |

安装 OpenHarmony 构建版本完全不读发布索引，但 `vfox search flutter` 会读，因为它要把官方版本和它们一起列出来。`PUB_HOSTED_URL` 是 `flutter pub get` 拉取包的地址，插件不读它。如果你用 CFUG 的镜像，Flutter 的[中国用户指南](https://docs.flutter.cn/community/china)里，除了 `FLUTTER_STORAGE_BASE_URL`，还把它设成了 `https://pub.flutter-io.cn`。

## Ubuntu 26.04.1

在 Bash 中：

1. 用下面的命令可以让设置在当前 Shell 里临时生效。

```bash
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
```

2. 要让环境变量一直生效，可以这样做：

```bash
sudo tee /etc/profile.d/flutter-storage.sh <<EOF
export FLUTTER_STORAGE_BASE_URL="https://storage.flutter-io.cn"
EOF

source /etc/profile.d/flutter-storage.sh
```

`/etc/profile.d` 里的文件由登录 Shell 读取，所以其他终端要重新登录之后才会生效。

## macOS

在 zsh 中，把这一行加进 `~/.zshrc`，再打开一个新终端：

```bash
echo 'export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn' >> ~/.zshrc
```

## Windows 11

在 PowerShell 7 中：

1. 用下面的命令可以让设置在当前 Shell 里临时生效。

```powershell
$env:FLUTTER_STORAGE_BASE_URL = "https://storage.flutter-io.cn"
```

2. 要让环境变量一直生效，可以这样做：

```powershell
[Environment]::SetEnvironmentVariable('FLUTTER_STORAGE_BASE_URL', 'https://storage.flutter-io.cn', 'Machine')
```

`Machine` 作用域需要以管理员身份启动的 PowerShell，对之后启动的程序生效。改用 `'User'` 则只对你的账户生效。

## 源码安装用的 GitHub 镜像

在 Linux ARM64 和 Windows ARM64 上，插件是从 git 源码而不是预编译的压缩包安装 Flutter 的。如果访问 `https://github.com` 有困难，可以设置环境变量 `VFOX_FLUTTER_GITHUB_MIRROR` 来改用镜像。它的值是一个 URL 前缀，会加在 GitHub 的地址前面。

常见的镜像：

| 镜像 | 值 |
|------|----|
| gh-proxy | `https://gh-proxy.org/` |

在 Bash 中：

1. 用下面的命令可以让设置在当前 Shell 里临时生效。

```bash
export VFOX_FLUTTER_GITHUB_MIRROR=https://gh-proxy.org/
```

2. 要让环境变量一直生效，可以这样做：

```bash
sudo tee /etc/profile.d/flutter-github-mirror.sh <<EOF
export VFOX_FLUTTER_GITHUB_MIRROR="https://gh-proxy.org/"
EOF

source /etc/profile.d/flutter-github-mirror.sh
```

在 PowerShell 7 中：

1. 用下面的命令可以让设置在当前 Shell 里临时生效。

```powershell
$env:VFOX_FLUTTER_GITHUB_MIRROR = "https://gh-proxy.org/"
```

2. 要让环境变量一直生效，可以这样做：

```powershell
[Environment]::SetEnvironmentVariable('VFOX_FLUTTER_GITHUB_MIRROR', 'https://gh-proxy.org/', 'Machine')
```

这个镜像只会改写以 `https://github.com/` 开头的 URL，所以上面的 `FLUTTER_STORAGE_BASE_URL` 不受影响。

值末尾没有斜杠的话，插件会替你补上，安装时会打印它克隆用的地址，地址里的用户名、密码和查询参数替换成 `***`：

```
Using GitHub mirror https://gh-proxy.org/https://github.com/flutter/flutter.git
```

只有对 `flutter/flutter` 的克隆会走它。这个镜像必须是 gh-proxy 这样的服务：前缀后面接完整的 GitHub 地址就能用。插件通过它拉取发布索引写明的提交，git 按这个提交号校验收到的内容，所以镜像换不进别的代码。镜像不响应时，三次尝试之后以 `cannot reach <地址>` 失败；镜像里没有这个提交时以 `failed to fetch <提交> from <地址>` 失败。见 [troubleshooting.md](troubleshooting.md#源码安装linux-arm64-和-windows-arm64)。

## OpenHarmony 仓库

安装 OpenHarmony 构建版本时，插件从 `https://gitcode.com/CPF-Flutter/flutter_flutter.git` 拉取该版本对应的提交。`VFOX_FLUTTER_OHOS_REPOSITORY` 指定另一个拉取来源，比如你自己维护的镜像，值是 `git fetch` 能接受的 URL 或绝对路径。相对路径会被拒绝，Windows 上带 `%`、双引号或控制字符的路径也一样。发布版本列表以及每个版本的提交号仍然来自 gitcode.com，所以[它的限流](troubleshooting.md#gitcodecom-被限流)照样生效。git 会按这个提交号校验收到的内容，所以另一个仓库只能给出该版本的代码，而且必须有这个提交。gitcode.com 没给出提交哈希的版本，不会从另一个仓库安装。

2026-12-01 时 AtomGit 提供同一个仓库。在 Bash 中：

```bash
export VFOX_FLUTTER_OHOS_REPOSITORY=https://atomgit.com/CPF-Flutter/flutter_flutter.git
```

在 PowerShell 7 中：

```powershell
$env:VFOX_FLUTTER_OHOS_REPOSITORY = "https://atomgit.com/CPF-Flutter/flutter_flutter.git"
```

要让它一直生效，按上面其他变量的做法添加，在 Linux 上单独放一个文件。安装时会打印拉取用的地址，地址里的用户名、密码和查询参数替换成 `***`：

```
Using OpenHarmony repository https://atomgit.com/CPF-Flutter/flutter_flutter.git
```

## 代理

代理不是镜像。vfox 自己的代理设置对插件的请求和压缩包的下载都有效，`git` 读的是它自己的设置（`HTTPS_PROXY`、`http.proxy`），见 [troubleshooting.md](troubleshooting.md#网络)。
