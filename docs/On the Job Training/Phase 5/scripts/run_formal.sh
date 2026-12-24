#!/usr/bin/env bash
# =============================================================================
# run_formal.sh: formal checks of the Rev 2 bus blocks (Yosys + yosys-smtbmc + Z3)
# Author : Vu Quoc Anh (SE203519)
# -----------------------------------------------------------------------------
#   1. axil_arbiter      (formal/fv_arbiter.v)
#        BMC 30 clocks, all properties (P1 .. P5, fairness included)
#        k-induction 20, safety properties P1 .. P4 (an unbounded proof)
#   2. axil_interconnect (formal/fv_xbar.v, TIMEOUT = 4)
#        BMC 30 clocks: no hang with slaves that may never answer, legal master
#        port, isolated slaves see no VALID
#   3. mutants of the arbiter (formal/mut/): each must FAIL, which shows that
#      the properties can see a bug
# Tools : yowasp-yosys, yowasp-yosys-smtbmc (pip install yowasp-yosys),
#         z3 (pip install z3-solver). Set YOSYS / SMTBMC to use other builds.
# Output: reports/formal.log
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/../formal"
YOSYS=${YOSYS:-yowasp-yosys}
SMTBMC=${SMTBMC:-yowasp-yosys-smtbmc}
LOG=../reports/formal.log
: > $LOG
fail=0

smt() {   # smt <name> <top> <defines> <files...>
    local name=$1 top=$2 defs=$3; shift 3
    $YOSYS -q -p "read_verilog -formal -DFORMAL $defs $*; prep -top $top; async2sync; dffunmap; write_smt2 -wires $name.smt2"
}
check() { # check <label> <expect PASSED|FAILED> <smtbmc args...>
    local label=$1 expect=$2; shift 2
    local st
    st=$($SMTBMC -s z3 "$@" 2>&1 | tee -a $LOG | grep -o 'Status: [A-Z]*' | tail -1)
    printf '%-58s %-16s (expected %s)\n' "$label" "$st" "$expect" | tee -a $LOG
    [ "$st" = "Status: $expect" ] || fail=1
}

smt fv_arbiter   fv_arbiter "" fv_arbiter.v ../src/axil_arbiter.v
smt fv_arbiter_s fv_arbiter "-DSAFETY_ONLY" fv_arbiter.v ../src/axil_arbiter.v
check "arbiter: BMC 30, P1..P5"                     PASSED -t 30 fv_arbiter.smt2
check "arbiter: k-induction 20, P1..P4"             PASSED -i -t 20 fv_arbiter_s.smt2

mkdir -p mut
sed 's/wr_prio  <= ~wr_pick;/wr_prio  <= wr_pick; /' ../src/axil_arbiter.v > mut/arb_m1.v
sed 's/assign m_awaddr   = wsel ? s1_awaddr : s0_awaddr;/assign m_awaddr   = wr_owner ? s1_awaddr : s0_awaddr;/' ../src/axil_arbiter.v > mut/arb_m2.v
sed 's/    assign s1_bvalid  = w1 \& m_bvalid;/    assign s1_bvalid  = m_bvalid;/' ../src/axil_arbiter.v > mut/arb_m3.v
for m in 1 2 3; do smt mut/m$m fv_arbiter "" fv_arbiter.v mut/arb_m$m.v; done
check "mutant 1 (round robin priority not toggled)"  FAILED -t 30 mut/m1.smt2
check "mutant 2 (address mux on the registered owner)" FAILED -t 30 mut/m2.smt2
check "mutant 3 (B sent to master 1 always)"         FAILED -t 30 mut/m3.smt2

smt fv_xbar fv_xbar "" fv_xbar.v ../src/axil_interconnect.v
check "interconnect: BMC 30, no hang, legal, isolation" PASSED -t 30 fv_xbar.smt2

[ $fail -eq 0 ] && echo "FORMAL: all results as expected" | tee -a $LOG || echo "FORMAL: unexpected result" | tee -a $LOG
exit $fail
