# Energy-Efficient FFT Accelerator on PicoSoC: RTL to GDS

A PicoRV32-based system-on-chip with a custom low-energy radix-2 FFT accelerator,
taken through the full digital ASIC flow: RTL, synthesis, place and route, and
gate-level sign-off simulation on the Cadence GPDK045 (45 nm) library. The firmware
uses the accelerator to turn an audio signal into the frequency domain, and a
Python script rebuilds the audio from that output to check it end to end.

Final design project for TU Delft ET4351.

## Architecture

- **CPU:** PicoRV32 (RV32IMC) inside PicoSoC, with SPI flash and UART
- **Accelerator** ([`src/design/accelerator_fft.v`](src/design/accelerator_fft.v)):
  in-place iterative radix-2 FFT. It has separate real and imaginary memory
  banks, each dual-ported, so it can read both butterfly operands every cycle.
  Twiddle factors are loaded from flash at run time.
- **Memory-mapped interface** ([`src/design/accelerator.v`](src/design/accelerator.v)):
  control/status register (reset, enable, done), FFT size and stage count, and
  the accelerator's SRAM mapped at `0x0300_0000`
- **Firmware** ([`firmware/accel_audio.c`](firmware/accel_audio.c)): splits the
  audio into chunks, writes them to the accelerator in bit-reversed order, starts
  it, waits for it to finish and streams the spectrum out over UART

## Results (post-route)

| Metric | Value |
|---|---|
| Energy per 32-point FFT chunk | ~20.1 nJ (target 24.6 nJ) |
| Standard-cell instances | 47,608 |
| Cell area | 180,243 µm² |
| Setup timing | Met, WNS +43.4 ns, 0 violating paths |
| Hold timing | Met, WNS +0.012 ns, 0 violating paths |
| Total power (VCD-annotated) | 0.286 mW (71% internal, 23% switching, 6% leakage) |
| Core density | 46.5% |

The spectrum matches the expected values in behavioural, post-synthesis and
post-layout simulation ([`sim_*/outputs.txt`](sim_behav/outputs.txt) vs
[`firmware/expected_output.txt`](firmware/expected_output.txt)).

Reports: [`synth/reports/`](synth/reports), [`pnr/finalReports/`](pnr/finalReports).

## Flow

| Step | Tool | Entry point |
|---|---|---|
| Firmware build | RISC-V GCC | `firmware/Makefile` |
| Behavioural sim | Questa | `sim_behav/run_behav_sim.sh` |
| Synthesis (with clock gating) | Cadence Genus | `synth/scripts/` |
| Post-synthesis sim | Questa + SDF | `sim_struct/run_struct_sim.sh` |
| Place and route | Cadence Innovus | `pnr/scripts/1..11.*.tcl` |
| Post-layout sim (setup/hold corners) | Questa + SDF | `sim_phys/run_pnr_sim_*.sh` |
| Output check | Python | `sw/verify.py` |

`run_all.sh` runs the whole flow.

## Not included

The scripts expect the university's EDA server environment (`setup.sh`). The
**Cadence GPDK045 standard cells and Synopsys SAED32 SRAM macros are licensed
and are not in this repo**, so neither is anything generated from them (GDS
layout, gate-level netlists, SDF files). Simulation waveforms and tool logs were also left out to
keep the repo small.

## Credits

PicoRV32, PicoSoC, SimpleUART and SPI memory controller by
[YosysHQ](https://github.com/YosysHQ/picorv32) (ISC license). Flow scripts
based on the TU Delft ET4351 course template.
