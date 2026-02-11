
import numpy as np
import matplotlib.pyplot as plt

# Parameters
N = 128
DATA_WIDTH = 16
FRAC_BITS = 12
PI_VAL = int(np.round(np.pi * (2**FRAC_BITS))) # 12868
TWO_PI_VAL = int(np.round(2 * np.pi * (2**FRAC_BITS))) # 25736

def to_fixed(x):
    return int(np.round(x * (2**FRAC_BITS)))

def wrap_fixed(diff):
    # Mimic Verilog Logic
    if diff > PI_VAL:
        return diff - TWO_PI_VAL
    elif diff < -PI_VAL:
        return diff + TWO_PI_VAL
    else:
        return diff

def generate_data():
    # 1. Generate Synthetic Phase (Cone or Gradient)
    x = np.linspace(-1, 1, N)
    y = np.linspace(-1, 1, N)
    xx, yy = np.meshgrid(x, y)
    
    # Continuous phase: 5 * (x^2 + y^2) 
    phi_cont = 10.0 * (xx**2 + yy**2) 
    
    # Wrap to [-pi, pi)
    phi_wrapped = (phi_cont + np.pi) % (2 * np.pi) - np.pi
    
    # Quantize to Fixed Point
    psi = np.array([[to_fixed(v) for v in row] for row in phi_wrapped], dtype=np.int32)
    # Clamp to 16-bit signed range just in case
    psi = np.clip(psi, -32768, 32767)
    
    # 2. Compute Golden Output
    # Initialize arrays
    dx = np.zeros((N, N), dtype=np.int32)
    dy = np.zeros((N, N), dtype=np.int32)
    gamma = np.zeros((N, N), dtype=np.int32)
    
    # Compute differences
    # dx[i,j] = wrap(psi[i+1, j] - psi[i, j])
    # dy[i,j] = wrap(psi[i, j+1] - psi[i, j])
    
    for i in range(N):
        for j in range(N):
            # dx (Vertical)
            if i < N-1:
                diff = psi[i+1, j] - psi[i, j]
                dx[i, j] = wrap_fixed(diff)
            else:
                dx[i, j] = 0 # Boundary
            
            # dy (Horizontal)
            if j < N-1:
                diff = psi[i, j+1] - psi[i, j]
                dy[i, j] = wrap_fixed(diff)
            else:
                dy[i, j] = 0 # Boundary

    # Compute Gamma
    # gamma[i,j] = dx[i,j] - dx[i-1,j] + dy[i,j] - dy[i,j-1]
    for i in range(N):
        for j in range(N):
            val_dx_curr = dx[i, j]
            val_dy_curr = dy[i, j]
            
            if i > 0:
                val_dx_prev = dx[i-1, j]
            else:
                val_dx_prev = 0
                
            if j > 0:
                val_dy_prev = dy[i, j-1]
            else:
                val_dy_prev = 0
            
            gamma[i, j] = val_dx_curr - val_dx_prev + val_dy_curr - val_dy_prev

    # 3. Write Files
    # input.mem: Hex format, 1 value per line, 16-bit 2's complement
    with open("input.mem", "w") as f:
        for i in range(N):
            for j in range(N):
                val = psi[i, j] & 0xFFFF
                f.write(f"{val:04x}\n")

    # golden.mem
    with open("golden.mem", "w") as f:
        for i in range(N):
            for j in range(N):
                val = gamma[i, j] & 0xFFFF
                f.write(f"{val:04x}\n")
                
    print(f"Generated input.mem and golden.mem for N={N}")
    
    # Optional: Visualisation
    # plt.imshow(phi_wrapped); plt.title("Psi Wrapped"); plt.show()
    # plt.imshow(gamma); plt.title("Gamma Fixed Point"); plt.show()

if __name__ == "__main__":
    generate_data()
