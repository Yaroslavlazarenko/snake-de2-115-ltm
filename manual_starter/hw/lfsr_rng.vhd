library ieee;
use ieee.std_logic_1164.all;

-- 16-bit Fibonacci LFSR pseudo-random number generator (x^16 + x^14 + x^13 + x^11 + 1).
entity lfsr_rng is
    port (
        sys_clk  : in  std_logic;
        rst_n    : in  std_logic;
        rand_val : out std_logic_vector(15 downto 0)
    );
end entity lfsr_rng;

architecture rtl of lfsr_rng is
    signal lfsr_reg : std_logic_vector(15 downto 0) := x"ACE1"; -- Non-zero seed
begin
    process(sys_clk, rst_n)
        variable fb : std_logic;
    begin
        if rst_n = '0' then
            lfsr_reg <= x"ACE1";
        elsif rising_edge(sys_clk) then
            fb := lfsr_reg(15) xor lfsr_reg(13) xor lfsr_reg(12) xor lfsr_reg(10);
            lfsr_reg <= lfsr_reg(14 downto 0) & fb;
        end if;
    end process;

    rand_val <= lfsr_reg;
end architecture rtl;
