# Naming consistency review (main @ 8182737, 19 Oct 2026)

Every entity's ports and internal signals in `ULA.srcs/sources_1/new/` were compared. The aim is that when you wire the top level, one net has one name everywhere, so most port maps read `x => x`.

---

## 1. Same net, different names across entities (fix these before the top level)

These are the ones that will bite during wiring. The left column is the net; the right shows every spelling found.

| Net | Spellings in use | Where |
|---|---|---|
| Border flag (active low) | `nborder`, `border_n` | `video_sync`, `latch_and_shift_reg_control_clks` / `cpu_memory_access` |
| Border flag (active high) | `border` | `contention_handler_3`, `video_address_generation` (same net, inverted, so it needs an inverter at the top) |
| Horizontal blank (active low) | `nhblank`, `h_blank_n` | `video_sync`, `horiz_timing` / `attr_output_latch_border_select_mux`, `attr_output_latch_colour_mux` |
| Vertical sync | `vsync`, `v_sync` | `video_sync` out / `interrupt`, both attr mux blocks in |
| Composite sync (active low) | `n_sync_5c`, `n_sync_6c`, `sync_n` | `video_sync` out / `pal_v_burst`, `yuv_video`, `yuv_control_signals`, `yuv` in |
| Video RAS (active low) | `n_vid_ras`, `vid_ras_n` | `ras_cas_generation` out / `video_address_generation` in |
| Display-qualified c3 (active low) | `n_vid_c3`, `vid_c3_n` | `ras_cas_generation` / `latch_and_shift_reg_control_clks` |
| Video enable | `video_en`, `vid_en` | `latch_and_shift_reg_control_clks`, wrapper / `attr_data_latch_paper_border_mux` |
| Shift-register load | `s_load`, `sload` | control clocks, wrapper / `pixel_serialiser`, `shift8` |
| 7 MHz clock | `clk_7`, `clk_7_n`, `clk_7_pixel`, `clk`, `clk_in` | various (polarity differences are real; the name for each polarity should be fixed) |
| Border colour | `b0`/`b1`/`b2` (border_reg out), `border_colour_bgr(2 downto 0)` (wrapper), `border_colour(2 downto 0)` (attr latch) | Bits are blue, red, green, so the `_bgr` suffix is misleading |
| Bright / flash | `hl`/`fl` vs `al6_hl`/`al7_fl` | wrapper / attr latch |
| Colours | `red`/`green`/`blue` | port order is B,G,R in the wrapper, B,R,G in the colour mux, R,G,B in `yuv*` |
| Test clock A | `tclka_n` (test_modes out) to `tclk_a` (master_horiz_counter in) | name says inverted on one side and not on the other |
| Video CAS | `vid_cas_pulse` (control clocks out) vs `vid_cas_ac` / `vid_cas_bd` (ras_cas_generation) | check which one `cpu_memory_access` should really take |

## 2. The `s_` prefix on ports

`s_load` is a **port** on `latch_and_shift_reg_control_clks` and the wrapper, which clashes with the `s_` internal-signal rule (the control-clocks block even has an internal `s_s_load`). `shift8` already uses `sload` (the book's SLoad). Pick one, and keep `s_` off ports.

## 3. Active-low spelling (four styles in use)

- `_n` suffix: the majority (`port_rd_n`, `int_n`, `ras_n`, `c0_n`, `v3_n` ...)
- `n` prefix: `nborder`, `nhblank`, `n_sync_5c`, `n_vid_ras`, `n_vid_c3`. Since VSG lowercased `nBorder` to `nborder`, the prefix no longer stands out
- `_bar`: `q_bar` (`d_ff`, `data_latch_1_bit`, `shift8`, `single_bit_shift_register`)
- `qbar`: `d_ff_nor`, `trc_ff`, `tce_ff`, `trce_ff`

Related trap: `_n` sometimes isn't "active low". `yuv_control_signals` uses `_n` for the **sign of a coefficient**, and `tclka_n` / `tclkb_n` follow the book's net name. Those are documented book names, so they are fine as exceptions, but the CLAUDE.md rule should list them.

## 4. Internal signals

`s_` is used fully or partly in the newer blocks (`cassette_input`, `keyboard_input`, `io_port_decode_0xfe`, `interrupt`, `test_modes`, `yuv_video`, `vert_line_counter`, parts of `contention_handler_3`, `cpu_memory_access`, `latch_and_shift_reg_control_clks`, `horiz_timing`). Older blocks don't use it at all: `attr_*`, `data_latch_*`, `pixel_*`, `shift8`, `single_bit_shift_register`, `video_address_generation`, `flash_clock`, `pal_v_burst`, `bit3_counter`, the flip-flops, `ras_cas_generation`, `yuv`, `yuv_control_signals`, `video_sync` (one `s_vsync` only).

Other internal styles in use: `_int` (`q_int`, `outputint`), `_sig` (`d_sig`), `_r` (registers in `ras_cas_generation`), and anonymous gate outputs in three spellings: `a_o`, `a_out`, `a_0`.

Note that `_c` means **carry** in `vert_line_counter` and **current** in `yuv`.

## 5. Counter taps and what the top level can reach

`master_horiz_counter` outputs only true `c0..c8`, but consumers want `c0_n`, `c1_n`, `c2_n`, `c3_n`, `c7_n`, `c8_n`. `vert_line_counter` outputs both polarities. `video_sync` exports **no** counter taps at all (`c*`, `v*`), even though `interrupt`, `pal_v_burst`, `video_address_generation`, `flash_clock` and the control clocks all need them. Decide whether `video_sync` exports the taps (both polarities, like the vertical counter) or whether the top level instantiates the counters itself.

`video_sync`'s `tclk_a` port is marked unused ("horiz_timing ties it to '0'"), so test mode A can't currently reach the C6..C8 counter through `video_sync`.

## 6. Files, entities and architectures

- File/entity mismatch: `single_bit_shift_reg.vhd` holds entity `single_bit_shift_register`. Already on the TODO list: `Vert_Line_counter.vhd`, `D_FF.vhd`, `D_FF_tb`, `b3_tb`.
- Architecture names: `behavioral` and `behavioural` (`yuv`), `structural` and `structure` (`single_bit_shift_register`), plus `synchronous` and `t_structure`.
- Port order: `yuv` interleaves inputs and outputs; `contention_handler_3` and `latch_and_shift_reg_control_clks` don't follow clock, reset, inputs, outputs.
- Data buses: I/O blocks use single bits (`di_0`, `do_6`), video blocks use vectors (`pixel_data(7 downto 0)`). That's fine if the top level slices one `d(7 downto 0)` bus, which is what CLAUDE.md already says.
