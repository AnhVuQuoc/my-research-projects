#!/usr/bin/env python3
# =============================================================================
# compare_rev3.py: the Rev 3 layout experiments (A: post route repair,
# B: always on ICG) in one table. Author: Vu Quoc Anh (SE203519)
# Usage: python3 scripts/compare_rev3.py [runs ...] > reports/compare_rev3.txt
# Needs reports/skew_<tag>_<tt|ss>.txt from scripts/run_clock_skew.sh
# =============================================================================
import json, re, sys, os
RUNS = sys.argv[1:] or ['run_r2_base', 'run_r3_a', 'run_r3_b', 'run_r3_ab', 'run_r3_abt',
                        'run_r3_bonly', 'run_r3_a20', 'run_r3_m40', 'run_r3_bl', 'run_r3_c16', 'run_r3_c12', 'run_r3',
                        'run_r3_p85', 'run_r3_o85']
DESC = {'run_r2_base':  'Rev 2 RTL, Rev 2 config',
        'run_r3_a':     'Rev 2 RTL + design repair after GRT 20 %, no timing repair after it',
        'run_r3_b':     'Rev 3 RTL (B), Rev 2 config            [pin swap bug: netlist wrong]',
        'run_r3_ab':    'Rev 3 RTL + design repair GRT 20 %      [pin swap bug: netlist wrong]',
        'run_r3_abt':   'Rev 3 RTL + design repair 20 % + timing [pin swap bug: netlist wrong]',
        'run_r3_bonly': 'Rev 3 RTL (B), Rev 2 config (config_r3_bonly.json), GLS PASS',
        'run_r3_a20':   'B + design repair after GRT 20 %, no timing repair after it',
        'run_r3_m40':   'B + design repair before CTS with 40 % margin',
        'run_r3_bl':    'B + CTS -balance_levels (no effect)',
        'run_r3_c16':   'B + A + CTS sink clusters 16 / 35 um',
        'run_r3_c12':   'B + A + CTS sink clusters 12 / 30 um',
        'run_r3':       'B + A: design repair after GRT 0 % + timing repair after GRT, GLS PASS',
        'run_r3_p85':   'run_r3 + PnR at 8.5 ns (signoff 10 ns)',
        'run_r3_o85':   'run_r3 + PnR at 8.5 ns + DELAY 2 synthesis + core util 50 (the _AG recipe)'}
SM = {}
def slewm(tag):
    f = f'reports/slew_margin_{tag}_ss.txt'
    if not os.path.exists(f):
        return '-'
    rows = [l.split() for l in open(f).read().splitlines()[2:]]
    return ' '.join(f'{r[2]}/{r[3]}' for r in rows)
def ffskew(tag, c):
    f = f'reports/skew_{tag}_{c}.txt'
    if not os.path.exists(f):
        return float('nan')
    m = re.search(r'Flip-flop to flip-flop skew.*?: ([\d.]+)', open(f).read())
    return float(m.group(1))
rows = []
for tag in RUNS:
    m = json.load(open(f'runs/{tag}/final/metrics.json'))
    ws = lambda s: min(v for k, v in m.items() if k.startswith('timing__setup__ws__corner:') and s in k)
    g = lambda p: [v for k, v in m.items() if k.startswith(p)]
    ss = ws('_ss_')
    rows.append((tag, ws('_tt_'), ss, 1000 / (10 - ss), ws('_ff_'), min(g('timing__hold__ws__corner:')),
                 ffskew(tag, 'tt'), ffskew(tag, 'ss'), m.get('antenna__violating__nets'),
                 max(g('design__max_slew_violation__count__corner')), max(g('design__max_cap_violation__count__corner')),
                 m['design__instance__area'], m['power__total'] * 1000))
print('Rev 3 layout experiments, OpenLane 2.0.0b17 (Vu Quoc Anh, SE203519)')
print('ss Fmax = 1000 / (10 - WNS_ss) MHz; skew = flip-flop to flip-flop (make skew), not the ICG gating check pair')
print()
h = f"{'run':13s}{'tt WNS':>8s}{'ss WNS':>8s}{'ss MHz':>8s}{'ff WNS':>8s}{'hold':>7s}{'skew tt':>8s}{'skew ss':>8s}{'ant':>5s}{'slew':>5s}{'cap':>5s}{'area um2':>10s}{'P mW*':>7s}  slew/cap pins >100,90,80,70 %"
print(h); print('-' * len(h))
for r in rows:
    print(f"{r[0]:13s}{r[1]:8.3f}{r[2]:8.3f}{r[3]:8.1f}{r[4]:8.3f}{r[5]:7.3f}{r[6]:8.3f}{r[7]:8.3f}{r[8]:5d}{r[9]:5d}{r[10]:5d}{r[11]:10.0f}{r[12]:7.2f}  {slewm(r[0])}")
print('\n* P = vectorless OpenLane estimate (10 % toggle guess), not the VCD power of section 11.9')
for t in RUNS:
    print(f'  {t:13s} {DESC.get(t, "")}')
