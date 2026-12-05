#!/bin/bash
################################################################################
## Step 2: Post-Synthesis Structural Simulation
##
## Requires: run_synthesis.sh completed successfully
##
## Usage:
##   ./run_simulation.sh
################################################################################

PROJECT_DIR="$(pwd)"
PYTHON="/usr/bin/python3"

echo ":::: INFO :::: Setting up environment..."
source setup.sh
set -e

# Structural simulation (post-synthesis gate-level with SDF)
echo ":::: INFO :::: Running structural simulation..."
cd "${PROJECT_DIR}/sim_struct"
source run_struct_sim_vcd.sh

echo ":::: INFO :::: Verifying structural simulation..."
${PYTHON} ../sw/verify.py sim_struct
cd "${PROJECT_DIR}"


################################################################################
# MEASUREMENTS
################################################################################
echo ""
echo "============================================================"
echo "  SIMULATION MEASUREMENTS (Post-Synthesis)"
echo "============================================================"

echo ""
echo "--- Structural Simulation Latency ---"
grep -E "(Complete latency|Accelerator runtime)" sim_struct/transcript | grep -v "^# vsim"

echo ""
echo "--- Functional Verification Output ---"
if [ -f sim_struct/outputs.txt ]; then
    echo "  Output file: sim_struct/outputs.txt"
    wc -l sim_struct/outputs.txt | awk '{print "  Output lines: "$1}'
fi

echo ""
echo "--- Synthesis Area Reference (post-export) ---"
grep "^et4351 " synth/reports/struct/et4351_area.rpt | \
    awk '{printf "  Cell Count: %s\n  Cell Area:  %.3f um2\n  Total Area: %.3f um2\n", $3, $4, $6}'

echo ""
echo "--- Synthesis Timing Reference (QoR) ---"
sed -n '/^Timing/,/^Total/p' synth/reports/struct/et4351_qor.rpt

echo "============================================================"
echo ":::: INFO :::: Simulation step complete."

