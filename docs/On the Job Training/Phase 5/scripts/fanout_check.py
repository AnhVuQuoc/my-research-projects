#!/usr/bin/env python3
# =============================================================================
# fanout_check.py: list the max fanout violations of a run and tell why each
#                  one is there (Rev 2, rewritten in Rev 3.1 patch 18)
# Author : Vu Quoc Anh (SE203519)
# -----------------------------------------------------------------------------
# The course SDC (P5 Lab Manual, Part L, "6. Design rules") sets
# set_max_fanout 10 [current_design]: "No gate output drives more than 10
# inputs (the layout tool adds buffers)". As written, the rule covers every
# gate, clock buffers included. The resizer repairs data nets only, CTS builds
# the clock tree with its own clustering, and antenna repair adds diodes after
# both, so violations can come from three places. This script reads the
# signoff STA list (checks.rpt), and for each pin prints the driver cell, the
# number of logic loads and of antenna diodes, and the kind of net:
#   data          a net the resizer should have buffered
#   clock root    clkbuf_0_*: the top of an H-tree, drives the next level
#   clock level   clkbuf_<n>_*: an inner H-tree buffer
#   clock leaf    clkbuf_leaf_*: drives one cluster of flip-flops
#   clock other   delay buffers of the latency balancing, ICG outputs
# Usage : python3 scripts/fanout_check.py runs/<tag>
# =============================================================================
import glob, os, re, sys
from collections import defaultdict

run = sys.argv[1]
rpts = sorted(glob.glob(os.path.join(run, '*-openroad-stapostpnr', '*', 'checks.rpt')))
if not rpts:
    raise SystemExit('no signoff STA checks.rpt in ' + run)
text = open(rpts[-1]).read()
sec = text.split('max fanout', 1)[1] if 'max fanout' in text else ''
rows = re.findall(r'^(\S+)\s+(\d+)\s+(\d+)\s+(-?\d*)\s*\(VIOLATED\)', sec, re.M)

# netlist: instance -> (cell, pin text), and net -> list of load cells
nl = os.path.join(run, 'final', 'nl', 'risc8_soc_top.nl.v')
insts = re.findall(r'\n\s*(sky130_\w+)\s+(\S+)\s*\((.*?)\);', open(nl).read(), re.S) if os.path.exists(nl) else []
clean = lambda s: s.strip().lstrip('\\').strip()          # escaped names: "\u_soc.x " -> "u_soc.x"
byname = {clean(n): (c, b) for c, n, b in insts}
loads = defaultdict(list)
for c, n, b in insts:
    for port, net in re.findall(r'\.(\w+)\(\s*([^)]*?)\s*\)', b):
        if port not in ('X', 'Y', 'Q', 'Q_N', 'GCLK', 'Z'):
            loads[clean(net)].append(c)


def kind(inst, net):
    if re.match(r'clkbuf_0_', inst):
        return 'clock root'
    if re.match(r'clkbuf_leaf_', inst):
        return 'clock leaf'
    if re.match(r'clkbuf_\d+_', inst):
        return 'clock level'
    if re.match(r'(clkbuf_|clkload|delaybuf|clkdly)', inst) or 'clk' in net:
        return 'clock other'
    return 'data'


table = []
for pin, limit, fanout, _ in rows:
    inst, port = pin.rsplit('/', 1)
    cell, body = byname.get(inst, ('?', ''))
    m = re.search(r'\.' + port + r'\(\s*([^)]*?)\s*\)', body)
    net = clean(m.group(1)) if m else ''
    ld = loads.get(net, [])
    d = sum('diode' in c for c in ld)
    table.append((kind(inst, net), pin, cell.replace('sky130_fd_sc_hd__', ''), int(fanout), len(ld) - d, d))

print(f'{run}: {len(rows)} max fanout violations (limit 10, SDC set_max_fanout)')
order = ['data', 'clock root', 'clock level', 'clock leaf', 'clock other']
for k in order:
    sel = [t for t in table if t[0] == k]
    if not sel:
        continue
    diode_only = sum(1 for t in sel if t[4] <= 10)
    print(f'  {k:12s}: {len(sel):3d}  largest fanout {max(t[3] for t in sel)},'
          f' {diode_only} would pass without their antenna diodes')
print('  pin                                   cell        fanout  logic  diode  kind')
for t in sorted(table, key=lambda t: (order.index(t[0]), -t[3]))[:60]:
    print(f'  {t[1]:37s} {t[2]:11s} {t[3]:6d} {t[4]:6d} {t[5]:6d}  {t[0]}')
if len(table) > 60:
    print(f'  ... {len(table) - 60} more')
