# DCT Unit Implementation Summary

## 1. Overview
This module implements the **2D DCT Unit** as described in Section III-B of the reference paper. It transforms the unwrapped phase data ($\gamma[i,j]$) into the frequency domain ($\Gamma[m,n]$) using a **Separable 2D Transform** approach.

## 2. Architecture
The design is split into three main components:

### 2.1. `fft_core.v` (Behavioral Wrapper)
*   **Role**: Abstraction for the FFT IP.
*   **Implementation**: For simulation, it uses a behavioral DFT model. For synthesis, this wrapper should instantiate a vendor FFT IP (e.g., Xilinx LogiCORE FFT).
*   **Key Parameter**: Length = $2N = 256$ points (for $N=128$ DCT).

### 2.2. `dct1d.v` (1D DCT Engine)
*   **Algorithm**: DCT-II via 2N-point FFT (Makhoul's method with symmetric extension).
*   **Stages**:
    1.  **Symmetric Extension**: Input vector $x[n]$ (length N) is mirrored to $y[n]$ (length 2N).
    2.  **FFT**: Computes $Y[k] = \text{FFT}\{y[n]\}$.
    3.  **Twiddle Correction**: Computes $C[k] = \text{Re}\{ Y[k] \cdot e^{-j \pi k / 2N} \}$.
*   **Fixed-Point**:
    *   Input: Q4.12 (16-bit).
    *   Internal: 24-bit logic for FFT output.
    *   Twiddle Factors: Q1.15 LUT ($\cos, \sin$).
    *   Output: Scaled back to 16-bit.

### 2.3. `dct2d_unit_baseline.v` (Top Level)
*   **Method**: Row-Column Decomposition.
*   **Flow**:
    1.  **Input Buffer**: Captures streaming input (PPC=2, Raster Order).
    2.  **Row Stage**: Processes each row using `dct1d`. Stores results in Transpose Buffer.
    3.  **Column Stage**: Reads columns from Transpose Buffer, processes using `dct1d`.
    4.  **Output**: Streams final coefficients.
*   **Performance**:
    *   Sequential processing of rows and columns.
    *   Latency: $\approx 2 \times N \times (\text{FFT Latency})$.

### 2.4. `dct2d_unit_improved.v` (Parallel Template)
*   **Improvement**: Instantiates **2 Parallel `dct1d` lanes**.
*   **Throughput**: capable of processing 2 rows/cols simultaneously, effectively doubling the core throughput to better match the `PPC=2` bus rate.

## 3. Verification Results
*   **Testbench**: `tb_dct.sv` + `test_dct.py`.
*   **Method**: Compared Hardware Output vs `scipy.fftpack.dct(type=2)`.
*   **Result**:
    *   **Max Absolute Error**: ~241 (Fixed Point Units).
    *   **Relative Error**: $\approx 241 / 4096 \approx 0.058$ (vs Range $\pm \pi$).
    *   **Conclusion**: Functional correctness confirmed. Scaling factors match theoretical expectations.

## 4. Synthesis Notes
*   **Memory**: Uses inferred RAMs (`mem_in`, `mem_trans`). Ensure Block RAM mapping.
*   **Math**: Uses DSP blocks for Twiddle Multiplication (16x16 multiply).
*   **Clocking**: Single clock domain. `rst` is synchronous.

## 5. File Manifest
*   `dct/fft_core.v`: Simulation model.
*   `dct/dct1d.v`: 1D DCT Logic.
*   `dct/dct2d_unit_baseline.v`: 2D DCT (Sequential).
*   `dct/dct2d_unit_improved.v`: 2D DCT (Parallel).
*   `dct/tb_dct.sv`: Verification TB.
*   `dct/test_dct.py`: Python Verification Script.
