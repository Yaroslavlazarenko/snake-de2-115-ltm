library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Dual-port RAM storing the 28x24 game grid (672 tiles x 2 bits).
-- Tile codes: 00 = Empty, 01 = Wall, 10 = Snake, 11 = Food.
entity tile_map_bram is
    port (
        -- Port A: write from Nios II (50 MHz)
        sys_clk   : in  std_logic;
        tile_addr : in  std_logic_vector(9 downto 0);
        tile_data : in  std_logic_vector(1 downto 0);
        tile_we   : in  std_logic;

        -- Port B: read by LCD controller (33.2 MHz)
        nclk      : in  std_logic;
        rd_addr   : in  std_logic_vector(9 downto 0);
        tile_code : out std_logic_vector(1 downto 0)
    );
end entity tile_map_bram;

architecture rtl of tile_map_bram is
    type ram_t is array (0 to 671) of std_logic_vector(1 downto 0);
    signal ram : ram_t := (others => "00");
begin
    -- Port A: synchronous write
    process(sys_clk)
        variable addr_a : integer range 0 to 1023;
    begin
        if rising_edge(sys_clk) then
            addr_a := to_integer(unsigned(tile_addr));
            if tile_we = '1' and addr_a < 672 then
                ram(addr_a) <= tile_data;
            end if;
        end if;
    end process;

    -- Port B: synchronous read for pixel rendering
    process(nclk)
        variable addr_b : integer range 0 to 1023;
    begin
        if rising_edge(nclk) then
            addr_b := to_integer(unsigned(rd_addr));
            if addr_b < 672 then
                tile_code <= ram(addr_b);
            else
                tile_code <= "00";
            end if;
        end if;
    end process;
end architecture rtl;
