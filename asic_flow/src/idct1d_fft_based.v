module idct1d_fft_based #(
    parameter N = 128,
    parameter IN_WIDTH  = 16, // Coeff input
    parameter DATA_WIDTH = 16, // Internal/FFT width
    parameter OUT_WIDTH = 16,
    parameter IFFT_RAM_REAL = "ifft_stimulus_real.mem",
    parameter IFFT_RAM_IMAG = "ifft_stimulus_imag.mem"
)(
    input  wire                   clk,
    input  wire                   rst,
    
    // Input Stream (Coefficients)
    input  wire                   in_valid,
    input  wire signed [IN_WIDTH-1:0] in_coeff,
    input  wire                   in_start, 
    
    // Output Stream (Samples)
    output reg                    out_valid,
    output reg signed [OUT_WIDTH-1:0] out_sample,
    output reg                    out_start
);

    // =========================================================================
    // 1. PRE-PROCESSING: Inverse Twiddle
    // =========================================================================
    // IDCT-II via IFFT:
    // V[k] = C[k] * exp(j * pi * k / 2N)
    // Then IFFT-2N. Re{v[n]} is result.
    
    // Look-Up Table for Twiddle Factors (Same angles as DCT but +j)
    reg signed [15:0] lut_cos [0:N-1];
    reg signed [15:0] lut_sin [0:N-1];
    
    initial begin
        // Reuse generated LUTs from DCT1D (Same angle base)
        // Use absolute paths mapped inside the container
        $readmemh("/openlane/designs/phase_unwrap_frontend/src/lut_cos.mem", lut_cos);
        $readmemh("/openlane/designs/phase_unwrap_frontend/src/lut_sin.mem", lut_sin);
    end
    
    // Input Handling FSM
    // We receive N coeffs. We need to feed 2N samples to IFFT (N data + N zeros).
    localparam S_IDLE = 0, S_FEED_DATA = 1, S_FEED_PAD = 2;
    reg [1:0] state;
    
    reg [($clog2(N)):0] in_cnt;
    reg [($clog2(N)):0] pad_cnt;
    
    reg ifft_in_valid;
    reg signed [DATA_WIDTH-1:0] ifft_in_real;
    reg signed [DATA_WIDTH-1:0] ifft_in_imag;
    reg ifft_in_start;
    
    wire ifft_out_valid;
    wire signed [DATA_WIDTH-1:0] ifft_out_real;
    wire signed [DATA_WIDTH-1:0] ifft_out_imag;
    wire ifft_out_start;
    
    // Buffer for Twiddle Multiplier Pipeline
    // Simple 1-cycle multiply for now? Or just combinational if freq allows.
    // Let's do registered input to IFFT.
    
    always @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
            in_cnt <= 0;
            pad_cnt <= 0;
            ifft_in_valid <= 0;
            ifft_in_start <= 0;
        end else begin
             // Default
            ifft_in_valid <= 0;
            ifft_in_start <= 0;
            
            case (state)
                S_IDLE: begin
                    if (in_valid && in_start) begin
                        state <= S_FEED_DATA;
                        in_cnt <= 0;
                        
                        // Process First Sample
                        // C[0] * (1 + j0)
                        ifft_in_real <= (in_coeff * lut_cos[0]) >>> 15;
                        ifft_in_imag <= (in_coeff * lut_sin[0]) >>> 15;
                        ifft_in_valid <= 1;
                        ifft_in_start <= 1;
                        
                        in_cnt <= 1;
                    end
                end
                
                S_FEED_DATA: begin
                    if (in_valid) begin
                         if (in_cnt < N) begin
                             // Multiply
                             // V_re = C * cos
                             // V_im = C * sin
                             // Note: Input C is real.
                             ifft_in_real <= (in_coeff * lut_cos[in_cnt]) >>> 15;
                             ifft_in_imag <= (in_coeff * lut_sin[in_cnt]) >>> 15;
                             ifft_in_valid <= 1;
                             
                             in_cnt <= in_cnt + 1;
                             
                             if (in_cnt == N-1) begin
                                 state <= S_FEED_PAD;
                                 pad_cnt <= 0;
                             end
                         end
                    end
                end
                
                S_FEED_PAD: begin
                     // Feed N zeros
                     ifft_in_real <= 0;
                     ifft_in_imag <= 0;
                     ifft_in_valid <= 1;
                     pad_cnt <= pad_cnt + 1;
                     
                     if (pad_cnt == N-1) begin
                         state <= S_IDLE;
                     end
                end
            endcase
        end
    end

    // IFFT Core Instantiation (Reused FFT Core logic)
    fft_core #(
        .FFT_LEN_LOG2($clog2(2*N)), // 256
        .DATA_WIDTH(DATA_WIDTH),
        .RAM_FILE_REAL(IFFT_RAM_REAL),
        .RAM_FILE_IMAG(IFFT_RAM_IMAG)
    ) u_ifft (
        .clk(clk),
        .rst(rst),
        .in_valid(ifft_in_valid),
        .in_real(ifft_in_real),
        .in_imag(ifft_in_imag),
        .in_start(ifft_in_start),
        .out_valid(ifft_out_valid),
        .out_real(ifft_out_real),
        .out_imag(ifft_out_imag),
        .out_start(ifft_out_start)
    );

    // =========================================================================
    // 2. POST-PROCESSING: Extract Real Part
    // =========================================================================
    // IDCT output is the real part of the first N samples?
    // Actually, scaling is needed?
    // DCT-II scaled up. IDCT-II usually scales too.
    // If we assume the "Mock" output is already correct spatial values, we just pass them.
    // We only take the first N samples from 2N output.
    
    reg [($clog2(2*N)):0] out_cnt_idx;
    
    always @(posedge clk) begin
        if (rst) begin
             out_valid <= 0;
             out_start <= 0;
             out_cnt_idx <= 0;
        end else begin
             if (ifft_out_valid) begin
                 if (ifft_out_start) out_cnt_idx <= 0;
                 else out_cnt_idx <= out_cnt_idx + 1;
                 
                 if (out_cnt_idx < N) begin
                     out_valid <= 1;
                     out_start <= (out_cnt_idx == 0);
                     // Take Real Part
                     out_sample <= ifft_out_real; 
                 end else begin
                     out_valid <= 0;
                     out_start <= 0;
                 end
             end else begin
                 out_valid <= 0;
                 out_start <= 0;
             end
        end
    end

endmodule
