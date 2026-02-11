
import numpy as np
import matplotlib.pyplot as plt
from mpl_toolkits.mplot3d import Axes3D
import os

# CONFIG
N = 128
SCALE = 1 << 13
INPUT_FILE = "input_case.mem"
OUTPUT_FILE = "hw_phi.mem"
PLOT_FILE = "final_3d_render.png"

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
                    pass
        arr = np.array(vals)
        if len(arr) > N*N:
            arr = arr[:N*N]
        elif len(arr) < N*N:
             arr = np.pad(arr, (0, N*N - len(arr)))
        return arr.reshape((N, N)).astype(np.float64) / SCALE
    except Exception as e:
        print(f"Error reading {filename}: {e}")
        return np.zeros((N, N))

def plot_final_render():
    print("Loading data for 3D Render...")
    psi_wrapped = read_mem_file(INPUT_FILE)
    phi_unwrapped = read_mem_file(OUTPUT_FILE)
    
    # Grid
    x = np.arange(N)
    y = np.arange(N)
    X, Y = np.meshgrid(x, y)
    
    # Figure Setup
    fig = plt.figure(figsize=(20, 10))
    
    # 1. Wrapped Phase (Input)
    ax1 = fig.add_subplot(1, 2, 1, projection='3d')
    surf1 = ax1.plot_surface(X, Y, psi_wrapped, cmap='twilight', edgecolor='none', vmin=-np.pi, vmax=np.pi, antialiased=True)
    ax1.set_title("Input: Wrapped Phase (Discontinuous)", fontsize=16)
    ax1.set_zlabel('Phase (rad)')
    ax1.view_init(elev=35, azim=-60)
    fig.colorbar(surf1, ax=ax1, shrink=0.5, aspect=10, label="Phase [-π, π]")

    # 2. Unwrapped Phase (Output)
    ax2 = fig.add_subplot(1, 2, 2, projection='3d')
    # Remove DC offset for cleaner visualization relative to 0
    phi_clean = phi_unwrapped - np.mean(phi_unwrapped)
    
    surf2 = ax2.plot_surface(X, Y, phi_clean, cmap='viridis', edgecolor='none', antialiased=True)
    ax2.set_title("Output: Unwrapped Surface (Continuous)", fontsize=16)
    ax2.set_zlabel('Phase (rad)')
    ax2.view_init(elev=35, azim=-60)
    fig.colorbar(surf2, ax=ax2, shrink=0.5, aspect=10, label="Continuous Phase")
    
    plt.suptitle(f"FPGA Phase Unwrapping: 3D Reconstruction (128x128)", fontsize=20)
    plt.tight_layout()
    plt.savefig(PLOT_FILE, dpi=150)
    print(f"Saved 3D render to {PLOT_FILE}")

if __name__ == "__main__":
    plot_final_render()
