"""Stage a user-level MCP service from the verified local 0.6.1 install."""
from pathlib import Path
import json
import shutil
import sys

BASE = Path(__file__).resolve().parent
PLUGIN = Path("plugins/within-progress")

def build(dest, installed):
    source = BASE.parent / PLUGIN
    out = dest / PLUGIN
    plugin = json.loads((source/"plugin.json").read_text())
    assert plugin["version"] == "0.6.1"
    code = (source/"progress.py").read_text()
    # Bind each server to the directory supplied by its Codex thread.
    code = code[:code.index("def project():")] + """ROOT = Path.cwd()


def project():
    return ROOT


""" + code[code.index("def snapshot("):]
    original = "application = project() / 'plugins' / 'within-progress' / APP"
    assert code.count(original) == 1
    code = code.replace(original, "application = Path("+repr(str(installed/PLUGIN))+") / APP")
    out.mkdir(parents=True)
    (out/"progress.py").write_text(code)
    shutil.copyfile(source/"view.html", out/"view.html")
    shutil.copytree(source/"Within Progress.app", out/"Within Progress.app")
    shutil.copyfile(BASE/"init_note.py", dest/"init_note.py")

def config(installed):
    path = json.dumps(str(installed/PLUGIN/"progress.py"), ensure_ascii=False)
    return f"""
# within-progress-global:begin
[mcp_servers.within_progress_global]
command = "/usr/bin/python3"
args = ["-I", "-B", {path}]
enabled = true
# within-progress-global:end
"""

if __name__ == "__main__":
    build(Path(sys.argv[1]), Path(sys.argv[2]))
    print(config(Path(sys.argv[2])))
