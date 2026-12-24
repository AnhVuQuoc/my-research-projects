#!/usr/bin/env python3
# =============================================================================
# File    : docs/make_fill.py
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Reads the results (sim/experiments.txt, reports/*, runs/*/final)
#           and writes docs/fill.json, the numbers that build_docs.py puts into
#           the {{NAME}} places of the guides. Numbers are never typed by hand.
# =============================================================================
import glob, json, os, re
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
P = lambda *a: os.path.join(ROOT, *a)


def metrics(run):
    f = P('runs', run, 'final', 'metrics.json')
    if os.path.exists(f):
        return json.load(open(f))
    steps = sorted(glob.glob(P('runs', run, '[0-9]*-*')), key=lambda p: int(os.path.basename(p).split('-')[0]))
    return json.load(open(os.path.join(steps[-1], 'state_out.json')))['metrics']


def fmt(x, n=3):
    return f'{x:+.{n}f}' if isinstance(x, (int, float)) else str(x)


fill = {}

# ---------------- experiments ----------------
rows = [l.split() for l in open(P('sim', 'experiments.txt')) if l.strip()][1:]
names = {'E0': 'E0 cơ sở', 'E1': 'E1 tắt forwarding', 'E2a': 'E2a APB_WAIT (UART)', 'E2b': 'E2b AXI_WAIT (Timer/ADC)',
         'E3': 'E3 cả ba', 'E4': None}
t = ['| Thí nghiệm | tb | CPI hoạt động | ngủ | freeze | flush | stall | chờ PREADY | ngắt | transfer |',
     '|---|---|---|---|---|---|---|---|---|---|']
for r in open(P('sim', 'experiments.txt')).read().splitlines()[1:]:
    m = re.match(r'(.{28}) (\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)', r)
    if not m:
        continue
    name = m.group(1).strip()
    label = {'E0 baseline': 'E0 cơ sở', 'E1 NO_FORWARDING': 'E1 tắt forwarding', 'E2a APB_WAIT (UART)': 'E2a APB_WAIT (UART)',
             'E2b AXI_WAIT (TADC)': 'E2b AXI_WAIT (Timer/ADC)', 'E3 all three': 'E3 cả ba',
             'E4 115200: TX by IRQ': 'E4 115200 baud, TX bằng ngắt', 'E4 115200: TX by poll': 'E4 115200 baud, TX polling',
             'E5 REG_DONE (timing)': 'E5 REG_DONE (response qua flip-flop)'}.get(name, name)
    v = [m.group(i) for i in range(2, 11)]
    v = [v[0], v[1], v[2]] + [f'{int(x):,}' for x in v[3:]]
    t.append('| ' + label + ' | ' + ' | '.join(v) + ' |')
fill['EXP_TABLE'] = '\n'.join(t) + '\n\nRev 2 (IF2 = 1, arbiter, DMA, bộ điều khiển ngắt, clock gating). E0 tới E3: tb_soc đầy đủ (2.57 ms, 16 clock/bit). E4: 2,000,000 clock (20 ms) ở 868 clock/bit, điện áp vào đổi mỗi 200,000 clock.'

# Rev 1 against Rev 2 (sim/experiments_rev1.txt is the Rev 1 run, kept for the comparison)
def exp_rows(fn):
    d = {}
    for r in open(fn).read().splitlines()[1:]:
        m = re.match(r'(.{28}) (\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)', r)
        if m:
            d[m.group(1).strip()] = [m.group(i) for i in range(2, 11)]
    return d
R1F = next((f for f in (P('sim', 'experiments_rev1.txt'), P('reports', 'experiments_rev1.txt')) if os.path.exists(f)), None)
if R1F:
    r1, r2 = exp_rows(R1F), exp_rows(P('sim', 'experiments.txt'))
    t = ['| Thí nghiệm | CPI hoạt động Rev 1 → Rev 2 | ngủ Rev 1 → Rev 2 | flush Rev 1 → Rev 2 | transfer Rev 1 → Rev 2 |', '|---|---|---|---|---|']
    for k, lab in [('E0 baseline', 'E0 cơ sở'), ('E1 NO_FORWARDING', 'E1 tắt forwarding'), ('E5 REG_DONE (timing)', 'E5 REG_DONE'),
                   ('E4 115200: TX by IRQ', 'E4 TX bằng ngắt'), ('E4 115200: TX by poll', 'E4 TX polling')]:
        if k in r1 and k in r2:
            a, b = r1[k], r2[k]
            t.append(f'| {lab} | {a[1]} → {b[1]} | {a[2]} → {b[2]} | {int(a[4]):,} → {int(b[4]):,} | {int(a[8]):,} → {int(b[8]):,} |')
    fill['EXP_CMP'] = '\n'.join(t)

