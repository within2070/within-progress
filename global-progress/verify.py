"""Test real Codex in disposable HOME, with no accounts, model turns or GUI."""
from pathlib import Path
import json, os, signal, subprocess, sys, tempfile, time
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build

def verify(w, live):
    home = w/"home"
    codex = home/".codex"
    codex.mkdir(parents=True)
    installed = (Path.home()/".codex" if live else codex)/"within-progress"
    if not live:
        build.build(installed,installed)
    else:
        assert build.config(installed) in (installed.parent/"config.toml").read_text()
        assert (build.BASE/"guidance.md").read_text() in (installed.parent/"AGENTS.md").read_text()
    script = installed/"init_note.py"
    app = installed/build.PLUGIN/"Within Progress.app"
    subprocess.run(["/usr/bin/codesign","--verify","--strict",app], check=True)
    env={"LANG":"en_US.UTF-8","HOME":str(home),"CODEX_HOME":str(codex),"PATH":os.environ["PATH"],"TMPDIR":str(home)}
    a,b,c = [w/name for name in ["空白 项目","已有记录","链接测试"]]
    for d in (a,b,c):
        d.mkdir()
    def init(p,ok=True):
        r=subprocess.run(["/usr/bin/python3","-I","-B",script],cwd=p,env=env,capture_output=True)
        assert (r.returncode==0)==ok,r
    init(a)
    assert list(a.iterdir())==[a/"PROGRESS.md"]
    note=b/"PROGRESS.md"
    note.write_text("## 已有进度\n- [x] 验证甲\n- [ ] 验证乙\n")
    before=note.read_bytes(),note.stat().st_mtime_ns
    init(b)
    (c/"PROGRESS.md").symlink_to(note)
    init(c,False)
    assert before==(note.read_bytes(),note.stat().st_mtime_ns)
    print("PASS 新建、保留旧便签、拒绝符号链接")
    local=build.BASE.parent
    configured=(local/'.codex/config.toml').is_file() and (local/'PROGRESS.md').is_file()
    projects=[a,b]+([local] if configured else [])
    (codex/"config.toml").write_text(build.config(installed)+''.join('[projects.'+json.dumps(str(p),ensure_ascii=False)+']\ntrust_level="trusted"\n' for p in projects))
    proc=subprocess.Popen(["codex","app-server","--listen","stdio://"],env=env,cwd=home,
                          stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,bufsize=0)
    seq=0
    def send(data):
        proc.stdin.write(json.dumps(data).encode()+b"\n")
    def call(method,**params):
        nonlocal seq
        seq+=1
        send(dict(id=seq,method=method,params=params))
        for line in proc.stdout:
            event=json.loads(line)
            if event.get("id")==seq:
                assert "error" not in event, (method,event.get("error"))
                return event["result"]
            assert "id" not in event, event.get("method")
        raise RuntimeError("Codex app-server exited")
    def thread(path):
        return call("thread/start",cwd=str(path),ephemeral=True,sandbox="read-only",approvalPolicy="never",useSearchMcp=False)["thread"]["id"]
    def services(tid):
        return {s["name"]:s for s in call("mcpServerStatus/list",threadId=tid,detail="full")["data"]}
    def fetch(tid,tool="show_progress",server="within_progress_global"):
        response=call("mcpServer/tool/call",threadId=tid,server=server,tool=tool,arguments={})
        assert not response.get("isError"),response.get("content")
        data=response["_meta"]["withinProgress"]
        print(server, data["projectName"], data["done"], data["total"])
        return data["projectName"],data["done"],data["total"]
    try:
        print(call("initialize",clientInfo={"name":"progress-validation","version":"1.0.0"},
                        capabilities={"experimentalApi":True})["userAgent"])
        send({"method":"initialized","params":{}})
        ids=[]
        for p in projects:
            end=time.monotonic()+8
            while True:
                markets=call("plugin/list",cwds=[str(p)],marketplaceKinds=["local"])["marketplaces"]
                entries={q["id"] for m in markets for q in m["plugins"] if q["enabled"] and q["installed"]}
                if p!=local or any(e.startswith("within-progress-") for e in entries):
                    break
                assert time.monotonic()<end,(entries,[m["name"] for m in markets])
                time.sleep(.12)
            ids.append(thread(p))
        assert fetch(ids[0])==(a.name,0,1)
        assert fetch(ids[1])==(b.name,1,2)
        if configured:
            result=fetch(ids[2])
            assert result[0]==local.name and result==fetch(ids[2],server="within_progress")
        note.write_text("## 进展\n- [x] 完成\n")
        assert fetch(ids[1],"refresh_progress")== (b.name,1,1)
        assert fetch(ids[0],"refresh_progress")== (a.name,0,1)
        item=services(ids[0])["within_progress_global"]
        assert item["runtimeStatus"]=="connected"
        uri=item["tools"]["show_progress"]["_meta"]["ui"]["resourceUri"]
        page=call("mcpServer/resource/read",threadId=ids[0],server="within_progress_global",uri=uri)["contents"][0]
        assert page["text"]==(installed/build.PLUGIN/"view.html").read_text()
        print("PASS 全局插件、独立刷新和侧栏页面")
    finally:
        proc.stdin.close()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.terminate()
            proc.wait(timeout=4)

if __name__=="__main__":
    signal.alarm(40)
    with tempfile.TemporaryDirectory(dir="/private/tmp") as temp:
        verify(Path(temp),"--installed" in sys.argv)
