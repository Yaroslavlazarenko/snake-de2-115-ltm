# Snake Game — DE2-115 FPGA + TRDB-LTM Touch LCD (HW/SW Co-Design)

Course project for **Hardware/Software Co-Design (WS 2025/2026, Task 7)** at Anhalt University of Applied Sciences (FB 6 / EMW).

- **Board:** Terasic DE2-115 (`EP4CE115F29C7`, Cyclone IV E)
- **Display & Touch:** Terasic TRDB-LTM (`800 x 480` RGB24 LCD + AD7843 resistive touch screen)
- **Tools:** Intel Quartus Prime 18.1 Lite + Platform Designer + Nios II SBT / Eclipse

---

## Repository Layout

| Path | Description |
|---|---|
| `hw/` | VHDL & Verilog hardware modules (`SnakeTop.vhd`, `clock_tick_gen.vhd`, `ltm_pll.vhd`, `lfsr_rng.vhd`, `tile_map_bram.vhd`, `lcd_matrix_ctrl.vhd`, Terasic SPI drivers) |
| `sw/main.c` | C game software for Nios II (`Soft-Key Decoder`, `Food Placement Manager`, `Snake FSM`) |
| `qsys/` | Platform Designer Tcl script (`create_snake_nios.tcl`) |
| `prebuilt/` | Ready-to-flash `SnakeTop.sof` and `SnakeApp.elf` |
| `run.sh` | Programs FPGA + runs Nios II + opens `nios2-terminal` |
| `build_all.sh` | Full automated build from CLI (`Qsys -> Quartus -> BSP -> ELF`) |
| `pins_SnakeTop.qsf` | DE2-115 + TRDB-LTM pinout for *Assignments -> Import Assignments...* |
| `manual_starter/` | Clean starter kit (without `.qpf`, `.qsys`, or `ltm_pll`) for building 100% from scratch in GUI |
| `docs/` | Block diagrams (`Block-diagram.html`, `Sublevel.html`), signal glossary (`signals_explanation.md`), GUI guide (`QUARTUS_ECLIPSE_GUIDE.md`), and Word report (`Snake_HW_SW_Report.docx`) |

---

## Option A: Ready to Run (10 seconds, no compilation needed)

Connect DE2-115 power + USB-Blaster and attach TRDB-LTM to the innermost 40-pin GPIO header (`JP5`), then run:

```bash
./run.sh
```

`run.sh` flashes `prebuilt/SnakeTop.sof` and runs `prebuilt/SnakeApp.elf` on Nios II.

---

## Option B: Full CLI Rebuild

To regenerate Qsys, recompile VHDL/Verilog in Quartus, and rebuild the C ELF:

```bash
./build_all.sh
./run.sh
```

After editing only `sw/main.c`, rebuild and re-flash quickly with:

```bash
./run.sh -b
```

---

## Option C: Build Manually From Scratch in Quartus & Eclipse GUI

If you want to go through every GUI step yourself (New Project Wizard, `ALTPLL` IP Catalog, Platform Designer, Import Pins, Quartus Programmer, Nios II Eclipse):

1. Open **`manual_starter/`** (or copy it to a separate working folder).
2. Follow **`manual_starter/QUARTUS_ECLIPSE_GUIDE.md`** step by step.
3. Import pin assignments from **`manual_starter/pins_SnakeTop.qsf`** via **Assignments -> Import Assignments...**.
