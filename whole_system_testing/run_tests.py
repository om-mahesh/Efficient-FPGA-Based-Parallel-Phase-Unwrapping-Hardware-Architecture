
import os
import numpy as np
import matplotlib.pyplot as plt
import subprocess
import shutil
import glob
from golden_model import run_golden_chain, wrap_to_pi

# ==============================================================================
# CONFIG
# ==============================================================================
N = 128
DATA_WIDTH = 16
FRAC_BITS = 13
SCALE = 1 << FRAC_BITS

SIM_BIN = "sim_system"
VERILOG_SOURCES = [
    "tb_system.sv",
    "../phase_unwrap_frontend.v",
    "../Laplace/laplacian_unit_improved.v",
    "../Laplace/phase_wrapper.v",
    "../dct/dct2d_unit_baseline.v",
    "../dct/dct1d.v",
    "../dct/fft_core.v",
    "../frequency_operation/freq_op_unit_baseline.v",
    "../idct/idct2d_unit_baseline.v",
    "../idct/idct1d_fft_based.v"
]

OUTPUT_DIR = "plots"
if not os.path.exists(OUTPUT_DIR):
    os.makedirs(OUTPUT_DIR)

# ==============================================================================
# HELPERS
# ==============================================================================
def save_fixed(filename, data):
    with open(filename, "w") as f:
        for v in data.flatten():
            val_real = int(np.round(v))
            if val_real < -32768: val_real = -32768
            if val_real > 32767: val_real = 32767
            f.write(f"{(val_real & 0xFFFF):04x}\n")

def load_fixed(filename):
    if not os.path.exists(filename):
        print(f"Warning: {filename} missing.")
        return np.zeros((N,N))
    try:
        vals = []
        with open(filename, "r") as f:
            for line in f:
                line = line.strip()
                if not line: continue
                try:
                    val = int(line, 16)
                    if val > 32767: val -= 65536
                    vals.append(val)
                except ValueError:
                    pass
        arr = np.array(vals)
        if len(arr) > N*N: arr = arr[:N*N]
        elif len(arr) < N*N: arr = np.pad(arr, (0, N*N - len(arr)))
        return arr.reshape((N,N)).astype(np.float64) / SCALE
    except Exception as e:
        print(f"Err reading {filename}: {e}")
        return np.zeros((N,N))

def metrics(name, hw, ref):
    if hw is None or ref is None: return 0,0
    # Center data for phase (constant offset irrelevant)
    hw_c = hw - np.mean(hw)
    ref_c = ref - np.mean(ref)
    
    diff = hw_c - ref_c
    max_err = np.max(np.abs(diff))
    rmse = np.sqrt(np.mean(diff**2))
    return max_err, rmse

