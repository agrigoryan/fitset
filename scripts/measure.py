#!/usr/bin/env python3
"""Local macOS linked-artifact measurements; archive size is not embedded size."""
import gzip,json,pathlib,subprocess
root=pathlib.Path(__file__).resolve().parents[1];out=root/'zig-out/measure';out.mkdir(parents=True,exist_ok=True)
(out/'empty.c').write_text('int main(void){return 0;}\n')
for name,source,extra in [('empty',out/'empty.c',[]),('wfc',root/'examples/checkerboard.c',[str(root/'zig-out/lib/libfitset.a')])]:
    subprocess.run(['clang','-Os','-Iinclude',str(source),*extra,'-Wl,-dead_strip','-o',str(out/name)],cwd=root,check=True)
    subprocess.run(['strip','-S','-x',str(out/name)],check=True)
subprocess.run([str(out/'wfc')],check=True,capture_output=True)
wasm=(root/'zig-out/bin/fitset.wasm').read_bytes()
report={'platform':'macOS ARM64','zig':'0.16.0','optimization':'ReleaseSafe','profile':'wfc-small',
        'empty_host_bytes':(out/'empty').stat().st_size,'feature_host_bytes':(out/'wfc').stat().st_size,
        'native_increment_bytes':(out/'wfc').stat().st_size-(out/'empty').stat().st_size,
        'raw_wasm_bytes':len(wasm),'gzip_wasm_bytes':len(gzip.compress(wasm,mtime=0)),
        'full_export_shared_bytes':(root/'zig-out/shared/lib/libfitset.dylib').stat().st_size,
        'notes':'Local measurements only; JS/worker assets and runtime study follow in M6/M8.'}
(root/'docs/evidence/footprint.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
