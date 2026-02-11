module dct1d_fft_based #(
    parameter N = 128,
    parameter IN_WIDTH  = 16,
    parameter DATA_WIDTH = 16, // Internal/FFT width
    parameter OUT_WIDTH = 16
)(
    input  wire                   clk,
    input  wire                   rst,
    
    // Input Stream (Samples)
    input  wire                   in_valid,
    input  wire signed [IN_WIDTH-1:0] in_sample,
    input  wire                   in_start, 
    
    // Output Stream (Coefficients)
    output reg                    out_valid,
    output reg signed [OUT_WIDTH-1:0] out_coeff,
    output reg                    out_start
);

    // =========================================================================
    // 1. INPUT STAGE: Symmetric Extension
    // =========================================================================
    // Buffer N samples to replay them in reverse order.
    reg signed [IN_WIDTH-1:0] in_buf [0:N-1];
    reg [($clog2(N)):0] in_cnt; // 0 to N
    reg [($clog2(2*N)):0] ext_cnt; // 0 to 2N
    reg processing_input;
    
    // FFT Interface
    reg fft_in_valid;
    reg signed [DATA_WIDTH-1:0] fft_in_real;
    reg signed [DATA_WIDTH-1:0] fft_in_imag;
    reg fft_in_start;
    wire fft_out_valid;
    wire signed [DATA_WIDTH-1:0] fft_out_real;
    wire signed [DATA_WIDTH-1:0] fft_out_imag;
    wire fft_out_start;
    
    // State for Extension
    localparam S_IDLE = 0, S_LOAD = 1, S_EXTEND = 2;
    reg [1:0] state;
    integer k;

    always @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
            in_cnt <= 0;
            ext_cnt <= 0;
            fft_in_valid <= 0;
            fft_in_start <= 0;
        end else begin
            // Default
            fft_in_valid <= 0;
            fft_in_start <= 0;
            
            case (state)
                S_IDLE: begin
                    if (in_valid && in_start) begin
                        state <= S_LOAD;
                        in_cnt <= 0;
                        // Stream first sample immediately to FFT?
                        // Yes, to minimize latency, we stream x[0] -> FFT input 0
                        // AND write to buffer.
                        in_buf[0] <= in_sample;
                        fft_in_real <= in_sample;
                        fft_in_imag <= 0;
                        fft_in_valid <= 1;
                        fft_in_start <= 1;
                        in_cnt <= 1; // Handled 1
                        $display("DEBUG DCT1D: Start loading vector at %t", $time);
                    end
                end
                
                S_LOAD: begin
                    if (in_valid) begin
                        in_buf[in_cnt] <= in_sample;
                        fft_in_real <= in_sample;
                        fft_in_imag <= 0;
                        fft_in_valid <= 1;
                        in_cnt <= in_cnt + 1;
                        
                        if (in_cnt == N-1) begin
                            state <= S_EXTEND;
                            ext_cnt <= 0; 
                        end
                    end
                end
                
                S_EXTEND: begin
                    fft_in_real <= in_buf[N - 1 - ext_cnt];
                    fft_in_imag <= 0;
                    fft_in_valid <= 1;
                    
                    ext_cnt <= ext_cnt + 1;
                    if (ext_cnt == N-1) begin
                        state <= S_IDLE; 
                    end
                end
            endcase
        end
    end

    // FFT Core Instantiation
    fft_core #(
        .FFT_LEN_LOG2($clog2(2*N)), // 256 for N=128
        .DATA_WIDTH(DATA_WIDTH)
    ) u_fft (
        .clk(clk),
        .rst(rst),
        .in_valid(fft_in_valid),
        .in_real(fft_in_real),
        .in_imag(fft_in_imag),
        .in_start(fft_in_start),
        .out_valid(fft_out_valid),
        .out_real(fft_out_real),
        .out_imag(fft_out_imag),
        .out_start(fft_out_start)
    );

    // =========================================================================
    // 2. POST-PROCESSING: Twiddle Factors & Real Part
    // =========================================================================
    // We get 2N outputs. We only need first N.
    // Formula: C[k] = Re { (Yr + jYi) * (Cos - jSin) }
    //               = Yr*Cos + Yi*Sin
    // Angle = -pi * k / (2N).
    // Cos is cos(pi*k/2N). Sin is sin(pi*k/2N).
    
    // Look-Up Table
    reg signed [15:0] lut_cos [0:N-1];
    reg signed [15:0] lut_sin [0:N-1];
    
    initial begin
        // Populate LUT for Simulation (In synth, use $readmemh or generated logic)
        // Cos/Sin scaled by 2^15 (Q1.15)
        integer i;
        real ang;
        for (i=0; i<N; i=i+1) begin
            ang = 3.1415926535 * i / (2.0 * N);
            lut_cos[i] = $rtoi($cos(ang) * 32767.0);
            lut_sin[i] = $rtoi($sin(ang) * 32767.0);
        end
    end
    
    reg [($clog2(2*N)):0] out_idx;
    reg signed [DATA_WIDTH+16:0] val_cos; // 16+16+1
    reg signed [DATA_WIDTH+16:0] val_sin;
    reg signed [DATA_WIDTH+16:0] sum_val;
    reg post_valid;
    
    always @(posedge clk) begin
        if (rst) begin
            out_idx <= 0;
            out_valid <= 0;
            out_start <= 0;
        end else if (fft_out_valid) begin
            // Track index
            if (fft_out_start) out_idx <= 0;
            else out_idx <= out_idx + 1;
            
            // Limit to first N coefficients
            if (out_idx < N) begin
                // Math: Yr*Cos + Yi*Sin
                // Note: out_idx corresponds to k
                // Wait, logic delay:
                // Multiply takes time. We can pipe it.
                // For simplicity here, combinational multiply + reg output.
                
                val_cos = fft_out_real * lut_cos[out_idx];
                val_sin = fft_out_imag * lut_sin[out_idx];
                sum_val = val_cos + val_sin;
                
                // Scale Down (Q1.15 * QX.Y -> Q(X+1).(Y+15))
                // We want to shift back 15 bits.
                // Assuming result fits in OUT_WIDTH.
                
                out_coeff <= sum_val[30:15]; // Crude scaling
                out_valid <= 1;
                out_start <= (out_idx == 0);
            end else begin
                out_valid <= 0;
                out_start <= 0;
            end
        end else begin
            out_valid <= 0;
            out_start <= 0;
        end
    end

endmodule
