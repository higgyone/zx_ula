# cpu_memory_access.vhd: review 1

Reviewed: the untracked copy in `C:\repos\ULA` (2026-10-04), against
`ras_cas_generation.vhd` at 100f195 (your local copy is identical).
I'm checking against your code and the project's own decisions. I don't have the
book page, so where I say "I expect the book has X", please confirm.

---

## 1. The `not(not(...))` delays don't exist: 0 ns in sim, a wire after synthesis

This is the main answer to your question. As written, **CAS has no delay after
`ram_16` at all**, so you won't get the ~80 ns RAS→CAS gap.

- In simulation, a VHDL `not` with no `after` clause takes **0 ns** (just a delta
  cycle). `not(not(not(ram_16)))` changes in the same instant as `ram_16`.
- In synthesis, Vivado folds the chain: an even count becomes a wire and an odd
  count becomes one inverter.

You've already hit this three times. The headers of `ras_cas_generation`,
`latch_and_shift_reg_control_clks` and `video_address_generation` all say "an
inverter chain is 0 ns in simulation and is optimised to a wire by synthesis".
Same physics here.

**What actually happens with the code as it is (CPU read of 0x4000–0x7FFF):**
the Z80 drops MREQ_n and RD_n together, so `ram_16`, `ras_n`, `mux_select` and
`cas_n` all switch **in the same instant**. On a real DRAM that captures the
column with the row address still on the pins. For writes you happen to get a
gap, because WR_n falls about one T-state after MREQ_n. That's luck rather than
design.

**What the delays are protecting (worth writing in the header):**
1. `ram_16_n` delayed → `mux_select` switches the address mux from row to column
   only **after** RAS has latched the row (row hold time).
2. `mux_select` delayed again → CAS falls only **after** the column address has
   settled on the pins (column setup).

So the order is RAS ↓ → mux to column → CAS ↓, and both gaps need to be real.

**How to make them real:** this is the project's existing decision (see
`decisions` memory): **register-stage delays** clocked from the MMCM clock, the
same way `ras_cas_generation` does it. Things to work out:
- Which clock? `ras_cas_generation` registers on `clk_14`, so one stage = 71.4 ns.
  That's the same RAS→CAS gap the video side already uses (its header lists
  "RAS→CAS 71 ns (≥20)"). Using the same clock keeps CPU and video CAS timing
  consistent and avoids a new clock domain. If you really want ~90 ns, you'd
  need a faster MMCM clock (e.g. 28 MHz: 3 stages ≈ 107 ns, 2.5 using both
  edges ≈ 89 ns). Is the exact figure important, or is it only the ordering?
- That makes this the **third** deliberately non-gate-accurate block. Give it
  the same treatment: a ⚠ header note, plus the book's gate version kept in a
  `REFERENCE ONLY` comment block.
- Inputs `mreq_n`, `rd_n`, `wr_n` come from the CPU. If the CPU clock is derived
  from c0, they're related to `clk_14`, but think about which edge you sample on
  (same open "resync" question as before).

## 2. The CAS line has the wrong polarity

Compare your RAS and CAS lines:

```
ras_n     <= not(ram_16 or vid_ras);                          -- NOR
com_cas_n <= (not(not(mux_select)) or vid_cas_ac or vid_cas_b_d); -- plain OR
```

`ram_16`, `mux_select`, `vid_ras`, `vid_cas_ac` and `vid_cas_bd` are all
**active-high** ("1 = this side wants the strobe"). A NOR of active-highs gives an
active-low strobe, so `ras_n` is right. The CAS line is a plain **OR**, so
`com_cas_n` is high when CAS should be asserted, and `cas_n` comes out
**inverted**. I expect the book draws a 3-input NOR there, like the RAS one. It's
the same OR-vs-NOR slip as the old `hsync` bug.

## 3. Two blocks now both merge CPU and video strobes

`ras_cas_generation` already merges RAS/CAS:
`n_ras <= vid_ras_n and cpu_ras; n_cas <= vid_cas_n and cpu_cas;`
with `cpu_ras`/`cpu_cas` as DEFERRED inputs waiting for this block.

Your `cpu_memory_access` also merges them (`ras_n = NOR(ram_16, vid_ras)`, CAS
likewise). You need **one** merge point. Also, the signals don't line up as they
stand:

