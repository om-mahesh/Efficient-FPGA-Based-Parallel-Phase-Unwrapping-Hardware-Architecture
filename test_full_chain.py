import numpy as np
import matplotlib.pyplot as plt
import os
import subprocess
from scipy.fftpack import dct, idct
from scipy.fft import fft, ifft

# ==============================================================================
# CONFIGURATION
# ==============================================================================
N = 128
DATA_WIDTH = 16
FRAC_BITS = 13 # Q3.13 format
SCALE = 1 << FRAC_BITS

INPUT_FILE = "input_full.mem"
OUTPUT_FILE = "output_full.mem"
RESULT_PLOT = "integration_full_result.png"

# Mock Memory Files
FFT_REAL = "fft_stimulus_real.mem"
FFT_IMAG = "fft_stimulus_imag.mem"
IFFT_REAL = "ifft_stimulus_real.mem"
IFFT_IMAG = "ifft_stimulus_imag.mem"

# ==============================================================================
# 1. GENERATE TEST DATA
# ==============================================================================
def wrap_phase(phi):
    return ((phi + np.pi) % (2 * np.pi)) - np.pi

def generate_data():
    x = np.linspace(-3, 3, N)
    X, Y = np.meshgrid(x, x)
    # Complex surface: Gaussians + Gradient
    phi_true = 8.0 * np.exp(-(X**2 + Y**2)) 
    phi_true -= 5.0 * np.exp(-((X-1)**2 + (Y-1)**2))
    phi_true += 5.0 * np.exp(-((X+1)**2 + (Y+1)**2))
    # Add linear gradient
    phi_true += 1.0 * X + 1.0 * Y
    
    psi_wrapped = wrap_phase(phi_true)
    return phi_true, psi_wrapped

# ==============================================================================
# 2. HELPER: MOCK GENERATION (INTERNAL ALGORITHMS)
# ==============================================================================
def save_mem(filename, data):
    """Saves complex or real data to hex memory file (16-bit signed)."""
    with open(filename, "w") as f:
        for v in data.flatten():
            # Real part if complex
            val_real = int(np.round(np.real(v)))
            if val_real < -32768: val_real = -32768
            if val_real > 32767: val_real = 32767
            f.write(f"{(val_real & 0xFFFF):04x}\n")

def gen_dct_stimulus(input_image):
    """
    Generates fft_stimulus_*.mem for the Mock DCT Unit.
    Matches dct1d_fft_based.v logic: Symmetric Extension -> FFT.
    """
    fft_r = []
    fft_i = []
    
    # Pass 1: Rows
    mapped_rows = []
    for r in range(N):
        # 1. Extend
        row = input_image[r, :] * SCALE
        ext = np.concatenate([row, row[::-1]])
        # 2. FFT
        res = fft(ext)
        fft_r.extend(np.real(res))
        fft_i.extend(np.imag(res))
        
        # Calculate Intermediate Result (DCT Coeffs) for Pass 2
        k = np.arange(N)
        twiddle = np.exp(-1j * np.pi * k / (2*N))
        Y_k = res[:N]
        dct_row = np.real(Y_k * twiddle)
        mapped_rows.append(dct_row)
        
    intermediate = np.array(mapped_rows) # (N, N)
    
    # Pass 2: Cols of Intermediate
    for c in range(N):
        col = intermediate[:, c]
        ext = np.concatenate([col, col[::-1]])
        res = fft(ext)
        fft_r.extend(np.real(res))
        fft_i.extend(np.imag(res))
        
    save_mem(FFT_REAL, np.array(fft_r))
    save_mem(FFT_IMAG, np.array(fft_i))
    
    # Return Gamma for next stage
    Gamma = dct(dct(input_image.T, type=2, norm=None).T, type=2, norm=None)
    return Gamma

