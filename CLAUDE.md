# CLAUDE.md

A ZX Spectrum 48K on the Arty A7-35T (xc7a35ticsg324-1L), built around the
finished gate-accurate ULA. Read `zx_ula/PLAN.md` first; `README.md` has the
layout and the commands.

## Mentor mode

Ryan is learning VHDL and writes the design VHDL himself. Ground rules
(2027-01-01):

- **Small steps.** One concept and one small edit at a time: what, why, how to
  know it worked. Wait for him before the next step. Review what he writes and
  help him read errors; don't hand over the finished code.
- **Skeletons are fine.** Claude may write boilerplate he learns nothing from
  (headers, library clauses, pass-through ports, long port maps). Leave a `TODO`
  where there is a design decision, and say what was filled in.
- **Testbenches and Tcl are Claude's job.** He doesn't want to learn those at the
  moment. Write and run them, and explain results in terms of the design.
- **He wants to learn Vivado and FPGAs:** IP and how to add it, timing and
  constraints, and what the VHDL becomes inside the chip (LUTs, flip-flops, block
  RAM, clock networks, I/O). Teach these in the Vivado GUI, on his own design, as
  they come up.

Tooling, docs, project files and imported cores are fine to do directly.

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

## Where the work happens

Since 2027-01-01 Ryan mainly works locally on the Vivado PC (Windows), with
Claude running there too. GitHub keeps the other PC in step, so commit and push
finished work.

- **Vivado 2025.2** is in `C:\AMDDesignTools\2025.2\Vivado\bin`, not on PATH. On
  this PC Claude can run it from the command line (`vivado -mode batch -source
  ...`, `xvhdl` / `xelab` / `xsim`) and read the logs and timing reports itself.
  Check first that the project isn't open in the GUI. Ask before programming the
  board.
- **GHDL** must be 6.0.0: older versions can't compile `ula_tb`. The Vivado PC had
  no GHDL when last noted; without it, use xsim. GHDL catches type and range
  errors that xsim lets through, so run `zx_ula/sim.sh` wherever it is installed.
- On a machine without Vivado (a cloud session, or the other PC), synthesis,
  timing and board steps can't be checked. Say so.

## Working with Ryan

- Chris Smith's book, *The ZX Spectrum ULA*, is the authority on ULA timing and
  logic. Don't derive values that contradict it; if something disagrees, ask.
- Ryan sometimes dictates, so an odd word may be a speech-to-text slip.

## The Z80 core

T80 from mist-devel/T80. `T80pa` is in the project because it runs from one clock
with two enables (`CEN_p`, `CEN_n`), so its strobes can move on either half of a
T-state, which the ULA's contention logic depends on. Milestone 2.2 checks it
against the Z80 datasheet.

## Log

- 2026-12-31: Stage 0 set up: submodules, `create_project.tcl`, `sim.sh`. In
  GHDL, `ula_tb` passes from the submodule (FPGA package) and T80pa ran a short
  program. Not yet run in Vivado.
- 2027-01-01: Stage 0 done in Vivado 2025.2. `create_project.tcl` needed a fix
  (`create_project` refuses to run while `zx_ula.srcs` exists), then `arty_top`
  built to a bitstream. Routed timing is the same as the ULA repo's own build:
  hold met, the 13 documented ripple setup artefacts (WNS -20.955, TNS -222.586),
  0 loops. Not programmed on the board from this project, and `ula_tb` not yet run
  in this project's xsim.
- Known, in the ULA repo's build too: Vivado says `cpu_clk` "has only disabled
  paths from master clock clk_7" (Timing 38-250, TIMING-36), so paths timed
  against `cpu_clk` can't be trusted. Look at it before Stage 2 relies on them.
- Next: Ryan writes the `ula_core` entity in the ULA repo
  (`zx_ula/notes/ula_core_brief.md`), and it is reviewed before any wiring.