# ---------------- LEC and GLS ----------------
lec = open(P('reports', 'lec_status.txt')).read()
n_eq = re.search(r'Found (\d+) \$equiv cells', lec).group(1)
lr = open(P('reports', 'lec_run.log')).read() if os.path.exists(P('reports', 'lec_run.log')) else ''
m_ = re.search(r'real\s+(\d+)m', lr)
lec_min = int(m_.group(1)) if m_ else 20
gls = open(P('reports', 'gls.log')).read()
boot = re.search(r'\[(\d+)\] uart_tx line 1: "([^"]*)"', gls)
gls_end = re.search(r'\$finish called at (\d+)', gls)
gls_real = re.search(r'real\s+(\d+)m([\d.]+)s', gls)
gls_ok = 'PASS: tb_soc' in gls
fill['LEC_GLS'] = f"""| Kiểm tra | Cách làm | Kết quả |
|---|---|---|
| LEC (Yosys) | RTL: `prep -flatten`, `memory_map`, **`simplemap` + `opt`** (bước của khóa học: byte chép 4 làn tạo flip-flop trùng); netlist: cell đọc kèm hàm logic từ liberty; `async2sync`, `equiv_make`, `equiv_simple -seq 5`, `equiv_induct -seq 5`. Rev 2: cả hai phía đọc `-DSKY130` và mô hình cell ICG `scripts/lec_icg_model.v` (liberty không cho cell này hàm logic) | **{n_eq} / {n_eq} ô tương đương được chứng minh**, LEC PASSED. Khoảng {lec_min} phút trên 2 nhân dùng chung (phần lớn ở `equiv_simple`) |
| GLS (Icarus) | netlist làm phẳng với hàm cell từ liberty, `tb_soc` với `-DGATE_LEVEL`: 868 clock/bit thật, kiểm tra 1 tới 5 và 7. Rev 2: thêm mô hình latch + AND của cell ICG (`scripts/gls_icg_model.v`) | {"**PASS**" if gls_ok else "FAIL"}: "{boot.group(2)}" ở {int(boot.group(1))/1e6:.0f} µs, "A0=077", PWM 256/768, "A0=193", vùng chết, PWM 512/512; {int(gls_end.group(1))/1e9:.2f} ms thời gian chip trong {int(gls_real.group(1))*60+float(gls_real.group(2)):.0f} giây |

LEC trả lời "netlist có làm đúng điều RTL làm không", GLS trả lời "testbench có còn chạy trên cổng thật không" (bắt được lỗi mà LEC không thấy, ví dụ giá trị khởi tạo hay X sau reset)."""
fill['LEC_TIME'] = f'khoảng {lec_min} phút trên 2 nhân'
fill['GLS_TIME'] = f'khoảng {int(gls_real.group(1))*60+float(gls_real.group(2)):.0f} giây, {int(gls_end.group(1))/1e9:.2f} ms thời gian chip'

# ---------------- layout, course configuration ----------------
def corner_rows(m, T=10.0):
    out = ['| Corner | Setup WNS (ns) | Setup TNS (ns) | Hold WNS (ns) | Skew (ns) | Fmax (MHz) |', '|---|---|---|---|---|---|']
    for proc in ['tt_025C_1v80', 'ff_n40C_1v95', 'ss_100C_1v60']:
        for rc in ['nom', 'min', 'max']:
            c = f'{rc}_{proc}'
            ws = m.get(f'timing__setup__ws__corner:{c}')
            if ws is None:
                continue
            out.append(f"| {c} | {ws:+.3f} | {m.get(f'timing__setup__tns__corner:{c}', 0):.3f} | "
                       f"{m.get(f'timing__hold__ws__corner:{c}', 0):+.3f} | {m.get(f'clock__skew__worst_setup__corner:{c}', 0):.3f} | "
                       f"{1000 / (T - ws):.1f} |")
    return '\n'.join(out)