# ==============================================================================
# MOCK FFT STIMULUS GENERATION (Reused)
# ==============================================================================
def gen_mock_stimulus(psi_wrapped):
    # This complexity is needed because we mock the FFT cores.
    # We must generate the stimulus files specific to this input image.
    # Reuse logic from test_full_chain.py, simplified/imported?
    # Better to copy-paste minimal logic to be self-contained in this framework.
    
    from scipy.fft import fft, ifft
    from scipy.fftpack import dct
    
    # 1. DCT Stimulus
    fft_r_dct = []
    fft_i_dct = []
    
    # Calculate Wrapped Gradients (DCT Input)
    pad = np.pad(psi_wrapped, 1, mode='edge')
    dct_in = np.zeros((N,N))
    for r in range(N):
        for c in range(N):
            mid = pad[r+1, c+1]
            l = wrap_to_pi(pad[r+1, c] - mid)
            r_ = wrap_to_pi(pad[r+1, c+2] - mid)
            u = wrap_to_pi(pad[r, c+1] - mid)
            d = wrap_to_pi(pad[r+2, c+1] - mid)
            dct_in[r,c] = l + r_ + u + d

    # DCT Pass 1
    mapped_rows = []
    for r in range(N):
        row = dct_in[r, :] * SCALE
        ext = np.concatenate([row, row[::-1]])
        res = fft(ext)
        fft_r_dct.extend(np.real(res))
        fft_i_dct.extend(np.imag(res))
        k = np.arange(N)
        twiddle = np.exp(-1j * np.pi * k / (2*N))
        mapped_rows.append(np.real(res[:N] * twiddle))
        
    intermediate = np.array(mapped_rows)
    # DCT Pass 2
    for c in range(N):
        col = intermediate[:, c]
        ext = np.concatenate([col, col[::-1]])
        res = fft(ext)
        fft_r_dct.extend(np.real(res))
        fft_i_dct.extend(np.imag(res))
        
    save_fixed("fft_stimulus_real.mem", np.array(fft_r_dct))
    save_fixed("fft_stimulus_imag.mem", np.array(fft_i_dct))
    
    # 2. IDCT Stimulus (Requires Gamma)
    # Calculate Gamma perfectly to feed FreqOp -> Phi -> IDCT
    Gamma = dct(dct(dct_in.T, type=2, norm=None).T, type=2, norm=None)
    
    # FreqOp
    m = np.arange(N)
    n = np.arange(N)
    M, NN = np.meshgrid(m, n, indexing='ij')
    denom = 2 * (np.cos(np.pi * M / N) + np.cos(np.pi * NN / N) - 2)
    denom[0,0] = 1.0
    Phi_F = Gamma / denom
    Phi_F[0,0] = 0.0
    
    # IDCT Pass 1
    fft_r_idct = []
    fft_i_idct = []
    inter_idct = np.zeros((N,N))
    
    for c in range(N):
        vec = Phi_F[:, c] * SCALE
        k = np.arange(N)
        twiddle = np.exp(1j * np.pi * k / (2*N))
        V = vec * twiddle
        padded = np.concatenate([V, np.zeros(N)])
        res = ifft(padded) * (2*N)
        res = res / (2*N) # Normalize
        fft_r_idct.extend(np.real(res))
        fft_i_idct.extend(np.imag(res))
        inter_idct[:, c] = np.real(res[:N])
        
    # IDCT Pass 2
    for r in range(N):
        vec = inter_idct[r, :]
        k = np.arange(N)
        twiddle = np.exp(1j * np.pi * k / (2*N))
        V = vec * twiddle
        padded = np.concatenate([V, np.zeros(N)])
        res = ifft(padded) * (2*N) / (2*N)
        fft_r_idct.extend(np.real(res))
        fft_i_idct.extend(np.imag(res))
        
    save_fixed("ifft_stimulus_real.mem", np.array(fft_r_idct))
    save_fixed("ifft_stimulus_imag.mem", np.array(fft_i_idct))


# ==============================================================================
# TEST CASES
# ==============================================================================
class TestCase:
    def __init__(self, name, func):
        self.name = name
        self.func = func

def gen_plane(N):
    x = np.linspace(-1, 1, N)
    X, Y = np.meshgrid(x, x)
    return 3.0*X + 2.0*Y

def gen_bowl(N):
    x = np.linspace(-1, 1, N)
    X, Y = np.meshgrid(x, x)
    return 5.0*(X**2 + Y**2)

def gen_combined(N):
    return gen_plane(N) + gen_bowl(N)

def gen_random(N):
    from scipy.ndimage import gaussian_filter
    noise = np.random.randn(N,N)
    return gaussian_filter(noise, sigma=5) * 10.0

def gen_peaks(N):
    x = np.linspace(-3, 3, N)
    X, Y = np.meshgrid(x, x)
    phi = 8.0 * np.exp(-(X**2 + Y**2)) 
    phi -= 5.0 * np.exp(-((X-1)**2 + (Y-1)**2))
    return phi + X + Y

