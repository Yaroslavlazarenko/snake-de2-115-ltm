library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Drives TRDB-LTM 800x480 sync signals, reads 28x24 tiles from BRAM (left 560 px),
-- and renders 4 rounded Soft-Keys with arrows on the right panel (240 px).
entity lcd_matrix_ctrl is
    port (
        nclk       : in  std_logic;
        rst_n      : in  std_logic;
        active_key : in  std_logic_vector(3 downto 0); -- [0]=UP, [1]=DOWN, [2]=LEFT, [3]=RIGHT
        game_state : in  std_logic_vector(1 downto 0); -- 00=IDLE, 01=PLAY, 10=GAME_OVER
        rd_addr    : out std_logic_vector(9 downto 0);
        tile_code  : in  std_logic_vector(1 downto 0);
        LTM_HD     : out std_logic;
        LTM_VD     : out std_logic;
        LTM_DEN    : out std_logic;
        LTM_R      : out std_logic_vector(7 downto 0);
        LTM_G      : out std_logic_vector(7 downto 0);
        LTM_B      : out std_logic_vector(7 downto 0)
    );
end entity lcd_matrix_ctrl;

architecture rtl of lcd_matrix_ctrl is
    -- TRDB-LTM 800x480 timing parameters (LTM User Manual, Table 3.2 & 3.3)
    constant H_LINE : integer := 1056;
    constant H_BP   : integer := 216;
    constant H_FP   : integer := 40;
    constant V_LINE : integer := 525;
    constant V_BP   : integer := 35;
    constant V_FP   : integer := 10;

    signal x_cnt : integer range 0 to H_LINE - 1 := 0;
    signal y_cnt : integer range 0 to V_LINE - 1 := 0;

    -- 20x20 pixel tile counters (avoids hardware division by 20)
    signal tile_x : integer range 0 to 27 := 0;
    signal sub_x  : integer range 0 to 19 := 0;
    signal tile_y : integer range 0 to 23 := 0;
    signal sub_y  : integer range 0 to 19 := 0;

    -- 1-cycle pipeline delay to match synchronous BRAM read latency
    signal px_x_d1   : integer range 0 to 799 := 0;
    signal px_y_d1   : integer range 0 to 479 := 0;
    signal tile_x_d1 : integer range 0 to 27 := 0;
    signal tile_y_d1 : integer range 0 to 23 := 0;
    signal sub_x_d1  : integer range 0 to 19 := 0;
    signal sub_y_d1  : integer range 0 to 19 := 0;
    signal den_d1    : std_logic := '0';
    signal hd_d1     : std_logic := '1';
    signal vd_d1     : std_logic := '1';
