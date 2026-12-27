# Within Progress · Codex 项目进度悬浮窗

把项目根目录的 `PROGRESS.md` 变成桌面进度环和 Codex 侧栏清单。主圈显示项目名与总进度，悬停展开每个小目标，点击任意小圈回到对应的验收项。

**[下载三平台安装包 · v0.6.1](https://github.com/within2070/within-progress/releases/download/v0.6.1/Within-Progress-0.6.1-Share.zip)**　·　[发行说明](https://github.com/within2070/within-progress/releases/tag/v0.6.1)　·　[English](README.en.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/orbit-dark.png">
  <img src="docs/orbit-light.png" alt="主圈收起、展开、查看第四项，以及贴近屏幕边缘时的自动排布" width="880">
</picture>

*macOS 界面示例。图中的项目与进度均为演示数据。*

## 从解压到看到进度

1. 下载 `Within-Progress-0.6.1-Share.zip`，完整解压。在对应系统的目录中双击下表里的程序，确认安装。每个系统账户安装一次即可。
2. 重新打开 Codex，在本机项目根目录开启新对话，开始一项需要修改文件的任务。Codex 会按安装的规则检查便签，缺失时创建，已有记录保留。
3. 在对话中发送 **显示项目进度**。核对项目名，在支持交互式侧栏的桌面客户端点击 **显示悬浮窗**。命令行可以查看文字摘要。

| 系统 | Intel / AMD 64 位 | ARM64 |
|---|---|---|
| macOS 14 及以上 | `macOS/安装项目进度.app` | 同一个通用应用 |
| Windows | `Windows/WithinProgress-x64.exe` | `Windows/WithinProgress-ARM64.exe` |
| Linux | `Linux/WithinProgress-x64.run` | `Linux/WithinProgress-ARM64.run` |

需要支持用户级 MCP 的 Codex。预编译版本无需额外安装 Python、Go 或 Node.js。Linux 桌面版使用 glibc 和 GTK 3，文件管理器可能要求先允许作为程序执行。下载页中的 `Source code` 是开发用源码，安装请选文件名带 `Share` 的 ZIP。

> macOS 应用采用本地临时签名，未做 Apple 公证。Windows 安装程序未使用商业发布证书。请核对来源和[文件校验值](docs/releases/v0.6.1.md)，遵循设备的安全策略。

## 看懂每个圆

- **主圈**按全部已勾选小目标数除以总数计算。即使阶段大小不同，每个小目标的权重仍然相同。
- **外圈**始终一项一圈。绿色表示已验收。目标多时自动缩小并分层，贴近屏幕边缘时向剩余空间排布。点击小圈可以定位到清单。
- **长条**按内容调宽，保持单行。20 项以内逐项展示，更多任务按阶段汇总。也可以只看当前小目标。
- **设置**从右键进入，支持改变尺寸、切换显示方式和锁定位置。拖动只移动悬浮窗。

### 在 Mac 上停靠到程序坞旁

把主圈拖向 Dock，在靠近一端的空位松手。空位不足时会移向桌面内侧。拖回桌面即可恢复原来的直径。

![程序坞旁的主圈与展开示意](docs/dock-preview/dock-1.png)

macOS 支持跟随对话、固定项目和可选的登录自启。Codex 桌面端未启动时，进度界面保持隐藏。Windows 和 Linux 在当前项目的侧栏按需打开窗口，切换项目时请在新项目中再次点击 **显示悬浮窗**，对应进度服务会话结束时窗口退出。Linux 推荐 X11 或 XWayland，纯 Wayland 下的位置和置顶由桌面环境决定。

## 进度从哪里来

在项目根目录保存一份 UTF-8 编码的 `PROGRESS.md`。使用二级标题划分阶段，给每个可独立验收的小目标写一个复选框。下面是一份虚构的 2/3 示例。

```markdown
# 读书会报名页

| 当前关注 | 状态 |
|---|---|
| 当前任务 | 进行中 · 核对满员后的提示。 |
| 阻塞原因 | 暂无。 |
| 下一步 | 检查取消报名后能否释放名额。 |

## 报名表单

- [x] A01 姓名为空时显示提示。
- [x] A02 重复报名时保留原记录。

## 名额管理

- [ ] B01 满员后停止接收新报名。
```

安装器会追加一段通用协作规则，要求 Codex 在可写工作开始时检查便签，每完成一个小目标就记录验收结果、证据、统计与下一步。只读咨询不会建表。侧栏和悬浮窗只读展示，实际维护依靠 Codex 遵循规则或用户编辑文件。

[6 项示例](Tests/Progress/fixtures/逐项示例.md)　·　[21 项示例](Tests/Progress/fixtures/阶段示例.md)　·　[九阶段压力测试样本](Tests/Progress/fixtures/九阶段数据.md)

## 安装位置、隐私与卸载

默认配置目录为 macOS / Linux 的 `~/.codex` 或 Windows 的 `%USERPROFILE%\.codex`。如果安装程序启动时设有绝对路径 `CODEX_HOME`，将使用该目录。

| 位置 | 用途 |
|---|---|
| `within-progress-share/` | 内置的进度服务和平台程序 |
| `config.toml` | 添加 `within_progress_global` 服务 |
| `AGENTS.md` | 添加进度维护规则 |
| `within-progress-backup-…/` | 保留修改前的配置文件，仅存放在本机 |

安装器遇到同名服务或定制文件会先停止，避免覆盖。进度服务按当前会话目录读取便签，进度内容会交给发起请求的本机 Codex 客户端。请勿把密码、令牌等敏感信息写入便签或公开问题报告。

要卸载，先关闭登录自启并退出悬浮窗和 Codex，再次运行安装程序，选择卸载。已有项目便签、无关配置、备份和显示偏好会保留。

## 开发与反馈

| 入口 | 内容 |
|---|---|
| [构建与复现](Distribution/README.md) | 从源码生成三平台安装包 |
| [验证记录](Distribution/VALIDATION.md) | 架构、隔离测试和验证边界 |
| [跨平台服务](Distribution/internal/service/) | MCP 接口和交互式面板 |
| [macOS 原生窗口](Tools/ProgressWindow/) | Swift、AppKit、停靠和项目跟随 |
| [Windows 与 Linux 窗口](Distribution/internal/overlay/) | 共享布局与各自的桌面接口 |
| [使用与排查](Distribution/public/使用说明.txt) | 安装、权限、平台差异和卸载 |
| [第三方软件声明](THIRD-PARTY-NOTICES.txt) | 依赖及其许可文本 |

遇到问题时，请在 [Issues](https://github.com/within2070/within-progress/issues) 说明操作系统、处理器架构、版本、复现步骤、实际现象与预期结果。附上最小化的虚构便签即可。
