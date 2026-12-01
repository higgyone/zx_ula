# cpu_memory_access.vhd: what it has to do

Mentor brief, written against `phase5-video` @ 100f195. This says **what** to build
and **why**. The gate equations are yours to take from Chris Smith's book; where I
quote numbers below they are the *observable behaviour* (what emulators measure),
which your gates must reproduce. If the book says something different, the book wins.

---

## 1. The one idea that makes it all click

The 48K ULA has **no arbiter**. The CPU and the video both use the lower 16K DRAM
(0x4000–0x7FFF), and the ULA avoids collisions by a single trick:

> **It stops the Z80's clock.** If the CPU is about to touch the lower 16K while the
> video is (or is about to be) fetching, the ULA holds the CPU clock **high** until the
> fetch window is over. The Z80 is static, so it just freezes mid-T-state.

Because of that, by the time the CPU actually asserts MREQ for a lower-16K access, the
video is guaranteed to be idle. That is why your `ras_cas_generation` can simply AND
`vid_ras_n` with `cpu_ras` and never worry about both being low at once. The
"arbitration" lives entirely in the clock stop. Keep that in mind, because it means
this block's job is to make sure that invariant is always true.

Note: the plan in CLAUDE.md (Phase 6) says `contention.vhd — WAIT signal… 5,5,4,4,3,3,2,2`.
That describes a different machine. The 48K does **not** use /WAIT; it stretches the
clock, and the 48K pattern is 6,5,4,3,2,1,0,0. Worth correcting that line when you
update the docs.

---

## 2. Where the CPU clock comes from (you already have it)

