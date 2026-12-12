#!/usr/bin/env bash
set -e
/home/mytx/.swiftpm/swift-sdks/darwin.artifactbundle/toolset/bin/ld64.lld "$@"
OUT=""
prev=""
for arg in "$@"; do
  if [ "$prev" = "-o" ]; then
    OUT="$arg"
    break
  fi
  prev="$arg"
done
if [ -n "$OUT" ] && [ -f "$OUT" ]; then
  python3 - "$OUT" << 'PY'
import sys, struct
path = sys.argv[1]
data = bytearray(open(path, 'rb').read())
magic = struct.unpack_from('<I', data, 0)[0]
if magic == 0xFEEDFACF:
    _, _, _, _, ncmds, _, _, _ = struct.unpack_from('<8I', data, 0)
    off = 32
    changed = False
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from('<2I', data, off)
        if cmd == 0xC:
            str_off = struct.unpack_from('<I', data, off + 8)[0]
            name = data[off + str_off:off + cmdsize].split(b'\x00', 1)[0].decode('utf-8', 'ignore')
            if 'SwiftUICore' in name:
                struct.pack_into('<I', data, off, 0x80000018)
                changed = True
        off += cmdsize
    if changed:
        open(path, 'wb').write(data)
PY
fi
