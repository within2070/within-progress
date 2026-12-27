<!-- within-progress-global:begin -->
## 本机项目的进度便签

- 可写任务开始时，在当前项目根目录检查 `PROGRESS.md`，保留既有记录。缺失时可从项目根目录运行 `/usr/bin/python3 -I -B "$HOME/.codex/within-progress/init_note.py"`，并根据实际交付内容填写。只读工作不建表，不跟随符号链接。
- 二级标题代表阶段。将每个独立验收条件写为一个 Markdown 复选框，根据验证结果勾选，并记下证据。
- 每完成一个小目标立即更新进度。同步总体和分阶段计数、当前任务、阻塞原因、下一步和北京时间。写入负责人在交接与结束时复核。
- 通过 `within_progress_global` 的 `show_progress` 核对项目名称和进度。用户指令与具体项目约定优先。
<!-- within-progress-global:end -->
