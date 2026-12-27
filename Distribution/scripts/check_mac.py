"""Run the signed payload in a disposable home. No desktop, login change or model task."""
from pathlib import Path
import hashlib, json, os, signal, subprocess as sp, sys, tempfile

def host(env,home,a,b):
    p=sp.Popen(['codex','app-server','--listen','stdio://'],cwd=home,env=env,stdin=sp.PIPE,stdout=sp.PIPE,stderr=sp.DEVNULL,bufsize=0)
    seq=0
    def send(m):
        p.stdin.write(json.dumps(m).encode()+b'\n')
    def rpc(method,**params):
        nonlocal seq
        seq+=1
        send(dict(id=seq,method=method,params=params))
        for line in p.stdout:
            v=json.loads(line)
            if v.get('id')==seq:
                assert 'result' in v,v.get('error')
                return v['result']
        raise RuntimeError('Codex app-server unexpectedly closed')
    def thread(root):
        return rpc('thread/start',cwd=str(root),ephemeral=True,sandbox='read-only',approvalPolicy='never',useSearchMcp=False)['thread']['id']
    def read(tid,tool='show_progress'):
        v=rpc('mcpServer/tool/call',threadId=tid,server='within_progress_global',tool=tool,arguments={})
        assert not v.get('isError'),v.get('content')
        d=v['_meta']['withinProgress']
        assert 'groups' not in v['structuredContent']
        return d['projectName'],d['done'],d['total']
    try:
        rpc('initialize',clientInfo={'name':'share-validation','version':'1.0.0'},capabilities={'experimentalApi':True})
        send({'method':'initialized','params':{}})
        x=thread(a);y=thread(b)
        assert read(x)==(a.name,0,1) and read(y)==(b.name,1,2)
        (b/'PROGRESS.md').write_text('- [x] 确认\n')
        assert read(y,'refresh_progress')==(b.name,1,1) and read(x,'refresh_progress')==(a.name,0,1)
        ui=rpc('mcpServer/resource/read',threadId=x,server='within_progress_global',uri='ui://within-progress/strip-v3.html')['contents'][0]
        assert 'open_progress_window' in ui['text']
        print('PASS real Codex MCP in two project roots, panel and refresh, isolated HOME')
    finally:
        p.stdin.close()
        try:p.wait(6)
        except sp.TimeoutExpired:p.terminate();p.wait(3)

def validate(installer,w):
    payload=installer/'Contents/Helpers/Within Progress.app'
    src=payload/'Contents/Helpers/WithinService'
    home=w/"Test O'Connor 中文"
    codex=home/'.codex'
    codex.mkdir(parents=True)
    a=w/'项目 A';b=w/'项目 B'
    a.mkdir();b.mkdir()
    note=b/'PROGRESS.md'
    note.write_text('## 校对\n- [x] 完成一次\n- [ ] 等待第二次\n')
    original=(note.read_bytes(),note.stat().st_mtime_ns)
    env={'LANG':'en_US.UTF-8','HOME':str(home),'CODEX_HOME':str(codex),'TMPDIR':str(home),'PATH':os.environ['PATH']}
    def run(*args,cwd=home,run=src,fail=False):
        r=sp.run([run,*args],env=env,cwd=cwd,capture_output=True,text=True,timeout=30)
        assert (r.returncode!=0)==fail,(r.returncode,r.stdout,r.stderr)
        return r.stdout
    run('--check',fail=True)
    assert list(codex.iterdir())==[]
    config=codex/'config.toml'
    guide=codex/'AGENTS.md'
    own=codex/'within-progress-share'
    config.write_text(''.join('[projects.'+json.dumps(str(root),ensure_ascii=False)+']\ntrust_level="trusted"\n' for root in (a,b)))
    guide.write_text('# Existing local rules\nKeep this text.\n')
    before=(config.read_bytes(),guide.read_bytes())
    run('--install')
    expected=own/'plugins/within-progress/Within Progress.app'
    service=expected/'Contents/Helpers/WithinService'
    assert service.read_bytes()==src.read_bytes()
    assert b'--init' in guide.read_bytes() and b'--mcp' in config.read_bytes()
    assert str(service) in config.read_text()
    run('--check')
    def state():
        return {str(x.relative_to(codex)):(hashlib.sha256(x.read_bytes()).digest(),x.stat().st_mtime_ns) for x in codex.rglob('*') if x.is_file()}
    previous=state()
    run('--install')
    assert previous==state()
    run('--init',run=service,cwd=a)
    run('--init',run=service,cwd=b)
    assert original==(note.read_bytes(),note.stat().st_mtime_ns)
    assert json.loads(run('--snapshot',run=service,cwd=b))['done']==1
    assert json.loads(run('--snapshot',run=service,cwd=a))['done']==0
    (own/'PROGRESS.md').write_bytes(note.read_bytes())
    assert '1/2' in run('--check',run=expected/'Contents/MacOS/WithinProgress')
    run('--uninstall',fail=True)
    assert (own/'PROGRESS.md').read_bytes()==note.read_bytes()
    (own/'PROGRESS.md').unlink()
    print('PASS native reader, installation, reinstallation, rules, preservation and conflict refusal')
    if not os.environ.get('SKIP_HOST'):host(env,home,a,b)
    config.write_bytes(config.read_bytes()+b'\n# Keep post-install edits\n')
    run('--uninstall')
    assert not own.exists()
    assert config.read_bytes()==before[0]+b'\n# Keep post-install edits\n',config.read_text()[-250:]
    assert guide.read_bytes()==before[1]
    assert note.exists() and (a/'PROGRESS.md').exists()
    e=w/'empty'
    e.mkdir()
    env.update(HOME=str(e),CODEX_HOME=str(e/'.codex'))
    run('--install',cwd=e)
    run('--check',cwd=e)
    run('--uninstall',cwd=e)
    assert not (e/'.codex/config.toml').exists() and not (e/'.codex/AGENTS.md').exists()
    print('PASS removal with edits, clean install and removal, project notes retained')
if __name__=='__main__':
    signal.alarm(90)
    with tempfile.TemporaryDirectory(dir='/private/tmp') as td:
        validate(Path(sys.argv[1]).resolve(),Path(td))
