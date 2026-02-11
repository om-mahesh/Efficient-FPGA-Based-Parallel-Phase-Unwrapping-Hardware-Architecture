
# Robust BD Repair Script
# Source this in Vivado Tcl Console

puts "--- Starting BD Repair ---"

# 1. Open Design
open_bd_design [get_files *.bd]

# 2. Refresh Module (In case RTL changed)
puts "Refreshing axis_phase_unwrap_0..."
catch {update_module_reference [get_bd_cells axis_phase_unwrap_0]}

# 3. Identify Clock Source
set sys_clk [get_bd_pins processing_system7_0/FCLK_CLK0]

# 4. Define Safe Connect Function
proc safe_connect_clk {clk_src pin_target} {
    if {[catch {connect_bd_net $clk_src $pin_target} err]} {
        puts " > Info: $pin_target connection skipped (Already connected?)"
    } else {
        puts " > Success: Connected $pin_target"
    }
}

# 5. Attempt Connections
puts "Connecting Clocks..."
safe_connect_clk $sys_clk [get_bd_pins axis_phase_unwrap_0/aclk]
safe_connect_clk $sys_clk [get_bd_pins axi_dma_0/m_axi_s2mm_aclk]
safe_connect_clk $sys_clk [get_bd_pins axi_dma_0/m_axi_mm2s_aclk]
safe_connect_clk $sys_clk [get_bd_pins axi_dma_0/s_axi_lite_aclk]

# Connect Resets if needed (Generic Peripheral Aresetn)
set rst_n [get_bd_pins rst_ps7_0_50M/peripheral_aresetn]
proc safe_connect_rst {rst_src pin_target} {
     if {[catch {connect_bd_net $rst_src $pin_target} err]} {
        # Ignore
    } else {
        puts " > Success: Connected Reset $pin_target"
    }
}
safe_connect_rst $rst_n [get_bd_pins axis_phase_unwrap_0/aresetn]

# 6. Validate
puts "Validating Design..."
if {[catch {validate_bd_design} err]} {
    puts "CRITICAL: Validation Failed!"
    puts $err
} else {
    puts "Validation Successful."
    save_bd_design
    
    # 7. Try Generation
    puts "Attempting Generation..."
    generate_target all [get_files *.bd]
    puts "Generation Done. Please run 'make_wrapper' manually if needed."
}

puts "--- Repair Complete ---"
