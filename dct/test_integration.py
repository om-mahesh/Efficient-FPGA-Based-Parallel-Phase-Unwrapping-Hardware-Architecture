import numpy as np
import subprocess
import os
from scipy.fftpack import dct
import matplotlib.pyplot as plt
from matplotlib.colors import LogNorm

# ==============================================================================
# CONFIGURATION
# ==============================================================================
N = 128
SCALE = 4096.0 # Q4.12
PI_VAL = 12868
TWO_PI_VAL = 25736

# ==============================================================================
# HELPER FUNCTIONS
# ==============================================================================
def to_fixed(f):
    return int(np.clip(f * SCALE, -32768, 32767)) & 0xFFFF

def from_fixed(h_str):
    val = int(h_str, 16)
    if val > 32767: val -= 65536
    return val / SCALE

def wrap_phase(x):
    return (x + np.pi) % (2 * np.pi) - np.pi

# ==============================================================================
# REFERENCE IMPLEMENTATION (Laplacian -> DCT)
# ==============================================================================
def laplacian_reference(psi):
    # Standard Laplacian: 4*psi[i,j] - psi[i-1,j] - ...
    # BUT logic is complex with wrapping differences.
    # We implement the exact logic as Hardware:
    # dx = W(psi[i,j] - psi[i,j-1]) ...
    # Gamma = dx[i,j] - dx[i,j+1] + dy[i,j] - dy[i+1,j]
    
    # Pad input for easier calc (Wrap? Or Zero? Hardware uses Zero at boundary start)
    # Hardware: 
    #   psi_center (current pixel)
    #   psi_right (next col) -> diff_y = W(psi_right - psi_center)
    #   psi_down? No. 
    # Hardware calcs:
    #   dx = W(in - center). Wait.
    #   dx = W(pixel - pixel_left).
    #   dy = W(pixel - pixel_up).
    #   Then Gamma = dx - dx_next + dy - dy_next.
    
    # Wait, my previous laplacian verification script used a specific kernel.
    # Let's lift logic from 'compute_golden' in run_image_test.py if possible?
    # Or reimplement carefully.
    
    # Let's use the simplest definition consistent with 'laplacian_unit_improved.v'
    # It computes:
    #   dx_curr = wrap(in - left) (Actually logic says: in - center ?? center is left delay?)
    #   Wait. 'psi_center' is delay N (current pixel for operation).
    #   'psi_right_neighbor' is delay N-1 (pixel to the right).
    #   dy_raw = right - center.
    #   dy_curr = wrap(right - center).
    #   So dy[i, j] = wrap(psi[i, j+1] - psi[i, j]).
    
    #   dx_raw = in - center.
    #   'in' is row above??
    #   No. 'in_pixels' is current input. 'psi_center' is delay N.
    #   So in is psi[i+1, j].
    #   dx_raw = psi[i+1, j] - psi[i, j]. 
    #   dx_curr = wrap(psi[i+1, j] - psi[i, j]).
    
    #   Gamma = dx[i-1, j] - dx[i, j] + dy[i, j-1] - dy[i, j].
    #   (With boundary masks).
    
    # Let's implement this vectorially.
    rows, cols = psi.shape
    gamma = np.zeros((rows, cols))
    
    # Compute Gradients
    dx = np.zeros((rows, cols))
    dy = np.zeros((rows, cols))
    
    for r in range(rows):
        for c in range(cols):
            # Dy: Right - Center
            if c < cols-1:
                dy[r, c] = wrap_phase(psi[r, c+1] - psi[r, c])
            else:
                dy[r, c] = 0 # Boundary
            
            # Dx: Down - Center (Hardware calls it dx)
            if r < rows-1:
                dx[r, c] = wrap_phase(psi[r+1, c] - psi[r, c])
            else:
                dx[r, c] = 0
                
    # Compute Gamma
    for r in range(rows):
        for c in range(cols):
            # Term 1: dx[i-1, j] (if i>0)
            term1 = dx[r-1, c] if r > 0 else 0
            # Term 2: - dx[i, j]
            term2 = -dx[r, c] if r < rows-1 else 0 # Masked by boundary logic
            
            # Term 3: dy[i, j-1] (if j>0)
            term3 = dy[r, c-1] if c > 0 else 0
            # Term 4: - dy[i, j]
            term4 = -dy[r, c] if c < cols-1 else 0
            
            gamma[r, c] = term1 + term2 + term3 + term4
            
    return gamma

