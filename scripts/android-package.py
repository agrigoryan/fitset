"""Build a JNI smoke APK, verify 16 KiB alignment, and run its worker fixture."""

import json
import os
import pathlib
import subprocess
import time
import zipfile

serial = os.environ.get("FITSET_ANDROID_SERIAL", "emulator-5554")
root = pathlib.Path(__file__).resolve().parents[1]
sdk = pathlib.Path.home() / "Library/Android/sdk"
out = root / "zig-out/android-app"
out.mkdir(exist_ok=True)
build_tools = sdk / "build-tools/36.0.0"
jar = sdk / "platforms/android-36/android.jar"
ndk = sorted((sdk / "ndk").glob("*"))[-1]
toolchain_bin = ndk / "toolchains/llvm/prebuilt/darwin-x86_64/bin"
cc = toolchain_bin / "aarch64-linux-android26-clang"


def run(*args):
    process = subprocess.run(
        [str(x) for x in args], cwd=root, capture_output=True, text=True
    )
    if process.returncode:
        print(process.stdout, process.stderr)
        process.check_returncode()
    return process


run(
    cc,
    "-fPIC",
    "-Iinclude",
    "-Dmain=fitset_fixture",
    "-c",
    "tests/model.c",
    "-o",
    out / "fixture.o",
)
run(
    cc,
    "-fPIC",
    "-Iinclude",
    "-Dmain=fitset_checkerboard",
    "-c",
    "examples/checkerboard.c",
    "-o",
    out / "wfc.o",
)
run(
    cc,
    "-shared",
    "examples/android/jni.c",
    out / "fixture.o",
    out / "wfc.o",
    "zig-out/packages/android-arm64/lib/libfitset.a",
    "-Wl,-z,max-page-size=16384",
    "-o",
    out / "libfitset_jni.so",
)
run(
    "javac",
    "-source",
    "8",
    "-target",
    "8",
    "-bootclasspath",
    jar,
    "-d",
    out,
    "examples/android/SmokeActivity.java",
)
classes = sorted((out / "com/fitset/smoke").glob("*.class"))
run(build_tools / "d8", "--lib", jar, "--min-api", "26", "--output", out, *classes)
run(
    build_tools / "aapt2",
    "link",
    "--manifest",
    "examples/android/AndroidManifest.xml",
    "-I",
    jar,
    "-o",
    out / "base.apk",
)
with zipfile.ZipFile(out / "base.apk", "a", compression=zipfile.ZIP_STORED) as apk:
    apk.write(out / "classes.dex", "classes.dex")
    apk.write(out / "libfitset_jni.so", "lib/arm64-v8a/libfitset_jni.so")
run(
    build_tools / "zipalign",
    "-f",
    "-P",
    "16",
    "4",
    out / "base.apk",
    out / "FitsetSmoke.apk",
)
key = out / "debug.keystore"
if not key.exists():
    run(
        "keytool",
        "-genkeypair",
        "-keystore",
        key,
        "-storepass",
        "android",
        "-keypass",
        "android",
        "-alias",
        "fitset",
        "-dname",
        "CN=Fitset Development",
        "-keyalg",
        "RSA",
        "-validity",
        "3650",
    )
run(
    build_tools / "apksigner",
    "sign",
    "--ks",
    key,
    "--ks-pass",
    "pass:android",
    "--key-pass",
    "pass:android",
    out / "FitsetSmoke.apk",
)
run(build_tools / "zipalign", "-c", "-P", "16", "4", out / "FitsetSmoke.apk")
headers = run(toolchain_bin / "llvm-readelf", "-lW", out / "libfitset_jni.so").stdout
loads = [line for line in headers.splitlines() if line.strip().startswith("LOAD")]
assert loads and all(int(line.split()[-1], 16) >= 16384 for line in loads)
run("adb", "-s", serial, "install", "--no-incremental", "-r", out / "FitsetSmoke.apk")
run("adb", "-s", serial, "shell", "am", "force-stop", "com.fitset.smoke")
run("adb", "-s", serial, "logcat", "-c")
run(
    "adb", "-s", serial, "shell", "am", "start", "-n", "com.fitset.smoke/.SmokeActivity"
)
deadline = time.monotonic() + 30
while True:
    log = run("adb", "-s", serial, "logcat", "-d", "-s", "FitsetSmoke:I", "*:S").stdout
    if "PASS" in log:
        break
    if time.monotonic() > deadline:
        raise RuntimeError("Android Activity did not report PASS: " + log)
    time.sleep(0.5)
result = {
    "executed": True,
    "runtime": "Android 16 ARM64 emulator",
    "log": log,
    "built": True,
    "apk_16k_alignment": True,
    "elf_loads": loads,
    "emulator_page_size": run(
        "adb", "-s", serial, "shell", "getconf", "PAGESIZE"
    ).stdout.strip(),
}
(root / "docs/evidence/android-app.json").write_text(
    json.dumps(result, indent=2) + "\n"
)
print(result)
