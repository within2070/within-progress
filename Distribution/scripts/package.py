"""Create and re-open the recipient-only ZIP from an explicit allowlist."""
from pathlib import Path,PurePosixPath
from html.parser import HTMLParser
from urllib.parse import unquote
import hashlib,json,os,plistlib,re,shutil,socket,stat,struct,subprocess,sys,tempfile,unicodedata,zipfile

ROOT=Path(__file__).resolve().parents[1]
DOCS=ROOT/'public'
NAME='Within-Progress-0.6.1-Share'
APP='macOS/安装项目进度.app'
INSIDE=APP+'/Contents/Helpers/Within Progress.app'
COMMON=('/Contents/Info.plist','/Contents/Resources/Within.icns','/Contents/_CodeSignature/CodeResources')
MAC_EXES=[APP+'/Contents/MacOS/WithinInstaller',INSIDE+'/Contents/MacOS/WithinProgress',INSIDE+'/Contents/Helpers/WithinService']
PROGRAMS=set(MAC_EXES+[b+s for b in (APP,INSIDE) for s in COMMON])
for family,ext in [('Windows','exe'),('Linux','run')]:
    for arch in ('x64','ARM64'):
        PROGRAMS.add(f'{family}/WithinProgress-{arch}.{ext}')
GUIDES={'先读我.html','使用说明.txt'}
NOTICES='Third-Party-Notices.txt'
SUMS='SHA256SUMS.txt'
ALLOWED=PROGRAMS|GUIDES|{NOTICES,SUMS}
def run(*cmd,**opts):
    return subprocess.run([str(s) for s in cmd],check=True,**opts)
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
def validate(condition,what):
    if not condition:raise ValueError(what)
def inventory(folder):
    tree={}
    for path in folder.rglob('*'):
        validate(not path.is_symlink(),'link in package')
        if not path.is_dir():
            validate(path.is_file(),'non-regular member')
            name=path.relative_to(folder).as_posix()
            validate(name in ALLOWED,'unexpected file '+name)
            tree[name]=path
    return tree
def license_file():
    root=Path(os.environ['GOROOT'])
    mods=Path(os.environ['GOPATH'])/'pkg/mod'
    entries=[('Go runtime and standard library',root/'LICENSE')]
    modules=json.loads(subprocess.check_output(['go','mod','edit','-json'],cwd=ROOT))
    for m in modules['Require']:
        dep=m['Path']+'@'+m['Version']
        entries.append((dep,mods/dep/'LICENSE'))
    text=['Within Progress 0.6.1 · Third-party software notices',
          'The following licenses apply to the listed components where included.']
    for name,p in entries:
        text.extend(['='*62,name,'-'*62,p.read_text().strip()])
    return '\n\n'.join(text)+'\n'
class Guide(HTMLParser):
    def handle_starttag(self,tag,attrs):
        validate(tag not in ('script','iframe','form','object','embed'),'unexpected active guide')
        for k,v in attrs:
            if k in ('src','href') and not v.startswith('#'):
                validate(unquote(v) in ALLOWED,'bad guide link '+v)
def check_private(tree):
    # These values are used solely for local checks and are not copied into the archive.
    project=ROOT.parent
    manifest=json.loads((project/'plugins/within-progress/plugin.json').read_bytes())
    markers={str(project),str(Path.home()),'/Users/','/private/tmp/','/private/var/folders/',
        socket.gethostname(),
        'within-progress-backup-0.', 'Project-Kit.zip','Within-Progress-0.6.1-Full.zip'}
    if re.fullmatch(r'within-progress-[\da-f]{12}',manifest['name']):
        markers.update([manifest['name'],manifest['name'].split('-')[-1]])
    if len(project.name)>=12 and project.name.lower()!='within-progress':
        markers.add(project.name)
    if len(Path.home().name)>=4:markers.add('/' + Path.home().name + '/')
    note=project/'PROGRESS.md'
    progress=note.read_text() if note.is_file() and not note.is_symlink() else ''
    for line in progress.splitlines():
        if line.startswith(('- [x] ','- [ ] ','- 20','| 当前任务','**总体完成','**总目标')) and len(line)>20:
            markers.add(line[:65])
    keys=set()
    for token in markers:
        if not token:continue
        for form in ('NFC','NFD'):
            for encoding in ('utf-8','utf-16le','utf-16be'):
                keys.add(unicodedata.normalize(form,token).encode(encoding).lower())
    needles=[k for k in keys if len(k)>=4]
    needles.sort(key=len,reverse=True)
    for name,f in tree.items():
        content=f.read_bytes().lower()
        validate(not any(k in content for k in needles),'private data check '+name)
        validate(not re.search(rb'(?:sk-(?:proj-)?[a-z0-9_-]{36,}|-----begin (?:rsa |ec |openssh )?private key-----)',content),'credential check '+name)

