
# FPGA Deployment Plan: Zybo Z7-10 (Zynq-7000)

## 1. System Architecture
For image processing on Zynq, the standard architecture assumes the **Processing System (PS)** acts as the master, handling data loading and interaction, while the **Programmable Logic (PL)** acts as a hardware accelerator.

### Data Flow
1.  **PC -> Zynq**: User sends wrapped phase image (binary) via **UART (Serial)** or Ethernet to Zynq DDR Memory.
2.  **Zynq DDR -> FPGA**: The ARM processor configures the **AXI DMA** (Direct Memory Access) controller to fetch the image from DDR and stream it to the FPGA logic via **AXI4-Stream**.
3.  **FPGA Processing**: The `phase_unwrap_frontend` (wrapped in AXI-Stream) processes pixels in real-time.
4.  **FPGA -> Zynq DDR**: The output stream is sent back to the AXI DMA, which writes results to a different region in Zynq DDR.
5.  **Zynq -> PC**: The ARM processor reads the result from memory and sends it back to PC via UART for visualization.

### Block Diagram
```mermaid
graph LR
    PC[PC (Python)] <-->|UART/Ethernet| PS[Zynq ARM Cortex-A9]
    PS <-->|AXI HP Port| DDR[DDR3 Memory]
    PS -- Config --> DMA[AXI DMA IP]
    DMA -- Stream (MM2S) --> FIFO_IN[AXI4-Stream FIFO]
    FIFO_IN --> CORE[Phase Unwrapper Core]
    CORE --> FIFO_OUT[AXI4-Stream FIFO]
    FIFO_OUT -- Stream (S2MM) --> DMA
```

## 2. Hardware Implementation Steps (Vivado)

### Step 1: AXI4-Stream Wrapper (`axis_phase_unwrap.v`)
To connect your custom RTL to Xilinx IPs (DMA), we need standard signal names:
*   **Input**: `s_axis_tdata`, `s_axis_tvalid`, `s_axis_tready`, `s_axis_tlast`.
*   **Output**: `m_axis_tdata`, `m_axis_tvalid`, `m_axis_tready`, `m_axis_tlast`.

**Logic**:
*   Map `s_axis_tvalid` to `in_valid`.
*   Map `s_axis_tdata` to `in_pixels`.
*   **Backpressure**: `s_axis_tready` should be driven by downstream `m_axis_tready`. The internal pipeline must stall if `ready` goes low. (Given our shift-register design, gating `clk` or `in_valid` works).
*   **TLAST Generation**: Use a counter to assert `m_axis_tlast` at pixel $N \times N$, allowing the DMA to know the frame is done.

### Step 2: Block Design
Create a generic `system.bd` in Vivado:
1.  **ZYNQ7 Processing System**: Configure for Zybo Z7-10 (enable UART, DDR, generic clock 100MHz).
2.  **AXI DMA**: Enable Read/Write Channels. Disable Scatter-Gather (Simple Mode is easier).
3.  **AXI SmartConnect**: Connect DMA Master ports to Zynq HP (High Performance) Slave ports.
4.  **AXI Interconnect**: Connect Zynq GP (General Purpose) Master ports to DMA Config Slave port.
5.  **axis_phase_unwrap**: Your custom RTL module added as a module reference or packaged IP.
6.  **AXI Stream Data FIFO**: Optional, but recommended to buffer bursts.

## 3. Software Implementation Steps (Vitis / Xilinx SDK)

### Step 1: Bare Metal C App (`main.c`)
*   Initialize `XAxiDma`.
*   Allocate input array (`psi`) and output array (`phi`) in memory.
*   Populate `psi` (e.g., generate a plane pattern in C loop).
*   Flush Data Cache (Ensure data is in DRAM, not just CPU L2).
*   `XAxiDma_SimpleTransfer(MM2S)`: Start sending input.
*   `XAxiDma_SimpleTransfer(S2MM)`: Start receiving output.
*   Wait for completion (Poll or Interrupt).
*   Invalidate Cache (Ensure CPU reads fresh DRAM data).
*   Compare `phi` vs expected or Print via `xil_printf`.

### Step 2: PC-Side Script (`deploy.py`)
*   Use `pyserial` to communicate with the Zybo COM port.
*   Send `input_case.mem` binary data.
*   Zynq accepts data, runs processing, sends result back.
*   Python reconstructs image and plots.

## 4. Resource Estimation (Zybo Z7-10)
*   **Logic**: The Z-7010 has ~17k LUTs.
*   **Our Core**: Estimated ~3-5k LUTs (PPC=2). Fit: **Comfortable**.
*   **BRAM**: Z-7010 has 60 Block RAMs. We use ~4-8 for line buffers/FFT. Fit: **Comfortable**.
*   **DSP**: Z-7010 has 80 DSP slices. We use multipliers for DCT/FreqOp. Check usage.

## 5. Next Actions
1.  **Create Wrapper**: `axis_wrapper.v`.
2.  **Verify Wrapper**: Simple TB to ensure `tready`/`tvalid` handshake works.
3.  **Provide Vivado Tcl**: A script to recreate the block design (Guide only, as I cannot run GUI).
