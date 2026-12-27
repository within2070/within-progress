# Within Progress · Codex 项目进度悬浮窗

把项目根目录的 `PROGRESS.md` 变成桌面进度环和 Codex 侧栏清单。无需切回文档，就能看见还有几项任务、当前在做什么、下一步该测什么。

**[下载三平台安装包 · v0.6.1](https://github.com/within2070/within-progress/releases/download/v0.6.1/Within-Progress-0.6.1-Share.zip)**　·　[发行说明](https://github.com/within2070/within-progress/releases/tag/v0.6.1)　·　[English](README.en.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/guide-dark.png">
  <img src="docs/guide-light.png" alt="开发桌面 Markdown 编辑器时，主圈显示 5/8，悬停展开八个目标，移到第 4 圈查看“验证崩溃恢复”" width="880">
</picture>

图中正在开发一款 **Markdown 编辑器**。8 项里已完成 5 项。把鼠标移到第 4 圈，就能看到尚待验证的“崩溃恢复”。[查看这份示例便签](docs/editor-example.md)

## 安装

下载文件名带 **Share** 的 ZIP，完整解压，双击与你的系统和处理器匹配的程序，确认安装。每个系统账户只需安装一次。

| 系统 | Intel / AMD 64 位 | ARM64 |
|---|---|---|
| macOS 14 及以上 | `macOS/安装项目进度.app` | 同一个通用应用 |
| Windows | `Windows/WithinProgress-x64.exe` | `Windows/WithinProgress-ARM64.exe` |
| Linux | `Linux/WithinProgress-x64.run` | `Linux/WithinProgress-ARM64.run` |

使用支持用户级 MCP 的 Codex。已编译版本无需额外安装 Python、Go 或 Node.js。Linux 桌面版使用 glibc 和 GTK 3，文件管理器可能要求先允许程序执行。

> macOS 应用采用本地临时签名，未做 Apple 公证。Windows 安装程序未使用商业发布证书。请核对来源和[校验值](docs/releases/v0.6.1.md)，遵循设备的安全策略。

## 跟着做一次 · 开发 Markdown 编辑器

### 1　从 Codex 打开悬浮窗

重新打开 Codex，在本机项目根目录开始一项可写任务。例如，给一个新项目发送这段话。

> 我要开发一款桌面 Markdown 编辑器。请把工作分成“编辑与存储”和“体验与发布”两个阶段，在 PROGRESS.md 里为每项功能写一个能验证的小目标。先实现文件打开和分屏预览，每通过一项就更新便签。

再发送 **显示项目进度**。在支持交互式面板的桌面客户端，点击侧栏左下方的 **显示悬浮窗**。命令行可以查看文字摘要。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" alt="Codex 进度面板左下方的“显示悬浮窗”按钮" width="620">
</picture>

### 2　从第 4 圈找到验收条件

把鼠标放到主圈上，每个小目标对应一个小圆。绿色表示已验收，空心表示待完成。点击第 4 圈，清单会定位到 **A04 验证崩溃恢复**。展开条目即可查看验收条件。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/checklist-dark.png">
  <img src="docs/checklist-light.png" alt="长条视图和当前小目标视图，右侧清单展开 A04 验证崩溃恢复" width="880">
</picture>

在这个示例里，自动保存已经完成，但还需要测试异常退出后能否恢复草稿。可以这样继续。

> 请在隔离的测试目录用虚构草稿验证 A04。模拟编辑器异常退出，重启后比对恢复内容。只有内容一致才勾选 A04，并记录测试结果和证据。

测试通过并更新便签后，主圈会从 **5/8（62.5%）** 变成 **6/8（75%）**。总进度按全部小目标计数，每个小目标权重相同。

### 3　按工作习惯切换视图

右键主圈，进入 **设置**。可以切换圆形、长条或当前小目标，在设置页调整尺寸。拖动只移动位置。

- **圆形**始终一项一圈，目标多时缩小并分层，贴边时向剩余空间排布。
- **长条**自动调宽并保持单行，20 项以内逐项显示，超过 20 项按阶段汇总。
- **当前小目标**只显示正在处理的那一句，例如“验证崩溃恢复”。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
  <img src="docs/settings-light.png" alt="macOS 设置页中的显示方式、主圈直径和登录自启" width="480">
</picture>

### 4　把主圈停到 Mac 的 Dock 旁

先解除位置锁定，把主圈拖向程序坞的一端，或右键选择 **停靠到程序坞旁**。主圈会避开图标，空位不足时移向桌面内侧。拖回桌面即可恢复原直径。

![Markdown 编辑器在 Dock 旁收起和展开的示意](docs/dock-preview/dock-1.png)

macOS 支持跟随当前对话、固定项目和登录自启。Codex 桌面端未启动时进度界面保持隐藏。Windows 和 Linux 请在目标项目侧栏再次点击 **显示悬浮窗** 来切换项目，进度服务会话结束时窗口退出。Linux 推荐 X11 或 XWayland，纯 Wayland 的窗口位置和置顶由桌面环境决定。

## 便签怎么写

使用 UTF-8 格式的 `PROGRESS.md`，二级标题区分阶段。下面是图中便签的节选。创建自己的项目时，请用实际任务和结果替换示例。

```markdown
## 编辑与存储

- [x] A01 打开 Markdown 文件。中文文件名和正文均能正确显示。
- [x] A02 实现分屏预览。编辑标题后，预览区同步更新。
- [x] A03 自动保存草稿。停止输入后，草稿已写入本地。
- [ ] A04 验证崩溃恢复。模拟异常退出，重启后应恢复未保存的草稿。
```

安装器会追加一段通用协作规则，要求 Codex 在首次可写工作时检查便签，缺失时新建，每完成一个小目标就同步结果和下一步。已有记录会保留。只读咨询不会建表。侧栏和悬浮窗只读展示，实际维护由 Codex 按规则执行，也可自行编辑。

[图中完整的 8 项便签](docs/editor-example.md)　·　[编辑器文件操作测试](Tests/Progress/fixtures/逐项示例.md)　·　[21 项阶段视图](Tests/Progress/fixtures/阶段示例.md)　·　[九阶段压力测试](Tests/Progress/fixtures/九阶段数据.md)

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