def gen_idct_stimulus(Phi_F):
    """
    Generates ifft_stimulus_*.mem for the Mock IDCT Unit.
    Matches idct1d_fft_based.v logic: Pre-Twiddle -> Pad -> IFFT.
    Assumes Phi_F corresponds to Gamma (Standard Orientation).
    IDCT Unit Pass 1: Reads Linear (Columns of Phi_F).
    IDCT Unit Pass 2: Reads Stride (Rows of Pass 1 Result).
    """
    ifft_r = []
    ifft_i = []
    
    # Pass 1: Process Columns of Phi_F
    intermediate = np.zeros((N,N))
    
    for c in range(N):
        # Input Vector
        vec = Phi_F[:, c] * SCALE # Column c
        
        # 1. Pre-Twiddle (Inverse: +j)
        k = np.arange(N)
        twiddle = np.exp(1j * np.pi * k / (2*N))
        V = vec * twiddle
        
        # 2. Pad
        padded = np.concatenate([V, np.zeros(N)])
        
        # 3. IFFT (Result is 2N complex)
        res = ifft(padded) * (2*N)
        
        # Scaling: Inverse of forward transform (which had 2*N gain).
        # We need to normalize by 2*N per dimension eventually.
        # Let's normalize by 2*N here (Per 1D pass).
        # So effective result is just ifft(padded)? 
        # No, ifft definition is 1/M sum.
        # We want the unnormalized sum? 
        # NO, we want the spatial value.
        # The result must fit in 16-bit fixed point.
        # So we must Normalize.
        res = res / (2*N) 
        
        ifft_r.extend(np.real(res))
        ifft_i.extend(np.imag(res))
        
        # HW Output is Real part of first N samples
        intermediate[:, c] = np.real(res[:N])

    # Pass 2: Process Rows of Intermediate
    # Wait, Pass 2 in IDCT unit reads Stride 1?
    # idct2d S_PASS_2 sets 'dct_in_coeff <= mem_inter[0*N + pass_idx]' (Stride read for Pass 2?)
    # Let's check idct2d_unit code memory access pattern.
    # S_PASS_1: mem_in[pass_idx * N + k] -> Linear -> Reads Rows?
    # If mem_in stores Transposed Data (from DCT output), Linear read = Column of original.
    # S_PASS_2: mem_inter[k * N + pass_idx] -> Stride -> Reads Columns of Intermediate?
    
    # Let's re-verify Orientation.
    # DCT Output: mem_out[linear] <= col_dct results.
    # If Col-DCT processed columns of image, and results written linearly:
    # mem_out = [Col0_DCT, Col1_DCT...]. (Transposed layout).
    
    # IDCT Input: mem_in = [Col0_Gamma, Col1_Gamma...].
    # S_PASS_1: Linear Read. Reads Col0_Gamma.
    # So Pass 1 processes Columns of Gamma. THIS MATCHES 'gen_idct_stimulus Pass 1'.
    
    # Pass 1 Output: IDCT(Col_Gamma). Stored in mem_inter[addr_row_write] (Linear).
    # So mem_inter = [IDCT(Col0), IDCT(Col1)...]. (Still Transposed-ish).
    
    # S_PASS_2: Stride Read?
    # Code: idct_in_coeff <= mem_inter[sample_idx * N + pass_idx]? 
    # Wait, my code for idct2d S_PASS_2:
    # "idct_in_coeff <= mem_inter[0 * N + pass_idx]" (Typo in my thought logic or code?)
    # Code Logic:
    # "idct_in_coeff <= mem_inter[(sample_idx + 1) * N + pass_idx];"
    # Yes, it reads with stride N.
    # Stride N on `mem_inter` (which is [Col0, Col1...]) means reading Row `pass_idx` across the Columns.
    # So Pass 2 processes Rows of the intermediate.
    # THIS MATCHES 'gen_idct_stimulus Pass 2' if I process Intermediate Rows.
    
    for r in range(N):
        vec = intermediate[r, :]
        
        k = np.arange(N)
        twiddle = np.exp(1j * np.pi * k / (2*N))
        V = vec * twiddle
        padded = np.concatenate([V, np.zeros(N)])
        
        res = ifft(padded) * (2*N)
        ifft_r.extend(np.real(res))
        ifft_i.extend(np.imag(res))
        
    save_mem(IFFT_REAL, np.array(ifft_r))
    save_mem(IFFT_IMAG, np.array(ifft_i))

# ==============================================================================
# 3. RUN VERIFICATION
# ==============================================================================
def read_mem_file(filename):
    if not os.path.exists(filename):
        print(f"Warning: {filename} does not exist.")
        return np.zeros((N, N))
    try:
        vals = []
        with open(filename, "r") as f:
            for line in f:
                line = line.strip()
                if line:
                    val = int(line, 16)
                    if val > 32767: val -= 65536
                    vals.append(val)
        arr = np.array(vals)
        if len(arr) < N*N:
             arr = np.pad(arr, (0, N*N - len(arr)))
        return arr.reshape((N, N)).astype(np.float64) / SCALE
    except Exception as e:
        print(f"Error reading {filename}: {e}")
        return np.zeros((N, N))

