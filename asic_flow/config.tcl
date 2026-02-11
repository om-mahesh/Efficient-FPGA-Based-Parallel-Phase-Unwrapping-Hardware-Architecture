
# OpenLane 1 Configuration (Tcl)

set ::env(DESIGN_NAME) "phase_unwrap_frontend"

set ::env(VERILOG_FILES) [glob $::env(DESIGN_DIR)/src/*.v]

# CRITICAL: Reduce image size to fit in synthesis memory
# N=128 causes ABC OOM (2M gates), N=8 is ultra-compact (~20K gates)
set ::env(VERILOG_DEFINES) "N=8"

set ::env(CLOCK_PORT) "clk"
set ::env(CLOCK_PERIOD) "10.0"

# Macro Mode (Not a full chip with padframe)
set ::env(DESIGN_IS_CORE) 0
set ::env(FP_SIZING) "absolute"
set ::env(DIE_AREA) "0 0 2000 2000"

set ::env(FP_CORE_UTIL) 40
set ::env(PL_TARGET_DENSITY) 0.45

# Power Pins
set ::env(VDD_NETS) [list {vccd1}]
set ::env(GND_NETS) [list {vssd1}]

# Synthesis
set ::env(SYNTH_USE_PG_PINS_DEFINES) "USE_POWER_PINS"
