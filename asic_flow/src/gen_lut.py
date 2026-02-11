
import math
import os

print("Starting LUT Gen...")
try:
    N = 128
    with open("lut_cos.mem", "w") as cos_file, open("lut_sin.mem", "w") as sin_file:
        for i in range(N):
            ang = 3.1415926535 * i / (2.0 * N)
            val_cos = int(math.cos(ang) * 32767.0)
            val_sin = int(math.sin(ang) * 32767.0)
            
            # Handle negatives (16-bit signed hex)
            if val_cos < 0: val_cos = (1 << 16) + val_cos
            if val_sin < 0: val_sin = (1 << 16) + val_sin
            
            # Mask to 16 bits
            val_cos &= 0xFFFF
            val_sin &= 0xFFFF
            
            cos_file.write(f"{val_cos:04x}\n")
            sin_file.write(f"{val_sin:04x}\n")
            
    print("Success: Generated lut_cos.mem and lut_sin.mem")
    print("CWD: " + os.getcwd())
except Exception as e:
    print(f"Error: {e}")
