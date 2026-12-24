#!/usr/bin/env python3
# metrics.py: print the signoff metrics of one OpenLane run (Phase 5, Vu Quoc Anh, SE203519)
# Usage: python3 scripts/metrics.py runs/<tag>
import json, sys, glob, os
run = sys.argv[1]
f = os.path.join(run, 'final', 'metrics.json')
if not os.path.exists(f):
    steps = sorted(glob.glob(os.path.join(run, '[0-9]*-*')), key=lambda p: int(os.path.basename(p).split('-')[0]))
    f = os.path.join(steps[-1], 'state_out.json')
    m = json.load(open(f))['metrics']
else:
    m = json.load(open(f))
rows = [('instances', 'design__instance__count'), ('utilization', 'design__instance__utilization'),
        ('die bbox (um)', 'design__die__bbox'), ('wirelength (um)', 'route__wirelength')]
for c in ['tt_025C_1v80', 'ss_100C_1v60', 'ff_n40C_1v95']:
    rows += [(f'setup WNS max_{c}', f'timing__setup__ws__corner:max_{c}'),
             (f'setup TNS max_{c}', f'timing__setup__tns__corner:max_{c}'),
             (f'hold WNS  min_{c}', f'timing__hold__ws__corner:min_{c}')]
rows += [('worst hold (all)', 'timing__hold__ws'), ('clock skew', 'clock__skew__worst_setup'),
         ('route DRC', 'route__drc_errors'), ('magic DRC', 'magic__drc_error__count'),
         ('klayout DRC', 'klayout__drc_error__count'), ('LVS errors', 'design__lvs_error__count'),
         ('antenna nets', 'antenna__violating__nets'), ('max slew vio', 'design__max_slew_violation__count'),
         ('max cap vio', 'design__max_cap_violation__count'), ('power total (W)', 'power__total')]
for name, k in rows:
    print(f'{name:24s} {m.get(k)}')
