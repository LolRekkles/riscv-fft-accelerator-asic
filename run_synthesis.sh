#!/bin/bash
################################################################################
## Step 1: Firmware + Behavioral Simulation + Synthesis
##
## Usage:
##   ./run_synthesis.sh
################################################################################

PROJECT_DIR="$(pwd)"
PYTHON="/usr/bin/python3"

echo ":::: INFO :::: Setting up environment..."
source setup.sh
set -e

# 1. Firmware (full audio — needed for behavioral sim)
echo ":::: INFO :::: Building firmware (full audio)..."
cd "${PROJECT_DIR}/firmware"
make clean && make
cd "${PROJECT_DIR}"

# 2. Behavioral simulation
echo ":::: INFO :::: Running behavioral simulation..."
cd "${PROJECT_DIR}/sim_behav"
source run_behav_sim.sh

echo ":::: INFO :::: Verifying behavioral simulation..."
${PYTHON} ../sw/verify.py sim_behav
cd "${PROJECT_DIR}"

# 3. Firmware (single chunk — used by synthesis, structural, and physical sims)
echo ":::: INFO :::: Building firmware (single chunk)..."
cd "${PROJECT_DIR}/firmware"
make clean && N_CHUNKS=1 make
cd "${PROJECT_DIR}"

# 4. Synthesis
echo ":::: INFO :::: Running synthesis..."
cd "${PROJECT_DIR}/synth"
source run_synth.sh
cd "${PROJECT_DIR}"


################################################################################
# MEASUREMENTS
################################################################################
echo ""
echo "============================================================"
echo "  SYNTHESIS MEASUREMENTS"
echo "============================================================"

echo ""
echo "--- Behavioral Simulation Results ---"
grep -E "(Complete latency|Accelerator runtime|first chunk started|Latency of first)" \
    sim_behav/transcript | grep -v "^# vsim"

echo ""
echo "--- Area: Post-Map (before optimization) ---"
grep "^et4351 " synth/reports/map/et4351_area.rpt | \
    awk '{printf "  Cell Count: %s\n  Cell Area:  %.3f um2\n  Total Area: %.3f um2\n", $3, $4, $6}'

echo ""
echo "--- Area: Post-Export (final netlist) ---"
grep "^et4351 " synth/reports/struct/et4351_area.rpt | \
    awk '{printf "  Cell Count: %s\n  Cell Area:  %.3f um2\n  Total Area: %.3f um2\n", $3, $4, $6}'

echo ""
echo "--- Timing: QoR Summary (post-export) ---"
sed -n '/^Timing/,/^Total/p' synth/reports/struct/et4351_qor.rpt

echo ""
echo "--- Timing: Worst Paths (post-map) ---"
grep -E "(Slack|Period|Clock)" synth/reports/map/et4351_timing.rpt | head -20

echo "============================================================"
echo ":::: INFO :::: Synthesis step complete."

