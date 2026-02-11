
import math

N = 128
cos_file = open("lut_cos.mem", "w")
sin_file = open("lut_sin.mem", "w")

print(f"Generating LUTs for N={N}...")

for i in range(N):
    ang = 3.1415926535 * i / (2.0 * N)
    val_cos = int(math.cos(ang) * 32767.0)
    val_sin = int(math.sin(ang) * 32767.0)
    
    # Handle negatives (16-bit signed hex)
    if val_cos < 0:
        val_cos = (1 << 16) + val_cos
    if val_sin < 0:
        val_sin = (1 << 16) + val_sin
        
    cos_file.write(f"{val_cos:04x}\n")
    sin_file.write(f"{val_sin:04x}\n")

cos_file.close()
sin_file.close()
print("Done: lut_cos.mem, lut_sin.mem")
