#!/usr/bin/env python3
"""Write the binary input both benches read: vocab strings + resolved merge ids.

Usage: gen_floor_bin.py <tokenizer.json> <floor.bin>

Layout (little endian):
    u32 vocab_count
    u32 merge_count
    vocab_count * (u32 byte_len, utf-8 bytes)   # index == token id
    merge_count * (u32 left_id, u32 right_id)   # rank == position
"""
import json
import struct
import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    source, target = Path(sys.argv[1]), Path(sys.argv[2])
    data = json.loads(source.read_text(encoding="utf-8"))
    vocab = data["model"]["vocab"]
    merges = data["model"]["merges"]

    by_id = [None] * len(vocab)
    for token, index in vocab.items():
        by_id[index] = token
    if any(token is None for token in by_id):
        raise SystemExit("vocab ids are not a dense 0..n-1 range")

    out = bytearray(struct.pack("<II", len(by_id), len(merges)))
    for token in by_id:
        encoded = token.encode("utf-8")
        out += struct.pack("<I", len(encoded)) + encoded
    missing = 0
    for pair in merges:
        left, right = pair.split(" ", 1) if isinstance(pair, str) else pair
        left_id, right_id = vocab.get(left), vocab.get(right)
        if left_id is None or right_id is None:
            missing += 1
            left_id = right_id = 0
        out += struct.pack("<II", left_id, right_id)

    target.write_bytes(out)
    print(
        f"wrote {target} ({target.stat().st_size} bytes, "
        f"vocab={len(by_id)}, merges={len(merges)}, unresolved={missing})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
