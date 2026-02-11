# DCT Unit Implementation Plan

## 1. Paper Overview & Requirements
Based on Section III-B of the reference paper (Chen et al. 2017):
*   **Goal**: Compute 2D DCT of the Laplacian output ($\gamma[i,j]$).
*   **Method**: Separable 2D Transform.
    1.  **Row DCT**: 1D DCT on each row -> Transpose Buffer.
    2.  **Column DCT**: 1D DCT on each column.
*   **1D Algorithm**: DCT-II via **2N-point FFT**.
    *   **Extension**: Start with $N$ samples $x[n]$. Extend to $2N$ by even symmetry: $y[n] = x[n], 0 \le n < N$ and $y[2N-1-n] = x[n]$.
    *   **FFT**: Compute $2N$-point DFT of $y[n]$ (real input).
    *   **Post-Process**: Multiply by twiddle factors $W_{2N}^{k/2} = e^{-j \pi k / (2N)}$ and take Real part.
    *   Formula: $X_{DCT}[k] = \text{Re}\left\{ Y_{FFT}[k] \cdot e^{-j \frac{\pi k}{2N}} \right\}$.

## 2. Fixed-Point Specification
*   **Input**: `DATA_WIDTH = 16` (Q4.12 or similar from Laplacian).
*   **Internal**: FFT processing expands bit width. The prompt suggests `INT_WIDTH = 24`.
*   **Output**: Truncate back to 16 bits (or check dynamic range).

## 3. Architecture

### 3.1. `fft_core` (Behavioral Model for Sim)
*   Since we target FPGA implementation, the actual design would instantiate a Xilinx FFT IP.
*   For **simulation verification**, we will write a `fft_behavioral.v` that implements the DFT formula directly (or a slow $O(N^2)$ loop) to guarantee correctness without complex structural FFT code.
*   interface: `in_valid, in_real, in_imag` -> `out_valid, out_real, out_imag`.

### 3.2. `dct1d` (The Core Engine)
*   **Input**: Stream of $N$ samples.
*   **Stage 1 - Extension**: Buffer $N$ samples, then stream out $2N$ samples (ping-pong or double rate? Or just stream $N$ zeros effectively but locally we feed the FFT).
    *   Actually, for streaming, if input is $N$ clocks, and FFT is $2N$ clocks, we need to double the clock or stall.
    *   **Wait**: The paper uses **Parallelism**. The Improved Unit uses **PPC=2**.
    *   If we have 2 pixels/clk, we have $N/2$ cycles for input.
    *   FFT of $2N$ points needs $2N$ cycles if sequential. This is a bottleneck.
    *   **However**, the paper likely uses optimizing the 2N FFT or sufficient parallel processing.
    *   **Assumption**: We process lines sequentially. The `dct1d` module will handle the rate adaptation.
    *   Actually, I will design `dct1d` to accept inputs and product outputs. The internal FFT latency will be handled.

### 3.3. `dct2d` (Top Level)
*   **Row Stage**:
    *   Instantiate `dct1d`.
    *   Write results to **Transpose Buffer** (RAM $N \times N$).
*   **Column Stage**:
    *   Read from Transpose Buffer (Column-wise).
    *   Feed to `dct1d` (Same instance reused? Or separate instance? "shared 1D DCT core" suggested).
*   **Control**: State machine to manage Row Write -> Col Read.

## 4. Verification
*   **Python Golden**: `scipy.fftpack.dct(type=2, norm=None)`.
*   **Testbench**: Feed Laplacian output, check DCT against Python.

## 5. Directory Structure
*   `laplace/dct/`
    *   `fft_core.v`
    *   `dct1d.v`
    *   `dct2d.v`
    *   `tb_dct.sv`
    *   `test_dct.py`
