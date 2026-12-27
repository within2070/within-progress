# Python 兼容层

本目录供原生窗口调试与旧版服务的兼容性测试。安装桌面版请看[使用指南](../README.md)。当前发行版使用内置的 Go 服务，运行时无需安装 Python。

## 组成

- [build.py](build.py) 将项目读取器改造成以会话工作目录为根的全局读取器，复制本地构建的 macOS 应用，并打印服务配置示例。
- [init_note.py](init_note.py) 仅在当前项目缺失便签时建立起步模板。已有文件会被保留，符号链接会被拒绝。
- [guidance.md](guidance.md) 是旧版用户级进度规则的通用示例。
- [verify.py](verify.py) 在临时用户目录中使用 Codex CLI 检查跨项目独立读表和刷新。已单独配置项目插件的工作区还可以比较两种服务的读数。

## 开发验证

在 macOS 的源码根目录执行。需要 Xcode Swift 6 工具链、Python 3 及 Codex CLI。

```sh
/usr/bin/python3 -I -B Tools/ProgressWindow/build.py
/usr/bin/python3 -I -B global-progress/verify.py
```

第一次构建会在项目插件目录下生成应用。该文件夹已在 Git 忽略清单中。测试使用临时的 HOME 和 CODEX_HOME，不会提交模型任务。已安装分享版的机器无需同时配置这一兼容层。
