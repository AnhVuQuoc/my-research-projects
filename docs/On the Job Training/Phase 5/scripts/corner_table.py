#!/usr/bin/env python3
# =============================================================================
# corner_table.py: timing by corner after routing, with Fmax (Phase 5)
# Author : Vu Quoc Anh (SE203519)
# Usage  : python3 scripts/corner_table.py runs/<tag> [period_ns]
# Reads the run metrics (final/metrics.json, or the last step if the flow
# stopped at a check) and prints, for the 9 STA corners (min / nom / max RC
# times tt / ss / ff), setup WNS and TNS, hold WNS, clock skew and
#     Fmax = 1000 / (T - setup WNS)   MHz
# (the clock period at which setup WNS would be exactly 0 on this layout).
# Rev 3.1: two more columns, max slew and max capacitance violations of the
# corner (LibreLane 3 reports them only at the ss corners for this chip).
# =============================================================================
import glob, json, os, sys

run = sys.argv[1]
T = float(sys.argv[2]) if len(sys.argv) > 2 else 10.0
f = os.path.join(run, 'final', 'metrics.json')
if os.path.exists(f):
    m = json.load(open(f))
else:
    steps = sorted(glob.glob(os.path.join(run, '[0-9]*-*')), key=lambda p: int(os.path.basename(p).split('-')[0]))
    m = json.load(open(os.path.join(steps[-1], 'state_out.json')))['metrics']

print(f'Timing after routing by corner (ns), clock period {T:.2f} ns ({1000 / T:.0f} MHz)')
print(f'{"corner":20s} {"setup WNS":>10s} {"setup TNS":>10s} {"hold WNS":>9s} {"skew":>7s} {"Fmax MHz":>9s} {"slew":>5s} {"cap":>4s}')
for proc in ['tt_025C_1v80', 'ff_n40C_1v95', 'ss_100C_1v60']:
    for rc in ['nom', 'min', 'max']:
        c = f'{rc}_{proc}'
        ws = m.get(f'timing__setup__ws__corner:{c}')
        if ws is None:
            continue
        ts = m.get(f'timing__setup__tns__corner:{c}', 0.0)
        wh = m.get(f'timing__hold__ws__corner:{c}', 0.0)
        sk = m.get(f'clock__skew__worst_setup__corner:{c}', 0.0)
        sl = m.get(f'design__max_slew_violation__count__corner:{c}', '-')
        cp = m.get(f'design__max_cap_violation__count__corner:{c}', '-')
        print(f'{c:20s} {ws:10.3f} {ts:10.3f} {wh:9.3f} {sk:7.3f} {1000.0 / (T - ws):9.1f} {sl:>5} {cp:>4}')
print('(skew column: worst pair of any check, includes the SDC uncertainty and the ICG gating check; flip-flop skew: make skew)')
