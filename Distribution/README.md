# Within Progress 可分发安装版

`Distribution` 与项目工作副本、个人归档相互独立。目标为收件人当前账户的 Codex 默认目录或其显式设置的 `CODEX_HOME`。分发版使用同一份进度解析与 MCP 实现，收件人不用预先安装 Go、Python 或 Node.js。桌面端需能加载本机 MCP。

| 平台 | 安装器 | 窗口 |
|---|---|---|
| macOS 14+ | 通用 Swift AppKit 安装应用，包含 Apple 芯片和 Intel 两种架构 | 项目原生 Swift 窗口，使用签名应用内置的读取器 |
| Windows | x64 和 ARM64 的原生用户程序 | Win32 图形界面，通过当前项目侧栏打开 |
| Linux | x86-64 和 ARM64 的桌面可执行文件 | GTK 3，使用桌面系统的字体和绘图服务 |

全局服务只从当前会话目录读取普通文件 `PROGRESS.md`。首次工作规则由接收者的 Codex 在可写项目里执行，独立初始化入口只在缺失时创建。悬浮窗和侧栏不会勾选便签。禁止将配置样本中的目录绑定到构建机。

## 分发范围

成品仅包含重新构建的安装程序、使用说明、依赖许可和清单。安装程序内嵌界面、只读服务和通用规则。构建时从空目录按白名单取用来源，屏蔽文件系统构建路径。测试样本、用户级或项目级实际配置、现有便签、历史包、旧版备份、图示和其他项目均不进入发布包。

## 开发

以 `go.mod` 和 `go.sum` 固定依赖，跨平台部分使用 Go，macOS 另外使用 Xcode Swift 6 工具链。构建和验证在临时目录中运行。安装工具只在明确安装或卸载时写入目标用户的目录。

## 本地构建与复核

在项目根目录运行。需要 macOS、Xcode 的 Swift 6、Go 1.26 或更高、go-winres 0.3.3、Python 3、Node.js 和 Codex CLI。接收者不需要这套构建工具。

```sh
cd Distribution
work="$(/usr/bin/mktemp -d)"
export GOROOT="$(go env GOROOT)"
export GOPATH="$(go env GOPATH)"
export GOBIN="$work/tools"
export PATH="$GOBIN:$PATH"
go mod download
go mod verify
go install github.com/tc-hib/go-winres@v0.3.3
go test ./...
CGO_ENABLED=1 go test -race ./...
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go vet ./...
GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go vet ./...
name=Within-Progress-0.6.1-Share
stage="$work/$name"
/usr/bin/python3 -I -B scripts/build_desktop.py "$stage"
/usr/bin/python3 -I -B scripts/build_mac.py "$stage/macOS"
/usr/bin/python3 -I -B scripts/package.py "$stage" "$work/$name.zip"
printf '%s\n' "$work/$name.zip"
```

- 使用全新的临时构建目录和输出路径。服务以 Go 嵌入 `internal/service/panel.html`，构建前会比对项目侧栏页面。改动侧栏后需同步更新。
- macOS 源码仅在分享版构建时定义 `WITHIN_DISTRIBUTION`，调用应用内置的 WithinService。普通项目构建继续使用原有读取器。通用安装器包含原生浮窗和服务，使用本机临时签名。
- Windows 资源使用受限于当前用户的 asInvoker 清单，安装器也是安装后的服务二进制。Linux 使用系统 glibc 和 GTK 3。两者都通过进度面板显式打开独立窗口，目录事件触发刷新，宿主连接关闭后退出。
- 打包脚本从固定路径清单收集 13 个程序和资源文件，再生成 4 份说明与校验文件，复查签名、架构、个人信息和原生解压结果，并在临时用户目录验证 macOS 读表及配置回退。它不会自动改写现有输出。
- 给接收者的说明保存在 [public/使用说明.txt](public/使用说明.txt)。[验证记录](VALIDATION.md)仅供项目维护，未进入分享包。
