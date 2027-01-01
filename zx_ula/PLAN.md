# zx_ula — plan for a working ZX Spectrum 48K on the Arty A7

The ULA (github.com/higgyone/ULA) is finished: gate-accurate, `ula_tb` green,
and running on the Arty. This repo builds a Spectrum around it in two stages:

1. **Stage 1 — the ULA draws a picture.** No CPU yet. A test screen preloaded
   into RAM, shown on a real monitor.
2. **Stage 2 — add a Z80.** A Z80 core, ROM, the rest of the RAM and a
   keyboard, booting to the Sinclair copyright message.

A short **Stage 3** list at the end covers what comes after (tape, sound,
loading games).

This plan says **what** to build, **why**, and **how you will know it
works**. The VHDL is yours to write. Each milestone ends with a check, and
the order is chosen so that every new block is tested before something else
depends on it.

---

## Ground rules carried over from the ULA

- **Keep a system testbench as the regression gate**, as `ula_tb` was for the
  ULA. Here it will be `zx_tb`: it drives the board-level top and checks what
  comes out. Run it after every change.
- **Two builds stay.** Simulate with `ula_build_pkg_sim` (gate-accurate) for
  short runs; use `ula_build_pkg_fpga` in simulation when you need long runs
  (a ROM boot is about a second of Spectrum time, which is hours with the NOR
  cells and minutes with real flip-flops).
- **One clock domain where you can.** Everything in the ULA hangs off
  `clk_14`. Try to keep the rest of the Spectrum on `clk_14` too, using
  *clock enables* rather than new clocks. Every extra clock is another XDC
  lesson and another place for a crossing bug.
- **The ULA is a submodule, not a copy.** Fixes go into the ULA repo and are
  pulled in here, so there is one ULA.

---

## Stage 0 — set up the repo (half a day)

**Status (2027-01-01): done.** `create_project.tcl` makes the project in Vivado
2025.2 and `arty_top` builds with the same routed timing as in the ULA repo.