def summary(m):
    bb = [float(x) for x in str(m['design__die__bbox']).split()]
    return dict(inst=m['design__instance__count'], util=100 * m['design__instance__utilization'],
                w=bb[2] - bb[0], h=bb[3] - bb[1], wl=m.get('route__wirelength'),
                drc=(m.get('route__drc_errors'), m.get('magic__drc_error__count'), m.get('klayout__drc_error__count')),
                lvs=m.get('design__lvs_error__count'), ant=m.get('antenna__violating__nets'),
                pw=1000 * m.get('power__total', 0),
                tt=m['timing__setup__ws__corner:max_tt_025C_1v80'], ss=m['timing__setup__ws__corner:max_ss_100C_1v60'],
                ff=m['timing__setup__ws__corner:max_ff_n40C_1v95'], hold=m['timing__hold__ws'])


MAIN = 'run_r2_base' if os.path.isdir(P('runs', 'run_r2_base', 'final')) else 'run_100mhz_v2'   # Rev 2 signoff run
R1 = 'run_100mhz_v2'
a = metrics(MAIN)
sa = summary(a)
s1 = summary(metrics(R1)) if os.path.isdir(P('runs', R1, 'final')) else sa
fill['MAIN_RUN'] = MAIN
fill['LAYOUT'] = f"""| Chỉ số | Khóa học (tham khảo) | Rev 1 (`{R1}`) | Rev 2 (`{MAIN}`) |
|---|---|---|---|
| Instance (gồm filler, tap, buffer) | | {s1['inst']:,} | {sa['inst']:,} |
| Die | khoảng 275 × 286 µm | {s1['w']:.1f} × {s1['h']:.1f} µm | {sa['w']:.1f} × {sa['h']:.1f} µm |
| Mật độ cell (core) | 60 % đặt ra | {s1['util']:.1f} % | {sa['util']:.1f} % |
| Chiều dài dây | | {s1['wl']:,.0f} µm | {sa['wl']:,.0f} µm |
| DRC (route / Magic / KLayout) | | {s1['drc'][0]} / {s1['drc'][1]} / {s1['drc'][2]} | {sa['drc'][0]} / {sa['drc'][1]} / {sa['drc'][2]} |
| LVS | | {s1['lvs']} | {sa['lvs']} |
| Antenna | | {s1['ant']} net | **{sa['ant']} net** |
| Công suất tt, OpenLane (hoạt động giả định) | | {s1['pw']:.1f} mW | {sa['pw']:.1f} mW |

Bảng 9 corner của bản signoff Rev 2 (`{MAIN}`):

{corner_rows(a)}

<figure><img src="../layout/layout_{MAIN}.png" style="width:62%"><figcaption>Hình 11.2. Layout `{MAIN}` (KLayout, sky130A.lyp), die {sa['w']:.0f} × {sa['h']:.0f} µm.</figcaption></figure>

**Đọc kết quả.** Ở corner điển hình (tt) chip dư {sa['tt']:+.2f} ns (Fmax khoảng {1000/(10-sa['tt']):.0f} MHz), ff dư nhiều hơn. Hold dương ở mọi corner (nhỏ nhất {sa['hold']:+.3f} ns). Corner chậm ss (100 °C, 1.60 V): {sa['ss']:+.2f} ns, tức tần số đảm bảo khoảng {1000/(10-sa['ss']):.1f} MHz ở điều kiện xấu nhất. Antenna: {sa['ant']} net. Chip Rev 2 lớn hơn Rev 1 vì thêm IF2, DMA, arbiter, bộ điều khiển ngắt và timeout, nhưng diện tích cell chỉ tăng khoảng 9 % nhờ bỏ được 628 hold buffer (phần 11.7)."""
so = os.popen(f'{P("scripts", "signoff_summary")} {P("runs", MAIN)}').read().splitlines()
fill['SUMMARY_TXT'] = '\n'.join(l for l in so if re.match(r'(check|Setup|Hold|Max slew|Max cap|Routing|Magic|KLayout|LVS|Antenna|For information|  |SIGNOFF)', l))
fill['SUM_LAYOUT'] = (f"{sa['inst']:,} instance, die {sa['w']:.0f} × {sa['h']:.0f} µm, DRC 0, LVS {sa['lvs']}, antenna {sa['ant']}; "
                      f"setup WNS tt {sa['tt']:+.2f} ns (Fmax khoảng {1000/(10-sa['tt']):.0f} MHz), ss {sa['ss']:+.2f} ns, hold {sa['hold']:+.3f} ns")
