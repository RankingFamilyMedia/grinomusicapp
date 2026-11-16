"""Create a portable source ZIP, excluding local credentials and build products."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import hashlib

root=Path(__file__).resolve().parents[1]
output=root.parent/'GrinoBeats_App_Source.zip'
excluded_dirs={'__pycache__','.venv','var','demo-data','.dart_tool','build','.git','.gradle','.cxx','.idea','Pods','.symlinks','ephemeral'}
excluded_names={'.env','local.properties','demo-accounts.txt','Generated.xcconfig','flutter_export_environment.sh','key.properties'}
with ZipFile(output,'w',ZIP_DEFLATED) as archive:
    for path in sorted(root.rglob('*')):
        if not path.is_file() or path.is_symlink(): continue
        relative=path.relative_to(root)
        if any(part in excluded_dirs for part in relative.parts): continue
        if path.name in excluded_names or path.name.startswith('.flutter-plugins'): continue
        if path.suffix in {'.pyc','.jks','.keystore','.sqlite3','.apk','.aab','.ipa'}: continue
        archive.write(path,str(Path(root.name)/relative))
with ZipFile(output) as archive:
    if archive.testzip() is not None: raise RuntimeError('ZIP validation failed')
    count=len(archive.namelist())
print(f'{output}: {count} files, {output.stat().st_size} bytes')
print('SHA-256:',hashlib.sha256(output.read_bytes()).hexdigest())
