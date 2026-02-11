
import os
import shutil

# Config
SRC_ROOT = r"C:\Users\omdag\OneDrive\Desktop\laplace"
DEST_DIR = r"C:\Users\omdag\OneDrive\Desktop\laplace\asic_flow\src"

# Map of (Subdirectory, Filename) -> Rename(Optional)
FILES_TO_COPY = [
    ("", "phase_unwrap_frontend.v"),
    (r"Laplace", "laplacian_unit_improved.v"),
    (r"Laplace", "phase_wrapper.v"),
    (r"dct", "dct2d_unit_baseline.v"),
    (r"dct", "dct1d.v"),
    (r"dct", "fft_core.v"),
    (r"frequency_operation", "freq_op_unit_baseline.v"),
    (r"idct", "idct2d_unit_baseline.v"),
    (r"idct", "idct1d_fft_based.v"),
    # Mem Files
    (r"dct", "fft_stimulus_real.mem"),
    (r"dct", "fft_stimulus_imag.mem"),
    (r"frequency_operation", "invlambda.mem"),
]

# IDCT uses ifft usually, but we verified it reuses the same core?
# Checks showed "Critical warning could not open ifft_stimulus_real.mem"
# So we need to copy fft_stimulus and rename it to ifft_stimulus for the IDCT instantiation?
# Parameter RAM_FILE_REAL bound to: ifft_stimulus_real.mem
# Start by copying fft_stimulus and duplicating as ifft_stimulus

EXTRA_COPIES = [
    ("fft_stimulus_real.mem", "ifft_stimulus_real.mem"),
    ("fft_stimulus_imag.mem", "ifft_stimulus_imag.mem"),
]

def copy_files():
    if not os.path.exists(DEST_DIR):
        os.makedirs(DEST_DIR)
        print(f"Created {DEST_DIR}")

    for subdir, fname in FILES_TO_COPY:
        src_path = os.path.join(SRC_ROOT, subdir, fname)
        dst_path = os.path.join(DEST_DIR, fname)
        
        if os.path.exists(src_path):
            shutil.copy2(src_path, dst_path)
            print(f"Copied {fname}")
        else:
            print(f"ERROR: Missing {src_path}")

    # Handle Extra Renames
    for src_name, dst_name in EXTRA_COPIES:
        src = os.path.join(DEST_DIR, src_name)
        dst = os.path.join(DEST_DIR, dst_name)
        if os.path.exists(src):
            shutil.copy2(src, dst)
            print(f"Created {dst_name} from {src_name}")
        else:
            print(f"ERROR: Could not create {dst_name}, source missing.")

if __name__ == "__main__":
    copy_files()
