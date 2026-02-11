import numpy as np
import subprocess
import os
from scipy.fftpack import dct
import matplotlib.pyplot as plt

N = 128
SCALE = 4096.0 # Q4.12

def to_fixed(f):
    return int(np.clip(f * SCALE, -32768, 32767)) & 0xFFFF

def from_fixed(h_str):
    val = int(h_str, 16)
    if val > 32767: val -= 65536
    return val / SCALE

def generate_pattern(mode, n):
    if mode == 'spikes':
        g = np.zeros((n, n))
        for _ in range(20):
            r, c = np.random.randint(0, n, 2)
            g[r, c] = np.random.choice([-np.pi, np.pi]) * 2.0
        return g
    elif mode == 'random':
        return np.random.uniform(-np.pi, np.pi, (n, n))
    elif mode == 'gradient':
        x = np.linspace(-np.pi, np.pi, n)
        y = np.linspace(-np.pi, np.pi, n)
        xv, yv = np.meshgrid(x, y)
        return xv + yv
    else:
        return np.zeros((n, n))

def generate_stimulus(gamma):
    # Generates FFT outputs for Row and Col stages and saves to file for Mock FFT
    
    n_dim = gamma.shape[0]
    fft_real = []
    fft_imag = []
    
    # Precompute Twiddles for Model (to generate intermediate Row Coeffs)
    k = np.arange(n_dim)
    twiddle = np.exp(-1j * np.pi * k / (2*n_dim))
    
    # ---------------------------------------------------------
    # ROW STAGE
    # ---------------------------------------------------------
    row_coeffs = np.zeros_like(gamma)
    for r in range(n_dim):
        row = gamma[r, :]
        # Symmetric Extension
        ext = np.concatenate([row, row[::-1]])
        y = np.fft.fft(ext) 
        
        # Saturate to 16-bit for Mock Hardware
        y_real = np.clip(y.real, -32768, 32767).astype(np.int32)
        y_imag = np.clip(y.imag, -32768, 32767).astype(np.int32)
        
        fft_real.extend(y_real)
        fft_imag.extend(y_imag)
        
        # Calculate Row Coeffs for next stage
        y_sat = y_real + 1j * y_imag
        c = (y_sat[:n_dim] * twiddle).real
        row_coeffs[r, :] = c

    # ---------------------------------------------------------
    # COL STAGE
    # ---------------------------------------------------------
    # Hardware reads Transpose Buffer Column-wise
    for c_idx in range(n_dim):
        col = row_coeffs[:, c_idx]
        ext = np.concatenate([col, col[::-1]])
        y = np.fft.fft(ext)
        
        y_real = np.clip(y.real, -32768, 32767).astype(np.int32)
        y_imag = np.clip(y.imag, -32768, 32767).astype(np.int32)
        
        fft_real.extend(y_real)
        fft_imag.extend(y_imag)

    # Write files
    with open("fft_stimulus_real.mem", "w") as f:
        for val in fft_real: f.write(f"{val & 0xFFFF:04x}\n")
    with open("fft_stimulus_imag.mem", "w") as f:
        for val in fft_imag: f.write(f"{val & 0xFFFF:04x}\n")

def main():
    COUNT = 50
    print(f"Starting Batch Verification (N={COUNT})...")
    
    # Compile Once
    print("Compiling Verilog...")
    cmd = "iverilog -g2012 -o sim_dct.vvp tb_dct.sv dct2d_unit_baseline.v dct1d.v fft_core.v"
    try:
        subprocess.run(cmd, shell=True, check=True)
    except:
        print("Compilation Failed!")
        return
        
    errors = []
    max_error_global = 0
    passed = 0
    
    modes = ['spikes', 'random', 'gradient']
    
    for i in range(COUNT):
        mode = modes[i % len(modes)]
        gamma_float = generate_pattern(mode, N)
        
        # Generate Stimulus (Mock FFTs) & Input
        gamma_fixed = np.array([[to_fixed(v) for v in row] for row in gamma_float], dtype=np.int32)
        generate_stimulus(gamma_fixed) 
        
        # Reference (Full Float DCT)
        ref_dct = dct(dct(gamma_float, axis=1, norm=None, type=2), axis=0, norm=None, type=2)

        # Write Input
        with open("gamma_input.mem", "w") as f:
            for r in range(N):
                for c in range(N):
                    f.write(f"{gamma_fixed[r, c]:04x}\n")
        
        # Run
        # stdout=subprocess.DEVNULL to keep it clean unless error
        # But user complained about stuckness. Let's keep it visible or print dots.
        # We print progress, so mute stdout.
        subprocess.run("vvp sim_dct.vvp", shell=True, check=True, stdout=subprocess.DEVNULL)
        
        # Read Output
        if not os.path.exists("dct_output.mem"):
             print(f"Test {i}: No Output!")
             continue
             
        with open("dct_output.mem", "r") as f:
             hw_out = [from_fixed(line.strip()) for line in f]
             
        if len(hw_out) < N*N:
             hw_out += [0] * (N*N - len(hw_out))
        
        hw_dct = np.array(hw_out[:N*N]).reshape((N, N))
        
        # Stats
        err = np.abs(hw_dct - ref_dct)
        curr_max = np.max(err)
        max_error_global = max(max_error_global, curr_max)
        errors.append(curr_max)
        
        if curr_max < 300:
            passed += 1
        else:
            print(f"Test {i} ({mode}) FAILED. Max Err: {curr_max:.2f}")
            
        print(f"Processed {i+1}/{COUNT}. MaxErr: {curr_max:.2f}")

    print("-" * 30)
    print(f"Batch Complete.")
    print(f"Passed: {passed}/{COUNT}")
    print(f"Global Max Error: {max_error_global:.2f}")
    print("-" * 30)
    
    # Visualize Last
    fig, ax = plt.subplots(1, 3, figsize=(15, 5))
    ax[0].imshow(gamma_float, cmap='bwr'); ax[0].set_title("Input Gamma")
    ax[1].imshow(np.log10(np.abs(ref_dct)+1e-9), cmap='jet'); ax[1].set_title("Ref DCT (Log)")
    ax[2].imshow(np.log10(np.abs(hw_dct)+1e-9), cmap='jet'); ax[2].set_title("HW DCT (Log)")
    plt.savefig("dct_result.png")

if __name__ == "__main__":
    main()
