#!/usr/bin/env bash
# Runs a testbench in GHDL (Linux, or Git Bash on Windows).
#
#   zx_ula/sim.sh ula_tb             the ULA's system test, on the FPGA flip-flops
#   PKG=sim zx_ula/sim.sh ula_tb     the same on the book's NOR gates (slower; GHDL
#                                    aborts on the known /V range check, see PLAN.md)
#   zx_ula/sim.sh my_tb --wave=my.ghw      extra options go to the simulation
#
# Your own files in zx_ula.srcs/ are picked up automatically.
set -euo pipefail
shopt -s nullglob

tb=${1:?usage: sim.sh <testbench> [ghdl run options]}
shift
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

files=()
for f in ula/ULA.srcs/sources_1/new/*.vhd; do
    case $f in
        */arty_top.vhd) ;;                                      # needs Vivado's clock IP
        */ula_build_pkg_*) [[ $f == *_"${PKG:-fpga}".vhd ]] && files+=("$f") ;;
        *) files+=("$f") ;;
    esac
done
files+=(ula/ULA.srcs/sim_1/new/ula_tb.vhd)
files+=(t80/T80_Pack.vhd t80/T80_Reg.vhd t80/T80_ALU.vhd t80/T80_MCode.vhd t80/T80.vhd t80/T80pa.vhd)
files+=(zx_ula.srcs/sources_1/new/*.vhd zx_ula.srcs/sim_1/new/*.vhd)

opts=(--std=08 -fsynopsys --workdir="$work")     # T80 uses std_logic_unsigned
ghdl -i "${opts[@]}" "${files[@]}"
ghdl -m "${opts[@]}" -Wno-hide "$tb"
ghdl -r "${opts[@]}" "$tb" "$@"
