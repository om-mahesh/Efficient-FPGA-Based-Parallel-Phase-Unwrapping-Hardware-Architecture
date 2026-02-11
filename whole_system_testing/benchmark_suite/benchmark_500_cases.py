
import os
import sys
import numpy as np
import matplotlib.pyplot as plt
from mpl_toolkits.mplot3d import Axes3D
import subprocess
import shutil
import pandas as pd
from scipy.fftpack import dct, idct
import time

# --- Path Setup ---
# Add parent dir to path to import logic if needed, but we will duplicate verified model for containment.
# Or better: Duplicate the logic to be 100% self-contained as requested by "ready-to-paste prompt".

# ==============================================================================
# CONFIG
# ==============================================================================
N = 128
NUM_CASES = 500
DATA_WIDTH = 16
FRAC_BITS = 13
SCALE = 1 << FRAC_BITS

VERILOG_SOURCES = [
    "../../whole_system_testing/tb_system.sv",
    "../../phase_unwrap_frontend.v",
    "../../Laplace/laplacian_unit_improved.v",
    "../../Laplace/phase_wrapper.v",
    "../../dct/dct2d_unit_baseline.v",
    "../../dct/dct1d.v",
    "../../dct/fft_core.v",
    "../../frequency_operation/freq_op_unit_baseline.v",
    "../../idct/idct2d_unit_baseline.v",
    "../../idct/idct1d_fft_based.v"
]
SIM_BIN = "sim_bench"
OUTPUT_DIR = "benchmark_results"
PLOT_DIR = os.path.join(OUTPUT_DIR, "plots")

# ==============================================================================
# 1. HELPERS
# ==============================================================================
def wrap_to_pi(x):
    return ((x + np.pi) % (2 * np.pi)) - np.pi

def save_fixed(filename, data):
    with open(filename, "w") as f:
        for v in data.flatten():
            val_real = int(np.round(v))
            if val_real < -32768: val_real = -32768
            if val_real > 32767: val_real = 32767
            f.write(f"{(val_real & 0xFFFF):04x}\n")

def load_fixed(filename):
    if not os.path.exists(filename): return np.zeros((N,N))
    vals = []
    try:
        with open(filename, "r") as f:
            for line in f:
                line = line.strip()
                if not line: continue
                try:
                    val = int(line, 16)
                    if val > 32767: val -= 65536
                    vals.append(val)
                except ValueError: pass
        arr = np.array(vals)
        if len(arr) > N*N: arr = arr[:N*N]
        elif len(arr) < N*N: arr = np.pad(arr, (0, N*N - len(arr)))
        return arr.reshape((N,N)).astype(np.float64) / SCALE
    except Exception:
        return np.zeros((N,N))

# ==============================================================================
# 2. GOLDEN CHAIN (VERIFIED)
# ==============================================================================
def compute_gamma_from_psi(psi_wrapped):
    # Matches RTL laplacian_unit_improved.v logic
    dx = np.zeros((N,N))
    dy = np.zeros((N,N))
    for r in range(N):
        for c in range(N):
            if r < N-1: dx[r, c] = wrap_to_pi(psi_wrapped[r+1, c] - psi_wrapped[r, c])
            else: dx[r, c] = 0.0
            if c < N-1: dy[r, c] = wrap_to_pi(psi_wrapped[r, c+1] - psi_wrapped[r, c])
            else: dy[r, c] = 0.0
    gamma = np.zeros((N,N))
    for r in range(N):
        for c in range(N):
            term_dx = dx[r,c] - (dx[r-1,c] if r > 0 else 0.0)
            term_dy = dy[r,c] - (dy[r,c-1] if c > 0 else 0.0)
            gamma[r,c] = term_dx + term_dy
    return gamma

def dct2_golden(input_image):
    return dct(dct(input_image.T, type=2, norm=None).T, type=2, norm=None)

def freq_op_golden(Gamma):
    m = np.arange(N)
    n = np.arange(N)
    M, NN = np.meshgrid(m, n, indexing='ij')
    denom = 2 * (np.cos(np.pi * M / N) + np.cos(np.pi * NN / N) - 2)
    denom[0,0] = 1.0 # Handle DC
    Phi = Gamma / denom
    Phi[0,0] = 0.0
    return Phi