def run_verification():
    print("[1] Generating Complex Test Data...")
    phi_true, psi_wrapped = generate_data()
    
    # Save Input
    psi_fixed = np.round(psi_wrapped * SCALE).astype(np.int16)
    save_mem(INPUT_FILE, psi_fixed)
            
    # Golden Model Calculation for Stimulus
    print("[1b] Generating FFT Stimulus...")
    pad = np.pad(psi_wrapped, 1, mode='edge')
    dct_in = np.zeros((N,N))
    for r in range(N):
        for c in range(N):
            mid = pad[r+1, c+1]
            l = wrap_phase(pad[r+1, c] - mid)
            r_ = wrap_phase(pad[r+1, c+2] - mid)
            u = wrap_phase(pad[r, c+1] - mid)
            d = wrap_phase(pad[r+2, c+1] - mid)
            dct_in[r,c] = l + r_ + u + d

    Gamma = gen_dct_stimulus(dct_in)
    
    # Freq Op
    m = np.arange(N)
    n = np.arange(N)
    M, NN = np.meshgrid(m, n, indexing='ij')
    denom = 2 * (np.cos(np.pi * M / N) + np.cos(np.pi * NN / N) - 2)
    denom[0,0] = 1.0 
    
    Phi_F = Gamma / denom
    Phi_F[0,0] = 0.0
    
    print("[1c] Generating IFFT Stimulus...")
    gen_idct_stimulus(Phi_F)
    
    # Final Reference
    phi_ref = idct(idct(Phi_F.T, type=2).T, type=2)
    phi_ref = phi_ref / (4.0 * N * N) 

    # Run Simulation
    print("[3] Running RTL Simulation...")
    cmd = [
        "iverilog", 
        "-g2012", 
        "-o", "sim_full", 
        "tb_phase_unwrap_frontend.sv", 
        "phase_unwrap_frontend.v",
        "Laplace/laplacian_unit_improved.v",
        "Laplace/phase_wrapper.v",
        "dct/dct2d_unit_baseline.v",
        "dct/dct1d.v",
        "dct/fft_core.v",
        "frequency_operation/freq_op_unit_baseline.v",
        "idct/idct2d_unit_baseline.v",
        "idct/idct1d_fft_based.v"
    ]
    
    subprocess.run(cmd, check=True)
    subprocess.run(["vvp", "sim_full"], check=True)
    
    # Read Outputs
    print("[4] Reading All Outputs...")
    res_input = read_mem_file(INPUT_FILE)
    res_gamma = read_mem_file("intermediate_gamma.mem")
    res_dct   = read_mem_file("intermediate_dct.mem")
    res_freq  = read_mem_file("intermediate_freq.mem")
    res_output= read_mem_file(OUTPUT_FILE)

    # Error Metrics
    err = res_output - phi_ref
    # Remove DC offset for fair comparison (Phase unwrap is up to a constant)
    err -= np.mean(err)
    
    max_err = np.max(np.abs(err))
    mean_err = np.mean(np.abs(err))
    
    print(f"Bests: Max Abs Error: {max_err:.4f}")
    print(f"Bests: Mean Abs Error: {mean_err:.4f}")
    
    # Plotting
    print("[5] Plotting Comprehensive Results...")
    plt.figure(figsize=(18, 10))
    
    # 1. Wrapped Input
    plt.subplot(2, 3, 1)
    plt.title("Step 1: Wrapped Input (Spatial)")
    plt.imshow(res_input, cmap='twilight', vmin=-np.pi, vmax=np.pi)
    plt.colorbar()

    # 2. Laplacian
    plt.subplot(2, 3, 2)
    plt.title("Step 2: Laplacian (Spatial Residues)")
    plt.imshow(res_gamma, cmap='seismic', vmin=-np.pi, vmax=np.pi)
    plt.colorbar()

    # 3. DCT Output
    plt.subplot(2, 3, 3)
    plt.title("Step 3: DCT Coeffs (Log Mag)")
    plt.imshow(np.log(np.abs(res_dct) + 1), cmap='inferno')
    plt.colorbar()
    
    # 4. FreqOps Output
    plt.subplot(2, 3, 4)
    plt.title("Step 4: Solved Potential (Log Mag)")
    plt.imshow(np.log(np.abs(res_freq) + 1), cmap='inferno')
    plt.colorbar()
    
    # 5. IDCT / Final Output
    plt.subplot(2, 3, 5)
    plt.title("Step 5: Unwrapped Output (Spatial)")
    plt.imshow(res_output, cmap='viridis')
    plt.colorbar()
    
    # 6. Error
    plt.subplot(2, 3, 6)
    plt.title(f"Error (MAE={mean_err:.2f})")
    plt.imshow(err, cmap='bwr')
    plt.colorbar()
    
    plt.tight_layout()
    plt.savefig(RESULT_PLOT)
    print(f"Saved comprehensive plot to {RESULT_PLOT}")

if __name__ == "__main__":
    run_verification()
