"""Build the project-local macOS accessory without launching it or installing a login item."""
import json
import os
from pathlib import Path
import plistlib
import runpy
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PLUGIN = ROOT / 'plugins' / 'within-progress'
SOURCE = PLUGIN / 'progress.py'
META = runpy.run_path(str(SOURCE))
BUNDLE = PLUGIN / META['APP']
EXE = 'WithinProgress'


def build():
    version = json.loads((PLUGIN / 'plugin.json').read_text())['version']
    if version != META['VERSION'] or f"version:'{version}'" not in (PLUGIN / 'view.html').read_text():
        raise ValueError('Plugin and panel versions must agree')
    if BUNDLE.is_symlink():
        raise ValueError('Refusing to replace linked application')
    if BUNDLE.exists():
        with (BUNDLE / 'Contents/Info.plist').open('rb') as fp:
            old=plistlib.load(fp)
        if old.get('CFBundleIdentifier') != META['APP_ID'] or old.get('CFBundleExecutable') != EXE:
            raise ValueError('Refusing to replace an unrelated application')
    with tempfile.TemporaryDirectory(prefix='within-window-build-',dir=ROOT) as work:
        folder = Path(work)
        app = folder / META['APP']
        mac = app / 'Contents/MacOS'
        resources = app / 'Contents/Resources'
        for d in [mac, resources]:
            d.mkdir(parents=True)
        env={**os.environ, 'CLANG_MODULE_CACHE_PATH': str(folder/'cache')}
        def run(cmd):
            subprocess.run(cmd,check=True,cwd=folder,env=env)
        compiler = ['/usr/bin/xcrun','swiftc','-swift-version','6','-warnings-as-errors',
                    '-target',__import__('platform').machine()+'-apple-macosx14.0','-module-cache-path',folder/'cache']
        run(compiler+['-parse-as-library','-Osize','-module-name','WithinProgress',
                      *sorted(HERE.glob('*.swift')),'-o',mac/EXE])
        if '--regenerate-icon' in sys.argv:
            icons=folder/'Within.iconset'
            icons.mkdir()
            run(compiler+[HERE/'Icon/main.swift','-o',folder/'make-icon'])
            run([folder/'make-icon',icons])
            run(['/usr/bin/iconutil','-c','icns','-o',folder/'Within.icns',icons])
            (folder/'Within.icns').replace(HERE/'Icon/Within.icns')
        shutil.copyfile(HERE/'Icon/Within.icns',resources/'Within.icns')
        shutil.copyfile(SOURCE,resources/'progress.py')
        info={
            'CFBundlePackageType':'APPL', 'CFBundleInfoDictionaryVersion':'6.0',
            'CFBundleExecutable':EXE, 'CFBundleIdentifier':META['APP_ID'],
            'CFBundleName':'Within Progress', 'CFBundleDisplayName':'项目进度',
            'CFBundleDevelopmentRegion':'zh_CN', 'CFBundleIconFile':'Within.icns',
            'CFBundleShortVersionString':version, 'CFBundleVersion':version,
            'LSMinimumSystemVersion':'14.0', 'NSHighResolutionCapable':True,
            'LSUIElement':True, 'NSPrincipalClass':'NSApplication',
            'NSDocumentsFolderUsageDescription':'仅在所选的本机项目中读取根目录的 PROGRESS.md，用于显示进度。',
            'WithinPortableProject':True
        }
        (app/'Contents/Info.plist').write_bytes(plistlib.dumps(info))
        run(['/usr/bin/codesign','--force','--sign','-','--timestamp=none',app])
        run(['/usr/bin/codesign','--verify','--strict',app])
        previous=folder/'previous.app'
        if BUNDLE.exists():
            BUNDLE.rename(previous)
        try:
            app.rename(BUNDLE)
        except BaseException:
            if previous.exists(): previous.rename(BUNDLE)
            raise
    print(f'Built {BUNDLE} · {version} (local ad hoc signature)')


if __name__=='__main__':
    build()