# ==============================================================================
# MOCK FFT STIMULUS GENERATOR (From test_dct.py)
# ==============================================================================
# We verify DCT using Mock FFT to speed up 'tb_integration'.
# We must generate 'fft_stimulus_real.mem' and 'fft_stimulus_imag.mem' 
# BASED ON THE EXPECTED LAPLACIAN OUTPUT.
def generate_fft_stimulus(gamma):
    n_dim = gamma.shape[0]
    fft_real = []
    fft_imag = []
    
    k = np.arange(n_dim)
    twiddle = np.exp(-1j * np.pi * k / (2*n_dim))
    
    # Row Stage
    row_coeffs = np.zeros_like(gamma)
    for r in range(n_dim):
        row = gamma[r, :]
        ext = np.concatenate([row, row[::-1]])
        y = np.fft.fft(ext) 
        y_real = np.clip(y.real, -32768, 32767).astype(np.int32)
        y_imag = np.clip(y.imag, -32768, 32767).astype(np.int32)
        fft_real.extend(y_real)
        fft_imag.extend(y_imag)
        
        y_sat = y_real + 1j * y_imag
        c = (y_sat[:n_dim] * twiddle).real
        row_coeffs[r, :] = c

    # Col Stage
    for c_idx in range(n_dim):
        col = row_coeffs[:, c_idx]
        ext = np.concatenate([col, col[::-1]])
        y = np.fft.fft(ext)
        y_real = np.clip(y.real, -32768, 32767).astype(np.int32)
        y_imag = np.clip(y.imag, -32768, 32767).astype(np.int32)
        fft_real.extend(y_real)
        fft_imag.extend(y_imag)

    with open("fft_stimulus_real.mem", "w") as f:
        for val in fft_real: f.write(f"{val & 0xFFFF:04x}\n")
    with open("fft_stimulus_imag.mem", "w") as f:
        for val in fft_imag: f.write(f"{val & 0xFFFF:04x}\n")

# ==============================================================================
# PATTERN GENERATOR
# ==============================================================================
def generate_wrapped_peaks(n):
    # Generates a 'Peaks' like function with high amplitude to cause wrapping
    x = np.linspace(-3, 3, n)
    y = np.linspace(-3, 3, n)
    xv, yv = np.meshgrid(x, y)
    
    # Gaussian peaks
    z = 3 * (1-xv)**2 * np.exp(-(xv**2) - (yv+1)**2) - \
        10 * (xv/5 - xv**3 - yv**5) * np.exp(-xv**2 - yv**2) - \
        1/3 * np.exp(-(xv+1)**2 - yv**2)
        
    # Scale up to cause phase wrapping (Range ~[-6, 8] -> scale by 2 -> [-12, 16])
    z_scaled = z * 2.0 
    
    return wrap_phase(z_scaled)

