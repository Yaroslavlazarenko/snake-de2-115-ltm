library ieee;
use ieee.std_logic_1164.all;

-- Top-Level Entity: connects Hardware modules (VHDL/Verilog) and Software core (Nios II).
entity SnakeTop is
    port (
        in_clock         : in    std_logic; -- PIN_Y2 (50 MHz)
        in_reset_n       : in    std_logic; -- PIN_M23 (KEY[0])

        -- AD7843 touch digitizer inputs
        in_ADC_PENIRQ_n  : in    std_logic; -- PIN_AB22
        in_ADC_DOUT      : in    std_logic; -- PIN_AC15
        in_ADC_BUSY      : in    std_logic; -- PIN_AB21

        -- TRDB-LTM LCD & Touch outputs
        LTM_NCLK         : out   std_logic; -- PIN_AE15
        LTM_HD           : out   std_logic; -- PIN_AF16
        LTM_VD           : out   std_logic; -- PIN_AD19
        LTM_DEN          : out   std_logic; -- PIN_AC19
        LTM_GREST        : out   std_logic; -- PIN_AH26
        LTM_R            : out   std_logic_vector(7 downto 0);
        LTM_G            : out   std_logic_vector(7 downto 0);
        LTM_B            : out   std_logic_vector(7 downto 0);
        LTM_SCEN         : out   std_logic; -- PIN_AH23
        LTM_SDA          : inout std_logic; -- PIN_AG26
        LTM_ADC_DCLK     : out   std_logic; -- PIN_AC21
        LTM_ADC_DIN      : out   std_logic  -- PIN_Y17
    );
end entity SnakeTop;

architecture structural of SnakeTop is
    -- Terasic reference drivers (LTM 3-wire init & AD7843 SPI)
    component lcd_spi_cotroller is
        port (
            iCLK          : in    std_logic;
            iRST_n        : in    std_logic;
            o3WIRE_SCLK   : out   std_logic;
            io3WIRE_SDAT  : inout std_logic;
            o3WIRE_SCEN   : out   std_logic;
            o3WIRE_BUSY_n : out   std_logic
        );
    end component;

    component adc_spi_controller is
        port (
            iCLK          : in  std_logic;
            iRST_n        : in  std_logic;
            oADC_DIN      : out std_logic;
            oADC_DCLK     : out std_logic;
            oADC_CS       : out std_logic;
            iADC_DOUT     : in  std_logic;
            iADC_BUSY     : in  std_logic;
            iADC_PENIRQ_n : in  std_logic;
            oTOUCH_IRQ    : out std_logic;
            oX_COORD      : out std_logic_vector(11 downto 0);
            oY_COORD      : out std_logic_vector(11 downto 0);
            oNEW_COORD    : out std_logic
        );
    end component;

    -- Platform Designer Nios II system (nios_snake.qsys)
    component nios_snake is
        port (
            clk_clk           : in  std_logic;
            reset_reset_n     : in  std_logic;
            raw_x_export      : in  std_logic_vector(11 downto 0);
            raw_y_export      : in  std_logic_vector(11 downto 0);
            pen_down_export   : in  std_logic;
            rand_val_export   : in  std_logic_vector(15 downto 0);
            game_tick_export  : in  std_logic;
            tile_ctrl_export  : out std_logic_vector(12 downto 0);
            active_key_export : out std_logic_vector(3 downto 0);
            game_state_export : out std_logic_vector(1 downto 0)
        );
    end component;

    signal nclk          : std_logic;
    signal rst_n         : std_logic;
    signal game_tick     : std_logic;

    signal ltm_sclk      : std_logic;
    signal adc_dclk      : std_logic;
    signal spi_busy_n    : std_logic;
    signal penirq_safe_n : std_logic;

    signal raw_x         : std_logic_vector(11 downto 0);
    signal raw_y         : std_logic_vector(11 downto 0);
    signal new_coord     : std_logic;
    signal hold_cnt      : integer range 0 to 4000000 := 0; -- 80 ms hold prevents PENIRQ flicker
    signal pen_down      : std_logic;

    signal rand_val      : std_logic_vector(15 downto 0);
    signal tile_ctrl     : std_logic_vector(12 downto 0);
    signal rd_addr       : std_logic_vector(9 downto 0);
    signal tile_code     : std_logic_vector(1 downto 0);
    signal active_key    : std_logic_vector(3 downto 0);
    signal game_state    : std_logic_vector(1 downto 0);