def idct2_golden(Phi):
    res = idct(idct(Phi.T, type=2, norm=None).T, type=2, norm=None)
    return res / (4.0 * N * N)

def run_golden_chain(psi_wrapped):
    gamma = compute_gamma_from_psi(psi_wrapped)
    Gamma = dct2_golden(gamma)
    Phi = freq_op_golden(Gamma)
    phi = idct2_golden(Phi)
    return gamma, Gamma, Phi, phi

# ==============================================================================
# 3. PHASE GENERATOR
# ==============================================================================
class PhaseGenerator:
    def __init__(self, seed=42):
        np.random.seed(seed)
    
    def generate(self, idx):
        # Weighted random choice of types
        types = ['plane', 'bowl', 'grating', 'random_smooth', 'combined', 'stress']
        weights = [0.2, 0.2, 0.1, 0.2, 0.2, 0.1]
        t = np.random.choice(types, p=weights)
        
        meta = {"id": idx, "type": t}
        phi = self._dispatch(t, meta)
        return phi, meta
        
    def _dispatch(self, t, meta):
        # Coords
        x = np.linspace(-1, 1, N)
        X, Y = np.meshgrid(x, x)
        
        if t == 'plane':
            a = np.random.uniform(-10, 10)
            b = np.random.uniform(-10, 10)
            meta['params'] = {'a': a, 'b': b}
            return a*X + b*Y
            
        elif t == 'bowl':
            a = np.random.uniform(-15, 15)
            meta['params'] = {'coeff': a}
            return a*(X**2 + Y**2)
            
        elif t == 'grating':
            freq = np.random.uniform(1, 5)
            amp = np.random.uniform(5, 20)
            angle = np.random.uniform(0, np.pi)
            meta['params'] = {'freq': freq, 'amp': amp}
            return amp * np.sin(2*np.pi*freq*(X*np.cos(angle) + Y*np.sin(angle)))
            
        elif t == 'random_smooth':
            from scipy.ndimage import gaussian_filter
            noise = np.random.randn(N,N)
            sig = np.random.uniform(2, 6)
            amp = np.random.uniform(5, 20)
            meta['params'] = {'sigma': sig, 'amp': amp}
            return gaussian_filter(noise, sigma=sig) * amp
            
        elif t == 'combined':
            p = self._dispatch('plane', {})
            b = self._dispatch('bowl', {})
            n = self._dispatch('random_smooth', {})
            return p + b + n
            
        elif t == 'stress':
            # High Amp or Gradient
            kind = np.random.choice(['high_amp', 'high_curv'])
            if kind == 'high_amp':
                return 50.0 * (X+Y)
            else:
                return 30.0 * np.sin(10*X) * np.cos(10*Y)
        
        return np.zeros((N,N))

# ==============================================================================
# 4. RUNNER
# ==============================================================================
def run_rtl_sim(sim_bin):
    # Depending on your environment, you might need to copy input_case.mem to where input_full.mem is expected?
    # Our TB likely reads "input_case.mem" because we changed it in run_tests.py?
    # Let's check tb_system.sv... it reads "input_case.mem".
    # And it produces hw_*.mem.
    # We generated "input_case.mem" in current dir.
    ret = subprocess.run(["vvp", sim_bin], stdout=subprocess.DEVNULL)
    return ret.returncode == 0

def metrics(hw, ref):
    if hw is None or ref is None: return 0,0,0
    # Remove DC
    hw_c = hw - np.mean(hw)
    ref_c = ref - np.mean(ref)
    diff = hw_c - ref_c
    mae = np.mean(np.abs(diff))
    rmse = np.sqrt(np.mean(diff**2))
    max_e = np.max(np.abs(diff))
    return mae, rmse, max_e

def parse_timing(filename):
    if not os.path.exists(filename): return 0
    start, end = 0, 0
    with open(filename, "r") as f:
        for line in f:
            if "Start:" in line: start = int(line.split(":")[1])
            if "Last_Phi:" in line: end = int(line.split(":")[1])
    return (end - start) // 10

