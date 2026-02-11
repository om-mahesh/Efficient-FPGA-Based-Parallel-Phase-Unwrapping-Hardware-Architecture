
import numpy as np
import os

def generate_lut(N=128, INVLAMBDA_WIDTH=32, FRAC_BITS=20, filename="invlambda.mem"):
    print(f"Generating Inverse Lambda LUT for N={N}...")
    print(f"Format: Signed {INVLAMBDA_WIDTH}-bit, {FRAC_BITS} fractional bits (Q{INVLAMBDA_WIDTH-FRAC_BITS}.{FRAC_BITS})")
    
    # Grid
    x = np.arange(N)
    y = np.arange(N)
    xv, yv = np.meshgrid(x, y, indexing='ij') # m, n
    
    # Compute Lambda
    # Lambda(m,n) = 2*cos(pi*m/N) + 2*cos(pi*n/N) - 4
    lam = 2 * np.cos(np.pi * xv / N) + 2 * np.cos(np.pi * yv / N) - 4
    
    # Compute Inverse
    # Handle singularity at (0,0)
    inv_lam = np.zeros_like(lam)
    
    # Mask non-zero elements
    mask = (lam != 0)
    inv_lam[mask] = 1.0 / lam[mask]
    
    # (0,0) is already 0.0
    
    # Stats
    max_val = np.max(np.abs(inv_lam))
    print(f"Max Absolute Inverse Value: {max_val:.4f}")
    if max_val >= (2**(INVLAMBDA_WIDTH - FRAC_BITS - 1)):
        print("WARNING: Values exceed fixed-point range!")
    
    # Quantize
    scale = (1 << FRAC_BITS)
    inv_lam_fixed = np.round(inv_lam * scale).astype(int)
    
    # Clip to verify range
    min_int = -(1 << (INVLAMBDA_WIDTH - 1))
    max_int = (1 << (INVLAMBDA_WIDTH - 1)) - 1
    inv_lam_fixed = np.clip(inv_lam_fixed, min_int, max_int)
    
    # Flatten to 1D (Raster Order: Row 0, Row 1...)
    flat_data = inv_lam_fixed.flatten()
    
    # Write .mem file
    # Verilog $readmemh expects hex strings
    with open(filename, "w") as f:
        for val in flat_data:
            # Handle 2's complement for hex formatting
            val_hex = val & ((1 << INVLAMBDA_WIDTH) - 1)
            f.write(f"{val_hex:0{INVLAMBDA_WIDTH//4}x}\n")
            
    print(f"Written {len(flat_data)} entries to {filename}")

if __name__ == "__main__":
    generate_lut()
