"""Render the GitHub guide on macOS using the fictional editor note and local UI code."""
import json
from pathlib import Path
import runpy
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[2]
SWIFT=ROOT/'Tools/ProgressWindow'
TEST=ROOT/'Tests/Progress'
DOCS=ROOT/'docs'
def render():
    parser=runpy.run_path(str(ROOT/'plugins/within-progress/progress.py'))['parse']
    note=parser((DOCS/'editor-example.md').read_text(encoding='utf-8'),general=True)
    assert (note['done'],note['total'])==(5,8) and note['groups'][0]['items'][3]['id']=='A04'
    with tempfile.TemporaryDirectory() as d:
        temp=Path(d)
        f=temp/'sample.json'
        f.write_text(json.dumps(note,ensure_ascii=False))
        for kind in ('GuidePreview','PanelPreview'):
            sources=['Progress']
            if kind=='GuidePreview':
                sources+=['Layout','Paint','Text','OrbitLayout','OrbitPaint']
            exe=temp/kind
            subprocess.run(['/usr/bin/xcrun','swiftc','-swift-version','6','-module-cache-path',temp/'cache',
                            *(SWIFT/(s+'.swift') for s in sources),TEST/(kind+'.swift'),'-o',exe],
                           cwd=ROOT,check=True,timeout=120)
            subprocess.run([exe,DOCS if kind=='GuidePreview' else ROOT,f],cwd=ROOT,check=True,timeout=30)
        for view in ('guide','panel','checklist'):
            for theme in ('light','dark'):
                image=DOCS/(view+'-'+theme+'.png')
                assert image.stat().st_size>10000 and image.read_bytes().startswith(b'\x89PNG')
if __name__=='__main__':render()