def validate_tree(root):
    files=inventory(root)
    validate(files.keys()==ALLOWED,'missing package files')
    check_private(files)
    parser=Guide()
    parser.feed(files['先读我.html'].read_text())
    parser.close()
    for rel,exe in files.items():
        if rel.endswith(('.exe','.run')):
            d=exe.read_bytes()
            arch='x64' if '-x64.' in rel else 'ARM64'
            if rel.endswith('.exe'):
                off=struct.unpack_from('<I',d,60)[0]
                machine=struct.unpack_from('<H',d,off+4)[0]
                subsystem=struct.unpack_from('<H',d,off+24+68)[0]
                validate(d[0:2]==b'MZ' and d[off:off+4]==b'PE\0\0' and machine=={'ARM64':0xaa64,'x64':0x8664}[arch]
                     and subsystem==2 and b'asInvoker' in d and b'requireAdministrator' not in d,rel)
            else:
                validate(d[:6]==b'\x7fELF\x02\x01' and struct.unpack_from('<H',d,18)[0]=={'ARM64':183,'x64':62}[arch],rel)
            validate(os.access(exe,os.X_OK),rel+' missing executable bit')
    for name in MAC_EXES:
        validate(os.access(files[name],os.X_OK),name)
        run('/usr/bin/lipo',files[name],'-verify_arch','arm64','x86_64')
    for app in (APP,INSIDE):
        info=plistlib.loads(files[app+'/Contents/Info.plist'].read_bytes())
        validate(info['CFBundleShortVersionString']=='0.6.1',app)
        run('/usr/bin/codesign','--verify','--strict','--deep',root/app)
    check=run('/usr/bin/shasum','-a','256','-c',SUMS,cwd=root,stdout=subprocess.PIPE)
    validate(check.stdout.count(b': OK')==len(ALLOWED)-1,'checksum mismatch')
    print('PASS',len(files),'allowlisted files. No private bindings, actual progress, machine identity, home paths, account files or nested archives.')
    print('PASS Universal macOS signature, both PE GUI / asInvoker and both ELF headers, modes and checksums.')
    return {name:(sha(path),stat.S_IMODE(path.stat().st_mode)) for name,path in files.items()}

def bundle(stage,out):
    validate(stage.name==NAME,'archive top-level name')
    for guide in GUIDES:
        shutil.copyfile(DOCS/guide,stage/guide)
    (stage/NOTICES).write_text(license_file())
    members=inventory(stage)
    (stage/SUMS).write_text(''.join(sha(p)+'  '+name+'\n' for name,p in sorted(members.items()) if name!=SUMS))
    source=validate_tree(stage)
    with zipfile.ZipFile(out,'x',compression=zipfile.ZIP_DEFLATED,compresslevel=9) as z:
        for name in sorted(source):
            path=stage/name
            info=zipfile.ZipInfo(NAME+'/'+name,(2026,12,27,0,0,0))
            info.create_system=3
            info.external_attr=(stat.S_IFREG|source[name][1])<<16
            z.writestr(info,path.read_bytes(),compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
    with zipfile.ZipFile(out) as z:
        validate(z.testzip() is None,'ZIP CRC')
        validate(len(z.infolist())==len(source)==len(set(n.casefold() for n in z.namelist())),'duplicate ZIP members')
        for item in z.infolist():
            path=PurePosixPath(item.filename)
            validate(not path.is_absolute() and path.parts[0]==NAME and '..' not in path.parts,'member path')
            key=path.relative_to(NAME).as_posix()
            validate(not item.extra and not item.comment and stat.S_ISREG(item.external_attr>>16),'hidden metadata')
            validate(source[key]==(hashlib.sha256(z.read(item)).hexdigest(),stat.S_IMODE(item.external_attr>>16)),'member mismatch')
    with tempfile.TemporaryDirectory() as td:
        run('/usr/bin/ditto','-x','-k',out,td)
        unpacked=Path(td)/NAME
        validate(source==validate_tree(unpacked),'extracted files differ')
        run('/usr/bin/python3','-I','-B',ROOT/'scripts/check_mac.py',unpacked/APP)
    print('PASS ZIP reopened with macOS ditto and tested from extracted files.')
    print(out.name,out.stat().st_size,sha(out))
if __name__=='__main__':
    bundle(Path(sys.argv[1]).resolve(),Path(sys.argv[2]).resolve())