# ==============================================================================
# MAIN
# ==============================================================================
def main():
    print("Integration Test: Laplacian -> DCT")
    print("Pattern: Wrapped Peaks (Realistic Input)")
    
    # 1. Generate Input Image (Phase Wrapped)
    psi = generate_wrapped_peaks(N)
    
    # 2. Compute Expected Intermediate (Laplacian Output)
    gamma_ref = laplacian_reference(psi)
    
    # 3. Compute Expected Final (DCT Output)
    dct_ref = dct(dct(gamma_ref, axis=1, norm=None, type=2), axis=0, norm=None, type=2)
    
    # 4. Generate Stimulus Files
    # 4A. Input Image (for Verilog)
    psi_fixed = np.array([[to_fixed(v) for v in row] for row in psi], dtype=np.int32)
    with open("input_integration.mem", "w") as f:
        # File needs N*N entries.
        for r in range(N):
            for c in range(N):
                f.write(f"{psi_fixed[r, c]:04x}\n")

    # 4B. Mock FFT Stimulus (Based on GAMMA_REF)
    # The DCT unit is Mocked for FFT. 
    # It receives Gamma from Laplacian Unit.
    # We anticipate the Laplacian Unit will produce 'gamma_ref'.
    # So we set up the FFT Mock to respond to 'gamma_ref'.
    gamma_ref_fixed = np.array([[to_fixed(v) for v in row] for row in gamma_ref], dtype=np.int32)
    # Note: Hardware Laplacian might have small errs? 
    # Usually exact for integer math + wrapping? 
    # Yes, Laplacian is add/sub/wrap on fixed point. Should be bit-exact if model correct.
    generate_fft_stimulus(gamma_ref) # Generates fft_stimulus_*.mem
    
    # 5. Compile Verilog
    print("Compiling Verilog...")
    # Include all needed files. 
    # Paths: 
    #   laplacian_unit_improved.v (Requires phase_wrapper.v)
    #   dct2d_unit_baseline.v
    #   dct1d.v
    #   fft_core.v
    #   tb_integration.sv
    
    # Files are scattered. Laplacian in Root? Check paths.
    # User said laplace/laplacian_unit_improved.v ? 
    # I have viewed it at: C:/Users/omdag/.gemini/antigravity/brain/.../laplacian_unit_improved.v
    # Wait. Is it in CWD? 
    # 'run_image_test.py' compiles 'laplacian_unit_improved.v'.
    # I should assume they are in '..' or copy them?
    # I will assume '../laplacian_unit_improved.v' etc.
    # Or just use relative paths.
    
    cmd = [
        "iverilog", "-g2012", "-o", "sim_int.vvp",
        "tb_integration.sv",
        "dct2d_unit_baseline.v",
        "dct1d.v",
        "fft_core.v",
        "../Laplace/laplacian_unit_improved.v",
        "../Laplace/phase_wrapper.v" 
    ]
    # Note: verify paths.
    # I am in 'dct/'. Parent is 'laplace/'.
    
    try:
        subprocess.run(cmd, check=True)
    except:
        print("Compilation Failed! Checking paths...")
        # Fallback: maybe files are in current dir if I copied them?
        # I didn't copy laplacian. 
        # I will assume standard layout.
        return

    # 6. Run Simulation
    print("Running Simulation...")
    subprocess.run(["vvp", "sim_int.vvp"], check=True) #, stdout=subprocess.DEVNULL)
    
    # 7. Analyze Output
    if not os.path.exists("output_integration.mem"):
        print("No output file!")
        return
        
    hw_out = []
    with open("output_integration.mem", "r") as f:
        hw_out = [from_fixed(line.strip()) for line in f]
        
    if len(hw_out) < N*N:
        print(f"Warning: Short Output {len(hw_out)}")
        hw_out += [0] * (N*N - len(hw_out))
        
    hw_dct = np.array(hw_out[:N*N]).reshape((N, N))
    
    # 8. Compare
    err = np.abs(hw_dct - dct_ref)
    max_err = np.max(err)
    mean_err = np.mean(err)
    print(f"Integration Check: Max Error = {max_err:.2f}")
    print(f"Integration Check: Mean Error = {mean_err:.2f}")
    
    # Visualize
    # Use consistent scaling for comparision
    # Log scale is tricky with 0, so we use Linear for raw check or Log with shared limits.
    # User suggested: vmin=-A, vmax=A for raw. 
    # But DCT has large DC component. Log is better for dynamic range.
    # Let's do Log with shared limits.
    
    A_ref = np.abs(dct_ref)
    A_hw = np.abs(hw_dct)
    max_val = max(np.max(A_ref), np.max(A_hw))
    
    fig, ax = plt.subplots(1, 4, figsize=(20, 5))
    ax[0].imshow(psi, cmap='hsv'); ax[0].set_title("Input Psi")
    ax[1].imshow(gamma_ref, cmap='bwr'); ax[1].set_title("Ref Gamma")
    
    # Shared Log Normalization
    # We need to handle 0 values for LogNorm.
    norm = LogNorm(vmin=1e-1, vmax=max(max_val, 1.0))
    
    im2 = ax[2].imshow(A_ref, cmap='jet', norm=norm)
    ax[2].set_title("Ref DCT (Log)")
    plt.colorbar(im2, ax=ax[2])
    
    im3 = ax[3].imshow(A_hw, cmap='jet', norm=norm)
    ax[3].set_title("HW DCT (Log)")
    plt.colorbar(im3, ax=ax[3])
    
    plt.savefig("integration_result.png")
    print("Saved integration_result.png")

if __name__ == "__main__":
    main()