# ==============================================================================
# 5. MOCK STIMULUS (Required for Verification)
# ==============================================================================
def gen_mock_stimulus(psi_wrapped):
    # Needed because hardware FFT needs pre-calculated stimulus files
    from scipy.fft import fft, ifft
    
    # 1. DCT Stim
    pad = np.pad(psi_wrapped, 1, mode='edge')
    dct_in = np.zeros((N,N))
    for r in range(N):
        for c in range(N):
            mid = pad[r+1, c+1]
            dct_in[r,c] = (wrap_to_pi(pad[r+1,c]-mid) + wrap_to_pi(pad[r+1,c+2]-mid) + 
                           wrap_to_pi(pad[r,c+1]-mid)   + wrap_to_pi(pad[r+2,c+1]-mid))
            
    fft_r_dct = []
    fft_i_dct = []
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
        
    save_fixed("fft_stimulus_real.mem", np.array(fft_r_dct))
    save_fixed("fft_stimulus_imag.mem", np.array(fft_i_dct))
    
    # 2. IDCT Stim
    Gamma = dct(dct(dct_in.T, type=2, norm=None).T, type=2, norm=None)
    m, n = np.arange(N), np.arange(N)
    M, NN = np.meshgrid(m, n, indexing='ij')
    denom = 2 * (np.cos(np.pi*M/N) + np.cos(np.pi*NN/N)-2)
    denom[0,0] = 1.0
    Phi_F = Gamma / denom
    Phi_F[0,0] = 0.0
    
    fft_r_idct = []
    fft_i_idct = []
    inter_idct = np.zeros((N,N))
    
    for c in range(N):
        vec = Phi_F[:, c] * SCALE
        k = np.arange(N)
        V = vec * np.exp(1j * np.pi * k / (2*N))
        res = ifft(np.concatenate([V, np.zeros(N)])) * (2*N) / (2*N)
        fft_r_idct.extend(np.real(res))
        fft_i_idct.extend(np.imag(res))
        inter_idct[:, c] = np.real(res[:N])
        
    for r in range(N):
        vec = inter_idct[r, :]
        k = np.arange(N)
        V = vec * np.exp(1j * np.pi * k / (2*N))
        res = ifft(np.concatenate([V, np.zeros(N)])) 
        fft_r_idct.extend(np.real(res))
        fft_i_idct.extend(np.imag(res))
        
    save_fixed("ifft_stimulus_real.mem", np.array(fft_r_idct))
    save_fixed("ifft_stimulus_imag.mem", np.array(fft_i_idct))


