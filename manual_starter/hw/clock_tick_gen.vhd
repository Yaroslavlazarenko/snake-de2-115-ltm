library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Generates 33.2 MHz LCD pixel clock (AltPLL), stabilized reset, and 5 Hz game tick.
entity clock_tick_gen is
    port (
        in_clock   : in  std_logic; -- 50 MHz board clock
        in_reset_n : in  std_logic; -- Active-low reset (KEY[0])
        nclk       : out std_logic; -- 33.2 MHz LCD pixel clock
        rst_n      : out std_logic; -- Active-low stabilized reset
        game_tick  : out std_logic  -- 5 Hz single-cycle pulse (200 ms)
    );
end entity clock_tick_gen;

architecture rtl of clock_tick_gen is
    signal pll_areset : std_logic;
    signal locked     : std_logic;
    signal cnt_rst    : unsigned(21 downto 0) := (others => '0');
    signal rst_reg_n  : std_logic := '0';
    signal tick_cnt   : unsigned(23 downto 0) := (others => '0');
begin
    -- 1. PLL: 50 MHz * 83 / 125 = 33.2 MHz (800x480 @ 60 Hz)
    pll_areset <= not in_reset_n;
    u_pll : entity work.ltm_pll
        port map (
            areset => pll_areset,
            inclk0 => in_clock,
            c0     => nclk,
            locked => locked
        );

    -- 2. Reset delay: hold rst_n low until reset released and PLL locked (~84 ms)
    process(in_clock, in_reset_n, locked)
    begin
        if in_reset_n = '0' or locked = '0' then
            cnt_rst   <= (others => '0');
            rst_reg_n <= '0';
        elsif rising_edge(in_clock) then
            if cnt_rst /= x"3FFFFF" then
                cnt_rst   <= cnt_rst + 1;
                rst_reg_n <= '0';
            else
                rst_reg_n <= '1';
            end if;
        end if;
    end process;
    rst_n <= rst_reg_n;

    -- 3. Game tick divider: 50,000,000 / 5 = 10,000,000 clock cycles
    process(in_clock, rst_reg_n)
    begin
        if rst_reg_n = '0' then
            tick_cnt  <= (others => '0');
            game_tick <= '0';
        elsif rising_edge(in_clock) then
            if tick_cnt = to_unsigned(9999999, 24) then
                tick_cnt  <= (others => '0');
                game_tick <= '1';
            else
                tick_cnt  <= tick_cnt + 1;
                game_tick <= '0';
            end if;
        end if;
    end process;
end architecture rtl;