| `cpu_memory_access` wants | `ras_cas_generation` provides |
|---|---|
| `vid_ras` (active-high) | `n_vid_ras` (active-low) |
| `vid_cas_ac`, `vid_cas_b_d` (separate, active-high) | no separate CAS legs; one internal `vid_cas_n`, merged into `n_cas` |

Two ways to resolve it:
- **A (my recommendation, keeps the book's structure):** make `cpu_memory_access`
  the merge point as the book draws it. Strip the CPU merge out of
  `ras_cas_generation`: delete `cpu_ras`/`cpu_cas`, and have it output its video
  strobes only (keep the `n_vid_ras` tap for `video_address_generation`). Because
  the synchronous block already combines AC and BD into one `vid_cas`, you'd take
  a single `vid_cas` input here. Note that as a documented deviation from the
  book's two legs. Update `ras_cas_tb` for the port change.
- **B (smaller change):** keep the merge in `ras_cas_generation`, and have this
  block output only `cpu_ras_n` / `cpu_cas_n` (the CPU legs, before merging) into
  those deferred ports.

Either is fine. The thing to avoid is both.

## 4. Smaller things

- **Compile error:** `a15 : in std_logic, -- address 15` has a comma instead of a semicolon.
- **`mux_select` is internal only.** If the book's net drives the external
  row/column address multiplexers for the CPU side, it needs to be an **output
  port**. Without it nothing switches the address to the column before CAS, which
  is the whole point of the delay. Check the schematic.
- **Naming:** `n_wr` vs `rd_n` vs `mreq_n` makes three styles for the same idea.
  Use `wr_n` to match the others (this is the open "active-low naming" TODO in
  CLAUDE.md, so don't add a fourth). `vid_cas_b_d` → `vid_cas_bd` to match
  `vid_cas_ac` and the book's name.
- **`a_out`** says nothing. It's `NOR(wr, rd)` = "neither read nor write", so
  something like `no_rd_wr` reads better (unless the book labels it).
- **Header and port comments:** every other block has a header (what it does,
  ports, book page) and a comment on each port with its polarity. Here
  `vid_ras`, `vid_cas_*`, `rom_cs_n`, `ras_n` and `cas_n` have none, and polarity
  is exactly where #2 and #3 went wrong. The header's job is to stop that.
- **No contention / clock-stop logic here.** That's fine if the book puts it in a
  separate section (I'd guess the CPU clock chapter). Then this file is "CPU DRAM
  access", and contention is its own block next. Worth stating in the header so
  the plan in CLAUDE.md stays accurate.
- **The logic that is right:** `ram_16 = NOR(a15, a14_n, mreq_n)` = lower 16K
  AND MREQ active ✔. `rom_cs = NOR(a14, a15)` = 0x0000–0x3FFF ✔.
  `we = NOR(ram_16_n, wr_n)` = write to lower 16K ✔. `ras_n` ✔ (once #3 is settled).
- **Git:** your local `phase5-video` is 2 commits behind origin. Pull
  (fast-forward) before you commit this, ideally onto its own branch.

## 5. Testbench (`cpu_memory_access_tb.vhd`), self-checking, ends with `finish`

1. **Decode table:** step a15/a14 through 00/01/10/11 with MREQ low and high.
   Assert `rom_cs_n` is low only for 00, and RAS/CAS/WE only for 01 with MREQ low.
2. **Read cycle** to 0x4000: drop MREQ_n and RD_n together (Z80 T1). Assert
   `ras_n` falls first, then `cas_n` falls **at least N ns later**.
   *Write this check before fixing #1; it should fail on the current code. That
   failing check is your proof the delay was missing.*
3. **Write cycle:** MREQ_n in T1, WR_n a T-state later. Assert `we_n` low only
   while writing, and that CAS still follows RAS by ≥ N ns.
4. **Upper RAM (0x8000+) and ROM:** assert no RAS, CAS or WE from the CPU side.
5. **Video side:** pulse `vid_ras` / `vid_cas` with the CPU idle. Assert they
   reach `ras_n`/`cas_n` with the right polarity. This is the check that catches #2.
6. **Release:** MREQ_n high → RAS and CAS both de-assert, and WE goes inactive.

Once #1 is registered, drive a real `clk_14` in the TB and phrase check 2 as
"CAS falls exactly k clocks after RAS".
