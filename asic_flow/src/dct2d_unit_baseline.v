module dct2d_unit_baseline #(
    parameter N = 128,
    parameter DATA_WIDTH = 16,
    parameter PPC = 2
)(
    input  wire                            clk,
    input  wire                            rst,

    // Input: Gammas
    input  wire                            in_valid,
    input  wire [PPC*DATA_WIDTH-1:0]       in_pixels,
    input  wire                            in_frame_start,

    // Output: DCT Coeffs
    output reg                             out_valid,
    output reg [PPC*DATA_WIDTH-1:0]        out_pixels,
    output reg                             out_frame_start
);

    // =========================================================================
    // MEMORY BUFFERS
    // =========================================================================
    // We utilize a "Store-and-Forward" architecture for the Baseline.
    // 1. Input Buffer (Stores incoming Frame)
    // 2. Transpose Buffer (Stores Row-DCT results)
    // 3. We stream output directly from Col-DCT? No, Col-DCT produces 1 coeff/clk.
    //    Output needs PPC=2. So we use Output Buffer.
    
    // OPTION 2: SRAM Inference Hints for Physical Implementation
    // These large arrays should be implemented as SRAM macros, not flip-flops
    (* ram_style = "block" *)
    reg signed [DATA_WIDTH-1:0] mem_in [0:N*N-1];
    (* ram_style = "block" *)
    reg signed [DATA_WIDTH-1:0] mem_trans [0:N*N-1];
    (* ram_style = "block" *)
    reg signed [DATA_WIDTH-1:0] mem_out [0:N*N-1];
    
    // Address Counters
    reg [$clog2(N*N):0] addr_in;
    reg [$clog2(N*N):0] addr_row_read;
    reg [$clog2(N*N):0] addr_row_write;
    // reg [$clog2(N*N):0] addr_col_read; // Not used directly
    
    // Split Output Counters
    reg [$clog2(N*N):0] addr_out_write;
    reg [$clog2(N*N):0] addr_out_read;
    
    // =========================================================================
    // INPUT CAPTURE
    // =========================================================================
    integer p;
    always @(posedge clk) begin
        if (rst) begin
             addr_in <= 0;
        end else if (in_valid) begin
            if (in_frame_start) begin
                addr_in <= 0;
                mem_in[0] <= in_pixels[DATA_WIDTH-1:0];
                mem_in[1] <= in_pixels[2*DATA_WIDTH-1:DATA_WIDTH];
                addr_in <= PPC; // Next address
            end else begin
                mem_in[addr_in]   <= in_pixels[DATA_WIDTH-1:0];
                mem_in[addr_in+1] <= in_pixels[2*DATA_WIDTH-1:DATA_WIDTH];
                addr_in <= addr_in + PPC;
                // Debug removed for synthesis
            end
        end
    end

    // =========================================================================
    // FSM CONTROL
    // =========================================================================
    localparam S_IDLE = 0, S_ROW_DCT = 1, S_COL_DCT = 2, S_OUTPUT = 3;
    reg [1:0] state;
    
    reg start_dct_row;
    reg start_dct_col;
    reg row_done, col_done;
    reg [($clog2(N)):0] row_idx;
    reg [($clog2(N)):0] col_idx;
    // Sub-FSM counters
    reg [($clog2(N)):0] out_cnt;
    // DCT Interface Signals
    reg dct_in_valid;
    reg signed [DATA_WIDTH-1:0] dct_in_sample;
    reg dct_in_start;
    wire dct_out_valid;
    wire signed [DATA_WIDTH-1:0] dct_out_coeff;
    wire dct_out_start;
    
    wire vector_done = (dct_out_valid && out_cnt == N-1);
    
    // We toggle reusing the SAME DCT instance for Row and Col phases?
    // Yes, Baseline uses 1 shared core.
    
    always @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
            row_idx <= 0;
            col_idx <= 0;
            start_dct_row <= 0;
            start_dct_col <= 0;
            out_valid <= 0;
            addr_out_read <= 0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (addr_in == N*N) begin
                        state <= S_ROW_DCT;
                        row_idx <= 0;
                        start_dct_row <= 1;
                        // Debug removed for synthesis
                    end
                end
                
                S_ROW_DCT: begin
                    if (row_idx == N && !processing_active) begin
                        state <= S_COL_DCT;
                        col_idx <= 0;
                        // Debug removed for synthesis
                    end
                end
                
                S_COL_DCT: begin
                    if (col_idx == N && !processing_active) begin
                        state <= S_OUTPUT;
                        addr_out_read <= 0; // Reset for Read
                        // Debug removed for synthesis
                    end
                end
                
                S_OUTPUT: begin
                    if (addr_out_read < N*N) begin
                        out_valid <= 1;
                        if (addr_out_read == 0) out_frame_start <= 1;
                        else out_frame_start <= 0;
                        
                        out_pixels[DATA_WIDTH-1:0] <= mem_out[addr_out_read];
                        if (PPC > 1) out_pixels[2*DATA_WIDTH-1:DATA_WIDTH] <= mem_out[addr_out_read+1];
                        
                        addr_out_read <= addr_out_read + PPC;
                    end else begin
                        out_valid <= 0;
                        state <= S_IDLE; 
                    end
                end
            endcase
            
            // Increment logic for Row/Col index is handled by monitor process below
            // Correction: Handled here to single-source the driver.
            if (vector_done) begin
                if (state == S_ROW_DCT) row_idx <= row_idx + 1;
                if (state == S_COL_DCT) col_idx <= col_idx + 1;
            end
        end
    end
    
    // Count Output to determine vector completion
    always @(posedge clk) begin
        if (rst) out_cnt <= 0;
        else if (dct_out_valid) begin
            out_cnt <= out_cnt + 1;
            if (out_cnt == N-1) begin
                out_cnt <= 0;
            end
        end
    end
    
    // =========================================================================
    // DCT WRAPPER & MUXING
    // =========================================================================
    dct1d_fft_based #(.N(N)) u_dct (
        .clk(clk),
        .rst(rst),
        .in_valid(dct_in_valid),
        .in_sample(dct_in_sample),
        .in_start(dct_in_start),
        .out_valid(dct_out_valid),
        .out_coeff(dct_out_coeff),
        .out_start(dct_out_start)
    );
    
    // -------------------------------------------------------------------------
    // Processing Logic (Unified Row/Col Muxing)
    // -------------------------------------------------------------------------
    reg [($clog2(N)):0] sample_idx;
    reg processing_active;
    
    // FSM Block extension for Indices
    // We already have FSM block above. We need to move row_idx/col_idx increment THERE.
    // But we can't edit the block above easily from here.
    // Actually, I am replacing the file content from line 147 to end, so I can't reach the FSM block (lines 88-144).
    // I need to use MULTI_REPLACE or just perform this careful surgery.
    
    // WAIT. Strategies:
    // 1. Rewrite the whole file. (Safest)
    // 2. Edit the specific blocks.
    
    // I will use `processing_active` logic here.
    always @(posedge clk) begin
        if (rst) begin
             dct_in_valid <= 0;
             sample_idx <= 0;
             processing_active <= 0;
             addr_row_write <= 0;
             row_done <= 0;
             addr_out_write <= 0;
        end else begin
            // Clear active flag when vector done
            if (vector_done) processing_active <= 0;
            
            // Ensures addr_out_write is cleared before Col Phase
            if (state == S_IDLE) addr_out_write <= 0;

            // DRIVER
            if (state == S_ROW_DCT) begin
                if (!processing_active && row_idx < N) begin
                    // Start a row
                    processing_active <= 1;
                    sample_idx <= 0;
                    dct_in_start <= 1;
                    dct_in_valid <= 1;
                    // Mux: Read from mem_in
                    dct_in_sample <= mem_in[row_idx * N + 0];
                end else if (processing_active) begin
                    dct_in_start <= 0; 
                    if (sample_idx < N) begin
                        dct_in_valid <= 1;
                         if (sample_idx < N-1)
                            dct_in_sample <= mem_in[row_idx * N + (sample_idx + 1)];
                         
                         sample_idx <= sample_idx + 1;
                    end else begin
                        dct_in_valid <= 0;
                    end
                end
            end else if (state == S_COL_DCT) begin
                // Drive Columns (Read from mem_trans with stride N)
                if (!processing_active && col_idx < N) begin
                    processing_active <= 1;
                    sample_idx <= 0;
                    dct_in_start <= 1;
                    dct_in_valid <= 1;
                    dct_in_sample <= mem_trans[0 * N + col_idx]; 
                end else if (processing_active) begin
                    dct_in_start <= 0;
                    if (sample_idx < N) begin
                        dct_in_valid <= 1;
                        if (sample_idx < N-1)
                           dct_in_sample <= mem_trans[(sample_idx + 1) * N + col_idx]; // Stride N
                        sample_idx <= sample_idx + 1;
                    end else begin
                        dct_in_valid <= 0;
                    end
                end
            end
            
            // MONITOR OUTPUT
            if (dct_out_valid) begin
                if (state == S_ROW_DCT) begin
                     mem_trans[addr_row_write] <= dct_out_coeff;
                     addr_row_write <= addr_row_write + 1;
                end else if (state == S_COL_DCT) begin
                     mem_out[addr_out_write] <= dct_out_coeff;
                     addr_out_write <= addr_out_write + 1;
                end
            end
        end
    end

endmodule
