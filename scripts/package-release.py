#!/usr/bin/env python3
"""Prepare local review artifacts/checksums. Never tag, push or publish."""
import hashlib,json,pathlib,subprocess,zipfile
root=pathlib.Path(__file__).resolve().parents[1];out=root/'zig-out/release';out.mkdir(parents=True,exist_ok=True)
# Honor ignore rules, include newly authored files before a milestone commit.
paths=subprocess.check_output(['git','ls-files','--cached','--others','--exclude-standard','-z'],cwd=root).decode().split('\0')
archive=out/'fitset-0.1.0-source.zip'
with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
 for name in sorted(set(paths)):
  p=root/name
  if not name or not p.is_file():continue
  info=zipfile.ZipInfo('fitset/'+name,date_time=(2026,9,6,0,0,0));info.compress_type=zipfile.ZIP_DEFLATED
  info.external_attr=(0o100755 if p.stat().st_mode&0o111 else 0o100644)<<16
  z.writestr(info,p.read_bytes())
files=[archive]
for folder in ['zig-out/packages','zig-out/qualification']:
 for p in sorted((root/folder).rglob('*')):
  if p.is_file() and not any('previous-' in x for x in p.parts) and p.suffix in ['.a','.so','.dylib','.dll','.lib','.h','.wasm','.mjs','.ts','.cmake','.modulemap','.plist']:
   files.append(p)
manifest={str(p.relative_to(root)):{'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p in files}
(out/'checksums.json').write_text(json.dumps(manifest,indent=2)+'\n')
print(f'{archive}: {len(paths)-1} source entries; {len(manifest)} local artifacts checksummed; no publication')