One T-state = 2 pixels. 448 pixels per line / 2 = **224 T-states per line**, and the
CPU clock is 3.5 MHz = 7 MHz / 2. Which counter bit already toggles at 3.5 MHz? **c0.**
So the free-running CPU clock is essentially c0 (check the book for its exact polarity
and whether it's taken from c0 or a phase of clk_7). The contention logic is then a
gate that **forces that clock high** when the stop condition is true.

Questions to answer from the book before writing anything:
- Is the CPU clock c0, c0_n, or something combined with clk_7?
- Is the stop condition **latched** so the clock can only ever freeze while it's high
  (no runt pulses)? A glitchy CPU clock would crash a real Z80, so I'd expect a latch
  or a carefully ordered gate. Find it.

---

## 3. The stop condition: three ingredients ANDed together

### a) "The video might be using the RAM" (timing window)
- Only on **display lines** and only during the **256 display pixels** (128 T-states).
  You already have this as `nborder` / `video_en` / `vid_c3`. Look at which one the
  book's contention gate uses; it matters because `video_en` is latched on c3 and is
  shifted relative to raw `nborder`.
- Within each 16-pixel (8 T-state) group (c3..c0), the clock is held for a window
  that's longer than the 8-pixel c3 fetch burst, because it has to cover:
  the address-enable opening a pixel early (`ae_n`, the `c0·c1·c2` term in
  `video_address_generation`), the burst itself, and the fact that the fetch is
  shifted one c2 period late (your a0-latch comment explains this).

**Work the pattern out yourself; it's a good exercise.** If the clock is held for a
window of W T-states out of every 8, a CPU that arrives at the first T-state of the
window waits W, one arriving a T-state later waits W−1, and so on, and one arriving
outside the window waits 0. The observed 48K pattern 6,5,4,3,2,1,0,0 therefore tells
you W = 6 T-states = 12 pixels out of every 16. Find the decode of c0..c3 in the book
that is "true for 12 of 16 counts" and check it lines up with where your fetches are.

(The famous "first contended T-state is 14335" is the same fact expressed in
frame-relative T-states from the INT. Your V counter puts display at V=0, so your
number will look different. Don't chase 14335; chase "the window lines up with the
fetch".)

### b) "The CPU is about to touch contended memory" (address decode)
- Contended = **A15 = 0 and A14 = 1**. Two address lines, nothing more.
- Here's the subtle bit: the 48K ULA decides from the **address bus**, not from MREQ
  being asserted. That's why Z80 internal cycles that leave a contended address on the
  bus (e.g. the extra cycles in `INC (HL)` or `LD A,(IX+d)`) also get delayed. It's
  also why "snow" happens when I is set to 0x40–0x7F (refresh puts IR on the bus).
- Check how the book uses **MREQ_n**. My understanding is that it's used to make sure
  the clock is only stopped at the **start** of a cycle (before MREQ falls), so once a
  CPU access is underway it isn't frozen in the middle of it. Confirm against the
  schematic.

### c) I/O contention (the ULA's own port)
- The ULA answers **any port with A0 = 0** (0xFE is just the conventional one). Those
  I/O cycles must also be stopped, because the ULA has to drive/read the data bus
  through its own pins, and it can't do that mid-fetch.
- Inputs: **IORQ_n** and **A0**. Also note an I/O address with A15..A14 = 01 gets
  contended by rule (b) during T1 regardless, which gives the well-known four I/O
  cases (high byte contended or not × A0 = 0 or 1). You don't need to implement the
  four cases explicitly; they should fall out of (b) + (c). Good TB check, though.
- Decode `ula_port_sel = IORQ active AND A0 = 0` here or in a separate block. Your
  `border_reg`, `keyboard` and `audio` blocks will all need it, so decide where it
  lives once.

---

## 4. The CPU's own DRAM strobes (the deferred inputs you left)

`ras_cas_generation` has two DEFERRED inputs, `cpu_ras` and `cpu_cas`. This block is
their real source. For a lower-16K access (A15=0, A14=1, MREQ_n=0):
- `cpu_ras_n` follows MREQ (row captured when MREQ falls).
- `cpu_cas_n` follows a short delay after RAS, gated by RD_n or WR_n (for writes, CAS
  should fall after the data is valid, which on the Z80 is when WR_n goes low).
- The book will also show who drives the address pins in the CPU phase. On the 48K the
  ULA's a0..a6 are only driven while `ae_n` is low; for CPU accesses the address comes
  through external multiplexers. Check whether the ULA outputs the mux select for
  those, and if so it belongs here.

This is the same problem you hit in `ras_cas_generation`: the book creates the
RAS→CAS gap with analogue delays. Per your earlier decision (block RAM, register-stage
delays clocked from the MMCM), expect this to be the **third** deliberately
non-gate-accurate piece. Document it the way you did there.

---

## 5. Ports to plan for (names are suggestions, follow your conventions)

| Direction | Signal | Why |
|---|---|---|
| in | `clk_7` / `clk_7_n` (and maybe `clk_14`) | to build/latch the CPU clock cleanly |
| in | `c0..c3` (+ complements the NORs need) | position in the 8-T-state group |
| in | display qualifier (`nborder` / `video_en` / `vid_c3_n`) | contention only during display |
| in | `a14`, `a15` | contended address decode |
| in | `a0`, `iorq_n` | ULA port / I/O contention |
| in | `mreq_n`, `rd_n`, `wr_n` | start-of-cycle qualifier, CPU RAS/CAS |
| out | `cpu_clk` | stoppable 3.5 MHz clock to the Z80 |
| out | `cpu_ras_n`, `cpu_cas_n` | into ras_cas_generation's deferred ports |
| out | `ula_port_sel` (optional here) | for border/keyboard/audio |

Keep the port order rule: clocks, reset, enables, other inputs, outputs.

---

## 6. FPGA traps to think about before you start

1. **Clock gating.** Gate-accurate means `cpu_clk` is a gated clock. On an FPGA a
   gated clock driving a soft Z80 (e.g. T80) is asking for trouble. Consider
   outputting **both**: the gate-faithful `cpu_clk` (for the TB and the docs) and a
   `cpu_clk_en` the soft CPU can use with the 14 MHz/7 MHz clock. Decide this now; it
   affects the top level.
2. **Ripple counter again.** This is the same open question as in
   `ras_cas_generation`: c0..c3 come off the ripple counter. If the stop decision is
   sampled on a clock edge, the sample must land after the ripple settles. Settle the
   "resync inside the block or at the integration point" question once and apply it
   here too.
3. **The no-collision invariant.** Write a TB assertion that `vid_ras_n = '0'` and
   `cpu_ras_n = '0'` are **never** true at the same time. That single check proves the
   contention window is wide enough.

---

## 7. Testbench ideas (self-checking, with `finish`)

- Drive the real `video_sync` timing, then issue a lower-16K access starting at each of
  the 8 T-state phases of a display group. Measure how many CPU clocks get swallowed;
  assert 6,5,4,3,2,1,0,0 (rotated to wherever your window starts).
- Same access to 0x8000+: assert 0 delay always.
- Same access on a border line, and in the right-border pixels of a display line:
  assert 0 delay.
- I/O to an even port vs an odd port, with high byte 0x40 vs 0x00: four cases.
- The collision invariant from 6.3, checked continuously.
- Assert `cpu_clk` never produces a pulse shorter than one 7 MHz half-period.

---

## When you push

Push `cpu_memory_access.vhd` (and a TB if you have one) to a branch and tell me in the
thread. I'll review it against this list and the book's logic, and point at what to
change rather than rewrite it.
