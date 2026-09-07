#!/usr/bin/env python3
"""Exercise the same native lifecycle fixture through C, C++, ctypes, cgo and JNI."""

import ctypes
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parents[1]
out = root / "zig-out/smoke"
out.mkdir(parents=True, exist_ok=True)
lib = root / "zig-out/lib/libfitset.a"
fixture = out / "fixture.o"
subprocess.run(
    [
        "clang",
        "-Iinclude",
        "-Dmain=fitset_fixture",
        "-c",
        "tests/model.c",
        "-o",
        str(fixture),
    ],
    cwd=root,
    check=True,
)
source = out / "main.c"
source.write_text("""#include "fitset.h"

#ifdef __cplusplus
extern "C"
#endif
int fitset_fixture(void);

int main(void) {
    return fitset_abi_version() != 1 || fitset_fixture() != 0;
}
""")
for language in ["c", "c++"]:
    exe = out / ("smoke-" + language.replace("+", "p"))
    subprocess.run(
        [
            "clang",
            "-x",
            language,
            "-Iinclude",
            str(source),
            "-x",
            "none",
            str(fixture),
            str(lib),
            "-o",
            str(exe),
        ],
        cwd=root,
        check=True,
    )
    subprocess.run([str(exe)], check=True)
dll = root / "zig-out/shared/lib/libfitset.dylib"
assert ctypes.CDLL(str(dll)).fitset_abi_version() == 1
(out / "main.go").write_text(f"""package main

/*
#cgo CFLAGS: -I{root / "include"}
#cgo LDFLAGS: {fixture} {lib}
#include "fitset.h"
extern int fitset_fixture(void);
*/
import "C"

func main() {{
    if C.fitset_abi_version() != 1 || C.fitset_fixture() != 0 {{
        panic("ABI")
    }}
}}
""")
subprocess.run(["go", "run", str(out / "main.go")], check=True)
java_home = pathlib.Path(
    subprocess.check_output(["/usr/libexec/java_home"], text=True).strip()
)
(out / "FitsetSmoke.java").write_text("""class FitsetSmoke {
    static native int version();

    public static void main(String[] args) {
        System.load(args[0]);
        if (version() != 1) {
            throw new AssertionError();
        }
    }
}
""")
(out / "jni.c").write_text("""#include <jni.h>
#include "fitset.h"

extern int fitset_fixture(void);

JNIEXPORT jint JNICALL Java_FitsetSmoke_version(JNIEnv *env, jclass type) {
    (void)env;
    (void)type;
    return fitset_abi_version() == 1 && fitset_fixture() == 0;
}
""")
subprocess.run(
    [str(java_home / "bin/javac"), str(out / "FitsetSmoke.java")], check=True
)
subprocess.run(
    [
        "clang",
        "-dynamiclib",
        "-Iinclude",
        "-I" + str(java_home / "include"),
        "-I" + str(java_home / "include/darwin"),
        str(out / "jni.c"),
        str(fixture),
        str(lib),
        "-o",
        str(out / "jni.dylib"),
    ],
    cwd=root,
    check=True,
)
subprocess.run(
    [
        str(java_home / "bin/java"),
        "-cp",
        str(out),
        "FitsetSmoke",
        str(out / "jni.dylib"),
    ],
    check=True,
)
print("C, C++, Python ctypes, Go cgo, Java JNI: PASS")
