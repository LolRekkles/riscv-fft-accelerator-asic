#!/bin/bash
################################################################################
## Step 3: Place & Route + Physical Simulation + Final Power Reports
##
## Requires: run_synthesis.sh and run_simulation.sh completed successfully
##
## Usage:
##   ./run_pnr_flow.sh
################################################################################

PROJECT_DIR="$(pwd)"
PYTHON="/usr/bin/python3"

echo ":::: INFO :::: Setting up environment..."
source setup.sh
set -e

# 1. Place and Route
echo ":::: INFO :::: Running place and route..."
cd "${PROJECT_DIR}/pnr"
source run_pnr.sh
cd "${PROJECT_DIR}"

# 2. Physical simulations (gate-level with PnR SDF back-annotation)
echo ":::: INFO :::: Running physical simulation (setup max — slow corner)..."
cd "${PROJECT_DIR}/sim_phys"
source run_pnr_sim_setup_max.sh

echo ":::: INFO :::: Running physical simulation (hold min — fast corner)..."
source run_pnr_sim_hold_min.sh

echo ":::: INFO :::: Verifying physical simulation..."
${PYTHON} ../sw/verify.py sim_phys
cd "${PROJECT_DIR}"

# 3. Final power report with VCD annotation (requires physical sim VCD)
echo ":::: INFO :::: Running final power report with VCD annotation..."
cd "${PROJECT_DIR}/pnr"
innovus -files ./scripts/11.finalPowerReports.tcl || echo "WARN: Power report failed"
cd "${PROJECT_DIR}"


################################################################################
# MEASUREMENTS
################################################################################
echo ""
echo "============================================================"
echo "  PnR MEASUREMENTS"
echo "============================================================"

echo ""
echo "--- Design Configuration ---"
echo "  Clock period: $(grep 'create_clock' src/sdc/et4351.sdc | head -1)"
echo "  Core area: 596.4 um x 596.4 um"

echo ""
echo "--- Area (post-route) ---"
grep "^et4351 " pnr/finalReports/report_area.rpt 2>/dev/null | \
    awk '{printf "  Inst Count: %s\n  Total Area: %.3f um2\n", $(NF-1), $NF}'

echo ""
echo "--- Latency ---"
echo "  Behavioral sim (full audio, 24 chunks):"
grep -E "(Complete latency|Accelerator runtime|first chunk started|Latency of first)" \
    sim_behav/transcript | grep -v "^# vsim" | sed 's/^#/   /'
echo ""
echo "  Physical sim (single chunk):"
grep -E "(Complete latency|Accelerator runtime)" sim_phys/transcript | \
    grep -v "^# vsim" | tail -6 | sed 's/^#/   /'

echo ""
echo "============================================================"
echo "  TIMING SIGNOFF"
echo "============================================================"

echo ""
echo "--- Setup Timing (Post-Route) ---"
find pnr/timingReports -name "*.summary.gz" | while read f; do gunzip -k "$f" 2>/dev/null; done
grep -A8 "Setup mode" pnr/timingReports/postRouteHold/et4351_postRoute.summary 2>/dev/null

echo ""
echo "--- Hold Timing (Post-Route) ---"
grep -A8 "Hold mode" pnr/timingReports/postRouteHold_hold/et4351_postRoute_hold.summary 2>/dev/null

echo ""
echo "============================================================"
echo "  SIGNOFF CHECKS"
echo "============================================================"

echo ""
echo "--- DRC Violations ---"
grep -i "violation\|No DRC" pnr/verifyReports/verify_drc.rpt 2>/dev/null

echo ""
echo "--- Connectivity ---"
grep -i "violation\|No Viol\|error" pnr/verifyReports/verifyConnectivity.rpt 2>/dev/null | tail -3

echo ""
echo "--- Antenna ---"
grep -i "violation\|No Viol" pnr/verifyReports/verifyProcessAntenna.rpt 2>/dev/null | tail -3

echo ""
echo "--- Geometry ---"
grep -i "violation\|No Viol\|error" pnr/verifyReports/verifyGeometry.rpt 2>/dev/null | tail -3

echo ""
echo "============================================================"
echo "  POWER ANALYSIS"
echo "============================================================"

echo ""
echo "--- Power at PnR Stages ---"
for rpt in pnr/powerReports/preCTS.rpt pnr/powerReports/postCTSHold.rpt pnr/powerReports/postRoute.rpt pnr/powerReports/postRouteHold.rpt; do
    if [ -f "$rpt" ]; then
        stage=$(basename "$rpt" .rpt)
        total=$(grep "^Total Power:" "$rpt" | tail -1 | awk '{print $3, $4}')
        echo "  ${stage}: ${total}"
    fi
done

echo ""
echo "--- Post-Route Power Breakdown (static) ---"
grep -E "(Sequential|Combinational|Clock|Macro|IO|^Total)" \
    pnr/powerReports/postRouteHold.rpt 2>/dev/null | head -10

echo ""
echo "--- Final VCD-Annotated Power Report ---"
if [ -f pnr/finalReports/report_power_postRouteVCD.rpt ]; then
    echo ""
    echo "  Activity Annotation Coverage:"
    grep -i "coverage\|annotation\|missing" pnr/finalReports/report_power_postRouteVCD.rpt | head -5
    echo ""
    echo "  Total Power Breakdown:"
    grep -E "(Sequential|Combinational|Clock|Macro|IO|^Total)" \
        pnr/finalReports/report_power_postRouteVCD.rpt | head -10
    echo ""
    echo "  Accelerator Hierarchy Power:"
    grep -E "soc/accel|accelerator|fft" pnr/finalReports/report_power_postRouteVCD.rpt | head -10
    echo ""
    echo "  Full Power Summary:"
    sed -n '/^Total Power/,/^----/p' pnr/finalReports/report_power_postRouteVCD.rpt | head -10
else
    echo "  WARNING: VCD-annotated power report not found!"
fi

echo ""
echo "============================================================"
echo "  ENERGY CALCULATION"
echo "============================================================"
LATENCY_US=$(grep "Latency of first chunk" sim_behav/transcript 2>/dev/null | awk '{print $NF}')
echo "  Latency per chunk: ${LATENCY_US} us"
echo "  (Compute Energy = Accel Power (mW) x Latency (us) = Energy (nJ))"
echo "  Baseline energy target: 24.6 nJ"

echo ""
echo "============================================================"
echo ":::: INFO :::: PnR flow complete."
