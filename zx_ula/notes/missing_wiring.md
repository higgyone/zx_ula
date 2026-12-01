# What's still unwired (as of phase6-io-devices @ 53a2624)

Found by going through every block's ports, deferred inputs, `=> open` connections and
"not built yet" notes. Your uncommitted `border_reg.vhd` isn't included (I haven't seen it yet).
Ordered roughly by how soon they block the top level.

---

## A. Small glue gates nobody owns yet

1. **ULA port decode.** One OR gate plus two qualifiers:
   - `ioreq_n = A0 OR IORQ_n` → `contention_handler_3.ioreq_n` (its header: "the OR gate is not built yet")
   - `port_rd_n = ioreq_n OR RD_n` → `keyboard_input.port_rd_n` (its header: "not built yet")
   - `port_wr_n = ioreq_n OR WR_n` → `border_reg`, and the audio latch later
   Check whether the book qualifies the read/write strobes with `ioreqtw3_n`
   (see A4) instead of the raw IORQ.
2. **Display-qualified c3 (`vid_c3` / `n_vid_c3`).** It's a DEFERRED input on **two**
   blocks: `ras_cas_generation.n_vid_c3` and `latch_and_shift_reg_control_clks.vid_c3_n`.
   `latch_and…` builds its own copy internally (`a_out = nborder AND c3`), but nothing
   outputs it. Decide who makes it (book) and feed both from one net.
3. **Border polarity.** `contention_handler_3.border` and `video_address_generation.border`
   want **active-high** border, but `video_sync` only outputs `nborder`. One inverter,
   in one place.
4. **`ioreqtw3_n`** (out of `contention_handler_3`) has **no consumer**. Find where the
   book uses it. My guess is it times the ULA's own data-bus drive/capture for the port
   (keyboard read / border write), which would make it the input to A1's strobes.

## B. Counter taps aren't brought out

This is the biggest gap. Nearly every block wants **c0–c8** (several want complements
too) and **v0–v8**:
- `ras_cas_generation`: c0, c1
- `latch_and_shift_reg_control_clks`: c0, c0_n, c1, c1_n, c2_n, c3_n
- `video_address_generation`: c0_n, c1, c1_n, c2, c2_n, c3..c7, v0..v7
- `contention_handler_3`: c0_n, c2, c3
- `yuv_video`: c4, c5, c6, c7_n, c8_n, v0
- `flash_clock`: v8_n

But `master_horiz_counter` sits **inside** `horiz_timing`, which only brings out `c8`, and
the vertical counter sits inside `video_sync`, which brings out **no** V taps at all.
Options:
- add the taps as outputs of `horiz_timing` → `video_sync` (simplest, keeps one counter instance), or
- move both counters up to the top level and have `video_sync` take them as inputs.

Also note the H counter has **no complement outputs** (the V counter does). So either add
`_n` outputs or put inverters at the top. The NOR-with-inverted-inputs style means
you'll want them.

## C. Clocks

5. **14 MHz from the Arty's 100 MHz** (MMCM; already decided). Then `clk_div_2` → `clk_7` / `clk_7_n`.
6. **Still open: the ripple-counter resync.** `ras_cas_generation` samples ripple-counter
   taps on `clk_14`, and its header flags this. `cpu_memory_access`'s register delay
   inherits the same question. Settle it before the top level.
7. **CPU clock to the soft Z80.** `contention_handler_3` gives `phicpu_n` (pin 32, with
   the PCB transistor still to add). If you use a soft core (T80 etc.), decide whether it
   runs on that gated clock or on a clock enable.

## D. Blocks not written yet

8. **`border_reg`** ✱ (yours, uncommitted). It also needs the port_wr_n from A1.
9. **Audio**: write D3 (MIC) and D4 (speaker), read D6 (EAR) onto the bus during
   `port_rd_n`. The book will show the shared EAR/MIC pin.
10. **INT generation.** This isn't in the CLAUDE.md plan at all. The ULA makes the 50 Hz
    `/INT` (once per frame, about 32 T-states long, tied to the V/H counters). Without it
    the ROM never scans the keyboard. Check the book for the exact gating.
11. **Data-bus pads.** `keyboard_input` drives D0–D4 as '0'/'H', but the INPUT side (the
    emitter follower) isn't modelled. That input is what feeds `pixel_data` / `attr_data`
    during video fetches and D0–D4 into `border_reg`. Something has to bring the
    bidirectional D0–D7 pins in and split them.
12. **DRAM address pins.** `video_address_generation` drives a0–a6 with `ae_n`, but
    nothing tri-states them yet (the CPU side goes through the external '157 muxes,
    selected by `ras_n`).

## E. Loose ends to decide, not build

- `video_sync.vrst => open`. Is it needed for INT (#10)?
- **Issue consistency:** `contention_handler_3` is the 6C001. `video_sync` gives both
  `n_sync_5c` and `n_sync_6c`, and `yuv_video` takes one `sync_n`. Pick the 6C
  variants throughout so the chip is one consistent issue.
- `pixel_serialiser`'s `data_out`, and the latch `q_bar` taps, left `open`. That's fine
  as long as the book has no consumer for them.

## F. Then the top level (`ULA.vhd`)

Once A–D exist, the top level is mostly wiring plus the off-chip models for the TB
(DRAM/ROM as block RAM, keyboard matrix, the PCB clock transistor). Draw the net list
on paper first: one row per net, with the driver and every consumer. That table
catches all the polarity mismatches before you write a line of VHDL.
