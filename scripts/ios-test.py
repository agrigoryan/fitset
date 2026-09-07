"""Run an already-built Swift consumer in an explicitly selected iOS simulator.

Build first: zig build build-ios-consumer --release=safe -Dprofile=wfc-count
This script does not build, boot, shut down, or modify simulator configuration.
"""

import argparse
import json
import os
import pathlib
import subprocess


def main():
    root = pathlib.Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulator", default=os.environ.get("FITSET_IOS_SIMULATOR"))
    parser.add_argument(
        "--consumer",
        type=pathlib.Path,
        default=root / "zig-out/packages/ios-simulator/swift-consumer",
    )
    args = parser.parse_args()
    simulator = args.simulator
    if not simulator:
        saved = root / "zig-out/simulator-id"
        if saved.exists():
            simulator = saved.read_text().strip()
    if not simulator:
        parser.error("pass --simulator UDID or set FITSET_IOS_SIMULATOR")
    if not args.consumer.is_file():
        parser.error("consumer missing; run zig build build-ios-consumer first")

    process = subprocess.run(
        ["xcrun", "simctl", "spawn", simulator, str(args.consumer.resolve())],
        capture_output=True,
        text=True,
    )
    result = {
        "executed": process.returncode == 0,
        "simulator": simulator,
        "consumer": "Swift importing XCFramework headers and executing C lifecycle fixture",
        "output": process.stdout + process.stderr,
    }
    (root / "docs/evidence/ios-simulator.json").write_text(
        json.dumps(result, indent=2) + "\n"
    )
    print(json.dumps(result, indent=2))
    process.check_returncode()


if __name__ == "__main__":
    main()
