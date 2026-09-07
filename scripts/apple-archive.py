#!/usr/bin/env python3
"""Repack Zig archives using Apple's archiver; preserve 8-byte Mach-O alignment."""
import pathlib, subprocess, sys, tempfile
source=pathlib.Path(sys.argv[1]).resolve()
output=pathlib.Path(sys.argv[2]).resolve()
with tempfile.TemporaryDirectory(prefix='fitset-archive-') as tmp:
    subprocess.run(['/usr/bin/ar','-x',str(source)],cwd=tmp,check=True)
    objects=sorted(str(p) for p in pathlib.Path(tmp).glob('*.o'))
    for name in objects: pathlib.Path(name).chmod(0o600)
    if not objects: raise RuntimeError('archive contains no objects')
    subprocess.run(['/usr/bin/libtool','-static','-o',str(output),*objects],check=True)
