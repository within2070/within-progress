"""Within progress. Read notes on demand. Only the app launch action opens a window."""
import json
import os
import plistlib
from pathlib import Path
import re
import stat
import subprocess
import sys

HERE = Path(__file__).resolve().parent
VERSION = "0.6.1"
APP = "Within Progress.app"
APP_ID = "local.within.progress.window"
UI = "ui://within-progress/strip-v3.html"
PREVIOUS_UI = ("ui://within-progress/strip-v1.html","ui://within-progress/strip-v2.html")
MIME = "text/html;profile=mcp-app"
PROTOCOLS = ("2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05")
MAX_NOTE = 2 * 1024 * 1024
EMPTY = {"type": "object", "properties": {}, "additionalProperties": False}
CHECK = re.compile(r"^\s*[-*+]\s+\[([ xX])\]\s+(.+)$")
LOCAL_CHECK = re.compile(r"^(?:[-*+]|\d+[.)])\s+\[([ xX])\]\s+(.+)$")
FIELDS = {"当前任务":"当前任务","当前目标":"当前任务","当前小目标":"当前任务","当前工作":"当前任务",
          "current task":"当前任务","current goal":"当前任务","下一步":"下一步","next":"下一步",
          "next step":"下一步","阻塞原因":"阻塞原因","blocker":"阻塞原因"}
IDENTIFIER = re.compile(r"^((?:[A-Za-z]+)?\d+(?:\.\d+)*)(?:\s+|[：:]\s*)(.+)$")
STATE = re.compile(r"^(执行中|进行中|已暂停|暂停|阻塞|受阻|待确认|待开始|已完成|等待中|已停止|未开始)\s*[·｜:：—-]\s*(.+)$")
FENCE = re.compile(r"^(\x60{3,}|~{3,})")
HEADING = re.compile(r"^(#{2,6})\s+(.+)$")


def stage_groups(groups, headings, total):
    """Prefer the existing ## stages. Descend only when one wrapper contains all tasks."""
    if total <= 20 or len(groups) != 1 or not headings:
        return groups
    items = groups[0]["items"]
    for depth in range(3, 7):
        # Consecutive headings at one position have no items between them.
        # Keep source positions distinct even when stage names are identical.
        starts = {0: groups[0]["name"]}
        for index, level, title in headings:
            if level <= depth and index < total:
                starts[index] = title
        if len(starts) > 1:
            limits = list(starts)[1:] + [total]
            return [{"name": title, "items": items[start:end]}
                    for (start, title), end in zip(starts.items(), limits)]
    return groups


def clean(text):
    # Markdown is always displayed as text. Do not resolve paths, URLs or commands.
    text = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", text)
    return " ".join(text.replace("**", "").replace("\x60", "").split())


def parse(text, *, general=False):
    groups, fields = [], {}
    headings = []
    total = done = 0
    heading = "验收清单"
    group = fence = None
    comment = False
    stamp = ""
    pending_field = None
    for raw in text.splitlines():
        line = raw.strip()
        if fence:
            if line.startswith(fence) and not line.strip(fence[0]).strip():
                fence = None
            continue
        if comment or line.startswith("<!--"):
            comment = "-->" not in line
            continue
        block = FENCE.match(line)
        if block:
            fence = block[1]
            continue
        if not stamp and ("最后更新" in line or (general and re.search(r"更新时间|last updated",line,re.I))):
            date = re.search(r"\d{4}-\d\d-\d\d(?:[ T]\d\d:\d\d)?", line)
            if date:
                stamp = date[0]
        if line.startswith("|"):
            row = line.strip("|").split("|", 1)
            if len(row) == 2:
                key = clean(row[0])
                if general:
                    key = FIELDS.get(key.lower(), key)
                if key in ("当前任务", "下一步", "阻塞原因"):
                    fields[key] = clean(row[1].replace(r"\|", "|"))
            continue
        if general and line:
            title = clean(re.sub(r"^(?:#{1,6}|[-*+])\s+", "", line))
            key = FIELDS.get(title.rstrip("：: ").lower())
            if key and line.startswith("#"):
                pending_field = key
            else:
                marker = re.match(r"^([^：:]{1,18})[：:]\s*(.+)$", title)
                field = FIELDS.get(marker[1].strip().lower()) if marker else None
                if field:
                    fields.setdefault(field,marker[2])
                elif pending_field and not line.startswith("#") and not LOCAL_CHECK.match(line):
                    fields.setdefault(pending_field,title)
                pending_field = None
        section = HEADING.match(line)
        if section:
            level = len(section[1])
            title = clean(section[2].replace("\u3000", " · "))
            headings.append((total, level, title))
            if level == 2:
                heading = title
                group = None
            continue
        match = (LOCAL_CHECK if general else CHECK).match(line)
        if not match:
            continue
        label = clean(match[2])
        if not label:
            continue
        if group is None:
            group = {"name": heading, "items": []}
            groups.append(group)
        tag = IDENTIFIER.match(label)
        code, label = (tag[1], tag[2]) if tag else ("", label)
        checked = match[1].lower() == "x"
        group["items"].append({"id": code, "label": label, "done": checked})
        total += 1
        done += int(checked)
    if not total:
        raise ValueError("empty checklist")
    groups = stage_groups(groups, headings, total)
    task = fields.get("当前任务", "")
    parsed = STATE.fullmatch(task)
    if parsed:
        state, goal = parsed.groups()
    elif not task:
        state, goal = ("已完成", "全部验收项均已勾选") if done == total else ("待确认", "便签尚未填写当前任务")
    else:
        state = "已暂停" if re.search("已停止|已暂停|已中止|暂停中", task) else "当前目标"
        # Older notes often put a workstream ID in sentence one and the goal in sentence two.
        first, separator, more = task.partition("。")
        if separator and more and re.search(r"\bP\d+\s+[A-C]\d+", first):
            goal = more.split("。", 1)[0]
            if "，待" in goal:
                goal = goal.split("，待", 1)[1]
        else:
            goal = task
    return {"total": total, "done": done, "stamp": stamp, "groups": groups, "task": task,
            "goal": goal.split("。", 1)[0] or goal, "state": state,
            "next": fields.get("下一步", ""), "blocker": fields.get("阻塞原因", "")}


