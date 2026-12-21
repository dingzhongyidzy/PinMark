"""From a clean checkout, run python Windows/package.py with .NET 10 and NSIS 3 on PATH."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

root = Path(__file__).resolve().parent
out = root / 'artifacts'
app = out / 'app'
setup = out / 'PinMark-0.6.2-Windows-x64-Setup.exe'
if app.exists():
    shutil.rmtree(app)
subprocess.run(['dotnet', 'publish', 'PinMark/PinMark.csproj', '-r', 'win-x64',
                '-c', 'Release', '--self-contained', 'true', '-o', str(app)],
               cwd=root, check=True)
assets = json.loads((root/'PinMark/obj/project.assets.json').read_text(encoding='utf-8-sig'))
packages = Path(next(iter(assets['packageFolders'])))
for name, license_name in [('microsoft.netcore.app.runtime.win-x64','LICENSE.TXT'),
                           ('microsoft.windowsdesktop.app.runtime.win-x64','LICENSE')]:
    framework = 'Microsoft.NETCore.App' if name.startswith('microsoft.netcore') else 'Microsoft.WindowsDesktop.App'
    runtime = json.loads((app/'PinMark.runtimeconfig.json').read_text())['runtimeOptions']['includedFrameworks']
    version = next(f['version'] for f in runtime if f['name']==framework)
    pack = packages/name/version
    for notice in pack.glob('*NOTICES*'):
        shutil.copyfile(notice,app/(name+'-NOTICES.txt'))
    shutil.copyfile(pack/license_name, app/(name+'-LICENSE.txt'))
# Never recursively delete a user-writable installation folder at uninstall.
commands=[]
for path in sorted(app.rglob('*'),key=lambda p:len(p.parts),reverse=True):
    rel=str(path.relative_to(app)).replace('/','\\')
    verb='RMDir' if path.is_dir() else 'Delete'
    commands.append(f'{verb} "$INSTDIR\\{rel}"')
(out/'uninstall-files.nsh').write_text('\n'.join(commands)+'\n',encoding='utf-8-sig')
nsis=os.environ.get('MAKENSIS') or shutil.which('makensis') or r'C:\Program Files (x86)\NSIS\makensis.exe'
subprocess.run([nsis,('/V2' if os.name=='nt' else '-V2'),'setup.nsi'],cwd=root,check=True)
digest=hashlib.sha256(setup.read_bytes()).hexdigest()
Path(str(setup)+'.sha256').write_text(f'{digest}  {setup.name}\n',encoding='ascii')
print(digest,setup.name)