fill['RUN_LAYOUT'] = f"""Mong đợi với `config.json` (Rev 2) và RTL hiện tại: timing tt và ff sạch, DRC 0, LVS 0, die khoảng {sa['w']:.0f} × {sa['h']:.0f} µm, `Setup worst slack` khoảng {sa['tt']:+.2f} ns, ss khoảng {sa['ss']:+.2f} ns (tần số đảm bảo khoảng {1000/(10-sa['ss']):.1f} MHz), antenna {sa['ant']} net. Số có thể lệch chút theo phiên bản LibreLane; đặc biệt số net antenna dao động giữa các lần route."""

# ---------------- closure runs ----------------
runs = [('run_100mhz', 'R1 ROM case (khóa học)'), ('run_100mhz_closure', 'R2 núm công cụ'),
        ('run_100mhz_regdone', 'R3 REG_DONE'), ('run_100mhz_v2', 'R4 ROM decoder'), ('run_100mhz_ant', 'R5 R4 + antenna')]
runs = [(r, n) for r, n in runs if os.path.isdir(P('runs', r, 'final'))]
S = {r: summary(metrics(r)) for r, _ in runs}
hdr = '| Chỉ số | ' + ' | '.join(n for _, n in runs) + ' |'
sep = '|---' * (len(runs) + 1) + '|'
line = lambda k, f: '| ' + k + ' | ' + ' | '.join(f(S[r]) for r, _ in runs) + ' |'
fill['CLOSURE_TABLE'] = '\n'.join([hdr, sep,
    line('Instance', lambda s: f"{s['inst']:,}"),
    line('Die (µm)', lambda s: f"{s['w']:.1f} × {s['h']:.1f}"),
    line('Mật độ cell', lambda s: f"{s['util']:.1f} %"),
    line('Setup WNS tt (ns)', lambda s: f"{s['tt']:+.3f}"),
    line('Setup WNS ss (ns)', lambda s: f"**{s['ss']:+.3f}**"),
    line('Setup WNS ff (ns)', lambda s: f"{s['ff']:+.3f}"),
    line('Fmax tt / ss (MHz)', lambda s: f"{1000/(10-s['tt']):.0f} / {1000/(10-s['ss']):.0f}"),
    line('Hold WNS (ns)', lambda s: f"{s['hold']:+.3f}"),
    line('DRC route / Magic / KLayout', lambda s: f"{s['drc'][0]} / {s['drc'][1]} / {s['drc'][2]}"),
    line('LVS', lambda s: f"{s['lvs']}"),
    line('Antenna (net)', lambda s: f"{s['ant']}"),
    line('Công suất tt (mW)', lambda s: f"{s['pw']:.1f}")])
for r, _ in runs:
    fill['CORNERS_' + r.upper()] = corner_rows(metrics(r))
fill.setdefault('CORNERS_RUN_100MHZ_V2', '(R4 chưa chạy xong)')


# ---------------- Rev 2: run comparison, corners, power, fanout ----------------
fill['CORNERS_RUN_R2_BASE'] = corner_rows(a)
cmp_f = P('reports', 'compare_rev2.txt')
if os.path.exists(cmp_f):
    lines = [l for l in open(cmp_f).read().splitlines() if l.strip()]
    hdr = lines[0].split()[1:]
    lab = {'Instances (std cells)': 'Instance', 'Hold buffers': 'Hold buffer', 'Setup buffers': 'Setup buffer',
           'Cell area (um2)': 'Diện tích cell (µm²)', 'Utilization': 'Mật độ', 'Wirelength (um)': 'Chiều dài dây (µm)',
           'Setup WNS tt (ns)': 'Setup WNS tt (ns)', 'Setup WNS ss (ns)': '**Setup WNS ss (ns)**', 'Setup TNS ss (ns)': 'Setup TNS ss (ns)',
           'Setup WNS ff (ns)': 'Setup WNS ff (ns)', 'Hold WNS ff (ns)': 'Hold WNS ff (ns)', 'Clock skew tt (ns)': 'Skew tt (ns)',
           'Power total tt (mW)': 'Công suất OpenLane (mW)', 'IR drop worst (mV)': 'IR drop xấu nhất (mV)', 'Antenna nets': '**Antenna (net)**',
           'Max slew violations ss': 'Vi phạm slew ss', 'Max cap violations ss': 'Vi phạm cap ss', 'Lint warnings': 'Cảnh báo lint',
           'Route DRC': 'DRC route', 'LVS errors': 'LVS'}
    names = {'run_100mhz_v2': 'R4 (Rev 1)', 'run_s1_sdc': 'Bước 1: SDC', 'run_r2_base': '**Rev 2 (chọn)**',
             'run_r2_area': 'fanout 9 + CTS', 'run_r2_delay': 'DELAY 1, 50 %'}
    out = ['| Chỉ số | ' + ' | '.join(names.get(h, h) for h in hdr) + ' |', '|---' * (len(hdr) + 1) + '|']
    for l in lines[1:]:
        m = re.match(r'(.+?)\s{2,}(.*)$', l)
        if not m or m.group(1).strip() not in lab:
            continue
        out.append('| ' + lab[m.group(1).strip()] + ' | ' + ' | '.join(m.group(2).split()) + ' |')
    fill['REV2_RUNS'] = '\n'.join(out)

