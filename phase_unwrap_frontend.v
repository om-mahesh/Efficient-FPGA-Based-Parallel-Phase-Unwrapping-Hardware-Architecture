module phase_unwrap_frontend #(
    parameter N = 128,
    parameter DATA_WIDTH = 16,
    parameter PPC = 2
)(
    input  wire                            clk,
    input  wire                            rst,

    // Wrapped input Ψ (from testbench)
    input  wire                            in_valid,
    input  wire [PPC*DATA_WIDTH-1:0]       in_pixels,
    input  wire                            in_frame_start,

    // Unwrapped output φ
    output wire                            out_valid,
    output wire [PPC*DATA_WIDTH-1:0]       out_pixels,
    output wire                            out_frame_start
);

    // =========================================================================
    // INTERCONECT SIGNALS
    // =========================================================================
    
    // Stage 1: Laplacian Output (Gamma)
    wire                            gamma_valid;
    wire [PPC*DATA_WIDTH-1:0]       gamma_pixels;
    wire                            gamma_frame_start;
    
    // Stage 2: DCT Output (Big Gamma / DCT Coeffs)
    wire                            dct_valid;
    wire [PPC*DATA_WIDTH-1:0]       dct_pixels;
    wire                            dct_frame_start;
    
    // Stage 3: Freq Op Output (Phi Frequency)
    wire                            freq_valid;
    wire [PPC*DATA_WIDTH-1:0]       freq_pixels;
    wire                            freq_frame_start;
    
    // Stage 4: IDCT Output (Phi Spatial) is directly 'out_*'
    
    // =========================================================================
    // INSTANTIATION
    // =========================================================================
    
    // 1. Laplacian Unit (Improved Parallel Implementation)
    laplacian_unit_improved #(
        .N(N), 
        .DATA_WIDTH(DATA_WIDTH),
        .PPC(PPC)
    ) u_laplacian (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_pixels(in_pixels),
        .in_frame_start(in_frame_start),
        .out_valid(gamma_valid),
        .out_pixels(gamma_pixels),
        .out_frame_start(gamma_frame_start)
    );
    
    // 2. DCT-2D Unit (Baseline)
    // Note: Laplacian output is Gamma. DCT Input is Gamma.
    dct2d_unit_baseline #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH),
        .PPC(PPC)
    ) u_dct (
        .clk(clk),
        .rst(rst),
        .in_valid(gamma_valid),
        .in_pixels(gamma_pixels),
        .in_frame_start(gamma_frame_start),
        .out_valid(dct_valid),
        .out_pixels(dct_pixels),
        .out_frame_start(dct_frame_start)
    );
    
    // 3. Frequency Operation Unit (Baseline)
    // Note: DCT Output is Transposed?
    // dct2d_unit_baseline produces output row-by-row but logically it might be transposed compared to input?
    // Let's check dct2d_unit_baseline implementation.
    // S_PASS_2 writes to mem_out row by row from col-dct. 
    // Col-DCT operates on columns.
    // Standard 2D DCT (Row-Col) produces Transposed output usually unless re-transposed.
    // Our implementation:
    // Pass 1: Row DCT -> Transpose Buffer (Stores Row major as if it was columns? No, stores normally).
    // mem_trans[row][col] = RowDCT(row, col).
    // Pass 2: Col DCT reads mem_trans column-wise. 
    // It produces res[col][row]? 
    // Standard separable: DCT(DCT(A).T).T
    // Our logic: S_COL_DCT reads stride N. Writes linearly to mem_out.
    // If it writes linearly, it writes Column 0 result, then Column 1 result...
    // Input to Freq Op is expected to be Transposed?
    // The freq_op_unit calculation is element-wise Gamma/Lambda.
    // Lambda(m,n) is symmetric-ish but coordinate dependent.
    // If DCT output is transposed, we must ensure FreqOp uses transposed coordinates OR input is re-transposed.
    // Assuming DCT output IS transposed (Column-Major order), then FreqOp should treat it as such.
    // Let's assume consistent flow: 
    // Laplacian (Row Major) -> DCT (Output Transposed) -> Freq Op (Processing Transposed) -> IDCT (Input Transposed -> Output Row Major).
    // This allows avoiding an explicit Transpose memory in FreqOp or IDCT input.
    // IDCT architecture implemented explicitly handles "Input is Transposed".
    
    freq_op_unit_baseline #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH),
        .PPC(PPC) 
        // Need parameters for Fixed Point?
        // .INVLAMBDA_WIDTH(32), .FRAC_BITS(20), .OUT_WIDTH(16) are default in module.
        // Assuming defaults match our needs.
    ) u_freq_op (
        .clk(clk),
        .rst(rst),
        .in_valid(dct_valid),
        .in_pixels(dct_pixels),
        .in_frame_start(dct_frame_start),
        .out_valid(freq_valid),
        .out_pixels(freq_pixels),
        .out_frame_start(freq_frame_start)
    );
    
    // 4. IDCT-2D Unit (Baseline)
    idct2d_unit_baseline #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH),
        .PPC(PPC)
    ) u_idct (
        .clk(clk),
        .rst(rst),
        .in_valid(freq_valid),
        .in_pixels(freq_pixels),
        .in_frame_start(freq_frame_start),
        .out_valid(out_valid),
        .out_pixels(out_pixels),
        .out_frame_start(out_frame_start)
    );
    
    // DEBUG MONITOR
    reg [31:0] cyc_cnt;
    always @(posedge clk) begin
        if (rst) cyc_cnt <= 0;
        else cyc_cnt <= cyc_cnt + 1;
        
        if (gamma_valid && cyc_cnt % 1000 == 0) $display("DEBUG TOP: Gamma Valid at %d", cyc_cnt);
        if (dct_valid && cyc_cnt % 1000 == 0) $display("DEBUG TOP: DCT Valid at %d", cyc_cnt);
        if (freq_valid && cyc_cnt % 1000 == 0) $display("DEBUG TOP: FreqOps Valid at %d", cyc_cnt);
        if (out_valid && cyc_cnt % 1000 == 0) $display("DEBUG TOP: IDCT Valid at %d", cyc_cnt);
        
        // Check frame starts
        if (gamma_frame_start) $display("DEBUG TOP: Gamma Frame Start at %d", cyc_cnt);
        if (dct_frame_start) $display("DEBUG TOP: DCT Frame Start at %d", cyc_cnt);
        if (freq_frame_start) $display("DEBUG TOP: Freq Frame Start at %d", cyc_cnt);
        if (out_frame_start) $display("DEBUG TOP: IDCT Frame Start at %d", cyc_cnt);
    end

endmodule
