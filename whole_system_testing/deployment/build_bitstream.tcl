
# Build Bitstream & Export XSA Script
# Source this in Vivado Tcl Console

puts "--- Starting Build Process ---"
puts "This will run Synthesis, Implementation, and Bitstream Generation."
puts "It may take 5-15 minutes. Please be patient."

# 1. Reset Runs (to ensure clean build)
# This forces Vivado to clear the "stuck" state
reset_run synth_1
reset_run impl_1

# 2. Launch Build (Synth -> Impl -> Bitstream)
# Using 4 jobs for speed
launch_runs impl_1 -to_step write_bitstream -jobs 4

# 3. Wait for completion (Blocking call)
wait_on_run impl_1

# 4. Check Status
set status [get_property STATUS [get_runs impl_1]]
puts "Run Status: $status"

if {[string match "*Complete*" $status] || [string match "*write_bitstream_complete*" $status]} {
    puts "Bitstream generated successfully!"
    
    # 5. Export Hardware (XSA)
    # This file is what Vitis needs to know about your hardware.
    # We must output it to a known location.
    set output_xsa "C:/Users/omdag/OneDrive/Desktop/laplace/whole_system_testing/deployment/phase_unwrap.xsa"
    
    write_hw_platform -fixed -include_bit -force -file $output_xsa
    
    puts "-----------------------------------------------------------"
    puts "SUCCESS!" 
    puts "Hardware Platform exported to:" 
    puts "  $output_xsa"
    puts ""
    puts "NEXT STEPS (Software):"
    puts "1. Open Vitis (Tools -> Launch Vitis IDE)."
    puts "2. Create 'Platform Project' using the .xsa file above."
    puts "3. Create 'Application Project' (Hello World) and paste main.c."
    puts "-----------------------------------------------------------"

} else {
    puts "ERROR: Build failed. Please check the 'Messages' tab for Red Errors."
}
