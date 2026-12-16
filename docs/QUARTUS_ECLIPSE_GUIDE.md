# Пошаговая инструкция: сборка Snake с нуля в Quartus Prime и Eclipse (GUI)

В архиве оставлены **только исходные файлы**, без заранее созданного проекта, PLL и Qsys — чтобы вы могли пройти все шаги вручную от пустого проекта до запуска на плате **DE2-115 + TRDB-LTM**.

---

## Шаг 1. Создание проекта в Quartus Prime 18.1

1. Распакуйте архив в удобную папку (например, `my_snake/`).
2. Откройте **Quartus Prime 18.1 Lite Edition**.
3. Меню **File → New Project Wizard...** → **Next**.
4. Укажите папку `my_snake/`:
   - **Name of this project:** `SnakeTop`
   - **Name of top-level design entity:** `SnakeTop`
   - Нажмите **Next** → выберите **Empty project** → **Next**.
5. На шаге **Add Files** добавьте все исходники из `hw/` и файл таймингов `SnakeTop.sdc`:
   - `hw/three_wire_controller.v`
   - `hw/lcd_spi_cotroller.v`
   - `hw/adc_spi_controller.v`
   - `hw/clock_tick_gen.vhd`
   - `hw/lfsr_rng.vhd`
   - `hw/tile_map_bram.vhd`
   - `hw/lcd_matrix_ctrl.vhd`
   - `hw/SnakeTop.vhd`
   - `SnakeTop.sdc`
6. На шаге **Family, Device & Board Settings**:
   - **Family:** `Cyclone IV E`
   - **Available devices:** выберите **`EP4CE115F29C7`** (плата DE2-115).
   - **Next → Next → Finish**.

---

## Шаг 2. Создание `ltm_pll` (50 МГц → 33.2 МГц) через IP Catalog

1. Откройте **Tools → IP Catalog**.
2. Найдите **Library → Basic Functions → Clocks; PLLs and Resets → PLL → ALTPLL** и дважды кликните.
3. Укажите имя файла **`hw/ltm_pll`** (итоговый путь `hw/ltm_pll.vhd`), выберите **VHDL** → **OK**.
4. В мастере **ALTPLL**:
   - **Device speed grade:** `7`
   - **What is the frequency of the inclk0 input:** `50.000 MHz`
   - Отметьте галочки `Create an 'areset' input` и `Create 'locked' output` → **Next** → **Next**.
   - На странице **Output Clocks (`clk c0`)**:
     - Выберите **Enter output clock frequency:** **`33.200 MHz`** (или Multiplication factor `83`, Division factor `125`).
   - Нажимайте **Next** до конца → **Finish** → на вопрос о добавлении `.qip` в проект нажмите **Yes**.

---

## Шаг 3. Создание Nios II в Platform Designer (Qsys)

1. Откройте **Tools → Platform Designer**.
2. Правой кнопкой по `clk_0` → **Rename** → переименуйте в `clk_reset` (проверьте **Clock frequency:** `50000000` Hz).
3. Через **IP Catalog** (слева) добавьте и настройте компоненты:
   - **Nios II Processor**:
     - Выберите **Nios II/e** (Tiny, не требует лицензии).
     - Переименуйте в `cpu`.
   - **On-Chip Memory (RAM or ROM)**:
     - Data width: `32`, Total memory size: **`65536`** bytes (64 KB), `Writable` = галочка.
     - Переименуйте в `ram`.
   - **JTAG UART**:
     - Параметры по умолчанию (`64` bytes), переименуйте в `jtag_uart`.
   - **PIO (Parallel I/O)** — добавьте **8 штук** и переименуйте ровно так:
     1. `raw_x` — Width: `12`, Direction: **Input**
     2. `raw_y` — Width: `12`, Direction: **Input**
     3. `pen_down` — Width: `1`, Direction: **Input**
     4. `rand_val` — Width: `16`, Direction: **Input**
     5. `game_tick` — Width: `1`, Direction: **Input**, включите **Synchronously capture** → Edge type: **`RISING`**, поставьте галочку **Enable bit-clearing for edge capture register**
     6. `tile_ctrl` — Width: `13`, Direction: **Output**, Reset value: `0`
     7. `active_key` — Width: `4`, Direction: **Output**, Reset value: `0`
     8. `game_state` — Width: `2`, Direction: **Output**, Reset value: `0`