TESTS = [
    TestCase("Plane", gen_plane),
    TestCase("Bowl", gen_bowl),
    TestCase("Combined", gen_combined),
    TestCase("Random", gen_random),
    TestCase("Peaks", gen_peaks)
]

# ==============================================================================
# MAIN RUNNER
# ==============================================================================
def run_case(case):
    print(f"\n--- Running Test Case: {case.name} ---")
    
    # 1. Generate & Write Input
    phi_true = case.func(N)
    psi_wrapped = wrap_to_pi(phi_true)
    save_fixed("input_case.mem", psi_wrapped * SCALE)
    
    # 2. Generate Mocks
    gen_mock_stimulus(psi_wrapped)
    
    # 3. Reference
    gamma_ref, Gamma_ref, Phi_ref, phi_ref = run_golden_chain(psi_wrapped, N)
    
    # 4. Simulation
    if not os.path.exists(SIM_BIN):
        # Compile Once? Or check? Let's compile here.
        cmd = ["iverilog", "-g2012", "-o", SIM_BIN] + VERILOG_SOURCES
        subprocess.run(cmd, check=True)
        
    subprocess.run(["vvp", SIM_BIN], check=True, stdout=subprocess.DEVNULL)
    
    # 5. Load Results
    gamma_hw = load_fixed("hw_gamma.mem")
    Gamma_hw = load_fixed("hw_dct.mem")
    Phi_hw   = load_fixed("hw_freq.mem")
    phi_hw   = load_fixed("hw_phi.mem")
    
    # 6. Metrics
    m_gamma = metrics("Gamma", gamma_hw, gamma_ref)
    m_dct   = metrics("DCT", Gamma_hw, Gamma_ref)
    m_freq  = metrics("Freq", Phi_hw, Phi_ref)
    m_phi   = metrics("Phi", phi_hw, phi_ref)
    
    print(f"Metrics (MaxErr, RMSE):")
    print(f"  Gamma: {m_gamma}")
    print(f"  DCT:   {m_dct}")
    print(f"  Freq:  {m_freq}")
    print(f"  Phi:   {m_phi}")
    
    # 7. Plot (4x4)
    # Row 1: Input, Gamma Ref, Gamma HW, Gamma Err
    # Row 2: DCT Ref, DCT HW, DCT Err, Hist
    # Row 3: Freq Ref, Freq HW, Freq Err, Hist
    # Row 4: Phi Ref, Phi HW, Phi Err, 3D Output Surface
    
    fig = plt.figure(figsize=(20, 18))
    fig.suptitle(f"Test Case: {case.name}", fontsize=16)
    
    # Helper to create subplots
    def add_plot(idx, data, title, cmap='viridis', is_log=False, vmin=None, vmax=None):
        ax = fig.add_subplot(4, 4, idx)
        d = np.log(np.abs(data)+1) if is_log else data
        if vmin is None and is_log: vmin = 0
        im = ax.imshow(d, cmap=cmap, vmin=vmin, vmax=vmax, aspect='auto')
        ax.set_title(title)
        return im
        
    # Row 1
    add_plot(1, psi_wrapped, "Input Wrapped", cmap='twilight', vmin=-np.pi, vmax=np.pi)
    add_plot(2, gamma_ref, "Gamma Ref", cmap='seismic')
    add_plot(3, gamma_hw, "Gamma HW", cmap='seismic')
    err_gamma = gamma_hw - gamma_ref
    add_plot(4, err_gamma, "Gamma Error", cmap='bwr')
    
    # Row 2 (DCT Log)
    def logs(x): return np.log(np.abs(x)+1)
    vmax_dct = np.max(logs(Gamma_ref))
    add_plot(5, Gamma_ref, "DCT Ref (Log)", cmap='inferno', is_log=True, vmax=vmax_dct)
    add_plot(6, Gamma_hw, "DCT HW (Log)", cmap='inferno', is_log=True, vmax=vmax_dct)
    err_dct = np.abs(Gamma_hw - Gamma_ref)
    add_plot(7, err_dct, "DCT Err Mag (Log)", cmap='inferno', is_log=True)
    
    ax8 = fig.add_subplot(4, 4, 8)
    ax8.hist(err_dct.flatten(), bins=50, log=True)
    ax8.set_title("DCT Err Hist")
    
    # Row 3 (Freq Log)
    vmax_freq = np.max(logs(Phi_ref))
    add_plot(9, Phi_ref, "Freq Ref (Log)", cmap='inferno', is_log=True, vmax=vmax_freq)
    add_plot(10, Phi_hw, "Freq HW (Log)", cmap='inferno', is_log=True, vmax=vmax_freq)
    err_freq = np.abs(Phi_hw - Phi_ref)
    add_plot(11, err_freq, "Freq Err Mag (Log)", cmap='inferno', is_log=True)
    
    ax12 = fig.add_subplot(4, 4, 12)
    ax12.hist(err_freq.flatten(), bins=50, log=True)
    ax12.set_title("Freq Err Hist")
    
    # Row 4 (Output + 3D)
    phi_hw_c = phi_hw - np.mean(phi_hw)
    phi_ref_c = phi_ref - np.mean(phi_ref)
    
    add_plot(13, phi_ref_c, "Phi Ref (2D)")
    add_plot(14, phi_hw_c, "Phi HW (2D)")
    
    err_phi = phi_hw_c - phi_ref_c
    add_plot(15, err_phi, f"Phi Err (MAE={np.mean(np.abs(err_phi)):.2f})", cmap='bwr')
    
    # 16. 3D Output Surface
    ax16 = fig.add_subplot(4, 4, 16, projection='3d')
    x_grid = np.arange(N)
    y_grid = np.arange(N)
    X, Y = np.meshgrid(x_grid, y_grid)
    
    # Plot Surface
    surf = ax16.plot_surface(X, Y, phi_hw_c, cmap='viridis', edgecolor='none', antialiased=True)
    ax16.set_title("Phi HW (3D Surface)")
    ax16.set_zlabel('Phase')
    ax16.view_init(elev=35, azim=-60)
    
    plt.tight_layout()
    plt.savefig(f"{OUTPUT_DIR}/case_{case.name}_pipeline.png")
    plt.close()
    
    return [m_gamma, m_dct, m_freq, m_phi]

