
# Fix Unconnected Clocks Script
# Source this in Vivado Tcl Console

# 1. Open the design if closed
open_bd_design [get_files *.bd]

# 2. Identify the Main Clock Source (Zynq FCLK_CLK0)
set sys_clk [get_bd_pins processing_system7_0/FCLK_CLK0]

# 3. Connect User Core Clock
connect_bd_net $sys_clk [get_bd_pins axis_phase_unwrap_0/aclk]

# 4. Connect DMA Clocks (S2MM was reported missing)
# We ensure ALL DMA clocks are tied to system clock for simplicity (Synchronous mode)
connect_bd_net $sys_clk [get_bd_pins axi_dma_0/m_axi_s2mm_aclk]
connect_bd_net $sys_clk [get_bd_pins axi_dma_0/m_axi_mm2s_aclk]
connect_bd_net $sys_clk [get_bd_pins axi_dma_0/s_axi_lite_aclk]

# 5. Ensure Reset is also connected (Optional but good practice)
# usually rst_ps7_0_50M/peripheral_aresetn connects to aresetn
# We leave this to automation if not reported faulty.

# 6. Validate and Save
validate_bd_design
save_bd_design

puts "-------------------------------------------------------"
puts "Clocks Connected! Now try 'Generate Output Products'..."
puts "-------------------------------------------------------"
