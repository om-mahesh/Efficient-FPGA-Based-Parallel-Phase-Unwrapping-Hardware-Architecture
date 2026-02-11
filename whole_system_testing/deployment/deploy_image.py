
import serial
import time
import numpy as np
import matplotlib.pyplot as plt
from mpl_toolkits.mplot3d import Axes3D

# CONFIG
PORT = "COM3" # User specific
BAUD = 115200
N = 128
PPC = 2
IMG_BYTES = N * N * 2

def generate_image():
    # Generate same "Plane" or "Bowl" as simulation
    x = np.linspace(-1, 1, N)
    X, Y = np.meshgrid(x, x)
    # Bowl
    phi_true = 5.0 * (X**2 + Y**2)
    # Wrap
    psi = ((phi_true + np.pi) % (2*np.pi)) - np.pi
    # Scale to 16-bit
    scale = 1 << 13
    psi_fixed = (psi * scale).astype(np.int16)
    return psi_fixed

def deploy():
    try:
        ser = serial.Serial(PORT, BAUD, timeout=10)
        print(f"Connected to {PORT}")
    except:
        print(f"Could not open {PORT}. check setup.")
        return

    # 1. Generate Image
    img = generate_image()
    print("Generated Input Image (Bowl). Sending...")
    
    # 2. Wait for Board Ready (Assuming main.c prints prompt)
    # Simple handshake: Wait for "Waiting" string or user press enter
    input("Press Enter when Board says 'Waiting for Input'...")
    
    # 3. Send binary data
    # Flatten row-major
    data = img.tobytes()
    ser.write(data)
    print(f"Sent {len(data)} bytes.")
    
    # 4. Wait for processing & Receive Result
    print("Waiting for Result...")
    # Using read() to fetch exact bytes. 
    # Warning: main.c provided earlier just PRINTS hex. 
    # To use this script, main.c should execute: `write(rx_buffer, bytes);`
    # or we parse the printed hex.
    # Parsing printed hex is safer for debug but slower.
    
    # Let's assume we copy-paste standard HEX output for now, or 
    # update main.c to support binary mode.
    # This script assumes a "Binary Mode" which requires a slightly different main.c loop.
    # For now, simpler: parse line based? No, 32KB is too much for printf.
    
    # Plan: Read exact N*N*2 bytes from serial.
    result_bytes = ser.read(IMG_BYTES)
    if len(result_bytes) != IMG_BYTES:
        print(f"Timeout/Error: Received {len(result_bytes)} bytes.")
        return
        
    print("Received Result. Reconstructing...")
    arr = np.frombuffer(result_bytes, dtype=np.int16)
    arr = arr.reshape((N,N))
    
    # 5. Plot
    phi_float = arr.astype(float) / (1<<13)
    
    plt.figure()
    plt.imshow(phi_float, cmap='viridis')
    plt.title("FPGA Result (Bowl)")
    plt.colorbar()
    plt.show()
    
    ser.close()

if __name__ == "__main__":
    deploy()
