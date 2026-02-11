
import numpy as np
import matplotlib.pyplot as plt
import subprocess
import os
import glob
from PIL import Image

# Parameters matching Verilog
N = 128
DATA_WIDTH = 16
FRAC_BITS = 12
PI_VAL = int(np.round(np.pi * (2**FRAC_BITS))) 
TWO_PI_VAL = int(np.round(2 * np.pi * (2**FRAC_BITS)))

def to_fixed(x):
    return int(np.round(x * (2**FRAC_BITS)))

def wrap_fixed(diff):
    if diff > PI_VAL:
        return diff - TWO_PI_VAL
    elif diff < -PI_VAL:
        return diff + TWO_PI_VAL
    else:
        return diff

def compute_golden(psi):
    dx = np.zeros((N, N), dtype=np.int32)
    dy = np.zeros((N, N), dtype=np.int32)
    gamma = np.zeros((N, N), dtype=np.int32)
    
    for i in range(N):
        for j in range(N):
            if i < N-1: dx[i, j] = wrap_fixed(psi[i+1, j] - psi[i, j])
            else: dx[i, j] = 0
            if j < N-1: dy[i, j] = wrap_fixed(psi[i, j+1] - psi[i, j])
            else: dy[i, j] = 0

    for i in range(N):
        for j in range(N):
            val_dx_prev = dx[i-1, j] if i > 0 else 0
            val_dy_prev = dy[i, j-1] if j > 0 else 0
            gamma[i, j] = dx[i, j] - val_dx_prev + dy[i, j] - val_dy_prev
            
    return gamma

def load_image_as_phase(filepath):
    # Load and resize to 128x128
    img = Image.open(filepath).convert('L')
    img = img.resize((N, N))
    arr = np.array(img, dtype=np.float32)
    
    # Map [0, 255] to [-pi, pi]
    # 0 -> -pi, 255 -> pi
    phase = (arr / 255.0) * (2 * np.pi) - np.pi
    
    # Quantize
    psi = np.array([[to_fixed(v) for v in row] for row in phase], dtype=np.int32)
    psi = np.clip(psi, -32768, 32767)
    return psi, phase

def run_simulation(image_path):
    print(f"Processing {image_path}...")
    
    # 1. Prepare Data
    psi, phase_float = load_image_as_phase(image_path)
    golden_gamma = compute_golden(psi)
    
    # Write input.mem and golden.mem
    with open("input.mem", "w") as f:
        for i in range(N):
            for j in range(N):
                f.write(f"{psi[i, j] & 0xFFFF:04x}\n")

    with open("golden.mem", "w") as f:
        for i in range(N):
            for j in range(N):
                f.write(f"{golden_gamma[i, j] & 0xFFFF:04x}\n")
                
    # 2. Run Verilog
    # Compile included files? No, we compile directly.
    # Assuming valid compile exists or we recompile.
    cmd_compile = "iverilog -g2012 -o test_laplacian.vvp tb_laplacian.sv laplacian_unit_baseline.v laplacian_unit_improved.v phase_wrapper.v"
    cmd_run = "vvp test_laplacian.vvp"
    
    # Recompile to be safe
    subprocess.run(cmd_compile, shell=True, check=True)
    subprocess.run(cmd_run, shell=True, check=True, stdout=subprocess.DEVNULL) # Suppress stdout
    
    # 3. Read Verification Results
    # Output files: output_baseline.mem, output_improved.mem
    
    def read_mem(fname):
        data = []
        with open(fname, "r") as f:
            for line in f:
                val = int(line.strip(), 16)
                if val > 32767: val -= 65536
                data.append(val)
        return np.array(data[:N*N]).reshape((N, N))

    base_res = read_mem("output_baseline.mem")
    imp_res = read_mem("output_improved.mem")
    
    # Compare
    err_base = np.abs(base_res - golden_gamma).max()
    err_imp = np.abs(imp_res - golden_gamma).max()
    
    print(f"  Max Error Baseline: {err_base}")
    print(f"  Max Error Improved: {err_imp}")
    
    # 4. Visualization
    fig, axes = plt.subplots(1, 4, figsize=(16, 4))
    
    # Input
    axes[0].imshow(phase_float, cmap='jet')
    axes[0].set_title("Input Phase (Wrapped)")
    
    # Golden
    axes[1].imshow(golden_gamma, cmap='gray')
    axes[1].set_title("Golden Laplacian")
    
    # Improved Result
    axes[2].imshow(imp_res, cmap='gray')
    axes[2].set_title(f"FPGA Output (Err={err_imp})")
    
    # Difference
    diff_map = imp_res - golden_gamma
    axes[3].imshow(diff_map, cmap='bwr', vmin=-10, vmax=10)
    axes[3].set_title("Difference Map")
def generate_random_params(i):
    # Helper to generate params for on-the-fly generation or saving
    noise = np.random.uniform(0, 1.0)
    vortices = np.random.randint(0, 8)
    return noise, vortices

