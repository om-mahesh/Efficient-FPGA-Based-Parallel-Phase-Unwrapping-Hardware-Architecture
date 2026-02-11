
# Vivado Tcl Script to Create Project & Add Sources
# Run this in the Vivado Tcl Console: source C:/Users/omdag/OneDrive/Desktop/laplace/whole_system_testing/deployment/create_vivado_project.tcl

# 1. Configuration
set project_name "phase_unwrap_system"
set project_dir "C:/Users/omdag/OneDrive/Desktop/laplace/vivado_project"
set part_name "xc7z010clg400-1" 
# Note: Zybo Z7-10 part. If it fails, check board files, but Part ID is usually safer.

# 2. Source Paths (Absolute)
set src_dir "C:/Users/omdag/OneDrive/Desktop/laplace"
set deploy_dir "C:/Users/omdag/OneDrive/Desktop/laplace/whole_system_testing/deployment"

# 3. Create Project
create_project -force $project_name $project_dir -part $part_name

# 4. Add Sources
# We add files individually to ensure deep paths are covered.

# Top Wrappers
add_files -norecurse $deploy_dir/axis_phase_unwrap.v
add_files -norecurse $src_dir/phase_unwrap_frontend.v

# Laplacian
add_files -norecurse $src_dir/Laplace/laplacian_unit_improved.v
add_files -norecurse $src_dir/Laplace/phase_wrapper.v

# DCT / IDCT / Freq
# (Using glob to catch everything in subfolders is safer if flattened, but we have specific files)
# Let's add the specific units we know.
add_files -norecurse $src_dir/dct/dct2d_unit_baseline.v
add_files -norecurse $src_dir/dct/dct1d.v
add_files -norecurse $src_dir/dct/fft_core.v

add_files -norecurse $src_dir/frequency_operation/freq_op_unit_baseline.v

add_files -norecurse $src_dir/idct/idct2d_unit_baseline.v
add_files -norecurse $src_dir/idct/idct1d_fft_based.v
# Assuming idct1d_fft_based uses the SAME fft_core.v or a different one? 
# Usually shared. If idct folder has its own fft_core, add it.
# Based on file lists seen before, fft_core.v was in dct/.
# If IDCT uses it, verify path.
# Logic: If 'fft_core' module is defined once, it's fine.

# 5. Update Compile Order
update_compile_order -fileset sources_1

# 6. Set Top (Optional, but helps Vivado check hierarchy)
set_property top axis_phase_unwrap [current_fileset]
update_compile_order -fileset sources_1

puts "-----------------------------------------------------------"
puts "Project Created Successfully!"
puts "Now try: Right Click Block Design -> Add Module -> axis_phase_unwrap"
puts "If it fails, check the 'Messages' tab for RED errors."
puts "-----------------------------------------------------------"
