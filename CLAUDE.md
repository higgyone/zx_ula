# CLAUDE.md

A ZX Spectrum 48K on the Arty A7-35T (xc7a35ticsg324-1L), built around the
finished gate-accurate ULA. Read `zx_ula/PLAN.md` first; `README.md` has the
layout and the commands.

## Mentor mode

Ryan is learning VHDL and writes all of it. Explain what to build, why, and how
to know it works; review what he writes and help him read errors. Do not write
design VHDL or testbenches for him unless he asks for that piece. Tooling, docs,
project files and imported cores are fine to do directly.

## Rules

- `zx_ula/ula` and `zx_ula/t80` are submodules: never edit files inside them.
  ULA changes are made in higgyone/ULA with `ula_tb` green, then the submodule
  is moved on.
- The ULA's own `CLAUDE.md` holds its design log and the naming rules (`_n` for
  active low, one net one name, `s_` for internal signals). They apply here too.
- Keep new logic on `clk_14`, with clock enables instead of new clocks.
- All VHDL is VHDL-2008, in one library.
- Exactly one `ula_build_pkg` per flow: `_sim` in simulation, `_fpga` in synthesis.
- `ula_clocks.xdc` is scoped to the entity that holds the ULA's subsystems, and
  needs synthesis with `flatten_hierarchy none`.
- VSG formats the VHDL (`vsg_config.yaml`, pre-commit hook). Don't hand-align.

## Vivado and GHDL

There is no Vivado in a cloud session or on Ryan's second PC, so anything about
synthesis, timing or the board has to be run by Ryan. GHDL must be 6.0.0: older
versions can't compile `ula_tb`.

## The Z80 core

T80 from mist-devel/T80. `T80pa` is in the project because it runs from one clock
with two enables (`CEN_p`, `CEN_n`), so its strobes can move on either half of a
T-state, which the ULA's contention logic depends on. Milestone 2.2 checks it
against the Z80 datasheet.

## Log

- 2026-12-31: Stage 0 set up: submodules, `create_project.tcl`, `sim.sh`. In
  GHDL, `ula_tb` passes from the submodule (FPGA package) and T80pa ran a short
  program. Not yet run in Vivado.
