module idct2d_unit_baseline #(
    parameter N = 128,
    parameter DATA_WIDTH = 16,
    parameter PPC = 2
)(
    input  wire                            clk,
    input  wire                            rst,

    // Input: Phi (Frequency Domain)
    input  wire                            in_valid,
    input  wire [PPC*DATA_WIDTH-1:0]       in_pixels,
    input  wire                            in_frame_start,

    // Output: Phi (Spatial Domain, Unwrapped)
    output reg                             out_valid,
    output reg [PPC*DATA_WIDTH-1:0]        out_pixels,
    output reg                             out_frame_start
);

    // =========================================================================
    // MEMORY BUFFERS
    // =========================================================================
    // 1. Input Buffer (Stores incoming Transposed Phi)
    // 2. Intermediate Buffer (Stores Result of Pass 1)
    // 3. Output Buffer
    
    reg signed [DATA_WIDTH-1:0] mem_in [0:N*N-1];
    reg signed [DATA_WIDTH-1:0] mem_inter [0:N*N-1];
    reg signed [DATA_WIDTH-1:0] mem_out [0:N*N-1];
    
    // Address Counters
    reg [$clog2(N*N):0] addr_in;
    reg [$clog2(N*N):0] addr_row_write; // For Inter Buffer
    reg [$clog2(N*N):0] addr_out_write; // For Out Buffer
    reg [$clog2(N*N):0] addr_out_read;  // For Output Stream
    
    // =========================================================================
    // INPUT CAPTURE
    // =========================================================================
    always @(posedge clk) begin
        if (rst) begin
             addr_in <= 0;
        end else if (in_valid) begin
            if (in_frame_start) begin
                addr_in <= 0;
                mem_in[0] <= in_pixels[DATA_WIDTH-1:0];
                mem_in[1] <= in_pixels[2*DATA_WIDTH-1:DATA_WIDTH];
                addr_in <= PPC;
            end else begin
                mem_in[addr_in]   <= in_pixels[DATA_WIDTH-1:0];
                mem_in[addr_in+1] <= in_pixels[2*DATA_WIDTH-1:DATA_WIDTH];
                addr_in <= addr_in + PPC;
            end
        end
    end

    // =========================================================================
    // FSM CONTROL
    // =========================================================================
    localparam S_IDLE = 0, S_PASS_1 = 1, S_PASS_2 = 2, S_OUTPUT = 3;
    reg [1:0] state;
    
    reg start_pass_1;
    reg start_pass_2;
    reg [($clog2(N)):0] pass_idx; // Row/Col index
    
    // Completion Logic (Only drives out_cnt_mon)
    reg [($clog2(N)):0] out_cnt_mon;
    // IDCT 1D Interface
    reg idct_in_valid;
    reg signed [DATA_WIDTH-1:0] idct_in_coeff;
    reg idct_in_start;
    wire idct_out_valid;
    wire signed [DATA_WIDTH-1:0] idct_out_sample;
    wire idct_out_start;
    
    wire vector_done = (idct_out_valid && out_cnt_mon == N-1);
    
    reg [($clog2(N)):0] sample_idx;
    reg processing_active;
    
    always @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
            pass_idx <= 0;
            idct_in_valid <= 0;
            idct_in_start <= 0;
            processing_active <= 0;
            out_valid <= 0;
            addr_row_write <= 0;
            addr_out_write <= 0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (addr_in == N*N) begin
                        state <= S_PASS_1; // Linear Processing (Cols of Original implicitly)
                        pass_idx <= 0;
                    end
                end
                
                S_PASS_1: begin
                    if (pass_idx == N && !processing_active) begin
                        state <= S_PASS_2; // Stride Processing (Rows of Original)
                        pass_idx <= 0;
                    end
                end
                
                S_PASS_2: begin
                    if (pass_idx == N && !processing_active) begin
                        state <= S_OUTPUT;
                        addr_out_read <= 0;
                    end
                end
                
                S_OUTPUT: begin
                    if (addr_out_read < N*N) begin
                        out_valid <= 1;
                        out_frame_start <= (addr_out_read == 0);
                        
                        out_pixels[DATA_WIDTH-1:0] <= mem_out[addr_out_read];
                        if (PPC > 1) out_pixels[2*DATA_WIDTH-1:DATA_WIDTH] <= mem_out[addr_out_read+1];
                        
                        addr_out_read <= addr_out_read + PPC;
                    end else begin
                        out_valid <= 0;
                        state <= S_IDLE;
                    end
                end
            endcase
            
            // Sub-FSM for Driving IDCT Core
            if (vector_done) processing_active <= 0;
            
            // Consolidate Address Resets
            if (state == S_IDLE) addr_row_write <= 0;
            if (state == S_PASS_1) addr_out_write <= 0;
            
            if (state == S_PASS_1 || state == S_PASS_2) begin
                if (!processing_active && pass_idx < N) begin
                    processing_active <= 1;
                    sample_idx <= 0;
                    idct_in_start <= 1;
                    idct_in_valid <= 1;
                    
                    if (state == S_PASS_1)
                        idct_in_coeff <= mem_in[pass_idx * N + 0]; // Linear
                    else
                        idct_in_coeff <= mem_inter[0 * N + pass_idx]; // Stride Read
                        
                end else if (processing_active) begin
                    idct_in_start <= 0;
                    if (sample_idx < N) begin
                        idct_in_valid <= 1;
                         // Pre-fetch next
                        if (sample_idx < N-1) begin
                            if (state == S_PASS_1)
                                idct_in_coeff <= mem_in[pass_idx * N + (sample_idx + 1)];
                            else
                                idct_in_coeff <= mem_inter[(sample_idx + 1) * N + pass_idx];
                        end
                        sample_idx <= sample_idx + 1;
                    end else begin
                        idct_in_valid <= 0;
                    end
                end
            end
            
            // Capture Output
            if (idct_out_valid) begin
                if (state == S_PASS_1) begin
                    mem_inter[addr_row_write] <= idct_out_sample;
                    addr_row_write <= addr_row_write + 1;
                end else if (state == S_PASS_2) begin
                    mem_out[addr_out_write] <= idct_out_sample;
                    addr_out_write <= addr_out_write + 1;
                end
            end
            
            // Increment Logic (Moved here to single-source pass_idx)
            if (vector_done) pass_idx <= pass_idx + 1;
        end
    end
    
    // Completion Logic
    always @(posedge clk) begin
        if (rst) out_cnt_mon <= 0;
        else if (idct_out_valid) begin
            out_cnt_mon <= out_cnt_mon + 1;
            if (out_cnt_mon == N-1) begin
                out_cnt_mon <= 0;
            end
        end
    end

    // Core Instance
    // Uses the IDCT 1D module
    idct1d_fft_based #(.N(N)) u_idct (
        .clk(clk),
        .rst(rst),
        .in_valid(idct_in_valid),
        .in_coeff(idct_in_coeff),
        .in_start(idct_in_start),
        .out_valid(idct_out_valid),
        .out_sample(idct_out_sample),
        .out_start(idct_out_start)
    );

endmodule
