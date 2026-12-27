"""Run in the chosen Codex project root. Only publish a new note, never replace one."""
import datetime
import os
from pathlib import Path
import tempfile

def init():
    root = Path.cwd()
    home = Path.home()
    if root in {root.parent, home, home / "Documents", home / "Desktop", home / "Downloads",
                home / "Documents/Codex Projects", home / ".codex"}:
        raise SystemExit("请在具体的项目根目录运行。")
    target = root / "PROGRESS.md"
    if target.is_symlink():
        raise SystemExit("便签是符号链接，未跟随或改写。")
    if target.exists():
        if not target.is_file():
            raise SystemExit("便签路径已被占用。")
        print("保留原有 PROGRESS.md")
        return
    stamp = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).strftime("%Y-%m-%d %H:%M")
    note = f"""# 项目进度便签

**总体完成 0%（0 / 1 项）**　·　待验 1 项　·　最后更新 {stamp}（北京时间）

**总目标**　待根据本项目的任务与交付要求填写。

| 当前关注 | 状态 |
|---|---|
| 当前任务 | 待确认 · 整理本次任务和验收标准。 |
| 阻塞原因 | 暂无。 |
| 下一步 | 按实际目标细分任务，核对已有成果和证据。 |

## 分阶段进度

| 阶段 | 已验 / 总数 | 待验 | 完成率 |
|---|---:|---:|---:|
| 01 · 准备 | 0 / 1 | 1 | 0% |

## 01　准备

- [ ] A01 明确本次交付范围。列出可独立验收的小目标及对应的验证方法。
"""
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=root, prefix=".progress-") as f:
        f.write(note)
        f.flush()
        try:
            os.link(f.name, target)
        except FileExistsError:
            raise SystemExit("便签路径刚被占用，未覆盖。")
    print("已创建 PROGRESS.md，请按实际任务填写。")

if __name__ == "__main__":
    init()