def parse_timing(filename):
    if not os.path.exists(filename): return 0, 0
    start = 0
    end = 0
    with open(filename, "r") as f:
        for line in f:
            if "Start:" in line: start = int(line.split(":")[1])
            if "Last_Phi:" in line: end = int(line.split(":")[1])
    
    cycles = (end - start) // 10 # 10ns period
    # Throughput: frames/sec @ 100MHz = 100e6 / cycles
    fps = 100e6 / cycles if cycles > 0 else 0
    return cycles, fps

def main():
    print("=== Whole System Verification ===")
    results = {}
    timing_data = {}
    
    for case in TESTS:
        res = run_case(case)
        results[case.name] = res
        cyc, fps = parse_timing("timing_full.log")
        timing_data[case.name] = (cyc, fps)
        
    print("\n\n=== FINAL SUMMARY ===")
    print(f"{'Test Case':<10} | {'Gamma(MAE)':<10} | {'DCT(MAE)':<10} | {'Freq(MAE)':<10} | {'Phi(MAE)':<10} | {'Cycles':<8} | {'FPS':<8}")
    print("-" * 90)
    for name, mets in results.items():
        cyc, fps = timing_data[name]
        print(f"{name:<10} | {mets[0][0]:<10.4f} | {mets[1][0]:<10.4f} | {mets[2][0]:<10.4f} | {mets[3][0]:<10.4f} | {cyc:<8} | {fps:<8.1f}")
    
    print("\n[NOTE] 'Better than Paper?': Check if MAE < 1.0 rad & FPS > Target.")

if __name__ == "__main__":
    main()
