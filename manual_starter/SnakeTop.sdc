create_clock -name in_clock -period 20.000 [get_ports {in_clock}]
derive_pll_clocks
derive_clock_uncertainty
set_clock_groups -asynchronous -group {in_clock} -group {u_clk|u_pll|altpll_component|auto_generated|pll1|clk[0]}
set_false_path -from [get_ports {in_reset_n in_ADC_*}]
set_false_path -to [get_ports {LTM_*}]