**What:**
- Add the ULA repo as a git submodule (e.g. `ula/`).
- A new Vivado project for zx_ula that adds the ULA's
  `ULA.srcs/sources_1/new/` files *from the submodule* (don't copy them),
  with `ula_build_pkg_sim.vhd` marked simulation-only and
  `ula_build_pkg_fpga.vhd` synthesis-only, all files VHDL-2008.
- Add `ula_clocks.xdc` from the submodule too: it is `SCOPED_TO_REF ula`, so
  it works with the ULA instantiated anywhere.
- The same folder layout as the ULA repo (`sources_1/new`, `sim_1/new`,
  `constraints/`), a `CLAUDE.md` design log, `.gitignore` for the Vivado
  generated folders, and the VSG config / pre-commit hook.

**Check:** a fresh clone with `git clone --recursive` opens in Vivado and
synthesises the existing `arty_top` from the submodule unchanged.

**Why first:** if the submodule path or package selection is wrong, every
later step fails in confusing ways.

---

## Stage 1 — the ULA draws a test image

### What the hardware will be

```
 100 MHz ──► MMCM ──► clk_14 ──────────────────────────────┐
                                                           │
                     ┌─────────── ula_core ───────────┐    │
                     │  ula (unchanged logic)         │◄───┘
  test "CPU" ──────► │  + digital RGB, BRIGHT, syncs  │
  (Stage 1.5)        │  + split pads (in/out/oe)      │
                     └───┬───────────┬────────────────┘
                 RAS/CAS/A0..A6/D    │ R G B BRIGHT, hsync, vsync (15.6 kHz)
                         ▼           ▼
                 video RAM 16K     scan doubler ──► palette ──► Pmod VGA
                 (block RAM,       (line buffer x2)   (4 bits     (31.25 kHz,
                  test screen)                         per colour)  50 Hz)
```

### Why VGA, and why a scan doubler

The Arty A7 has **no video connector**. The cheapest route is the
**Digilent Pmod VGA** (4 bits each of R, G, B plus HS/VS, takes two Pmod
ports; JB + JC leaves JA for your scope signals).

The Spectrum's video is PAL TV timing: **15.625 kHz lines, 50 Hz frames**.
Nearly all VGA monitors refuse 15 kHz. A **scan doubler** fixes that: store
each Spectrum line in a small buffer as it arrives, and send it out **twice**,
each time at double speed. The result is 31.25 kHz / 50 Hz, the same timing
as 576p (720×576@50), which most monitors and TVs with a VGA input accept.

A nice coincidence makes this easy: a Spectrum line is 448 pixels at 7 MHz
(64 µs). Played back in 32 µs, that is 448 pixels at **14 MHz**, which is
`clk_14`. So the doubler reads at `clk_14` and writes at the pixel rate, and
the whole video path stays in one clock domain.

**Decision to note (not needed yet):** if your monitor won't take 50 Hz
576p, the fallback is a full **frame buffer** feeding standard
640×480@60 (needs a 25.175 MHz clock and a second clock domain, and shows
tearing because 50 ≠ 60). The A7-35T has room for it (~225 KB of block RAM).
Find out early with milestone 1.3a.

### 1.1 — an FPGA-facing ULA (`ula_core`) — *in the ULA repo*

Step-by-step brief: [`notes/ula_core_brief.md`](notes/ula_core_brief.md).

The `ula` entity models the **40 pins of the real chip**: `'Z'`, `'H'`,
open collector, analogue millivolts. That is right for `ula_tb` and wrong
inside an FPGA, where there are no tri-states or pull-ups between blocks.
`docs/ula_interface.md` ("What changes for an all-FPGA Spectrum") lists what
is needed. In short:

| Needed | Why | Where it comes from today |
|---|---|---|
| `red`, `green`, `blue`, `bright` out | VGA needs digital colour, not /Y U V | internal `s_red..s_hl` in `ula` |
| `hsync`, `vsync`, `hblank_n` out | the scan doubler needs to know where a line and a frame start | `hsync_6c` is mapped `open` in `video_sync`; `vsync` already exported by `ula_timing` |
| `cpuclk` out (non-inverted) | Stage 2: the Z80's clock | `ula_memory_cpu`, mapped `open` |
| `ae_n` out | who owns A0..A6 (ULA during a fetch, else the CPU via the '157) | mapped `open` |
| each inout pad as `x_in`, `x_out`, `x_oe` | no `'Z'` / `'H'` inside the fabric | `d0..d7`, `a0`, `k0`, `ras_n`, `int_n`, `phicpu_n` |

**Recommended structure:** don't edit the pads out of `ula`. Instead:

- Rename the guts to `ula_core` with the split `in/out/oe` ports and the new
  outputs above.
- Keep `ula` as a thin pin-model wrapper around `ula_core` that turns each
  `out/oe` pair back into `'0'` / `'H'` / `'Z'`, exactly as now.

That way `ula_tb` keeps testing the real-pin behaviour, unchanged, and
zx_ula instantiates `ula_core` directly. (Name the inner entity what you
like; the point is *one* logic block, *two* faces.)

**Checks:**
- `ula_tb` passes with both packages, with only its external-name paths updated
  (the nets it reads move down into `ula_core`). This is the proof the split
  didn't change behaviour.
- A small addition to `ula_tb`: the new digital `red/green/blue/bright` ports
  equal the internal nets it already reads through external names. Once that
  passes, `ula_tb` can stop using external names.
- `arty_top` still builds, 0 loops.

### 1.2 — the video RAM (lower 16K) with a test screen

**What it is:** a synthesisable version of the DRAM in `ula_tb`'s board
model, built from block RAM.

- The ULA multiplexes a 14-bit address onto 7 pins: **row on A0..A6 when
  `ras_n` falls, column when `cas_n` falls**. The RAM block latches the row
  on the RAS edge and the column on the CAS edge, joins them into a 14-bit
  address, and returns the byte.
- Do the edge detection **in the `clk_14` domain** (register `ras_n` /
  `cas_n` and compare with last tick), not by clocking flip-flops on `ras_n`.
  That avoids two more clocks. It works because `ras_cas_generation` is
  synchronous to `clk_14` already.
- **Timing budget, worked from your own tables:** CAS falls at tick 1 of the
  4-pixel cycle, and the display-byte latch strobe is active at tick 2 and
  closes at tick 3 (`latch_and_shift_reg_control_clks` header). So the byte
  has to be on the bus about **one to two ticks (70–140 ns)** after CAS
  falls. A block RAM read takes one clock. **Work out on paper** which
  `clk_14` edge sees CAS low, which edge the address reaches the RAM, and
  which edge the data comes out, and confirm it lands before the latch
  closes. If it is tight, the fallback is a faster RAM clock from the same
  MMCM (28 or 56 MHz) on the read side only.
- **Preload** with a test screen. Two ways:
  - an inferred block RAM whose initial value comes from a VHDL function that
    reads a hex file with `textio` during elaboration (works in Vivado
    synthesis *and* in GHDL/xsim: one source of truth); or
  - the Block Memory Generator IP with a `.coe` file (Vivado-only).
  The first is the better learning exercise and keeps simulation identical.
- **What test screen:** something where a mistake is obvious. Suggestions:
  - the 6912-byte layout (6144 pixel bytes + 768 attribute bytes) with
    **every attribute different**: all 8 inks × 8 papers, BRIGHT on half,
    FLASH on a few cells;
  - pixel patterns that expose the **scrambled address**: a different
    pattern on each of the 8 pixel rows in a character cell, and each third
    of the screen labelled;
  - or a real `SCREEN$` file (a 6912-byte dump) you like. Any address bug
    turns a real picture into recognisable stripes.

**Check:** `zx_tb` (new) runs the ULA with *this* RAM block instead of
`ula_tb`'s behavioural DRAM, and the colour of every display pixel matches
the expected screen, like `ula_tb` does. Reuse `ula_tb`'s checking idea.

**Bonus check (very satisfying):** have the testbench **write one frame to a
`.ppm` image file** with `textio` (PPM is a text header plus RGB triples, the
easiest image format to write). Then you can *look* at the simulated frame
on your PC before you ever program the board.

### 1.3 — scan doubler, palette, VGA timing

**1.3a first: a VGA pattern generator on its own.** Before connecting the
ULA, build just the output timing (448 clocks per line at 14 MHz, 624 lines,
your own hsync/vsync) and show colour bars. This answers "does my monitor
accept 31.25 kHz / 50 Hz?" in an afternoon, before you have invested in the
doubler.

Then:

- **Line buffer:** two lines of storage (ping-pong): while one Spectrum line
  is being written, the previous one is read out twice. 448 entries × 4 bits
  (R, G, B, BRIGHT) per line: tiny, distributed or block RAM.
- **Write side:** one entry per Spectrum pixel. The ULA's pixel clock is a
  derived clock; rather than clocking the buffer on it, use a `clk_14`
  process with a **write enable** every second tick (you already know the
  phase: `clk_7`). Find the line start from the ULA's `hsync` (or `hblank_n`)
  edge, seen in the `clk_14` domain.
- **Read side:** a counter at `clk_14`, 0..447, run twice per Spectrum line,
  with **its own** VGA hsync and the vsync stretched to doubled lines. Don't
  forward the ULA's hsync: its width and position are for a TV.
- **Palette:** RGB + BRIGHT → 4 bits per channel. On a real Spectrum, normal
  colours are about 85 % of full scale and BRIGHT is 100 %, and black is
  black either way. So each channel is `0`, a "normal" level (about 12 or 13
  of 15) or `15`. Pick values that look right on your monitor.
- **Blanking:** the ULA already forces RGB to `'0'` in blanking. VGA also
  wants black outside its own active area; decide which of the 448 × 624
  positions you show (the full border is about 352 × 296 Spectrum pixels).

**Checks:**
- Testbench: feed the doubler a known pattern and check each input line comes
  out twice, in order, with the right sync positions and widths.
- `zx_tb`: dump the VGA output (not the ULA's RGB) to a `.ppm` and compare it
  with 1.2's image.
- Board: the test screen on the monitor. **Milestone 1 reached.**

### 1.4 — board top and constraints

- `zx_top` replaces `arty_top`: MMCM (reuse `clk_wiz_14`), `ula_core`, video
  RAM, scan doubler, Pmod VGA pins in the XDC (the Pmod VGA reference manual
  maps its 12 colour bits and HS/VS onto two Pmod connectors).
- Keep LEDs / JA for debug: `locked`, the 1 Hz `/INT` blink you already have.
- **Timing:** the new logic is all `clk_14`, so it adds no clocks. Check that
  the paths from ULA-derived signals (RGB, syncs, RAS/CAS) into your `clk_14`
  registers are timed and met.

### 1.5 — a "fake CPU" to test the CPU side without a Z80 (optional, recommended)

A small state machine driven by the board's switches and buttons that
performs **real Z80-style bus cycles** on the ULA: an `OUT (0xFE)` (border
colour from switches), an `IN (0xFE)` (keyboard / EAR bits to LEDs), and a
memory write into screen RAM (draw something with a button).

**Why:** Stage 2 has many new things at once (core, ROM, RAM, bus muxes,
keyboard). If the ULA's CPU side, the bus mux and the lower-RAM write path
already work with a simple, predictable master, a Stage 2 failure is narrowed
to the Z80 wiring.

**Checks:** border changes with the switches on the monitor; a button press
shows on an LED via `IN`; written bytes appear on screen.

---

## Stage 2 — a Z80 and a working Spectrum

### Memory map and buses

| Range | What | Contended | On the real board |
|---|---|---|---|
| 0x0000–0x3FFF | ROM, 16K | no | ULA's `rom_cs_n` |
| 0x4000–0x7FFF | lower RAM, 16K (screen at 0x4000–0x5AFF) | **yes** | the ULA's DRAM (1.2) |
| 0x8000–0xFFFF | upper RAM, 32K | no | separate DRAMs, decoded from A15 |

Block RAM needed: 16 + 16 + 32 = 64 KB of the A7-35T's ~225 KB.

**Two data buses.** On the real board, the CPU's data bus and the
ULA/lower-RAM bus are joined through **470 Ω resistors**. That lets the ULA
fetch video bytes on its side while the CPU reads ROM or upper RAM on the
other, and when they both drive, the ULA side wins at the ULA. In the FPGA
this becomes two buses and a few muxes:

- **ULA-side bus** (what the ULA's `d_in` and the lower RAM see): the lower
  RAM's output during its read; otherwise the CPU's data out (that is how a
  CPU write reaches the lower RAM and how `OUT (0xFE)` reaches the border
  latch).
- **CPU data in:** from ROM, upper RAM, or the ULA-side bus (lower-RAM reads,
  and the ULA's `IN (0xFE)` drive, where the ULA's `d_out`/`d_oe` win).
- **Lower RAM address:** the ULA's A0..A6 when `ae_n` says the ULA owns it,
  else the '157 mux model: CPU A0..A6 while `ras_n` is high, A7..A13 after it
  falls. This is the '157 in `ula_tb`'s board model, now as a mux.

Sketch it on paper as a table of "who drives, when" before writing any VHDL.
Every row of that table is a test case.

### Glue on the board (not inside the ULA)

- `ioreq_n` = Z80 `/IORQ` **OR** A0 (even ports only; see `ula_interface.md`).
- **Keyboard matrix:** the ULA reads 5 columns (`k0..k4`); the 8 half-rows are
  selected by the Z80's **A8..A15** (a half-row is active when its address
  line is low). The matrix itself is board logic: an 8 × 5 bit array of
  "pressed" flags, and `k(n)` = low if any pressed key in column *n* sits in
  a selected half-row.
- **Keyboard source.** The Arty has no PS/2 socket. Two options:
  - **USB-UART** (the Arty's micro-USB already has one): a small UART receiver
    plus a "key down / key up" protocol from a script on the PC. No extra
    hardware, easy to drive from a testbench. **Recommended first.**
  - **Pmod PS2** + a PS/2 keyboard: more authentic, more to write (PS/2
    receiver, scan-code → matrix table).

### Choosing and clocking the Z80 core

**Core:** **T80** (VHDL, open source, used by most FPGA Spectrums, e.g. in
MiSTer). It comes in several wrappers. Read their headers and choose:

- a **synchronous** variant with a **clock enable** (often called `T80se`):
  runs on `clk_14` and advances only when you pulse the enable; or
- the **asynchronous-bus** variant (`T80a`): aims at real Z80 pin timing,
  with strobes moving on both clock edges like a real Z80.

**Why this matters here more than in most projects:** the ULA's contention
and interrupt logic look at `/MREQ`, A14/A15 and `/IORQ` at **particular
half-T-states**. A real Z80 drops `/MREQ` half-way through T1 (on the falling
clock edge). If the core moves its strobes a half-cycle off, contention can
still "work" but be wrong by a T-state, and some games and demos will show it.

**Clocking recommendation:** keep the Z80 in the `clk_14` domain. Take the
ULA's new `cpuclk` output, register it at `clk_14`, and make **rising and
falling enables** from its edges (4 `clk_14` ticks per T-state when not
contended). Contention then simply stretches the gap between enables, as on
the real chip. The alternative (clocking the core directly from `cpuclk`
through a BUFG) is closer to the hardware but makes `cpuclk` a real clock,
adds clock-domain crossings to the RAMs and is harder to time. Revisit only if
the checks below fail.

**Imported:** mist-devel/T80, as the submodule `t80/`, with a third wrapper,
`T80pa`, in the project: one clock and separate enables for the two halves of a
T-state, which is exactly the clocking recommended above. `T80se` moves its
strobes only once per T-state, and `T80a` needs `cpuclk` as a real clock.

**Decision for you:** which T80 variant. Settle it with milestone 2.2's
timing comparison, not by preference.

### Milestones

**2.1 — core on its own.** T80 + ROM + upper RAM only, no ULA, running a
tiny hand-written test program (a few instructions assembled by hand or with
an assembler on the PC, loaded as the ROM). E.g. write a pattern to RAM, loop,
`HALT`.
*Check:* a testbench sees the expected bus cycles and RAM contents. You learn
the core's interface here, away from the ULA.

**2.2 — bus timing against the Z80 datasheet.** In simulation, compare the
core's `/MREQ`, `/RD`, `/WR`, `/IORQ` against the Z80 datasheet's timing
diagrams (opcode fetch M1, memory read/write, I/O, interrupt acknowledge),
relative to your enables.
*Check:* each strobe edge lands in the right half-T-state. This is where the
T80 variant decision is made.

**2.3 — core + ULA, test ROM.** Wire everything in the memory map table. Test
ROM: `OUT (0xFE)` through all 8 border colours, write a pattern into screen
RAM, enable interrupts in IM 1 and count frames in the handler, `IN (0xFE)`
in a loop.
*Checks (in `zx_tb`):*
- the border changes and the pattern appears (dump a `.ppm`);
- one interrupt per frame, acknowledged, handler runs;
- **contention timing:** the well-documented 48K pattern. A contended access
  in the display area is delayed by **6, 5, 4, 3, 2, 1, 0, 0** T-states
  depending on the T-state it starts in (the pattern repeats every 8
  T-states, starting near T-state 14335 after the interrupt). Write a test
  that times a few contended reads and checks the delays. If the 6,5,4,... is
  shifted, the core's strobe timing (2.2) or your enable generation is off.

**2.4 — real 48K ROM.** Load the Spectrum 48K ROM image. (Amstrad allows the
ROM to be distributed for emulator use; whether to commit the image to a
public repo is your call. The usual alternative is keeping it out of git and
loading it from a local file at build time.)
*Checks:*
- Simulation (with `ula_build_pkg_fpga` for speed): after about a second or
  two of Spectrum time (the ROM clears and tests the RAM first) the screen
  RAM holds the **"© 1982 Sinclair Research Ltd"** line. Dump the `.ppm`.
- Board: the copyright message on the monitor. **Milestone 2 reached.**

**2.5 — keyboard.** UART (or PS/2) → matrix → `k0..k4`.
*Checks:* a testbench types a key over the UART model and sees the matrix
change; on the board, type `PRINT 1+1` and get `2`. (In 48K BASIC, keys
produce keywords: `P` gives `PRINT`.)

---

## Stage 3 — later

- **Loading software.** Easiest first: a **snapshot loader** (`.sna` / `.z80`
  file sent over the UART into RAM and the CPU registers). Most authentic:
  tape audio into EAR (`d5` / the ULA's EAR path) from a PC sound card or a
  `.tap` player. Or a Pmod microSD.
- **Sound.** The speaker / MIC bits are digital inside the FPGA. A pin
  through an RC filter, or a Pmod AMP2, plays the beeper.
- **Contention-sensitive demos** as the final exam of the ULA timing (e.g.
  border-effect and multicolour demos).

---

## Risks and things to watch

- **Monitor compatibility** with 576p-style 50 Hz: find out at 1.3a.
- **Video RAM read timing** (1.2): work out the tick-by-tick budget before
  building; it is the one place where the RAM must be fast.
- **Z80 strobe timing vs the ULA's contention** (2.2–2.3): the subtle part of
  the whole project. The 6,5,4,3,2,1,0,0 test is the referee.
- **Simulation run time:** gate-accurate full boots are too slow. Use the
  fpga package for long runs; keep the sim package for short targeted tests.
- **Changes in the ULA repo** (1.1) are ULA work: keep `ula_tb` green with
  both packages before bumping the submodule here.
- Known open ULA item: GHDL's `ula_tb` with the sim package aborts on a
  `yuv` `v` range check (a C6..C8 ripple glitch at pixel 255→256 opens the
  burst window briefly). Harmless for the FPGA (/Y U V are unused there), but
  worth fixing before relying on GHDL for `zx_tb`.

---

## Order of work at a glance

| # | Milestone | Done when |
|---|---|---|
| 0 | Repo + submodule + project | fresh clone builds `arty_top` |
| 1.1 | `ula_core` / `ula` split, digital RGB + syncs + `cpuclk` out (ULA repo) | `ula_tb` green, both packages |
| 1.2 | Video RAM block, test screen | `zx_tb` pixels match, `.ppm` looks right |
| 1.3a | VGA timing alone | colour bars on your monitor |
| 1.3 | Scan doubler + palette | test screen on the monitor |
| 1.5 | Fake CPU (optional) | border from switches, `IN` to LEDs |
| 2.1 | T80 alone | test program runs in sim |
| 2.2 | Bus timing vs datasheet | variant chosen |
| 2.3 | T80 + ULA + test ROM | border, screen, interrupt, 6-5-4-3-2-1-0-0 |
| 2.4 | 48K ROM | copyright message on the monitor |
| 2.5 | Keyboard | `PRINT 1+1` → `2` |
