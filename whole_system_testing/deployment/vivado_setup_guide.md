
# Vivado Setup Guide (Zybo Z7-10)

This guide walks you through creating the FPGA system in Vivado.

## 1. Create Project
1.  Open **Vivado**.
2.  **Create New Project** -> "phase_unwrap_system".
3.  **Part selection**: Select **Zybo Z7-10** (Parts: `xc7z010...` or Boards tab).

## 2. Add Source Files
1.  Click **Add Sources** -> **Add or create design sources**.
2.  Add ALL your verilog files:
    *   `axis_phase_unwrap.v` (The Wrapper)
    *   `phase_unwrap_frontend.v`
    *   `laplacian_unit_improved.v`
    *   `phase_wrapper.v`
    *   `dct/dct2d_unit_baseline.v` (and all submodules: `dct1d.v`, `fft_core.v`)
    *   `frequency_operation/freq_op_unit_baseline.v`
    *   `idct/idct2d_unit_baseline.v` (and submodules)
3.  Ensure `axis_phase_unwrap` is set as Top (Optional, but good for check).

## 3. Create Block Design
1.  Click **Create Block Design** -> `design_1`.
2.  **Add ZYNQ**:
    *   Right click -> Add IP -> **ZYNQ7 Processing System**.
    *   Click **Run Block Automation** (Apply Board presets).
    *   Double click ZYNQ -> **PS-PL Configuration** -> Enable **HP Slave AXI Interface** (Select `S AXI HP0 interface`).
3.  **Add DMA**:
    *   Add IP -> **AXI Direct Memory Access**.
    *   Double click -> Uncheck **Scatter Gather Engine**.
    *   Ensure Read and Write channels are enabled.
    *   Set Width of buffer lengths register to say 14 (supports > 8KB). N*N*2 = 32KB.
4.  **Add Your Core**:
    *   Right click on white space -> **Add Module**.
    *   Select `axis_phase_unwrap`.
    *   It should appear with AXI Stream ports.
5.  **Interconnect**:
    *   Click **Run Connection Automation**.
    *   Select `All Automation`. This will add AXI Interconnects, Processor System Reset, and AXI SmartConnects to link Zynq <-> DMA.
6.  **Manually Connect Streams**:
    *   Connect `DMA M_AXIS_MM2S` -> `axis_phase_unwrap s_axis`.
    *   Connect `axis_phase_unwrap m_axis` -> `DMA S_AXIS_S2MM`.
    *   (Optional) Insert **AXI4-Stream Data FIFO** in between if you want extra buffering.

## 4. Build Bitstream
1.  **Generate Wrapper**: Right click `design_1` in Sources -> **Create HDL Wrapper**.
2.  **Run Synthesis & Implementation**.
3.  **Generate Bitstream**.
4.  **Export Hardware**: File -> Export -> Export Hardware -> **Include Bitstream** -> `system.xsa`.

## 5. Software (Vitis)
1.  Tools -> Launch Vitis IDE.
2.  Create Platform Project from `system.xsa`.
3.  Create Application Project (`Hello World` template).
4.  Replace `helloworld.c` with the provided `main.c`.
5.  Build and Run on Board (Program FPGA).

## 6. Run Demo
1.  Connect Zybo USB (UART).
2.  Run `main.c` on board. Terminal says "Waiting...".
3.  On PC, run `python deploy_image.py`.
4.  See the plot!