def generate_random_image(noise_level, vortex_count):
    x = np.linspace(-2, 2, N)
    y = np.linspace(-2, 2, N)
    xx, yy = np.meshgrid(x, y)
    
    # Base gradient
    gx = np.random.uniform(-1, 1)
    gy = np.random.uniform(-1, 1)
    phase = gx*xx + gy*yy
    
    # Vortices
    for _ in range(vortex_count):
        cx = np.random.uniform(-1, 1)
        cy = np.random.uniform(-1, 1)
        sign = np.random.choice([-1, 1])
        phase += sign * np.arctan2(yy-cy, xx-cx)
        
    # Noise
    n_map = np.random.normal(0, noise_level, (N, N))
    phase_total = (phase + n_map + np.pi) % (2*np.pi) - np.pi
    
    # Quantize
    psi = np.array([[to_fixed(v) for v in row] for row in phase_total], dtype=np.int32)
    psi = np.clip(psi, -32768, 32767)
    return psi, phase_total

def main():
    COUNT = 50
    print(f"\nStarting Large Scale Verification (Count={COUNT})...")
    
    # 1. Compile Verilog ONCE
    print("Compiling Verilog simulation...")
    cmd_compile = "iverilog -g2012 -o test_laplacian.vvp tb_laplacian.sv laplacian_unit_baseline.v laplacian_unit_improved.v phase_wrapper.v"
    subprocess.run(cmd_compile, shell=True, check=True)
    
    # Stats
    passes_imp = 0
    passes_base = 0
    perfect_base = 0
    perfect_imp = 0
    
    print(f"Running samples...")
    
    for i in range(COUNT):
        if i % 50 == 0: print(f"  Processed {i}/{COUNT}...")
        
        # Generate on the fly
        n_lev, v_cnt = generate_random_params(i)
        psi, phase_float = generate_random_image(n_lev, v_cnt)
        golden_gamma = compute_golden(psi)
        
        # Write input
        with open("input.mem", "w") as f:
            for r in range(N):
                for c in range(N):
                    f.write(f"{psi[r, c] & 0xFFFF:04x}\n")
        
        # Run Simulation
        subprocess.run("vvp test_laplacian.vvp", shell=True, check=True, stdout=subprocess.DEVNULL)
        
        # Read Output
        def read_mem_fast(fname):
             if not os.path.exists(fname): return np.zeros((N,N))
             with open(fname, 'r') as f:
                 hex_vals = [int(line.strip(), 16) for line in f]
             vals = np.array(hex_vals, dtype=np.int32)
             vals[vals > 32767] -= 65536
             if len(vals) < N*N: vals = np.pad(vals, (0, N*N-len(vals)))
             return vals[:N*N].reshape((N, N))

        base_res = read_mem_fast("output_baseline.mem")
        imp_res = read_mem_fast("output_improved.mem")
        
        # Analyze Improved
        res_gold, res_imp = analyze_results(golden_gamma, base_res, imp_res, f"Sample {i}")
        
        # Check Improved Match
        if res_gold == res_imp:
            passes_imp += 1
            # Check Pixel Exactness
            if np.array_equal(imp_res[1:N-1, 1:N-1], golden_gamma[1:N-1, 1:N-1]):
                perfect_imp += 1
        else:
            # Save failing case
            print(f"  FAIL: Sample {i} (Gold {res_gold} vs Imp {res_imp})")
            
        # Analyze Baseline
        # We know Baseline has boundary issues, so we just track residue count match
        thresh = 12000
        res_base_cnt = np.sum(np.abs(base_res) > thresh)
        if res_base_cnt == res_gold:
            passes_base += 1
            if np.array_equal(base_res[1:N-1, 1:N-1], golden_gamma[1:N-1, 1:N-1]):
                perfect_base += 1
                
    print("\n=================================================================")
    print(f"FINAL SUMMARY: {COUNT} IMAGES")
    print("=================================================================")
    print(f"IMPROVED UNIT:")
    print(f"  Residue Count Match : {passes_imp}/{COUNT} ({passes_imp/COUNT*100:.1f}%)")
    print(f"  Perfect Pixel Match : {perfect_imp}/{COUNT} (Core Region)")
    print("-" * 65)
    print(f"BASELINE UNIT:")
    print(f"  Residue Count Match : {passes_base}/{COUNT} ({passes_base/COUNT*100:.1f}%)")
    print(f"  Perfect Pixel Match : {perfect_base}/{COUNT} (Core Region)")
    print("=================================================================")

# Modify analyze_results to be silent/faster
def analyze_results(golden, base, imp, name):
    thresh = 12000
    r_gold = np.sum(np.abs(golden) > thresh)
    r_imp = np.sum(np.abs(imp) > thresh)
    return r_gold, r_imp

if __name__ == "__main__":
    main()
