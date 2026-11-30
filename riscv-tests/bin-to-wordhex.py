#!/usr/bin/env python3
"""Convert an objcopy binary into little-endian 32-bit readmemh words."""

from pathlib import Path
import sys


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: bin-to-wordhex.py INPUT.bin OUTPUT.hex", file=sys.stderr)
        return 2
    data = bytearray(Path(sys.argv[1]).read_bytes())
    data.extend(b"\0" * ((-len(data)) % 4))
    lines = []
    for offset in range(0, len(data), 4):
        lines.append(f"{int.from_bytes(data[offset:offset+4], 'little'):08x}\n")
    Path(sys.argv[2]).write_text("".join(lines), encoding="ascii")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

