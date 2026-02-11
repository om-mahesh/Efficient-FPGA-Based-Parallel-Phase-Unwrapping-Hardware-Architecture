# Contributing to FPGA Phase Unwrapping Project

Thank you for your interest in contributing to this project! This document provides guidelines for contributing.

## 🎯 How to Contribute

### Reporting Bugs

If you find a bug, please create an issue with:
- Clear description of the problem
- Steps to reproduce
- Expected vs actual behavior
- Your environment (OS, tool versions)
- Relevant log files or simulation outputs

### Suggesting Enhancements

Enhancement suggestions are welcome! Please:
- Check existing issues first
- Provide clear use case
- Explain expected benefits
- Consider backwards compatibility

### Pull Requests

1. **Fork and Clone**
   ```bash
   git fork https://github.com/om-mahesh/Efficient-FPGA-Based-Parallel-Phase-Unwrapping-Hardware-Architecture.git
   git clone https://github.com/YOUR_USERNAME/Efficient-FPGA-Based-Parallel-Phase-Unwrapping-Hardware-Architecture.git
   cd Efficient-FPGA-Based-Parallel-Phase-Unwrapping-Hardware-Architecture
   ```

2. **Create Feature Branch**
   ```bash
   git checkout -b feature/your-feature-name
   ```

3. **Make Changes**
   - Follow coding standards (see below)
   - Add/update tests as needed
   - Update documentation

4. **Test Thoroughly**
   ```bash
   # Run relevant tests
   cd whole_system_testing
   python run_tests.py
   
   # Test specific modules
   cd <module_dir>
   python test_<module>.py
   ```

5. **Commit**
   ```bash
   git add .
   git commit -m "feat: Add amazing new feature"
   ```
   
   Use conventional commit messages:
   - `feat:` - New feature
   - `fix:` - Bug fix
   - `docs:` - Documentation changes
   - `test:` - Test additions/changes
   - `refactor:` - Code refactoring
   - `perf:` - Performance improvements

6. **Push and Create PR**
   ```bash
   git push origin feature/your-feature-name
   ```
   Then open a Pull Request on GitHub

## 🔧 Development Guidelines

### Verilog/SystemVerilog Code Style

- **Follow IEEE 1800-2012 standards**
- **Naming conventions**:
  - Modules: `snake_case` (e.g., `freq_op_unit_baseline`)
  - Signals: `snake_case` (e.g., `in_valid`, `dct_pixels`)
  - Parameters: `UPPER_CASE` (e.g., `DATA_WIDTH`, `N`)
  - Registers: `reg_` prefix optional
  - Wires: `wire_` prefix optional

- **Formatting**:
  - 4-space indentation
  - Max line length: 100 characters
  - Always use begin-end blocks for clarity

- **Comments**:
  - Module headers with description
  - Inline comments for complex logic
  - Document timing assumptions

**Example:**
```verilog
module example_unit #(
    parameter DATA_WIDTH = 16,
    parameter N = 128
)(
    input  wire                     clk,
    input  wire                     rst,
    input  wire [DATA_WIDTH-1:0]    data_in,
    output reg  [DATA_WIDTH-1:0]    data_out
);
    // State machine
    localparam IDLE  = 2'b00;
    localparam PROC  = 2'b01;
    
    reg [1:0] state;
    
    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
        end else begin
            case (state)
                IDLE: /* ... */
                PROC: /* ... */
            endcase
        end
    end
endmodule
```

### Python Code Style

- Follow **PEP 8**
- Use **type hints** where applicable
- **Docstrings** for all functions

```python
def compute_dct(image: np.ndarray, norm: str = 'ortho') -> np.ndarray:
    """
    Compute 2D DCT of input image.
    
    Args:
        image: Input 2D array
        norm: Normalization mode ('ortho' or None)
        
    Returns:
        DCT coefficients
    """
    return dct(dct(image.T, type=2, norm=norm).T, type=2, norm=norm)
```

### Testing Requirements

All contributions must include appropriate tests:

1. **New Modules**: 
   - Testbench (`.sv`)
   - Python validation script
   - Golden model comparison

2. **Bug Fixes**:
   - Regression test demonstrating the fix

3. **Features**:
   - Unit tests
   - Integration test if affecting pipeline

### Directory Structure

When adding new modules:

```
new_module/
├── module_core.v           # Main RTL
├── module_helper.v         # Support modules (if any)
├── tb_module.sv            # Testbench
├── test_module.py          # Validation script
├── golden_model.py         # Reference implementation
└── README.md               # Module-specific documentation
```

## 📝 Documentation

- Update `README.md` if changing public API
- Add inline comments for complex algorithms
- Include timing diagrams where helpful
- Update this CONTRIBUTING.md if process changes

## ✅ Checklist Before Submitting PR

- [ ] Code follows style guidelines
- [ ] All tests pass locally
- [ ] New tests added for new features
- [ ] Documentation updated
- [ ] Commit messages are clear
- [ ] No unnecessary files (check `.gitignore`)
- [ ] Synthesis/simulation verified (if applicable)

## 🌟 Good First Issues

Look for issues tagged with:
- `good-first-issue` - Beginner-friendly
- `help-wanted` - Community assistance needed
- `documentation` - Documentation improvements

## 📧 Questions?

If you have questions:
- Check existing documentation
- Search closed issues
- Open a new discussion issue
- Contact maintainers

## 🙏 Recognition

Contributors will be acknowledged in:
- GitHub contributors page
- Release notes (for significant contributions)
- Project README (for major features)

Thank you for contributing! 🚀
