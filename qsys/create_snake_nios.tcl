package require -exact qsys 18.1

create_system nios_snake

set_project_property DEVICE_FAMILY {Cyclone IV E}
set_project_property DEVICE {EP4CE115F29C7}

# 1. Clock & Reset
add_instance clk_reset clock_source
set_instance_parameter_value clk_reset clockFrequency {50000000}
set_instance_parameter_value clk_reset clockFrequencyKnown {true}
set_instance_parameter_value clk_reset resetSynchronousEdges {NONE}

# 2. Nios II/e (Tiny — no license required)
add_instance cpu altera_nios2_gen2
set_instance_parameter_value cpu impl {Tiny}

# 3. On-Chip RAM (64 KB)
add_instance ram altera_avalon_onchip_memory2
set_instance_parameter_value ram dataWidth {32}
set_instance_parameter_value ram memorySize {65536}
set_instance_parameter_value ram writable {true}
set_instance_parameter_value ram initMemContent {true}

# 4. JTAG UART (debug console)
add_instance jtag_uart altera_avalon_jtag_uart
set_instance_parameter_value jtag_uart writeBufferDepth {64}
set_instance_parameter_value jtag_uart readBufferDepth {64}

# 5. Input PIOs (Hardware -> Software)
add_instance raw_x altera_avalon_pio
set_instance_parameter_value raw_x direction {Input}
set_instance_parameter_value raw_x width {12}

add_instance raw_y altera_avalon_pio
set_instance_parameter_value raw_y direction {Input}
set_instance_parameter_value raw_y width {12}

add_instance pen_down altera_avalon_pio
set_instance_parameter_value pen_down direction {Input}
set_instance_parameter_value pen_down width {1}

add_instance rand_val altera_avalon_pio
set_instance_parameter_value rand_val direction {Input}
set_instance_parameter_value rand_val width {16}

add_instance game_tick altera_avalon_pio
set_instance_parameter_value game_tick direction {Input}
set_instance_parameter_value game_tick width {1}
set_instance_parameter_value game_tick captureEdge {true}
set_instance_parameter_value game_tick edgeType {RISING}
set_instance_parameter_value game_tick bitClearingEdgeCapReg {true}

# 6. Output PIOs (Software -> Hardware)
add_instance tile_ctrl altera_avalon_pio
set_instance_parameter_value tile_ctrl direction {Output}
set_instance_parameter_value tile_ctrl width {13}
set_instance_parameter_value tile_ctrl resetValue {0}

add_instance active_key altera_avalon_pio
set_instance_parameter_value active_key direction {Output}
set_instance_parameter_value active_key width {4}
set_instance_parameter_value active_key resetValue {0}

add_instance game_state altera_avalon_pio
set_instance_parameter_value game_state direction {Output}
set_instance_parameter_value game_state width {2}
set_instance_parameter_value game_state resetValue {0}

# Clock & Reset connections
foreach blk {cpu jtag_uart raw_x raw_y pen_down rand_val game_tick tile_ctrl active_key game_state} {
    add_connection clk_reset.clk ${blk}.clk
    add_connection clk_reset.clk_reset ${blk}.reset
    add_connection cpu.debug_reset_request ${blk}.reset
}
add_connection clk_reset.clk ram.clk1
add_connection clk_reset.clk_reset ram.reset1
add_connection cpu.debug_reset_request ram.reset1

# Avalon-MM connections
add_connection cpu.instruction_master ram.s1
add_connection cpu.instruction_master cpu.debug_mem_slave

add_connection cpu.data_master ram.s1
add_connection cpu.data_master cpu.debug_mem_slave
add_connection cpu.data_master jtag_uart.avalon_jtag_slave
add_connection cpu.data_master raw_x.s1
add_connection cpu.data_master raw_y.s1
add_connection cpu.data_master pen_down.s1
add_connection cpu.data_master rand_val.s1
add_connection cpu.data_master game_tick.s1
add_connection cpu.data_master tile_ctrl.s1
add_connection cpu.data_master active_key.s1
add_connection cpu.data_master game_state.s1

add_connection cpu.irq jtag_uart.irq
set_connection_parameter_value cpu.irq/jtag_uart.irq irqNumber {0}

# CPU Reset and Exception vectors
set_instance_parameter_value cpu resetSlave {ram.s1}
set_instance_parameter_value cpu resetOffset {0}
set_instance_parameter_value cpu exceptionSlave {ram.s1}
set_instance_parameter_value cpu exceptionOffset {32}
set_instance_parameter_value cpu breakSlave {cpu.debug_mem_slave}

# Export conduits to SnakeTop.vhd
add_interface clk clock sink
set_interface_property clk EXPORT_OF clk_reset.clk_in
add_interface reset reset sink
set_interface_property reset EXPORT_OF clk_reset.clk_in_reset

foreach pio {raw_x raw_y pen_down rand_val game_tick tile_ctrl active_key game_state} {
    add_interface ${pio} conduit end
    set_interface_property ${pio} EXPORT_OF ${pio}.external_connection
}

auto_assign_system_base_addresses
save_system nios_snake.qsys
