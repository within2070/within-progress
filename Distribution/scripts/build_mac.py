"""Make an offline universal installer. Only explicitly named outputs are staged."""
from pathlib import Path
import concurrent.futures, hashlib, json, os, plistlib, shutil, subprocess, sys, tempfile

ROOT=Path(__file__).resolve().parents[1]
PROJECT=ROOT.parent
SOURCE=PROJECT/'Tools/ProgressWindow'
VERSION=json.loads((PROJECT/'plugins/within-progress/plugin.json').read_bytes())['version']
assert VERSION=='0.6.1'
def run(*args,**opts):
    subprocess.run([str(a) for a in args],cwd=ROOT,check=True,**opts)

def build(output):
    app=output/'安装项目进度.app'
    payload=app/'Contents/Helpers/Within Progress.app'
    if app.exists():raise SystemExit('Choose a fresh build directory')
    for d in (app,payload):
        for folder in ('MacOS','Resources','Helpers'):
            (d/'Contents'/folder).mkdir(parents=True,exist_ok=True)
        shutil.copyfile(SOURCE/'Icon/Within.icns',d/'Contents/Resources/Within.icns')
    settings=plistlib.loads((SOURCE/'Info.plist').read_bytes())
    assert settings['CFBundleShortVersionString']==VERSION
    (payload/'Contents/Info.plist').write_bytes(plistlib.dumps(settings))
    outer=dict(CFBundlePackageType='APPL',CFBundleExecutable='WithinInstaller',
        CFBundleIconFile='Within.icns',CFBundleName='Within Progress Installer',
        CFBundleDisplayName='安装项目进度',CFBundleIdentifier='local.within.progress.share.installer',
        CFBundleVersion=VERSION,CFBundleShortVersionString=VERSION,
        CFBundleInfoDictionaryVersion='6.0',CFBundleDevelopmentRegion='zh_CN',
        LSMinimumSystemVersion='14.0',LSUIElement=True,NSHighResolutionCapable=True)
    (app/'Contents/Info.plist').write_bytes(plistlib.dumps(outer))
    binaries={'WithinProgress':payload/'Contents/MacOS/WithinProgress',
              'WithinService':payload/'Contents/Helpers/WithinService',
              'WithinInstaller':app/'Contents/MacOS/WithinInstaller'}
    with tempfile.TemporaryDirectory() as td:
        temp=Path(td)
        def slice(target):
            kind,cpu=target
            name=temp/(kind+'-'+cpu)
            if kind=='WithinService':
                env=dict(os.environ,CGO_ENABLED='0',GOOS='darwin',GOARCH={'arm64':'arm64','x86_64':'amd64'}[cpu])
                run('go','build','-trimpath','-buildvcs=false','-ldflags=-s -w -buildid=','-o',name,'.',env=env)
            else:
                swift=['/usr/bin/xcrun','swiftc','-swift-version','6','-parse-as-library','-Osize',
                       '-module-name',kind,'-target',cpu+'-apple-macosx14.0',
                       '-file-prefix-map',str(PROJECT)+'=.', '-debug-prefix-map',str(temp)+'=.',
                       '-module-cache-path',temp/('cache-'+cpu),'-warnings-as-errors']
                if kind=='WithinProgress':
                    run(*swift,'-D','WITHIN_DISTRIBUTION',*sorted(SOURCE.glob('*.swift')),'-o',name)
                else:run(*swift,ROOT/'macOS/Install.swift','-o',name)
            print('built',kind,cpu,flush=True)
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
            list(ex.map(slice,[(k,arch) for k in binaries for arch in ['arm64','x86_64']]))
        for kind,dest in binaries.items():
            run('/usr/bin/lipo','-create',temp/(kind+'-arm64'),temp/(kind+'-x86_64'),'-output',dest)
            dest.chmod(0o755)
            run('/usr/bin/lipo',dest,'-verify_arch','arm64','x86_64')
    for obj in (binaries['WithinService'],payload,app):
        run('/usr/bin/codesign','--force','--sign','-','--timestamp=none',obj)
        run('/usr/bin/codesign','--verify','--deep','--strict',obj)
    print('Verified macOS universal binaries and both app signatures')

if __name__=='__main__':
    build(Path(sys.argv[1]).resolve())
