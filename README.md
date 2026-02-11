# Efficient FPGA-Based Parallel Phase Unwrapping Hardware Architecture

[![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Hardware](https://img.shields.io/badge/Hardware-FPGA-orange.svg)]()
[![Language](https://img.shields.io/badge/Language-Verilog-green.svg)]()

## 📋 Table of Contents

 - [Overview](#overview)
- [Key Features](#key-features)
- [Architecture](#architecture)
- [Project Structure](#project-structure)
- [Getting Started](#getting-started)
  - [Prerequisites](#prerequisites)
  - [Installation](#installation)
- [Usage](#usage)
  - [Running Simulations](#running-simulations)
  - [FPGA Deployment](#fpga-deployment)
  - [ASIC Synthesis](#asic-synthesis)
- [Algorithm Pipeline](#algorithm-pipeline)
- [Performance Metrics](#performance-metrics)
- [Testing & Validation](#testing--validation)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [License](#license)
- [References](#references)

## 🔬 Overview

This repository contains a **hardware-accelerated phase unwrapping system** designed for FPGA implementation. Phase unwrapping is a critical operation in various scientific and engineering applications including:

- **Interferometric SAR (InSAR)** - Terrain mapping and deformation analysis
- **Optical Interferometry** - Surface metrology and wavefront sensing
- **MRI Imaging** - Magnetic field mapping
- **Fringe Pattern Analysis** - Optical testing and profilometry

The implementation uses a **DCT-based Poisson solver** approach to perform parallel 2D phase unwrapping with high throughput and deterministic latency, making it suitable for real-time processing applications.

### Research Publication

This work is based on the paper:
> **"An Efficient FPGA-Based Parallel Phase Unwrapping Hardware Architecture"**  
> Authors: Chintu Badmas et al.  
> [Paper Link](An_Efficient_FPGA-Based_Parallel_Phase_Unwrapping_Hardware_Architecture_CHINTUBADMAS.pdf)

## ✨ Key Features

- **Fully Pipelined Architecture**: Achieves high throughput with PPC (Pixels Per Clock) processing
- **Parallel Processing**: 2D DCT/IDCT with dual-pass (row-column) separable transforms
- **Scalable Design**: Configurable image dimensions (default: 128×128)
- **Fixed-Point Arithmetic**: Q3.13 format for efficient hardware implementation
- **Multi-Platform Support**:
  - FPGA synthesis (Vivado)
  - ASIC flow (OpenLane/Sky130)
  - RTL simulation (Icarus Verilog)
- **Comprehensive Testing**: Full verification framework with golden model validation

## 🏗️ Architecture

The phase unwrapping pipeline consists of four major stages:

```
┌─────────────┐    ┌─────────┐    ┌────────────┐    ┌─────────┐
│  Wrapped    │───▶│Laplacian│───▶│   2D-DCT   │───▶│ Freq Op │
│   Input Ψ   │    │  Unit   │    │            │    │  Unit   │
└─────────────┘    └─────────┘    └────────────┘    └─────────┘
                        γ              Γ(m,n)         Φ(m,n)
                                                          │
┌─────────────┐    ┌─────────┐                          │
│  Unwrapped  │◀───│ 2D-IDCT │◀─────────────────────────┘
│   Output φ  │    │         │
└─────────────┘    └─────────┘
```

### Stage Details

1. **Laplacian Unit** (`Laplace/`)
   - Computes wrapped phase differences using 4-neighbor stencil
   - Parallel implementation with edge padding
   - Modules: `laplacian_unit_improved.v`, `phase_wrapper.v`

2. **2D-DCT Unit** (`dct/`)
   - FFT-based DCT implementation for efficiency
   - Separable row-column processing
   - Modules: `dct2d_unit_baseline.v`, `dct1d.v`, `fft_core.v`

3. **Frequency Operation Unit** (`frequency_operation/`)
   - Solves Poisson equation in frequency domain: Φ = Γ/λ
   - Pre-computed inverse eigenvalue LUT
   - Module: `freq_op_unit_baseline.v`

4. **2D-IDCT Unit** (`idct/`)
   - IFFT-based inverse DCT
   - Converts solution back to spatial domain
   - Modules: `idct2d_unit_baseline.v`, `idct1d_fft_based.v`

### Top-Level Integration

The complete system is integrated in `phase_unwrap_frontend.v`, which provides:
- Streaming pixel interface (PPC=2 default)
- Frame synchronization signals
- Debug monitoring

## 📁 Project Structure

```
laplace/
├── phase_unwrap_frontend.v       # Top-level integration module
├── test_full_chain.py             # End-to-end verification script
├── plot_paper_figure.py           # Results visualization
│
├── Laplace/                       # Stage 1: Laplacian computation
│   ├── laplacian_unit_improved.v  # Parallel Laplacian with edge handling
│   ├── phase_wrapper.v            # Phase wrapping utility [-π, π]
│   ├── tb_laplacian.sv            # Testbench
│   └── run_image_test.py          # Validation scripts
│
├── dct/                           # Stage 2: 2D-DCT transform
│   ├── dct2d_unit_baseline.v      # 2D DCT controller (row-col passes)
│   ├── dct1d.v                    # 1D DCT engine
│   ├── fft_core.v                 # FFT primitive (symmetric extension)
│   ├── tb_dct.sv                  # Testbench
│   └── test_dct.py                # Golden model comparison
│
├── frequency_operation/           # Stage 3: Poisson solver
│   ├── freq_op_unit_baseline.v    # Element-wise division Γ/λ
│   ├── gen_invlambda.py           # LUT generator for 1/λ(m,n)
│   ├── tb_freq_op.sv              # Testbench
│   └── test_freq_op.py            # Verification script
│
├── idct/                          # Stage 4: 2D-IDCT transform
│   ├── idct2d_unit_baseline.v     # 2D IDCT controller
│   └── idct1d_fft_based.v         # 1D IDCT using IFFT
│
├── whole_system_testing/          # Integration & benchmarks
│   ├── tb_system.sv               # Full system testbench
│   ├── run_tests.py               # Automated test suite
│   ├── golden_model.py            # Reference implementation
│   ├── benchmark_suite/           # Performance evaluation datasets
│   │   ├── show_stats.py          # Metrics analysis
│   │   └── [test images]
│   └── deployment/                # FPGA deployment utilities
│
├── asic_flow/                     # ASIC synthesis (OpenLane)
│   ├── config.tcl                 # OpenLane configuration
│   ├── run_asic_flow.bat          # Windows runner
│   ├── run_asic_wsl.sh            # WSL/Linux runner
│   ├── src/                       # ASIC-specific sources
│   └── runs/                      # Synthesis outputs
│
├── vivado_project/                # FPGA implementation (Xilinx)
│   └── [Vivado project files]
│
└── comprehensive_test_images/     # Additional test datasets
```

## 🚀 Getting Started

### Prerequisites

**For RTL Simulation:**
```bash
# Verilog simulation
sudo apt install iverilog gtkwave

# Python dependencies
pip install numpy scipy matplotlib
```

**For FPGA Synthesis (Xilinx Vivado):**
- Vivado Design Suite 2020.2 or later
- Target: Xilinx 7-series or UltraScale devices

**For ASIC Flow (OpenLane):**
- OpenLane (containerized or native installation)
- Sky130 PDK
- Docker (recommended)

### Installation

1. **Clone the repository:**
```bash
git clone https://github.com/om-mahesh/Efficient-FPGA-Based-Parallel-Phase-Unwrapping-Hardware-Architecture.git
cd Efficient-FPGA-Based-Parallel-Phase-Unwrapping-Hardware-Architecture
```

2. **Setup Python environment:**
```bash
python -m venv .venv
source .venv/bin/activate  # On Windows: .venv\Scripts\activate
pip install numpy scipy matplotlib
```

## 💻 Usage

### Running Simulations

#### Full System Verification

The end-to-end verification tests all four stages of the pipeline:

```bash
cd whole_system_testing
python run_tests.py
```

This will:
1. Generate synthetic test data with known ground truth
2. Run RTL simulation using Icarus Verilog
3. Compare hardware output against golden model
4. Generate visualizations and error metrics

**Output:**
- `final_summary.txt` - Error statistics (MAE, Max Error)
- `plots/` - Stage-by-stage visualization

#### Individual Module Testing

**Test Laplacian Unit:**
```bash
cd Laplace
python run_image_test.py
```

**Test DCT Module:**
```bash
cd dct
python test_dct.py
```

**Test Frequency Operations:**
```bash
cd frequency_operation
python test_freq_op.py
# Generate inverse eigenvalue LUT
python gen_invlambda.py
```

**Full Chain Test:**
```bash
python test_full_chain.py
```

Expected output shows intermediate results at each stage and final error metrics.

### FPGA Deployment

#### Using Vivado

1. Open the Vivado project:
```bash
cd vivado_project
vivado phase_unwrap.xpr  # Or create new project
```

2. Add source files in order:
   - `phase_unwrap_frontend.v` (top)
   - All module dependencies from `Laplace/`, `dct/`, `frequency_operation/`, `idct/`

3. Set synthesis constraints and target device

4. Run synthesis → Implementation → Generate bitstream

#### Resource Utilization (Example: Xilinx XC7Z020)

| Resource | Usage | Available | Utilization |
|----------|-------|-----------|-------------|
| LUTs     | ~15K  | 53,200    | ~28%        |
| FFs      | ~20K  | 106,400   | ~19%        |
| BRAMs    | 45    | 140       | 32%         |
| DSPs     | 48    | 220       | 22%         |

*Note: Actual utilization depends on PPC configuration and target size*

### ASIC Synthesis

Using OpenLane for ASIC design:

```bash
cd asic_flow

# On Linux/WSL
./run_asic_wsl.sh

# On Windows (WSL environment)
run_asic_flow.bat
```

The flow uses Sky130 PDK and generates:
- Synthesized netlist
- Floor plan and placement
- Routing (if configured)
- GDS layout
- Timing/Power reports

## 🔄 Algorithm Pipeline

### Mathematical Background

Phase unwrapping solves for the unwrapped phase φ given the wrapped observation ψ:

```
ψ = W{φ}
where W{·} wraps to [-π, π]
```

The DCT-based approach reformulates this as a Poisson equation:

```
∇²φ = ∇²ψ̃
```

where ψ̃ is the wrapped phase differences.

**In Frequency Domain:**

```
λ(m,n) Φ(m,n) = Γ(m,n)

λ(m,n) = 2[cos(πm/N) + cos(πn/N) - 2]

Φ(m,n) = Γ(m,n) / λ(m,n)
```

### Data Flow

1. **Input**: Wrapped phase image (128×128, Q3.13 format)
2. **Laplacian**: Compute γ = ∇²ψ̃ (wrapped differences)
3. **DCT**: Transform Γ = DCT{γ}
4. **Division**: Φ = Γ/λ element-wise
5. **IDCT**: Recover φ = IDCT{Φ}
6. **Output**: Unwrapped phase

## 📊 Performance Metrics

### Timing Characteristics

| Metric | Value |
|--------|-------|
| Clock Frequency (FPGA) | 100-150 MHz |
| Latency (128×128) | ~100K cycles |
| Throughput | 2 pixels/cycle |
| Processing Time @ 100MHz | ~1ms |

### Accuracy

Typical error metrics on synthetic test data:
- **Mean Absolute Error (MAE)**: < 0.1 radians
- **Maximum Error**: < 0.5 radians
- Accuracy depends on fixed-point precision and test complexity

## 🧪 Testing & Validation

### Test Coverage

1. **Unit Tests**:
   - Individual module verification against NumPy/SciPy golden models
   - Located in each module directory

2. **Integration Tests**:
   - Full pipeline validation
   - `whole_system_testing/run_tests.py`

3. **Benchmark Suite**:
   - Real-world test images
   - `whole_system_testing/benchmark_suite/`
   - Includes various fringe patterns and complexity levels

### Verification Methodology

```python
# Golden model (Python)
phi_ref = poisson_solver_dct(wrapped_phase)

# RTL simulation
phi_hw = run_rtl_simulation(wrapped_phase)

# Compare
error = phi_hw - phi_ref
mae = np.mean(np.abs(error - np.mean(error)))  # Remove DC offset
```

## 📚 Documentation

- **Algorithm Details**: See [Paper](An_Efficient_FPGA-Based_Parallel_Phase_Unwrapping_Hardware_Architecture_CHINTUBADMAS.pdf)
- **DCT Implementation**: `dct/dct_summary.md`
- **FPGA Deployment**: `whole_system_testing/fpga_deployment_plan.md`
- **Module-Specific Docs**: Each directory contains implementation plans and summaries

## 🤝 Contributing

Contributions are welcome! Please follow these guidelines:

1. **Fork** the repository
2. **Create** a feature branch (`git checkout -b feature/AmazingFeature`)
3. **Test** your changes thoroughly
4. **Commit** with clear messages (`git commit -m 'Add AmazingFeature'`)
5. **Push** to the branch (`git push origin feature/AmazingFeature`)
6. **Open** a Pull Request

### Development Guidelines

- Follow Verilog coding standards (IEEE 1800-2012)
- Include testbenches for new modules
- Update documentation for API changes
- Verify synthesis/timing closure

## 📜 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## 🔗 References

1. Ghiglia, D. C., & Pritt, M. D. (1998). *Two-Dimensional Phase Unwrapping: Theory, Algorithms, and Software*. Wiley.
2. Takeda, M., et al. (1982). "Fourier-transform method of fringe-pattern analysis for computer-based topography and interferometry." *JOSA*, 72(1), 156-160.
3. Badmas, C., et al. "An Efficient FPGA-Based Parallel Phase Unwrapping Hardware Architecture."

## 🙏 Acknowledgments

- Research conducted as part of advanced digital design coursework
- Built using open-source tools: Icarus Verilog, OpenLane, Sky130 PDK
- Inspired by real-world interferometry applications

## 📧 Contact

For questions, issues, or collaboration opportunities:

- **GitHub Issues**: [Report a bug](https://github.com/om-mahesh/Efficient-FPGA-Based-Parallel-Phase-Unwrapping-Hardware-Architecture/issues)
- **Email**: [Your email or project contact]

---

**⭐ If you find this project useful, please consider giving it a star!**
