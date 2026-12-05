#!/bin/bash
cd "$(dirname "$0")"

# Compile the PDK cell library
vlog /data/Cadence/gpdk045_v60/gsclib045_svt_v4.7/gsclib045/verilog/fast_vdd1v2_basicCells.v

# Compile the design
vlog ../pnr/outputs/et4351.phys.v +define+PHYS=1 -timescale 1ns/1ps

# Compile the testbench
vlog ../src/testbench/spiflash.v +incdir+../src/ +define+PHYS=1 -timescale 1ns/1ps
vlog -sv ../src/testbench/tb_et4351.sv +incdir+../src/ +define+PHYS=1 -timescale 1ns/1ps

# Launch the simulation - WITHOUT +nosdfwarn to see timing violations
vsim testbench -c -do ./scripts/run_vcd_hold.cmd -t 1ns \
            -sdfmin /testbench/dut=../pnr/outputs/et4351.phys.sdf \
            +nosdferror -v2k_int_delays \
            +firmware=../firmware/accel_audio.hex \
            +fft_data=../firmware/fft_data.hex