begin
    -- Stage 1: Scan counters, sync pulses, and BRAM read address
    process(nclk, rst_n)
        variable vis : boolean;
    begin
        if rst_n = '0' then
            x_cnt <= 0; y_cnt <= 0;
            tile_x <= 0; sub_x <= 0; tile_y <= 0; sub_y <= 0;
            px_x_d1 <= 0; px_y_d1 <= 0;
            tile_x_d1 <= 0; tile_y_d1 <= 0; sub_x_d1 <= 0; sub_y_d1 <= 0;
            den_d1 <= '0'; hd_d1 <= '0'; vd_d1 <= '0';
        elsif rising_edge(nclk) then
            if x_cnt = H_LINE - 1 then
                x_cnt <= 0;
                if y_cnt = V_LINE - 1 then
                    y_cnt <= 0; tile_y <= 0; sub_y <= 0;
                else
                    y_cnt <= y_cnt + 1;
                    if y_cnt >= V_BP and y_cnt < V_LINE - V_FP - 1 then
                        if sub_y = 19 then
                            sub_y <= 0; tile_y <= tile_y + 1;
                        else
                            sub_y <= sub_y + 1;
                        end if;
                    end if;
                end if;
                tile_x <= 0; sub_x <= 0;
            else
                x_cnt <= x_cnt + 1;
                if x_cnt >= H_BP and x_cnt < H_BP + 559 then
                    if sub_x = 19 then
                        sub_x <= 0; tile_x <= tile_x + 1;
                    else
                        sub_x <= sub_x + 1;
                    end if;
                end if;
            end if;

            if x_cnt = 0 then hd_d1 <= '0'; else hd_d1 <= '1'; end if;
            if y_cnt = 0 then vd_d1 <= '0'; else vd_d1 <= '1'; end if;

            vis := (x_cnt >= H_BP) and (x_cnt < H_LINE - H_FP) and
                   (y_cnt >= V_BP) and (y_cnt < V_LINE - V_FP);

            if vis then
                den_d1    <= '1';
                px_x_d1   <= x_cnt - H_BP;
                px_y_d1   <= y_cnt - V_BP;
                tile_x_d1 <= tile_x;
                tile_y_d1 <= tile_y;
                sub_x_d1  <= sub_x;
                sub_y_d1  <= sub_y;
            else
                den_d1 <= '0';
            end if;
        end if;
    end process;

    rd_addr <= std_logic_vector(to_unsigned(tile_y * 28 + tile_x, 10));

    -- Stage 2: Pixel color generation (left: game grid, right: 4 Soft-Keys)
    process(nclk, rst_n)
        variable r, g, b   : std_logic_vector(7 downto 0);
        variable sx, sy    : integer;
        variable cx, cy    : integer;
        variable dx, dy    : integer;
        variable bx, by    : integer;
        variable btn_idx   : integer range 0 to 4;
        variable is_press  : boolean;
        variable is_arrow  : boolean;
    begin
        if rst_n = '0' then
            LTM_HD <= '0'; LTM_VD <= '0'; LTM_DEN <= '0';
            LTM_R <= (others => '0'); LTM_G <= (others => '0'); LTM_B <= (others => '0');
        elsif rising_edge(nclk) then
            LTM_HD  <= hd_d1;
            LTM_VD  <= vd_d1;
            LTM_DEN <= den_d1;

            r := x"00"; g := x"00"; b := x"00";

            if den_d1 = '1' then
                if px_x_d1 < 560 then
                    -- Left region (560x480): 28x24 game grid
                    sx := sub_x_d1;
                    sy := sub_y_d1;
                    if sx < 10 then cx := sx; else cx := 19 - sx; end if;
                    if sy < 10 then cy := sy; else cy := 19 - sy; end if;

                    -- Checkerboard background
                    if ((tile_x_d1 + tile_y_d1) mod 2) = 0 then
                        r := x"11"; g := x"18"; b := x"27";
                    else
                        r := x"16"; g := x"20"; b := x"32";
                    end if;

                    case tile_code is
                        when "00" => -- Empty cell
                            null;

                        when "01" => -- Wall (red on GAME_OVER, slate gray otherwise)
                            if game_state = "10" then
                                if sx <= 1 or sy <= 1 then       r := x"F8"; g := x"71"; b := x"71";
                                elsif sx >= 18 or sy >= 18 then r := x"99"; g := x"1B"; b := x"1B";
                                else                            r := x"DC"; g := x"26"; b := x"26"; end if;
                            else
                                if sx <= 1 or sy <= 1 then       r := x"64"; g := x"74"; b := x"8B";
                                elsif sx >= 18 or sy >= 18 then r := x"33"; g := x"41"; b := x"55";
                                else                            r := x"47"; g := x"55"; b := x"69"; end if;
                            end if;

                        when "10" => -- Snake segment (rounded square with highlight)
                            if (cx + cy >= 3) and (sx >= 1 and sx <= 18 and sy >= 1 and sy <= 18) then
                                if (cx = 1 or cy = 1 or (cx + cy = 3)) then
                                    r := x"15"; g := x"80"; b := x"3D";
                                elsif (sx >= 4 and sx <= 7 and sy >= 4 and sy <= 6) then
                                    r := x"86"; g := x"EF"; b := x"AC";
                                else
                                    r := x"22"; g := x"C5"; b := x"5E";
                                end if;
                            end if;

                        when others => -- Food ("11"): round apple with leaf and highlight
                            dx := sx - 10;
                            dy := sy - 11;
                            if (sx >= 9 and sx <= 11 and sy >= 2 and sy <= 4) or
                               (sx >= 11 and sx <= 13 and sy = 3) then
                                r := x"4A"; g := x"DE"; b := x"80";
                            elsif (dx * dx + dy * dy) <= 49 then
                                if (sx >= 6 and sx <= 8 and sy >= 7 and sy <= 8) then
                                    r := x"FF"; g := x"E4"; b := x"E6";
                                elsif (dx * dx + dy * dy) >= 36 then
                                    r := x"B9"; g := x"1C"; b := x"1C";
                                else
                                    r := x"EF"; g := x"44"; b := x"44";
                                end if;
                            end if;
                    end case;
                else
                    -- Right region (240x480): divider + 4 Soft-Key buttons
                    if px_x_d1 < 564 then
                        r := x"33"; g := x"41"; b := x"55";
                    else
                        r := x"0F"; g := x"17"; b := x"2A";
                    end if;

                    btn_idx := 0; bx := 0; by := 0; is_press := false;
                    if px_x_d1 >= 640 and px_x_d1 < 720 and px_y_d1 >= 80 and px_y_d1 < 160 then
                        btn_idx := 1; bx := px_x_d1 - 640; by := px_y_d1 - 80;  is_press := (active_key(0) = '1');
                    elsif px_x_d1 >= 640 and px_x_d1 < 720 and px_y_d1 >= 320 and px_y_d1 < 400 then
                        btn_idx := 2; bx := px_x_d1 - 640; by := px_y_d1 - 320; is_press := (active_key(1) = '1');
                    elsif px_x_d1 >= 565 and px_x_d1 < 645 and px_y_d1 >= 200 and px_y_d1 < 280 then
                        btn_idx := 3; bx := px_x_d1 - 565; by := px_y_d1 - 200; is_press := (active_key(2) = '1');
                    elsif px_x_d1 >= 715 and px_x_d1 < 795 and px_y_d1 >= 200 and px_y_d1 < 280 then
                        btn_idx := 4; bx := px_x_d1 - 715; by := px_y_d1 - 200; is_press := (active_key(3) = '1');
                    end if;

                    if btn_idx /= 0 then
                        if bx < 40 then cx := bx; else cx := 79 - bx; end if;
                        if by < 40 then cy := by; else cy := 79 - by; end if;

                        if (cx + cy) >= 8 then
                            is_arrow := false;
                            case btn_idx is
                                when 1 => is_arrow := (by >= 24 and by <= 54 and abs(bx - 40) * 3 <= (by - 24) * 2);
                                when 2 => is_arrow := (by >= 25 and by <= 55 and abs(bx - 40) * 3 <= (55 - by) * 2);
                                when 3 => is_arrow := (bx >= 24 and bx <= 54 and abs(by - 40) * 3 <= (bx - 24) * 2);
                                when others => is_arrow := (bx >= 25 and bx <= 55 and abs(by - 40) * 3 <= (55 - bx) * 2);
                            end case;

                            if is_arrow then
                                r := x"FF"; g := x"FF"; b := x"FF"; -- White arrow icon
                            elsif (cx < 2 or cy < 2 or (cx + cy) < 10) then
                                if is_press then r := x"A7"; g := x"F3"; b := x"D0";
                                else             r := x"60"; g := x"A5"; b := x"FA"; end if;
                            else
                                if is_press then r := x"10"; g := x"B9"; b := x"81";
                                elsif by < 40 then r := x"25"; g := x"63"; b := x"EB";
                                else               r := x"1D"; g := x"4E"; b := x"D8"; end if;
                            end if;
                        end if;
                    end if;
                end if;
            end if;

            LTM_R <= r; LTM_G <= g; LTM_B <= b;
        end if;
    end process;
end architecture rtl;
