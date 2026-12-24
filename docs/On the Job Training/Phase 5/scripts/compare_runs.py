#!/usr/bin/env python3
# =============================================================================
# compare_runs.py: side by side signoff metrics of several OpenLane runs
# Author : Vu Quoc Anh (SE203519)
# Usage  : python3 scripts/compare_runs.py runs/<a> runs/<b> ...  [--md]
# =============================================================================
import json, sys, os
args = [a for a in sys.argv[1:] if not a.startswith('--')]
md = '--md' in sys.argv
rows = [
    ('Instances (std cells)',   'design__instance__count__stdcell', '{:.0f}'),
    ('Hold buffers',            'design__instance__count__hold_buffer', '{:.0f}'),
    ('Setup buffers',           'design__instance__count__setup_buffer', '{:.0f}'),
    ('Cell area (um2)',         'design__instance__area__stdcell', '{:.1f}'),
    ('Utilization',             'design__instance__utilization', '{:.3f}'),
    ('Wirelength (um)',         'route__wirelength', '{:.0f}'),
    ('Setup WNS tt (ns)',       'timing__setup__ws__corner:max_tt_025C_1v80', '{:.3f}'),
    ('Setup WNS ss (ns)',       'timing__setup__ws__corner:max_ss_100C_1v60', '{:.3f}'),
    ('Setup TNS ss (ns)',       'timing__setup__tns__corner:max_ss_100C_1v60', '{:.3f}'),
    ('Setup WNS ff (ns)',       'timing__setup__ws__corner:max_ff_n40C_1v95', '{:.3f}'),
    ('Hold WNS tt (ns)',        'timing__hold__ws__corner:min_tt_025C_1v80', '{:.3f}'),
    ('Hold WNS ss (ns)',        'timing__hold__ws__corner:min_ss_100C_1v60', '{:.3f}'),
    ('Hold WNS ff (ns)',        'timing__hold__ws__corner:min_ff_n40C_1v95', '{:.3f}'),
    ('Clock skew tt (ns)',      'clock__skew__worst_setup__corner:max_tt_025C_1v80', '{:.3f}'),
    ('Power total tt (mW)',     'power__total', 'mW'),
    ('IR drop worst (mV)',      'ir__drop__worst', 'mV'),
    ('Antenna nets',            'antenna__violating__nets', '{:.0f}'),
    ('Max fanout violations',   'design__max_fanout_violation__count', '{:.0f}'),
    ('Max slew violations ss',  'design__max_slew_violation__count__corner:max_ss_100C_1v60', '{:.0f}'),
    ('Max cap violations ss',   'design__max_cap_violation__count__corner:max_ss_100C_1v60', '{:.0f}'),
    ('Lint warnings',           'design__lint_warning__count', '{:.0f}'),
    ('Route DRC',               'route__drc_errors', '{:.0f}'),
    ('Magic DRC',               'magic__drc_error__count', '{:.0f}'),
    ('LVS errors',              'design__lvs_error__count', '{:.0f}'),
]
ms = [json.load(open(os.path.join(r, 'final', 'metrics.json'))) for r in args]
names = [os.path.basename(r.rstrip('/')) for r in args]
def fmt(v, f):
    if v is None: return '-'
    if f == 'mW': return f'{v*1000:.2f}'
    if f == 'mV': return f'{v*1000:.2f}'
    return f.format(v)
if md:
    print('| Metric | ' + ' | '.join(names) + ' |')
    print('|---|' + '---:|' * len(names))
    for n, k, f in rows:
        print(f'| {n} | ' + ' | '.join(fmt(m.get(k), f) for m in ms) + ' |')
else:
    print(f'{"Metric":26s}' + ''.join(f'{n:>18s}' for n in names))
    for n, k, f in rows:
        print(f'{n:26s}' + ''.join(f'{fmt(m.get(k), f):>18s}' for m in ms))