4. **Соединения во вкладке System Contents:**
   - `clk_reset.clk` → `clk` (`clk1` у `ram`) **всех** модулей.
   - `clk_reset.clk_reset` и `cpu.debug_reset_request` → `reset` (`reset1` у `ram`) **всех** модулей.
   - `cpu.instruction_master` → `ram.s1` и `cpu.debug_mem_slave`.
   - `cpu.data_master` → `ram.s1`, `cpu.debug_mem_slave`, `jtag_uart.avalon_jtag_slave` и `.s1` всех 8 `PIO`.
   - **IRQ:** в колонке **IRQ** соедините `cpu.irq` с `jtag_uart.irq` (номер `0`).
   - Откройте параметры `cpu` (двойной клик) → вкладка **Vectors**:
     - Reset Vector Memory: `ram.s1` (Offset `0x0`)
     - Exception Vector Memory: `ram.s1` (Offset `0x20`)
   - В колонке **Export** (двойной клик): экспортируйте `clk_in` как `clk`, `clk_in_reset` как `reset`, и `external_connection` у всех 8 PIO под их точными именами (`raw_x`, `raw_y`, `pen_down`, `rand_val`, `game_tick`, `tile_ctrl`, `active_key`, `game_state`).
5. Меню **System → Assign Base Addresses** (убедитесь, что внизу нет красных ошибок).
6. **File → Save As...** → сохраните в корень проекта под именем **`nios_snake.qsys`**.
7. Меню **Generate → Generate HDL...**:
   - **Synthesis:** выберите **`VHDL`** → нажмите **Generate** → после завершения **Close** и закройте Platform Designer.
8. В Quartus добавьте сгенерированный Qsys в проект:
   - **Project → Add/Remove Files in Project...** → **Add** → выберите `nios_snake/synthesis/nios_snake.qip` → **OK**.

---

## Шаг 4. Импорт распиновки из файла

1. Меню **Assignments → Import Assignments...**.
2. Нажмите **`...`**, выберите файл **`pins_SnakeTop.qsf`** → **OK**.
3. Откройте **Assignments → Pin Planner** и убедитесь, что все 38 портов (`in_clock = PIN_Y2`, `in_reset_n = PIN_M23`, `LTM_*`, `in_ADC_*`) привязаны к пинам с уровнем `3.3-V LVTTL`.

---

## Шаг 5. Компиляция и прошивка FPGA

1. Нажмите **Processing → Start Compilation** и дождитесь `0 errors`.
2. Подключите к компьютеру **DE2-115** (USB-Blaster + питание) и подключите шлейф **TRDB-LTM** во внутренний разъём GPIO (`JP5`).
3. Откройте **Tools → Programmer** → **Hardware Setup...** → выберите **USB-Blaster** → **Close**.
4. Убедитесь, что добавлен `output_files/SnakeTop.sof` и стоит галочка **Program/Configure**, затем нажмите **Start** (`100% (Successful)`).

---

## Шаг 6. Сборка и запуск C-кода в Eclipse (Nios II SBT)

1. В Quartus откройте **Tools → Nios II Software Build Tools for Eclipse**.
2. Укажите папку Workspace (например, `my_snake/software_ws`) → **OK**.
3. В Eclipse: **File → New → Nios II Application and BSP from Template**.
4. В **SOPC Information File name** выберите **`nios_snake.sopcinfo`** из папки вашего проекта.
5. Заполните:
   - **Project name:** `SnakeApp`
   - **Templates:** **`Blank Project`**
   - Нажмите **Finish**.
6. Добавьте исходник `sw/main.c` в проект `SnakeApp`:
   - Правой кнопкой по `SnakeApp` → **Import... → General → File System** → укажите папку `sw/` и отметьте `main.c` → **Finish**.
7. Включите компактную библиотеку C, чтобы код точно влез в 64 КБ On-Chip RAM:
   - Правой кнопкой по `SnakeApp_bsp` → **Nios II → BSP Editor...**
   - Поставьте галочки **`enable_small_c_library`** и **`enable_reduced_device_drivers`**.
   - Нажмите **Generate** → **Exit**.
8. Правой кнопкой по `SnakeApp` → **Build Project**.
9. Правой кнопкой по `SnakeApp` → **Run As → Nios II Hardware** (если спросит кабель — выберите `USB-Blaster` на вкладке **Target Connection** → **Refresh Connections** → **Apply → Run**).
10. В окне **Nios II Console** появится:
    `Snake ready! Tap any Soft-Key on LCD to start.`
    Можно играть на сенсорном экране.
