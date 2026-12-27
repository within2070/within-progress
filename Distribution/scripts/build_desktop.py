"""Rebuild Windows and Linux binaries. No installers run during packaging."""
import json,os,shutil,subprocess,sys,tempfile
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
def build(out):
    src=BASE.parent/'plugins/within-progress/view.html'
    assert src.read_bytes()==(BASE/'internal/service/panel.html').read_bytes()
    with tempfile.TemporaryDirectory() as td:
        stage=Path(td)
        for p in BASE.rglob('*.go'):
            if p.name.endswith('_test.go'):continue
            dest=stage/p.relative_to(BASE)
            dest.parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(p,dest)
        for rel in ('go.mod','go.sum','internal/service/panel.html'):
            shutil.copyfile(BASE/rel,stage/rel)
        icons=stage/'Within.iconset'
        subprocess.run(['/usr/bin/iconutil','-c','iconset',BASE.parent/'Tools/ProgressWindow/Icon/Within.icns','-o',icons],check=True)
        subprocess.run(['go-winres','simply','--arch','amd64,arm64','--out','share','--product-name','Within Progress',
            '--original-filename','WithinProgress.exe','--file-description','项目进度 · 全局安装','--file-version','0.6.1.0',
            '--product-version','0.6.1.0','--manifest','gui','--icon',icons/'icon_256x256.png'],cwd=stage,check=True)
        for platform in ('Windows','Linux'):
            target=out/platform;target.mkdir(parents=True,exist_ok=True)
            for arch,label in [('amd64','x64'),('arm64','ARM64')]:
                extensions={'Windows':'.exe','Linux':'.run'}
                binary=target/('WithinProgress-'+label+extensions[platform])
                flags='-s -w -buildid='+(' -H=windowsgui' if platform=='Windows' else '')
                env=dict(os.environ,CGO_ENABLED='0',GOOS=platform.lower(),GOARCH=arch)
                subprocess.run(['go','build','-mod=readonly','-trimpath','-buildvcs=false','-ldflags='+flags,
                    '-o',binary,'.'],cwd=stage,env=env,check=True)
                binary.chmod(0o755)
                print(platform,label,binary.stat().st_size,flush=True)

if __name__=='__main__':build(Path(sys.argv[1]).resolve())
