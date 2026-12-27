"""Validate the signed helper and its views off screen. No user settings or documents are changed."""
import json
from pathlib import Path
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'Tools/ProgressWindow'
TESTS = ROOT / 'Tests/Progress'
PLUGIN = ROOT / 'plugins/within-progress'
APP = PLUGIN / 'Within Progress.app'
BINARY = APP / 'Contents/MacOS/WithinProgress'


def check():
    run = lambda args: subprocess.run(args, cwd=ROOT, check=True, timeout=90)
    run(['/usr/bin/codesign','--verify','--strict',APP])
    run(['/usr/bin/plutil','-lint',APP/'Contents/Info.plist'])
    info=plistlib.loads((APP/'Contents/Info.plist').read_bytes())
    assert info['WithinPortableProject'] is True
    with tempfile.TemporaryDirectory(prefix='within-window-check-') as td:
        scratch=Path(td)
        note=scratch/'sample.json'
        import runpy
        parser=runpy.run_path(str(PLUGIN/'progress.py'))['parse']
        if (ROOT/'PROGRESS.md').is_file() and not (ROOT/'PROGRESS.md').is_symlink():
            data=subprocess.check_output(['/usr/bin/python3','-I','-B',PLUGIN/'progress.py','--snapshot'],cwd=ROOT)
        else:
            data=json.dumps(parser((TESTS/'fixtures/逐项示例.md').read_text(),general=True)).encode('utf-8')
        note.write_bytes(data)
        actual=json.loads(data)
        groups=actual['groups']
        assert actual['total']==sum(len(g['items']) for g in groups)
        assert actual['done']==sum(item['done'] for g in groups for item in g['items'])
        # A portable checkout or the isolated staging area might not be the target.
        if (ROOT/'PROGRESS.md').is_file() and not (ROOT/'PROGRESS.md').is_symlink():
            summary=subprocess.check_output([BINARY,'--check'],text=True,timeout=8)
            assert f"{actual['done']}/{actual['total']}" in summary
            print('Signed helper:',summary.strip())
        def compile_test(name,*sources):
            tool=scratch/name
            run(['/usr/bin/xcrun','swiftc','-swift-version','6','-warnings-as-errors',
                 *(['-Osize','-target',__import__('platform').machine()+'-apple-macosx14.0'] if name in ('WindowTests','Render','DrawRegression') else []),
                 '-module-cache-path',scratch/'cache',*[SOURCE/(s+'.swift') for s in sources],
                 TESTS/(name+'.swift'),'-o',tool])
            return tool
        run([compile_test('NativeTests','Progress','Layout'),APP/'Contents/Resources/progress.py'])
        run([compile_test('LeaseTests','Progress','Lease')])
        run([compile_test('LifecycleTests','ClientLifecycle')])
        run([compile_test('OrbitLayoutTests','OrbitLayout')])
        run([compile_test('OrbitPaintTests','Progress','Layout','Paint','Text','OrbitLayout','OrbitPaint')])
        routing=['Progress','Projects','CatalogMonitor','ProjectFeed']
        run([compile_test('ProjectTests',*routing),APP/'Contents/Resources/progress.py'])
        ui=[*routing,'Lease','Layout','Paint','Text','Views','Window','Settings','ClientLifecycle','LoginItem','OrbitLayout','OrbitPaint','OrbitView','DockPlacement']
        run([compile_test('DockTests',*ui)])
        run([compile_test('SettingsTests',*ui)])
        windows=compile_test('WindowTests',*ui)
        drawings=compile_test('DrawRegression','Progress','Layout','Paint','Text','Views')
        samples=[note]
        import runpy
        parse=runpy.run_path(str(PLUGIN/'progress.py'))['parse']
        for name in sorted((TESTS/'fixtures').glob('*.md')):
            sample=scratch/(name.stem+'.json')
            sample.write_text(json.dumps(parse(name.read_text(),general=True),ensure_ascii=False))
            samples.append(sample)
        for item in samples:
            run([windows,item])
        run([drawings,*samples])
        render=compile_test('Render','Progress','Layout','Paint','Text')
        for mode in ('light','dark'):
            target=scratch/(mode+'.png')
            run([render,note,target,mode,'projects'])
            assert target.read_bytes().startswith(b'\x89PNG') and target.stat().st_size>20000
        print('PASS · light and dark off-screen rendering, no visible windows')


if __name__=='__main__':
    check()