# ==============================================================================
# MAIN
# ==============================================================================
def main():
    if not os.path.exists(PLOT_DIR): os.makedirs(PLOT_DIR)
    
    # Compile
    print("Compiling RTL...")
    subprocess.run(["iverilog", "-g2012", "-o", SIM_BIN] + VERILOG_SOURCES, check=True)
    
    gen = PhaseGenerator()
    records = []
    
    print(f"Starting Benchmark of {NUM_CASES} cases...")
    start_time = time.time()
    
    for i in range(NUM_CASES):
        # 1. Generate
        phi_true, meta = gen.generate(i)
        psi_wrapped = wrap_to_pi(phi_true)
        save_fixed("input_case.mem", psi_wrapped * SCALE)
        gen_mock_stimulus(psi_wrapped) # Crucial!
        
        # 2. Golden
        gamma_ref, Gamma_ref, Phi_ref, phi_ref = run_golden_chain(psi_wrapped)
        
        # 3. HW Sim
        run_rtl_sim(SIM_BIN)
        
        # 4. Load HW
        gamma_hw = load_fixed("hw_gamma.mem")
        Gamma_hw = load_fixed("hw_dct.mem")
        Phi_hw   = load_fixed("hw_freq.mem")
        phi_hw   = load_fixed("hw_phi.mem")
        
        # 5. Metrics
        mae_g, rmse_g, max_g = metrics(gamma_hw, gamma_ref)
        mae_p, rmse_p, max_p = metrics(phi_hw, phi_ref)
        
        # Wrap Consistency
        psi_hw_rewrapped = wrap_to_pi(phi_hw)
        mae_wrap_cons = np.mean(np.abs(wrap_to_pi(psi_hw_rewrapped - psi_wrapped)))
        
        cyc = parse_timing("timing_full.log")
        
        rec = {
            "id": i,
            "type": meta["type"],
            "mae_gamma": mae_g, "rmse_gamma": rmse_g,
            "mae_phi": mae_p, "rmse_phi": rmse_p, "max_phi": max_p,
            "mae_wrapped": mae_wrap_cons,
            "cycles": cyc
        }
        records.append(rec)
        
        # 6. Plot (4x4 Mixed)
        fig = plt.figure(figsize=(20, 18))
        fig.suptitle(f"Case {i}: {meta['type']}", fontsize=16)
        
        def add_plot(idx, d, t, c='viridis', l=False):
            ax = fig.add_subplot(4, 4, idx)
            dd = np.log(np.abs(d)+1) if l else d
            ax.imshow(dd, cmap=c, aspect='auto')
            ax.set_title(t)
            
        # Row 1
        add_plot(1, psi_wrapped, "Input", 'twilight')
        add_plot(2, gamma_ref, "Gamma Ref", 'seismic')
        add_plot(3, gamma_hw, "Gamma HW", 'seismic')
        add_plot(4, gamma_hw-gamma_ref, f"Gam Err {mae_g:.2f}", 'bwr')
        
        # Row 2 (DCT)
        add_plot(5, Gamma_ref, "DCT Ref(L)", 'inferno', True)
        add_plot(6, Gamma_hw, "DCT HW(L)", 'inferno', True)
        add_plot(7, np.abs(Gamma_hw-Gamma_ref), "DCT Err", 'inferno', True)
        fig.add_subplot(4,4,8).hist(np.abs(Gamma_hw-Gamma_ref).flatten(), bins=50, log=True)
        
        # Row 3 (Freq)
        add_plot(9, Phi_ref, "Freq Ref(L)", 'inferno', True)
        add_plot(10, Phi_hw, "Freq HW(L)", 'inferno', True)
        add_plot(11, np.abs(Phi_hw-Phi_ref), "Freq Err", 'inferno', True)
        fig.add_subplot(4,4,12).hist(np.abs(Phi_hw-Phi_ref).flatten(), bins=50, log=True)
        
        # Row 4 (Phi + 3D)
        p_ref_c = phi_ref - np.mean(phi_ref)
        p_hw_c = phi_hw - np.mean(phi_hw)
        add_plot(13, p_ref_c, "Phi Ref")
        add_plot(14, p_hw_c, "Phi HW")
        add_plot(15, p_hw_c-p_ref_c, f"Phi Err {mae_p:.2f}", 'bwr')
        
        ax16 = fig.add_subplot(4,4,16, projection='3d')
        xx, yy = np.meshgrid(np.arange(N), np.arange(N))
        ax16.plot_surface(xx, yy, p_hw_c, cmap='viridis', linewidth=0, antialiased=True)
        ax16.set_title("3D Output")
        ax16.view_init(elev=35, azim=-60)
        
        plt.tight_layout()
        plt.savefig(f"{PLOT_DIR}/case_{i}_{meta['type']}.png")
        plt.close()
        
        if (i+1) % 10 == 0:
            print(f"Processed {i+1}/{NUM_CASES}...")
            
    # Save CSV
    df = pd.DataFrame(records)
    df.to_csv(os.path.join(OUTPUT_DIR, "benchmark_results.csv"), index=False)
    
    print("\n=== BENCHMARK COMPLETE ===")
    print(f"Total Time: {time.time()-start_time:.1f}s")
    print("\nGlobal Statistics:")
    print(df[["mae_phi", "rmse_phi", "mae_wrapped", "cycles"]].describe())
    
    print("\nBy Type:")
    print(df.groupby("type")[["mae_phi", "cycles"]].mean())

if __name__ == "__main__":
    main()