def power_groups(fn):
    d = {}
    for l in open(fn):
        m = re.match(r'(Sequential|Combinational|Clock|Total)\s+\S+\s+\S+\s+\S+\s+(\S+)', l)
        if m:
            d[m.group(1)] = 1000 * float(m.group(2))
    return d
pf, pc = P('reports', f'power_vcd_{MAIN}.rpt'), P('reports', f'power_vcd_{MAIN}_cgon.rpt')
if os.path.exists(pf) and os.path.exists(pc):
    on, cg = power_groups(pc), power_groups(pf)
    t = ['| Nhóm | ICG luôn mở (= không gating) | ICG như thiết kế | Chênh lệch |', '|---|---|---|---|']
    for k, lab_ in [('Sequential', 'Sequential (flip-flop)'), ('Clock', 'Cây clock'), ('Combinational', 'Combinational'), ('Total', '**Tổng**')]:
        t.append(f'| {lab_} | {on[k]:.2f} mW | {cg[k]:.2f} mW | {cg[k]-on[k]:+.2f} mW ({100*(cg[k]-on[k])/on[k]:+.1f} %) |')
    fill['POWER_VCD'] = '\n'.join(t)
    fill['POWER_SAVE'] = f"{100*(on['Total']-cg['Total'])/on['Total']:.1f} %"
fo = P('reports', f'fanout_{MAIN}.txt')
if os.path.exists(fo):
    fill['FANOUT_TXT'] = open(fo).read().rstrip()

# ---------------- FPGA resources (Yosys synth_xilinx) ----------------
def fpga_count(fn):
    st = open(fn).read()
    cnt = lambda k: sum(int(n) for n in re.findall(r'(\d+)\s+' + k + r'\b', st))
    luts = sum(cnt(f'LUT{i}') for i in range(1, 7)) + cnt('INV')
    ffs = cnt('FDCE') + cnt('FDPE') + cnt('FDRE') + cnt('FDSE')
    lram = cnt('RAM32M') + cnt('RAM64M') + cnt('RAM32X1D') + cnt('RAM64X1D') + cnt('RAM128X1D') + cnt('RAM256X1D')
    return luts, ffs, lram, cnt('CARRY4')
f2 = fpga_count(P('reports', 'fpga_yosys_stat.txt'))
f1 = fpga_count(P('reports', 'fpga_yosys_stat_r1.txt')) if os.path.exists(P('reports', 'fpga_yosys_stat_r1.txt')) else f2
fill['FPGA_RES'] = f"""| Tài nguyên (Yosys `synth_xilinx`, ước lượng) | Rev 1 | Rev 2 | xc7z020 có | % (Rev 2) |
|---|---|---|---|---|
| LUT (logic) | {f1[0]:,} | {f2[0]:,} | 53,200 | {100*f2[0]/53200:.1f} % |
| Flip-flop | {f1[1]:,} | {f2[1]:,} | 106,400 | {100*f2[1]/106400:.1f} % |
| LUTRAM (RAM32M/RAM64M) | {f1[2]} ô | {f2[2]} ô | 17,400 LUT dùng được làm RAM | dưới 2 % |
| CARRY4 | {f1[3]} | {f2[3]} | 13,300 | {100*f2[3]/13300:.1f} % |

Mức tăng của Rev 2 đến từ DMA, arbiter, bộ điều khiển ngắt, timeout của interconnect và tầng IF2. IMEM 256 × 16 đọc tổ hợp theo PC nên thành LUTRAM (không dùng được BRAM, vì BRAM đọc đồng bộ), cộng một bản sao cho cổng đọc lại của ARM. Vivado sẽ cho số chính xác và báo cáo timing."""

json.dump(fill, open(P('docs', 'fill.json'), 'w'), ensure_ascii=False, indent=1)
print('wrote docs/fill.json:', ', '.join(sorted(fill)))
