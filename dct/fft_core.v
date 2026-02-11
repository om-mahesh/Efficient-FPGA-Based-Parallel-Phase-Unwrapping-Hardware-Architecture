`timescale 1ns / 1ps

module fft_core #(
    parameter FFT_LEN_LOG2 = 8,   // 256-point FFT
    parameter DATA_WIDTH   = 16,
    parameter RAM_FILE_REAL = "fft_stimulus_real.mem",
    parameter RAM_FILE_IMAG = "fft_stimulus_imag.mem"
)(
    input  wire                  clk,
    input  wire                  rst,
    input  wire                  in_valid,
    input  wire signed [DATA_WIDTH-1:0] in_real,
    input  wire signed [DATA_WIDTH-1:0] in_imag,
    input  wire                  in_start, // Start of frame/vector

    output reg                   out_valid,
    output reg signed [DATA_WIDTH-1:0] out_real,
    output reg signed [DATA_WIDTH-1:0] out_imag,
    output reg                   out_start
);

    localparam LEN = 1 << FFT_LEN_LOG2;
    
    // Internal Memory for Simulation
    reg signed [DATA_WIDTH-1:0] buf_real [0:LEN-1];
    reg signed [DATA_WIDTH-1:0] buf_imag [0:LEN-1];
    integer idx_in;
    
    // Output Buffer
    reg signed [DATA_WIDTH-1:0] res_real [0:LEN-1];
    reg signed [DATA_WIDTH-1:0] res_imag [0:LEN-1];
    integer idx_out;
    integer out_cnt;
    
    // DFT Computation Variables (Real/Sim only)
    real dft_r [0:LEN-1];
    real dft_i [0:LEN-1];
    integer k, n;
    real angle;
    real PI = 3.14159265358979323846;
    
    // Mock Memory
    // Assuming 256*256 samples max? Or streaming?
    // We utilize a pointer to a global array loaded from file.
    // Since we can't allocate infinite memory, we reuse a buffer?
    // No, for verification we load the whole sequence.
    // Max size: 2 phases * 128 lines * 256 points = 65536. 
    // We use a large buffer.
    
    localparam MAX_SAMPLES = 65536 * 2; // Safety margin
    reg signed [DATA_WIDTH-1:0] mock_real [0:MAX_SAMPLES-1];
    reg signed [DATA_WIDTH-1:0] mock_imag [0:MAX_SAMPLES-1];
    integer mock_ptr;
    
    initial begin
        // Try to load mock data
        $readmemh(RAM_FILE_REAL, mock_real);
        $readmemh(RAM_FILE_IMAG, mock_imag);
        mock_ptr = 0;
    end

    // Input Logic
    always @(posedge clk) begin
        if (rst) begin
            idx_in <= 0;
            idx_out <= 0;
            out_valid <= 0;
            out_start <= 0;
            out_cnt <= 0;
            // Reset mock_ptr per frame? 
            // Usually testbench handles resets. 
            // We assume linear execution for the batch.
        end else begin
            // Input Collection
            if (in_valid) begin
                if (in_start) idx_in = 0; 
                
                if (idx_in < LEN) begin
                    // Consume input (ignore value in Mock mode, or check it)
                    // buf_real[idx_in] = in_real;
                    
                    if (idx_in == LEN-1) begin
                        // Mock Output Generation
                        integer val_ptr;
                        val_ptr = mock_ptr;
                        // Transfer from ROM to Output Buffer
                        for (k=0; k<LEN; k=k+1) begin
                            // Read next 256 samples
                            res_real[k] <= mock_real[val_ptr + k];
                            res_imag[k] <= mock_imag[val_ptr + k];
                        end
                        mock_ptr <= mock_ptr + LEN;
                        
                        // Start Output Stream
                        out_cnt <= LEN; 
                        idx_out <= 0;
                    end
                    idx_in = idx_in + 1;
                end
            end
            
            // Output Streaming
            if (out_cnt > 0) begin
                out_valid <= 1;
                out_real <= res_real[idx_out];
                out_imag <= res_imag[idx_out];
                out_start <= (idx_out == 0);
                
                idx_out <= idx_out + 1;
                out_cnt <= out_cnt - 1;
            end else begin
                out_valid <= 0;
                out_start <= 0;
            end
        end
    end


endmodule
