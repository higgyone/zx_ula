# Milestone 1.1: `ula_core`

This work is in the **ULA repo**, on a branch. zx_ula picks it up afterwards.

## The idea

`ula` models a chip with 40 pins, so some of its outputs are `'Z'` or `'H'`.
Those only exist at a real FPGA pin. Inside the FPGA, where the ULA will talk to
the Z80 and the RAM, a shared wire has to become separate signals: the value to
drive, and whether it is being driven.

So split `ula` in two:

- **`ula_core`** holds the six subsystems and `interrupt`, and has only `'0'` /
  `'1'` ports.
- **`ula`** keeps its 40 pins. It instantiates `ula_core` and contains the pads:
  the only place where `'Z'` and `'H'` are written.

`arty_top` and `ula_tb` keep using `ula`. zx_ula will use `ula_core`.

## Where the pads are today

They are inside the leaf blocks, so the split reaches further down than `ULA.vhd`.

| Pin | Pad is in | Driven when | Pad type | Also read? |
|---|---|---|---|---|
| d0..d4 | `keyboard_input` | port read, and the key is down | open collector, `'H'` | d0..d2 border, d3 MIC, d4 speaker, all by the video fetch |
| d6 | `cassette_input` | port read, and EAR is 0 | open collector, `'H'` | video fetch |
| d5, d7 | none (`d7 <= 'H'` in `ULA.vhd`) | never | | video fetch |
| a0..a6 | `video_address_generation` | `ae_n = '0'` | tri-state, `'Z'` | a0 only, by the port decode |
| k0 | `test_modes` | test mode B | open collector, `'H'` | `keyboard_input` |
| ras_n | `cpu_memory_access` | `rasen_n = '0'` | tri-state, `'Z'` | no |
| int_n | `interrupt` | line 248, 64 pixels | open collector, `'H'` | no |
| phicpu_n | `contention_handler_3` | `cpuclk = '1'` | open collector, `'Z'` | no |

## The ports `ula_core` needs

**Shared pins, as in / out / enable**

- `d_in`, `d_out` (8 bits each) and one `d_oe`. I suggest `d_oe` means "this is a
  port read" and `d_out` carries the key and EAR levels, because the Spectrum's
  data mux will ask exactly that question. Decide what `d_out(5)` and `d_out(7)`
  should be, given what a real Spectrum reads there.
- `a_out` (7 bits), `a_oe`, and `a0_in`.
- `k_in` for the keys, plus an out and enable for `k0`.
- `ras_n` with its own enable.

**Outputs that become ordinary signals:** `int_n`, and `cpuclk` in place of
`phicpu_n`.

**New outputs for VGA:** `red`, `green`, `blue`, `bright`, `hsync`, `vsync`,
`hblank_n`. All exist already. `hsync_6c` is mapped `open` in `ula_timing`,
`cpuclk` in `ula_memory_cpu` and `ae_n` in `ula_video_fetch`, so those three need
a port adding on the way up.

**The rest** (clock, CPU strobes, `cas_n`, `we_n`, `rom_cs_n`, the analogue levels)
passes straight through.

## Order of work

Run `ula_tb` after every step. If it goes red, the last step did it.

1. **Move, don't change.** Put the contents of `ula` in `ula_core` with the pins
   exactly as they are, and make `ula` a plain wrapper.
2. **Export the extras:** the VGA outputs and `cpuclk`.
3. **Move the pads up, one row of the table at a time.** Start with `int_n`: one
   driver and no reader. Then `ras_n`, a0..a6, `phicpu_n`, `k0`, and d last.
   Each leaf block's own testbench expects the old `'H'` or `'Z'`, so update it in
   the same commit.

## Three traps

- **`ula_tb` needs one small edit.** It reads internal nets by path, such as
  `.ula_tb.dut.s_red`, and those nets move down a level in step 1. Change the
  paths only, never a check.
- **The constraints follow the subsystems.** `ula_clocks.xdc` is scoped to `ula`
  and its paths start at `timing_subsystem/...`. After step 1 it has to be scoped
  to `ula_core`, in both Vivado projects. If it isn't, Vivado warns that no pins
  matched and the clocks are silently missing.
- **The wrapper reads its pins too.** `d_in` comes from the resolved pin, which
  can be `'H'`. Work out what a NOR gate and a `= '1'` comparison each do with
  `'H'`, and where the conversion to `'1'` belongs.

## Done when

- `ula_tb` passes with both packages (`_sim` in xsim, because GHDL has the known
  /V range abort).
- The leaf testbenches you touched pass.
- No `'Z'` or `'H'` is left in any design file except `ULA.vhd`.
- `arty_top` builds with 0 combinational loops and no "No pins matched" warnings.

## Start here

Write only the `ula_core` entity, the port list with a comment on each port, and
push it or paste it for review before you wire anything.
