# Port 0xFE: how the ULA is addressed

Written against `phase6-io-devices` @ 53a2624 (`contention_handler_3`, `keyboard_input`).
I've read "memory stressing format" as "addressing format". If you meant something else,
tell me.

---

## 1. What the Z80 puts on the bus for an I/O cycle

Every Z80 I/O cycle has a **16-bit** address, not 8:

| Instruction | A0–A7 | A8–A15 |
|---|---|---|
| `IN A,(n)` / `OUT (n),A` | n | the A register |
| `IN r,(C)` / `OUT (C),r` | C | B |

IORQ_n falls in T2, together with RD_n (read) or WR_n (write). The cycle is
T1, T2, TW (an automatic wait state), T3. You already rely on this in
`contention_handler_3`, where IORQ falls just after T2's rising edge.

## 2. The ULA only looks at A0

The ULA **partially decodes**: it is selected by `IORQ active AND A0 = 0`. It ignores
A1–A15. So **every even port is the ULA**, and 0xFE is just a convention.

Why 0xFE = `1111 1110` in particular: Sinclair's add-ons each decode *another* low
address bit as active low (the ZX Printer uses A2, Interface 1 uses A3/A4, and so on).
Writing to 0xFE pulls only A0 low, so no add-on thinks it is being addressed too.
Port 0xFA (`1111 1010`, A0 and A2 both low) would hit the ULA *and* the printer.

So in your design, the whole address decode is one gate:

```
ioreq_n = A0 OR IORQ_n        -- active low: "an I/O cycle to the ULA"
```

That's the "OR gate is not built yet" note in `contention_handler_3`'s header.

## 3. The high byte has a job on reads: keyboard half-row select

The ULA ignores A8–A15 as an *address*, but they go to the keyboard matrix as
half-row selects (active low). That's exactly the table in `keyboard_input`'s header:

- `LD A,0xFE : IN A,(0xFE)` → A8 = 0 → reads CAPS SHIFT, Z, X, C, V
- `LD A,0x7F : IN A,(0xFE)` → A15 = 0 → reads SPACE, SYM SHIFT, M, N, B
- `LD A,0x00 : IN A,(0xFE)` → all rows: "is any key down?"

On writes the high byte is ignored entirely.

## 4. The data format

**Read (IN):**

| Bit | Meaning | Your block |
|---|---|---|
| D0–D4 | keyboard columns k0–k4, active low ('0' = key down) | `keyboard_input` ✔ |
| D5 | not driven (input-only pin) | — |
| D6 | EAR input | audio block (to do) |
| D7 | not driven | — |

**Write (OUT):**

| Bit | Meaning | Your block |
|---|---|---|
| D0–D2 | border colour (b0 blue, b1 red, b2 green) | `border_reg` (to do) |
| D3 | MIC output (tape save) | audio block (to do) |
| D4 | EAR / speaker output | audio block (to do) |
| D5–D7 | ignored | — |

## 5. What this means for your next gates

From one shared `ioreq_n` you need two qualified strobes:

```
port_rd_n = ioreq_n OR RD_n     -- keyboard_input already expects this
port_wr_n = ioreq_n OR WR_n     -- border_reg / audio latch on this
```

Things to check in the book:
- **Where the book builds these gates.** Do they sit in the contention block, in the
  I/O block, or in a decode block of their own? You now have three consumers
  (`contention_handler_3`, `keyboard_input`, `border_reg`). Build the gates **once**
  and fan the outputs out.
- **When the write is captured.** Is the border/speaker latch transparent while
  `port_wr_n` is low (like your `data_latch_1_bit`), or edge-triggered? This decides
  exactly which T-state the border colour changes on, and border-effect demos depend
  on that.

## 6. How it ties back to contention

Because the full 16-bit address is on the bus during an I/O cycle, **the high byte also
feeds the memory-address leg of `contention_handler_3`**. That gives the four known
I/O contention cases (C = check, N = no check, :n = T-states):

| High byte 0x40–0x7F? | A0 = 0 (ULA port)? | Pattern |
|---|---|---|
| no | no | N:4 |
| no | yes | N:1, C:3 |
| yes | no | C:1, C:1, C:1, C:1 |
| yes | yes | C:1, C:3 |

Your header already explains the third row (no MREQ, so nothing masks it). A good TB
for `contention_handler_3` drives all four rows and checks the stall counts at each
of the 8 window phases. Note the `OUT (C),A` case where B = 0x40..0x7F and C = 0xFE.
That's the bottom row, and it's the one people most often get wrong.
