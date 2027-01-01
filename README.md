# zx_ula

A ZX Spectrum 48K on a Digilent Arty A7-35T, built around the gate-accurate
[ULA](https://github.com/higgyone/ULA) and a T80 (Z80) core.

[`zx_ula/PLAN.md`](zx_ula/PLAN.md) has the stages and what each one must prove.
The next block to write is described in
[`zx_ula/notes/ula_core_brief.md`](zx_ula/notes/ula_core_brief.md).

## Get it

```
git clone --recursive https://github.com/higgyone/zx_ula.git
```

In a clone you already have: `git pull`, then `git submodule update --init`.

## Layout

```
zx_ula/
  PLAN.md, notes/        the plan and the design notes
  create_project.tcl     makes zx_ula.xpr (run once)
  sim.sh                 runs a testbench in GHDL
  ula/                   submodule: the finished ULA
  t80/                   submodule: the Z80 core (top used here: T80pa)
  zx_ula.srcs/
    sources_1/new/       this project's VHDL
    sim_1/new/           its testbenches
    constrs_1/new/       arty_a7_35.xdc, the board pins
```

## Vivado

First time only, in the Vivado Tcl console:

```
source <path to repo>/zx_ula/create_project.tcl
```

This makes `zx_ula/zx_ula.xpr` with `arty_top` (the ULA's smoke test) as the
synthesis top and `ula_tb` as the simulation top. Generate a bitstream to prove
the setup, then commit `zx_ula.xpr` and `zx_ula.srcs/sources_1/ip/`. On other
PCs, just open the project.

## GHDL

GHDL 6.0.0, from Git Bash or Linux: `zx_ula/sim.sh ula_tb`

## Changing the ULA

Work in your own clone of the ULA repo, not in `zx_ula/ula/`. When the change is
merged there, move this repo on to it:

```
git submodule update --remote zx_ula/ula
git add zx_ula/ula
git commit -m "Update the ULA"
```

## Licences

This repo and the ULA are MIT. The T80 is BSD-style: its notice is at the top of
each file in `zx_ula/t80/` and has to go with any bitstream you distribute.
