import numpy as np
import matplotlib.pyplot as plt
from mpl_toolkits.mplot3d import Axes3D
import matplotlib.gridspec as gridspec
import os

# Configuration
N = 128
SCALE = 1 << 13
INPUT_FILE = "input_full.mem"
OUTPUT_FILE = "output_full.mem"
PLOT_FILE = "paper_figure.png"

def read_mem_file(filename):
    if not os.path.exists(filename):
        print(f"Warning: {filename} does not exist.")
        return np.zeros((N, N))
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
                    pass # Ignore 'xxxx' or bad lines
        
        arr = np.array(vals)
        if len(arr) > N*N:
            arr = arr[:N*N] # Truncate extra
        elif len(arr) < N*N:
             arr = np.pad(arr, (0, N*N - len(arr)))
             
        return arr.reshape((N, N)).astype(np.float64) / SCALE
    except Exception as e:
        print(f"Error reading {filename}: {e}")
        return np.zeros((N, N))

def plot_paper_style():
    # Load Data
    print("Loading data...")
    res_input = read_mem_file(INPUT_FILE)
    res_gamma = read_mem_file("intermediate_gamma.mem")
    res_dct   = read_mem_file("intermediate_dct.mem")
    res_freq  = read_mem_file("intermediate_freq.mem")
    res_output= read_mem_file(OUTPUT_FILE)
    
    # Calculate Error (approximate ref)
    # We don't have Ref here easily, so we skip Error or just show Output?
    # Actually, we can just show the Output, or re-calculate Ref if needed.
    # Let's show the 5 stages + maybe just a blank or the same 4 2D plots.
    # User said: "plot all the steps".
    # Steps: Input -> Lap -> DCT -> Freq -> Output.
    # Error is good too.
    # Let's try to reload the Ref logic? Too complex.
    # Let's just plot the 5 stages.
    
    # Grid Setup
    fig = plt.figure(figsize=(20, 12))
    gs = gridspec.GridSpec(2, 4, height_ratios=[1.5, 1]) 
    # Row 0: 2 Large 3D plots (Input, Output)
    # Row 1: 3 or 4 Small 2D plots (Lap, DCT, Freq, ?)
    
    x = np.arange(N)
    y = np.arange(N)
    X, Y = np.meshgrid(x, y)
    
    # 1. Input Wrapped (3D)
    ax1 = fig.add_subplot(gs[0, 0:2], projection='3d')
    surf1 = ax1.plot_surface(X, Y, res_input, cmap='twilight', edgecolor='none', vmin=-np.pi, vmax=np.pi)
    ax1.set_title('(a) Wrapped Phase Input (3D)', fontsize=14)
    ax1.set_zlabel('Phase (rad)')
    fig.colorbar(surf1, ax=ax1, shrink=0.5, aspect=10)
    ax1.view_init(elev=30, azim=-60)
    
    # 2. Unwrapped Output (3D)
    ax2 = fig.add_subplot(gs[0, 2:4], projection='3d')
    surf2 = ax2.plot_surface(X, Y, res_output, cmap='viridis', edgecolor='none')
    ax2.set_title('(b) Unwrapped Phase Output (3D)', fontsize=14)
    ax2.set_zlabel('Phase (rad)')
    fig.colorbar(surf2, ax=ax2, shrink=0.5, aspect=10)
    ax2.view_init(elev=30, azim=-60)
    
    # 3. Laplacian (2D)
    ax3 = fig.add_subplot(gs[1, 0])
    im3 = ax3.imshow(res_gamma, cmap='seismic', vmin=-np.pi, vmax=np.pi)
    ax3.set_title('(c) Laplacian (Residues)', fontsize=12)
    fig.colorbar(im3, ax=ax3, orientation='horizontal')
    
    # 4. DCT (2D Log)
    ax4 = fig.add_subplot(gs[1, 1])
    im4 = ax4.imshow(np.log(np.abs(res_dct) + 1), cmap='inferno')
    ax4.set_title('(d) DCT Spectrum (Log)', fontsize=12)
    fig.colorbar(im4, ax=ax4, orientation='horizontal')
    
    # 5. Freq Op (2D Log)
    ax5 = fig.add_subplot(gs[1, 2])
    im5 = ax5.imshow(np.log(np.abs(res_freq) + 1), cmap='inferno')
    ax5.set_title('(e) Solved Potential (Log)', fontsize=12)
    fig.colorbar(im5, ax=ax5, orientation='horizontal')
    
    # 6. Final Output (2D View)
    ax6 = fig.add_subplot(gs[1, 3])
    im6 = ax6.imshow(res_output, cmap='viridis')
    ax6.set_title('(f) Unwrapped (2D View)', fontsize=12)
    fig.colorbar(im6, ax=ax6, orientation='horizontal')

    plt.tight_layout()
    plt.savefig(PLOT_FILE, dpi=100)
    print(f"Saved paper figure to {PLOT_FILE}")

if __name__ == "__main__":
    plot_paper_style()
