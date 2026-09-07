#!/usr/bin/env python3
import ctypes, pathlib, subprocess
root=pathlib.Path(__file__).resolve().parents[1]
out=root/'zig-out/smoke'; out.mkdir(parents=True,exist_ok=True)
lib=root/'zig-out/lib/libfitset.a'
source=out/'main.c'
source.write_text('#include "fitset.h"\nint main(void){return fitset_abi_version()!=1;}\n')
for language in ['c','c++']:
    exe=out/('smoke-'+language.replace('+','p'))
    subprocess.run(['clang','-x',language,'-Iinclude',str(source),'-x','none',str(lib),'-o',str(exe)],cwd=root,check=True)
    subprocess.run([str(exe)],check=True)
dll=root/'zig-out/shared/lib/libfitset.dylib'
assert ctypes.CDLL(str(dll)).fitset_abi_version()==1
(out/'main.go').write_text('package main\n/*\n#cgo CFLAGS: -I'+str(root/'include')+'\n#cgo LDFLAGS: '+str(lib)+'\n#include "fitset.h"\n*/\nimport "C"\nfunc main(){if C.fitset_abi_version()!=1 {panic("ABI")}}\n')
subprocess.run(['go','run',str(out/'main.go')],check=True)
java_home=pathlib.Path(subprocess.check_output(['/usr/libexec/java_home'],text=True).strip())
(out/'FitsetSmoke.java').write_text('class FitsetSmoke { static native int version(); public static void main(String[] a) { System.load(a[0]); if(version()!=1) throw new AssertionError(); }}\n')
(out/'jni.c').write_text('#include <jni.h>\n#include "fitset.h"\nJNIEXPORT jint JNICALL Java_FitsetSmoke_version(JNIEnv *e,jclass c){(void)e;(void)c;return fitset_abi_version();}\n')
subprocess.run([str(java_home/'bin/javac'),str(out/'FitsetSmoke.java')],check=True)
subprocess.run(['clang','-dynamiclib','-Iinclude','-I'+str(java_home/'include'),'-I'+str(java_home/'include/darwin'),str(out/'jni.c'),str(lib),'-o',str(out/'jni.dylib')],cwd=root,check=True)
subprocess.run([str(java_home/'bin/java'),'-cp',str(out),'FitsetSmoke',str(out/'jni.dylib')],check=True)
print('C, C++, Python ctypes, Go cgo, Java JNI: PASS')