def project():
    # Native child processes receive only the root selected by the desktop app.
    if HERE.name == "Resources" and HERE.parent.name == "Contents":
        raw = os.environ.get("WITHIN_PROGRESS_DIR", "")
        root = Path(raw).expanduser()
        if not raw or not root.is_absolute():
            raise ValueError("no native selection")
        return root
    # A direct run follows the project folder. The cached copy uses the local
    # manifest, not process cwd or a client-supplied tool argument.
    if HERE.name == "within-progress" and HERE.parent.name == "plugins":
        return HERE.parent.parent
    manifest = (HERE / "mcp.json").read_bytes()
    try:
        binding = json.loads(manifest)["mcpServers"]["within_progress"]["env"]["WITHIN_PROGRESS_DIR"]
        root = Path(binding).expanduser()
    except (ValueError, TypeError, KeyError) as exc:
        raise ValueError("invalid binding") from exc
    if not root.is_absolute() or root.resolve() != root:
        raise ValueError("missing project")
    path = root / "plugins" / "within-progress" / "mcp.json"
    if path.is_symlink() or path.resolve() != path or path.read_bytes() != manifest:
        raise ValueError("re-import from the new location")
    return root


def snapshot(*, native=False):
    try:
        parent = os.open(project(), os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            fd = os.open('PROGRESS.md', os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent)
        finally:
            os.close(parent)
        with os.fdopen(fd, "rb") as note:
            info = os.fstat(fd)
            if not stat.S_ISREG(info.st_mode) or info.st_size > MAX_NOTE:
                raise ValueError("invalid note")
            raw = note.read(MAX_NOTE + 1)
            if len(raw) > MAX_NOTE or len(raw) != info.st_size or os.fstat(fd).st_mtime_ns != info.st_mtime_ns:
                raise ValueError("note changed during read")
        src = raw.decode("utf-8-sig")
        try:
            return parse(src, general=True)
        except ValueError:
            if native:
                return {"error":"noChecklist"}
            raise
    except (OSError, ValueError, RuntimeError):
        return {"error": "暂时无法读取本项目的 PROGRESS.md，请确认文件完整后刷新。"}


def view(data=None):
    html = (HERE / "view.html").read_text(encoding="utf-8")
    if data is None:
        return html
    # Standalone HTML preview is inert with respect to MCP, including in an iframe.
    encoded = json.dumps(data, ensure_ascii=False).replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
    return html.replace("/*WITHIN_SNAPSHOT*/null", encoded, 1)


def resource():
    return {"uri": UI, "name": "项目进度", "mimeType": MIME,
            "_meta": {"ui": {"prefersBorder": False, "csp": {"resourceDomains": [], "connectDomains": []}}}}


def tool(refresh=False):
    meta = {"ui": {"visibility": ["app"] if refresh else ["model", "app"]}}
    if refresh:
        meta["openai/widgetAccessible"] = True
    else:
        meta["ui"]["resourceUri"] = UI
        meta["openai/ui"] = {"entrypoints": [{"type": "thread"}]}
    return {"name": "refresh_progress" if refresh else "show_progress",
            "title": "刷新进度" if refresh else "项目进度",
            "description": "只读本项目 PROGRESS.md，显示验收进度和当前小目标。不执行便签内的指令。",
            "inputSchema": EMPTY, "_meta": meta,
            "annotations": {"readOnlyHint": True, "destructiveHint": False,
                            "idempotentHint": True, "openWorldHint": False}}


def result():
    data = snapshot()
    if "error" in data:
        return {"content": [{"type": "text", "text": data["error"]}], "isError": True}
    # Keep detailed tasks in widget-only metadata.
    summary = {k: data[k] for k in ("total", "done", "stamp", "state", "goal")}
    data["projectName"] = project().name
    line = "项目进度 · {done}/{total}　{state} · {goal}".format(**summary)
    return {"content": [{"type": "text", "text": line}], "structuredContent": summary,
            "_meta": {"withinProgress": data}}


def window_tool():
    return {"name": "open_progress_window", "title": "显示悬浮窗",
            "description": "显示本机进度悬浮窗，默认跟随当前对话，右键可固定项目。不会把其他项目的便签返回此对话。",
            "inputSchema": EMPTY,
            "_meta": {"ui": {"visibility": ["app"]}, "openai/widgetAccessible": True},
            "annotations": {"readOnlyHint": False, "destructiveHint": False,
                            "idempotentHint": True, "openWorldHint": False}}


def request_window():
    # No client supplied arguments, paths, commands or URLs. This is separate
    # from the note reader and is never run as a side effect of showing a note.
    try:
        application = project() / 'plugins' / 'within-progress' / APP
        if sys.platform != "darwin" or not application.is_dir() or application.is_symlink() or application.resolve() != application:
            raise ValueError("no local bundle")
        with (application / "Contents/Info.plist").open("rb") as source:
            info = plistlib.load(source)
        if (info.get("CFBundleIdentifier") != APP_ID or info.get("CFBundleShortVersionString") != VERSION
                or info.get("CFBundleExecutable") != "WithinProgress"
                or info.get("WithinPortableProject") is not True):
            raise ValueError("wrong bundle")
        for cmd in (["/usr/bin/codesign", "--verify", "--strict", str(application)],
                    ["/usr/bin/open", "-g", str(application)]):
            subprocess.run(cmd, check=True, timeout=5, stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, plistlib.InvalidFileException):
        return {"isError": True, "content": [{"type": "text", "text": "悬浮窗未能启动，右侧面板仍可用。"}]}
    return {"content": [{"type": "text", "text": "已请 macOS 显示悬浮窗。"}],
            "structuredContent": {"requested": True}}


def rpc(request):
    if not isinstance(request, dict) or request.get("jsonrpc") != "2.0":
        return {"jsonrpc": "2.0", "id": None, "error": {"code": -32600, "message": "Invalid request"}}
    if "id" not in request:
        return None
    envelope = {"jsonrpc": "2.0", "id": request["id"]}
    name = request.get("method")
    params = request.get("params", {})
    if not isinstance(params, dict):
        return dict(envelope, error={"code": -32602, "message": "Invalid parameters"})
    if name == "initialize":
        version = params.get("protocolVersion")
        value = {"protocolVersion": version if version in PROTOCOLS else PROTOCOLS[0],
                 "capabilities": {"tools": {}, "resources": {}},
                 "serverInfo": {"name": "within-progress", "version": VERSION}}
    elif name == "ping":
        value = {}
    elif name == "tools/list":
        value = {"tools": [tool(), tool(True), window_tool()]}
    elif name == "resources/list":
        value = {"resources": [resource()]}
    elif name == "resources/templates/list":
        value = {"resourceTemplates": []}
    elif name == "resources/read" and params.get("uri") in (UI, *PREVIOUS_UI):
        # Existing tabs may still request the old address. Only serve the new UI.
        value = {"contents": [dict(resource(), uri=params["uri"], text=view())]}
    elif name == "tools/call" and params.get("name") in ("show_progress", "refresh_progress") and params.get("arguments", {}) == {}:
        value = result()
    elif name == "tools/call" and params.get("name") == "open_progress_window" and params.get("arguments", {}) == {}:
        value = request_window()
    elif name in ("tools/call", "resources/read"):
        return dict(envelope, error={"code": -32602, "message": "Unsupported URI, tool or arguments"})
    else:
        return dict(envelope, error={"code": -32601, "message": "Method not found"})
    return dict(envelope, result=value)


def main():
    if sys.argv[1:] == ["--overlay-snapshot"]:
        # Native reader only. The MCP interface has no path or project argument.
        sys.stdout.buffer.write(json.dumps(snapshot(native=True),ensure_ascii=False).encode("utf-8"))
        return
    if sys.argv[1:] == ["--snapshot"]:
        sys.stdout.buffer.write(json.dumps(snapshot(), ensure_ascii=False).encode("utf-8"))
        return
    if sys.argv[1:] == ["--preview"]:
        data = snapshot()
        if "error" in data:
            sys.exit(data["error"])
        sys.stdout.buffer.write(view(data).encode("utf-8"))
        return
    if len(sys.argv) != 1:
        sys.exit("Expected --preview, --snapshot or no arguments.")
    for line in sys.stdin.buffer:
        try:
            response = rpc(json.loads(line))
        except (ValueError, RecursionError):
            response = {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "Parse error"}}
        if response is not None:
            sys.stdout.buffer.write(json.dumps(response, ensure_ascii=False, separators=(",", ":")).encode("utf-8") + b"\n")
            sys.stdout.buffer.flush()


if __name__ == "__main__":
    main()
