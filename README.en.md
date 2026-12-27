# Within Progress

A desktop progress ring and interactive sidebar for local Codex projects. Within Progress reads the checkboxes in your project's `PROGRESS.md`. The center shows the project and overall completion. Hover for individual steps, then click a circle to jump to its checklist entry.

**[Download v0.6.1 for macOS, Windows and Linux](https://github.com/within2070/within-progress/releases/download/v0.6.1/Within-Progress-0.6.1-Share.zip)** · [Release notes](docs/releases/v0.6.1.md) · [中文](README.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/guide-dark.png">
  <img src="docs/guide-light.png" alt="A Markdown editor with five of eight goals verified. Hover to inspect the fourth goal, crash recovery." width="880">
</picture>

## Getting started

Download **Within-Progress-0.6.1-Share.zip**, extract it completely and double-click one installer. Confirm installation for the current user. The prebuilt packages do not require Go, Python or Node.js.

| Platform | x64 | ARM64 |
|---|---|---|
| macOS 14+ | `macOS/安装项目进度.app` | Same universal app |
| Windows | `Windows/WithinProgress-x64.exe` | `Windows/WithinProgress-ARM64.exe` |
| Linux | `Linux/WithinProgress-x64.run` | `Linux/WithinProgress-ARM64.run` |

The macOS app has an ad hoc signature and is not notarized. The Windows programs have no publisher certificate. Check the download against the [published checksum](docs/releases/v0.6.1.md) and follow your organization's security policy. Linux requires glibc and uses GTK 3 for the floating window. Your file manager may require marking the program as executable.

Reopen Codex, start a writable task from a local project root, and ask **Show project progress**. A compatible Codex client with user-level MCP support is required. In a client that renders interactive panels, click **显示悬浮窗** to open the floating widget. The command line can display the text summary. Most controls and the bundled guidance are in Chinese.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" alt="Use the Show floating window button at the bottom left of the Codex progress panel." width="615">
</picture>

## Example · building a Markdown editor

The [example note](docs/editor-example.md) tracks eight goals. Five are complete. Hover over the center and point at circle 4 to see the pending crash recovery test. Click it to locate **A04** in the checklist.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/checklist-dark.png">
  <img src="docs/checklist-light.png" alt="Progress bar, current goal and the expanded crash recovery acceptance test." width="880">
</picture>

Autosave has already passed. To verify recovery, simulate an unexpected exit with a disposable draft in an isolated test directory. Reopen the editor and compare its restored text with the expected content. Only after the check passes, record the evidence and mark A04 complete. The progress ring then moves from **5/8 (62.5%)** to **6/8 (75%)**.

## How it works

- A `##` heading starts a stage. Each Markdown checkbox is one goal. Overall progress is the count of completed goals divided by all goals.
- The installer adds guidance instructing Codex to check for the note on the first writable task, preserve existing notes, and update progress after each verified goal. The panel reads the note. People and the coding assistant maintain it.
- In circle mode, even a long list has one circle per goal. In bar mode, lists of more than 20 goals are grouped by stage.
- Right-click for settings. Dragging moves the window without resizing it. macOS also supports following the current conversation, pinning a project, optional launch at login and placement beside the Dock.
- On Windows and Linux, open the widget from each project's panel. It closes when its service session ends. X11 and XWayland are recommended. Wayland compositors may control positioning and stacking.

### Adjust the widget

Right-click the ring to switch views or open settings. Drag to move. On macOS, drag the ring toward either end of the Dock to use a free space beside the icons.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
  <img src="docs/settings-light.png" alt="Display mode, main ring diameter and login item on macOS" width="460">
</picture>

![The editor widget placed next to the macOS Dock](docs/dock-preview/dock-1.png)

## Data and removal

The app uses the current user's Codex directory, normally `~/.codex`, or an absolute `CODEX_HOME` if supplied. It installs into `within-progress-share/`, merges marked blocks into `config.toml` and `AGENTS.md` and backs up existing files before modifying them. Project notes stay in their own folders. The requesting Codex client receives the progress data. Keep secrets out of notes and issue reports.

To remove the app, disable launch at login if enabled, quit the widget and Codex, then run the same installer again and choose uninstall. Existing notes, unrelated configuration, local backups and display preferences are preserved.

[Sample note](Tests/Progress/fixtures/逐项示例.md) · [Build guide](Distribution/README.md) · [Validation](Distribution/VALIDATION.md) · [Third-party notices](THIRD-PARTY-NOTICES.txt) · [Report an issue](https://github.com/within2070/within-progress/issues)
