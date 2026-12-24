#!/usr/bin/env python3
# =============================================================================
# pin_swap_check.py: find input pins swapped between two netlists and check
# with the cell function from the liberty file whether the logic changed
# Author : Vu Quoc Anh (SE203519)
# Usage  : python3 scripts/pin_swap_check.py <netlist before> <netlist after> [liberty]
#          e.g. runs/<tag>/*-openroad-cts/risc8_soc_top.nl.v and
#               runs/<tag>/final/nl/risc8_soc_top.nl.v
# Why    : OpenROAD 2023-07 repair_timing swapped A_N and B of and2b cells.
#          X = !A_N & B is not symmetric in A_N and B, so the logic changed,
#          and LVS cannot see it (layout and netlist agree). A swap of two
#          pins that play the same role (A1 and A2 of a21o, A_N and B_N of
#          and4bb) is legal. This script evaluates the cell function for every
#          input pattern with the two pins exchanged.
# Output : one line per swap that changes the logic, then a summary line;
#          exit code 1 if the logic changed
# Rev 3.1: v1 flagged every swap that touched a pin named *_N, which also
#          flagged legal swaps of two inverted pins. Now decided by the function.
# =============================================================================
import glob, itertools, os, re, sys

INST = re.compile(r'^\s*(sky130_\w+)\s+(\\?\S+)\s*\((.*?)\);', re.S | re.M)
PIN = re.compile(r'\.(\w+)\s*\(\s*([^()]*?)\s*\)')


def load(fn):
    cells = {}
    for m in INST.finditer(open(fn).read()):
        cells[m.group(2)] = (m.group(1), dict(PIN.findall(m.group(3))))
    return cells


def find_lib(arg):
    """liberty path: argument, $LIBDIR, $PDK_ROOT/sky130A, then a search under
    $PDK_ROOT and ~/.ciel (ciel keeps versions in ~/.ciel/ciel/sky130/versions/<hash>/)"""
    if arg:
        return arg
    name = 'sky130_fd_sc_hd__tt_025C_1v80.lib'
    if os.environ.get('LIBDIR') and os.path.isfile(os.path.join(os.environ['LIBDIR'], name)):
        return os.path.join(os.environ['LIBDIR'], name)
    rel = os.path.join('sky130A', 'libs.ref', 'sky130_fd_sc_hd', 'lib', name)
    roots = [os.environ.get('PDK_ROOT', ''), os.path.expanduser('~/.ciel'), '/opt/pdk/share/pdk']
    for r in roots:
        if not r or not os.path.isdir(r):
            continue
        if os.path.isfile(os.path.join(r, rel)):
            return os.path.join(r, rel)
        for dirpath, dirs, files in os.walk(r, followlinks=True):
            if dirpath.count(os.sep) - r.count(os.sep) > 10:
                dirs[:] = []
                continue
            if name in files and dirpath.endswith(os.path.join('sky130A', 'libs.ref', 'sky130_fd_sc_hd', 'lib')):
                return os.path.join(dirpath, name)
    return None


def lib_functions(path, wanted):
    """cell name -> {output pin: function string}, only for cells in wanted"""
    funcs = {}
    text = open(path).read()
    for m in re.finditer(r'cell\s*\(\s*"?(\w+)"?\s*\)\s*\{', text):
        name = m.group(1)
        if name not in wanted:
            continue
        nxt = text.find('\n    cell (', m.end())
        body = text[m.end(): nxt if nxt > 0 else len(text)]
        outs = {}
        for pm in re.finditer(r'pin\s*\(\s*"?(\w+)"?\s*\)\s*\{', body):
            seg = body[pm.end(): pm.end() + 4000]
            fm = re.search(r'(?<!_)function\s*:\s*"([^"]+)"', seg.split('pin (')[0])
            if fm:
                outs[pm.group(1)] = fm.group(1)
        funcs[name] = outs
    return funcs


def parse(expr):
    """Liberty boolean expression -> nested tuples. Precedence (high to low):
    ! and postfix ', ^, & (or * or a space), | (or +)."""
    toks = re.findall(r"[A-Za-z_]\w*|[!&|^()*+']|[01]", expr)
    pos = [0]

    def peek():
        return toks[pos[0]] if pos[0] < len(toks) else None

    def take():
        pos[0] += 1
        return toks[pos[0] - 1]

    def p_or():
        n = p_and()
        while peek() in ('|', '+'):
            take()
            n = ('|', n, p_and())
        return n

    def p_and():
        n = p_xor()
        while peek() in ('&', '*') or (peek() not in (None, ')', '|', '+', '^', "'")):
            if peek() in ('&', '*'):
                take()
            n = ('&', n, p_xor())
        return n

    def p_xor():
        n = p_not()
        while peek() == '^':
            take()
            n = ('^', n, p_not())
        return n

    def p_not():
        if peek() == '!':
            take()
            return ('!', p_not())
        t = take()
        n = p_or() if t == '(' else (int(t) if t in ('0', '1') else t)
        if t == '(':
            take()                       # ')'
        while peek() == "'":
            take()
            n = ('!', n)
        return n

    return p_or()


def ev(n, env):
    if isinstance(n, int):
        return n
    if isinstance(n, str):
        return env[n]
    if n[0] == '!':
        return 1 - ev(n[1], env)
    a, b = ev(n[1], env), ev(n[2], env)
    return a & b if n[0] == '&' else (a | b if n[0] == '|' else a ^ b)


def changes_logic(func_by_out, p, q):
    pins = sorted(set(re.findall(r'[A-Za-z_]\w*', ' '.join(func_by_out.values()))))
    if p not in pins or q not in pins:
        return None                      # unknown: pin not in a function
    codes = {o: parse(f) for o, f in func_by_out.items()}
    for vals in itertools.product((0, 1), repeat=len(pins)):
        env = dict(zip(pins, vals))
        sw = dict(env)
        sw[p], sw[q] = env[q], env[p]
        for c in codes.values():
            if ev(c, env) != ev(c, sw):
                return True
    return False


def main():
    if len(sys.argv) < 3:
        sys.exit('usage: pin_swap_check.py <netlist before> <netlist after> [liberty]')
    a, b = load(sys.argv[1]), load(sys.argv[2])
    swaps = []
    for name, (ca, pa) in a.items():
        if name not in b:
            continue
        cb, pb = b[name]
        for p, q in itertools.combinations(sorted(pa), 2):
            if p in pb and q in pb and pa[p] == pb[q] and pa[q] == pb[p] and pa[p] != pa[q]:
                swaps.append((name, ca, cb, p, q, pa[p], pa[q]))
    lib = find_lib(sys.argv[3] if len(sys.argv) > 3 else None)
    if not lib:
        print('WARNING: sky130_fd_sc_hd liberty not found, give its path as the third argument')
    funcs = lib_functions(lib, {s[2] for s in swaps}) if lib else {}
    bad = unknown = 0
    for name, ca, cb, p, q, n1, n2 in swaps:
        verdict = changes_logic(funcs[cb], p, q) if funcs.get(cb) else None
        if verdict is None:
            unknown += 1
            print(f"UNKNOWN {name} {ca} -> {cb}: {p}<->{q} (no liberty function)")
        elif verdict:
            bad += 1
            print(f"WRONG   {name} {ca} -> {cb}: {p}<->{q} ({n1}, {n2})")
    print(f"{len(swaps)} pin swaps, {bad} change the logic, {unknown} not checked: "
          + ("logic CHANGED" if bad else ("logic kept" if not unknown else "check the UNKNOWN lines")))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