begin
    LTM_NCLK  <= nclk;
    LTM_GREST <= in_reset_n;

    -- Shared serial bus arbitration: LCD init runs first (spi_busy_n = 0), then touch SPI
    LTM_ADC_DCLK  <= adc_dclk when spi_busy_n = '1' else ltm_sclk;
    penirq_safe_n <= in_ADC_PENIRQ_n or (not spi_busy_n);

    -- Hold pen_down high for 80 ms after each valid coordinate packet
    process(in_clock, rst_n)
    begin
        if rst_n = '0' then
            hold_cnt <= 0;
        elsif rising_edge(in_clock) then
            if new_coord = '1' then
                hold_cnt <= 4000000;
            elsif hold_cnt > 0 then
                hold_cnt <= hold_cnt - 1;
            end if;
        end if;
    end process;
    pen_down <= '1' when hold_cnt > 0 else '0';

    -- 1. Clock, PLL (33.2 MHz), Reset & 5 Hz Game Tick
    u_clk : entity work.clock_tick_gen
        port map (
            in_clock   => in_clock,
            in_reset_n => in_reset_n,
            nclk       => nclk,
            rst_n      => rst_n,
            game_tick  => game_tick
        );

    -- 2. LCD 3-Wire Initialization
    u_lcd_init : lcd_spi_cotroller
        port map (
            iCLK          => in_clock,
            iRST_n        => rst_n,
            o3WIRE_SCLK   => ltm_sclk,
            io3WIRE_SDAT  => LTM_SDA,
            o3WIRE_SCEN   => LTM_SCEN,
            o3WIRE_BUSY_n => spi_busy_n
        );

    -- 3. Touch SPI Controller (AD7843)
    u_touch_spi : adc_spi_controller
        port map (
            iCLK          => in_clock,
            iRST_n        => rst_n,
            oADC_DIN      => LTM_ADC_DIN,
            oADC_DCLK     => adc_dclk,
            oADC_CS       => open,
            iADC_DOUT     => in_ADC_DOUT,
            iADC_BUSY     => in_ADC_BUSY,
            iADC_PENIRQ_n => penirq_safe_n,
            oTOUCH_IRQ    => open,
            oX_COORD      => raw_x,
            oY_COORD      => raw_y,
            oNEW_COORD    => new_coord
        );

    -- 4. Hardware 16-bit LFSR RNG
    u_lfsr : entity work.lfsr_rng
        port map (
            sys_clk  => in_clock,
            rst_n    => rst_n,
            rand_val => rand_val
        );

    -- 5. Dual-Port Tile Map BRAM (28x24)
    u_bram : entity work.tile_map_bram
        port map (
            sys_clk   => in_clock,
            tile_addr => tile_ctrl(9 downto 0),
            tile_data => tile_ctrl(11 downto 10),
            tile_we   => tile_ctrl(12),
            nclk      => nclk,
            rd_addr   => rd_addr,
            tile_code => tile_code
        );

    -- 6. LCD Timing & Pixel Renderer
    u_lcd_ctrl : entity work.lcd_matrix_ctrl
        port map (
            nclk       => nclk,
            rst_n      => rst_n,
            active_key => active_key,
            game_state => game_state,
            rd_addr    => rd_addr,
            tile_code  => tile_code,
            LTM_HD     => LTM_HD,
            LTM_VD     => LTM_VD,
            LTM_DEN    => LTM_DEN,
            LTM_R      => LTM_R,
            LTM_G      => LTM_G,
            LTM_B      => LTM_B
        );

    -- 7. Nios II Software Core
    u_nios : nios_snake
        port map (
            clk_clk           => in_clock,
            reset_reset_n     => rst_n,
            raw_x_export      => raw_x,
            raw_y_export      => raw_y,
            pen_down_export   => pen_down,
            rand_val_export   => rand_val,
            game_tick_export  => game_tick,
            tile_ctrl_export  => tile_ctrl,
            active_key_export => active_key,
            game_state_export => game_state
        );
end architecture structural;
