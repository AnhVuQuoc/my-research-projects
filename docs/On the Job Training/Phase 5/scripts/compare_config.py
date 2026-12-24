#!/usr/bin/env python3
# =============================================================================
# compare_config.py: compare two flow configurations key by key, both ways
# Author : Vu Quoc Anh (SE203519)
# Usage  : python3 scripts/compare_config.py <A.json> <B.json>
#          A and B are both config files (before a run) or both resolved.json
#          files of two runs (after the runs). Paths are compared by file name.
# Output : one line per key that differs (or exists on one side only), then a
#          summary; exit code 1 if anything differs
# Rev 3.1: v1 looped only over the keys of our config.json and looked them up
#          in the other run, so 10 keys that only the _AG config set (resizer
#          corners, repair margins, excluded cells, pin order, ...) never
#          showed up. v2 takes the union of both key sets.
# =============================================================================
import json, os, sys


def norm(v):
    if isinstance(v, str):
        v = v.split('::')[-1]
        return os.path.basename(v) if '/' in v else v
    if isinstance(v, list):
        return [norm(x) for x in v]
    if isinstance(v, (int, float)) and not isinstance(v, bool):
        return float(v)
    return v


def main():
    if len(sys.argv) != 3:
        sys.exit('usage: compare_config.py <A.json> <B.json>')
    a = json.load(open(sys.argv[1]))
    b = json.load(open(sys.argv[2]))
    keys = sorted(set(a) | set(b))
    diff = 0
    for k in keys:
        if k == 'meta':
            continue
        va, vb = a.get(k, '<not set>'), b.get(k, '<not set>')
        if norm(va) != norm(vb):
            diff += 1
            print(f"DIFF {k:36s} A={str(va)[:70]}  B={str(vb)[:70]}")
    print(f"{len(keys)} keys, {diff} differ"
          + ("" if diff else ": same configuration"))
    sys.exit(1 if diff else 0)


if __name__ == '__main__':
    main()
