`timescale 1ns / 1ps

// ============================================================================
// File: laplacian_unit_baseline.v
// Description: Baseline implementation of the Laplacian Unit based on
//              Chen et al., 2017.
//              Specs: Single pixel per clock, Q4.12 Fixed Point.
// ============================================================================

module laplacian_unit_baseline #(
    parameter N = 128,              // Image Width (and Height)
    parameter DATA_WIDTH = 16,      // Fixed-point width (Q4.12)
    parameter PI_VAL = 12868,       // 3.14159 * 2^12
    parameter TWO_PI_VAL = 25736    // 6.28318 * 2^12
)(
    input  wire                   clk,
    input  wire                   rst,

    // Input Stream
    input  wire                   in_valid,
    input  wire signed [DATA_WIDTH-1:0] in_pixel,      // psi (i+1, j) conceptually
    input  wire                   in_frame_start,    // High for first pixel of frame

    // Output Stream
    output reg                    out_valid,
    output reg signed [DATA_WIDTH-1:0] out_pixel,     // gamma (i, j)
    output reg                    out_frame_start
);

    // ========================================================================
    // Internal Signals
    // ========================================================================
    
    // Shift Register 1 (Psi Buffer): Need accesses to N+1 old pixels
    wire signed [DATA_WIDTH-1:0] psi_curr_in;  // psi(i+1, j) -- Current Input
    wire signed [DATA_WIDTH-1:0] psi_center;   // psi(i, j)   -- Delayed by N
    wire signed [DATA_WIDTH-1:0] psi_right;    // psi(i, j+1) -- Delayed by N-1

    // Phase Difference Signals
    wire signed [DATA_WIDTH-1:0] diff_x_raw;   // psi(i+1, j) - psi(i, j)
    wire signed [DATA_WIDTH-1:0] diff_y_raw;   // psi(i, j+1) - psi(i, j)
    
    wire signed [DATA_WIDTH-1:0] dx_curr;      // Delta x(i, j) [Wrapped]
    wire signed [DATA_WIDTH-1:0] dy_curr;      // Delta y(i, j) [Wrapped]

    // Reuse Signals
    wire signed [DATA_WIDTH-1:0] dx_prev_row;  // Delta x(i-1, j)
    wire signed [DATA_WIDTH-1:0] dy_prev_col;  // Delta y(i, j-1)
    
    // Coordinates
    reg [31:0] current_i, current_j; 

    assign psi_curr_in = in_pixel;

    // ========================================================================
    // 1. Shift Register 1: Psi (Depth N+1)
    // ========================================================================
    // We need taps at N (Center) and N-1 (Right).
    // Shift register shifts from input (0) to end (N). 
    
    reg signed [DATA_WIDTH-1:0] shift_reg_psi [0:N]; 
    integer k;
    
    always @(posedge clk) begin
        if (rst) begin
            for (k=0; k<=N; k=k+1) shift_reg_psi[k] <= 0;
        end else if (in_valid) begin
            // Shift
            for (k=N; k>0; k=k-1) begin
                shift_reg_psi[k] <= shift_reg_psi[k-1];
            end
            shift_reg_psi[0] <= psi_curr_in;
        end
    end

    assign psi_right  = shift_reg_psi[N-1]; // Delay N-1
    assign psi_center = shift_reg_psi[N];   // Delay N

    // ========================================================================
    // 2. AGU & Coordinates for Output
    // ========================================================================
    
    reg [15:0] op_i, op_j;
    reg op_valid;
    
    reg [31:0] startup_cnt;
    always @(posedge clk) begin
        if (rst) begin
            startup_cnt <= 0;
            op_i <= 0; op_j <= 0;
            op_valid <= 0;
        end else if (in_valid) begin
            if (startup_cnt < N) begin
                startup_cnt <= startup_cnt + 1;
                op_valid <= 0;
            end else begin
                op_valid <= 1;
                // Increment op coords immediately for next cycle
                if (op_j == N-1) begin
                    op_j <= 0;
                    op_i <= op_i + 1;
                end else begin
                    op_j <= op_j + 1;
                end
            end
            
            if (in_frame_start) begin
                startup_cnt <= 0;
                op_i <= 0; op_j <= 0;
                op_valid <= 0; 
            end
        end else begin
             op_valid <= 0; 
        end
    end
    
    // Boundary Masks for Current Terms (Calculated at op_i, op_j)
    reg signed [DATA_WIDTH-1:0] dx_curr_masked;
    reg signed [DATA_WIDTH-1:0] dy_curr_masked;
    
    // ========================================================================
    // 3. Phase Wrappers and Difference
    // ========================================================================
    
    assign diff_x_raw = psi_curr_in - psi_center; // psi(i+1, j) - psi(i, j) => Vertical
    assign diff_y_raw = psi_right - psi_center;   // psi(i, j+1) - psi(i, j) => Horizontal
    
    phase_wrapper #(.DATA_WIDTH(DATA_WIDTH), .PI_VAL(PI_VAL), .TWO_PI_VAL(TWO_PI_VAL))
        wrap_x (.diff_in(diff_x_raw), .diff_wrapped(dx_curr));

    phase_wrapper #(.DATA_WIDTH(DATA_WIDTH), .PI_VAL(PI_VAL), .TWO_PI_VAL(TWO_PI_VAL))
        wrap_y (.diff_in(diff_y_raw), .diff_wrapped(dy_curr));
        
    always @(*) begin
        if (op_i == N-1) dx_curr_masked = 0; else dx_curr_masked = dx_curr;
        if (op_j == N-1) dy_curr_masked = 0; else dy_curr_masked = dy_curr;
    end

    // ========================================================================
    // 4. Reuse Buffers (SR 2 and Delay)
    // ========================================================================
    
    // Buffer dx (Vertical) for N cycles (Reuse as Previous Row)
    reg signed [DATA_WIDTH-1:0] shift_reg_dx [0:N-1];
    
    always @(posedge clk) begin
        if (rst) begin
            for (k=0; k<N; k=k+1) shift_reg_dx[k] <= 0;
        end else if (in_valid) begin
             for (k=N-1; k>0; k=k-1) shift_reg_dx[k] <= shift_reg_dx[k-1];
             shift_reg_dx[0] <= dx_curr_masked; // Store current computed dx
        end
    end
    
    // dx_prev_row is Delay N of dx.
    assign dx_prev_row = shift_reg_dx[N-1]; 
    
    // Delay for dy (Horizontal) 1 cycle
    reg signed [DATA_WIDTH-1:0] dy_reg_delay;
    always @(posedge clk) begin
        if (rst) dy_reg_delay <= 0;
        else if (in_valid) dy_reg_delay <= dy_curr_masked;
    end
    assign dy_prev_col = dy_reg_delay;
    
    // Boundary conditions for Prev terms
    reg signed [DATA_WIDTH-1:0] dx_prev_masked;
    reg signed [DATA_WIDTH-1:0] dy_prev_masked;
    
    always @(*) begin
        if (op_i == 0) dx_prev_masked = 0; else dx_prev_masked = dx_prev_row;
        if (op_j == 0) dy_prev_masked = 0; else dy_prev_masked = dy_prev_col; 
    end

    // ========================================================================
    // 5. Final Calculation
    // ========================================================================
    
    wire signed [DATA_WIDTH-1:0] gamma_comb;
    assign gamma_comb = dx_curr_masked - dx_prev_masked + dy_curr_masked - dy_prev_masked;
    
    // Output Registers
    always @(posedge clk) begin
        if (rst) begin
            out_valid <= 0;
            out_pixel <= 0;
            out_frame_start <= 0;
        end else begin
            out_valid <= op_valid;
            out_pixel <= gamma_comb;
            
            if (op_valid && op_i==0 && op_j==0) out_frame_start <= 1;
            else out_frame_start <= 0;


        end
    end

endmodule
