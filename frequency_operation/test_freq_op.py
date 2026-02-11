
import numpy as np
import os
import subprocess
import matplotlib.pyplot as plt

# ==============================================================================
# CONFIGURATION
# ==============================================================================
N = 128
DATA_WIDTH = 16
INVLAMBDA_WIDTH = 32
FRAC_BITS_LAMBDA = 20 # Q12.20 for 1/Lambda
FRAC_BITS_PIXEL = 13  # Q3.13 for Gamma/Phi (Assumption)

def to_fixed(f, width=16, frac=13):
    scale = 1 << frac
    val = int(round(f * scale))
    # Saturate
    max_val = (1 << (width-1)) - 1
    min_val = -(1 << (width-1))
    if val > max_val: val = max_val
    if val < min_val: val = min_val
    return val

def from_fixed(i, width=16, frac=13):
    # Handle signed
    if i >= (1 << (width-1)):
        i -= (1 << width)
    return float(i) / (1 << frac)

def generate_valid_gamma(n):
    # Reverse engineer Gamma to fit in output range
    # 1. Generate Phi in range [-3.5, 3.5] (safe from saturation)
    phi_target = np.random.uniform(-3.5, 3.5, (n, n))
    phi_target[0,0] = 0.0 # DC
    
    # 2. Compute Lambda
    idx = np.arange(n)
    x, y = np.meshgrid(idx, idx, indexing='ij')
    lam = 2 * np.cos(np.pi * x / n) + 2 * np.cos(np.pi * y / n) - 4
    
    # 3. Compute Gamma = Phi * Lambda
    gamma = phi_target * lam
    
    return gamma

def compute_golden(gamma, n):
    idx = np.arange(n)
    x, y = np.meshgrid(idx, idx, indexing='ij')
    
    # Lambda = 2cos(pi*m/N) + 2cos(pi*n/N) - 4
    lam = 2 * np.cos(np.pi * x / n) + 2 * np.cos(np.pi * y / n) - 4
    
    phi = np.zeros_like(gamma)
    
    mask = (lam != 0)
    phi[mask] = gamma[mask] / lam[mask]
    
    # Saturate Golden to match HW range (Q3.13 => approx [-4, 4])
    # Max val = (2**(15)-1)/2^13 approx 3.999
    # Min val = -(2**15)/2^13 = -4.0
    max_range = (1 << (DATA_WIDTH-1)) - 1
    min_range = -(1 << (DATA_WIDTH-1))
    
    phi_fixed = np.round(phi * (1 << FRAC_BITS_PIXEL))
    phi_fixed = np.clip(phi_fixed, min_range, max_range)
    
    return phi_fixed / (1 << FRAC_BITS_PIXEL)

def main():
    print("Test Frequency Operation Unit (Poisson Solver)")
    
    # 1. Generate Input
    # Use valid gamma so output is within range [-4, 4] approximately
    gamma = generate_valid_gamma(N)
    
    # 2. Golden Model
    phi_ref = compute_golden(gamma, N)
    
    # 3. Create Input File
    flat_gamma = gamma.flatten()
    fixed_gamma = [to_fixed(v, DATA_WIDTH, FRAC_BITS_PIXEL) for v in flat_gamma]
    
    with open("gamma_input.mem", "w") as f:
        for val in fixed_gamma:
            f.write(f"{val & 0xFFFF:04x}\n")
            
    # 4. Compile Verilog
    print("Compiling...")
    cmd = [
        "iverilog", "-g2012", "-o", "sim_freq.vvp",
        "tb_freq_op.sv", "freq_op_unit_baseline.v"
    ]
    subprocess.run(cmd, check=True)
    
    # 5. Run Simulation
    print("Running Simulation...")
    subprocess.run(["vvp", "sim_freq.vvp"], check=True)
    
    # 6. Read Output
    if not os.path.exists("phi_output.mem"):
        print("Error: Output file not found.")
        return
        
    with open("phi_output.mem", "r") as f:
        lines = f.readlines()
        
    hw_vals = [int(line.strip(), 16) for line in lines]
    hw_phi_flat = [from_fixed(v, DATA_WIDTH, FRAC_BITS_PIXEL) for v in hw_vals]
    hw_phi = np.array(hw_phi_flat).reshape(N, N)
    
    # Debug: Print first few values
    print("Debug Samples:")
    for i in range(5):
        print(f"Index {i}: Hex={hw_vals[i]:04x}, Float={hw_phi_flat[i]:.4f}, Ref={phi_ref.flatten()[i]:.4f}")
    
    # 7. Compare
    # Note: Hardware uses quantized 1/Lambda, so expect some error.
    # Q12.20 for Lambda means precision ~1e-6.
    # But Gamma * InvLambda product is rounded.
    
    diff = np.abs(hw_phi - phi_ref)
    max_err = np.max(diff)
    mean_err = np.mean(diff)
    
    print(f"Max Absolute Error: {max_err:.6f}")
    print(f"Mean Absolute Error: {mean_err:.6f}")
    
    # Check against reasonable threshold
    # The error comes from quantization of 1/Lambda AND the final rounding.
    # Expect error around 1 LSB of output format (1/8192 approx 1e-4) plus some gain error.
    
    # Visualize
    fig, ax = plt.subplots(1, 3, figsize=(15, 5))
    ax[0].imshow(np.abs(gamma), cmap='jet'); ax[0].set_title("Input Gamma")
    ax[1].imshow(np.abs(phi_ref), cmap='jet'); ax[1].set_title("Ref Phi")
    ax[2].imshow(np.abs(hw_phi), cmap='jet'); ax[2].set_title("HW Phi")
    plt.savefig("freq_test_result.png")
    print("Saved freq_test_result.png")

if __name__ == "__main__":
    main()
