#!/usr/bin/env python3
"""macOS linked-host, full-export and complete browser asset accounting."""
import gzip,hashlib,json,pathlib,platform,re,subprocess
root=pathlib.Path(__file__).resolve().parents[1];out=root/'zig-out/measure';out.mkdir(parents=True,exist_ok=True)
(out/'empty.c').write_text('int main(void){return 0;}\n');reports=[]
def run(args):return subprocess.check_output([str(x) for x in args],cwd=root,text=True)
for profile in ['core','wfc-small','wfc-count']:
 for mode in ['ReleaseSafe','ReleaseSmall','ReleaseFast']:
    prefix=root/'zig-out/qualification'/profile/mode;static=out/profile/mode;static.mkdir(parents=True,exist_ok=True)
    run(['scripts/zig','build','--release='+mode.removeprefix('Release').lower(),'-Dprofile='+profile,'--prefix',static])
    for name,source,extra in [('empty',out/'empty.c',[]),('feature',root/('tests/model.c' if profile=='core' else 'examples/checkerboard.c'),[static/'lib/libfitset.a'])]:
        run(['clang','-Os','-Iinclude',source,*extra,'-Wl,-dead_strip','-o',static/name]);run(['strip','-S','-x',static/name])
    run([static/'feature'])
    assets={}
    for name in ['fitset.wasm','fitset.mjs','worker.mjs','fitset.d.ts']:
        path=prefix/'bin'/name;data=path.read_bytes()
        br=int(run(['node','-e',"const f=require('fs'),z=require('zlib');console.log(z.brotliCompressSync(f.readFileSync(process.argv[1]),{params:{[z.constants.BROTLI_PARAM_QUALITY]:11}}).length)",path]))
        assets[name]={'raw':len(data),'gzip':len(gzip.compress(data,mtime=0)),'brotli':br,'sha256':hashlib.sha256(data).hexdigest()}
    full=prefix/'lib/libfitset.dylib'
    expected=set(re.findall(r'\b(fitset_\w+)\(', ''.join((root/'include'/f).read_text() for f in ['fitset.h','fitset_wfc.h'])))
    actual=set(re.findall(r'\b_(fitset_\w+)\b',run(['nm','-gU',full])))
    assert expected==actual,(expected-actual,actual-expected)
    web=json.loads(run(['node','-e',"const f=require('fs');const m=new WebAssembly.Module(f.readFileSync(process.argv[1]));console.log(JSON.stringify({imports:WebAssembly.Module.imports(m),exports:WebAssembly.Module.exports(m)}))",prefix/'bin/fitset.wasm']))
    assert not web['imports']
    bridge=set(re.findall(r'pub export fn (fitset_\w+)',(root/'src/wasm.zig').read_text()))
    assert {x['name'] for x in web['exports'] if x['kind']=='function'}==expected|bridge
    exports=run(['nm','-gU',full]);deps=run(['otool','-L',full])
    unexpected=[line.split()[-1] for line in exports.splitlines() if line.split() and not line.split()[-1].startswith('_fitset_')]
    record={'profile':profile,'mode':mode,'empty_host_bytes':(static/'empty').stat().st_size,'feature_host_bytes':(static/'feature').stat().st_size,'native_increment_bytes':(static/'feature').stat().st_size-(static/'empty').stat().st_size,'full_export_shared_bytes':full.stat().st_size,'archive_bytes_not_embedded_size':(static/'lib/libfitset.a').stat().st_size,'assets':assets,'runtime_assets_totals':{k:sum(v[k] for name,v in assets.items() if name!='fitset.d.ts') for k in ['raw','gzip','brotli']},'shared_undefined_symbols':run(['nm','-u',full]),'host_sections':run(['size','-m',static/'feature']),'shared_dependencies':deps,'non_fitset_exports':unexpected}
    if profile=='wfc-small':assert record['native_increment_bytes']<=128*1024 and assets['fitset.wasm']['raw']<=256*1024
    reports.append(record);print(profile,mode,record['native_increment_bytes'],assets['fitset.wasm']['raw'],flush=True)
(root/'docs/evidence/footprint.json').write_text(json.dumps({'platform':platform.platform(),'zig':'0.16.0','cpu':'baseline','native_link':'Apple clang -Os, dead_strip, strip -S -x; libc in empty and feature host','compression':'gzip mtime=0; Node Brotli quality 11; estimates, no HTTP transfer claim','wasm_surface':web,'profiles':reports},indent=2)+'\n')
