`timescale 1ns / 1ps

module freq_op_unit_baseline #(
    parameter N = 128,
    parameter DATA_WIDTH = 16,
    parameter PPC = 2,
    parameter INVLAMBDA_WIDTH = 32,
    parameter FRAC_BITS = 20,
    parameter OUT_WIDTH = 16
)(
    input  wire                            clk,
    input  wire                            rst,

    // Input: Gamma[m,n] from DCT, raster order
    input  wire                            in_valid,
    input  wire [PPC*DATA_WIDTH-1:0]       in_pixels,
    input  wire                            in_frame_start,

    // Output: Phi[m,n], same order
    output reg                             out_valid,
    output reg [PPC*OUT_WIDTH-1:0]         out_pixels,
    output reg                             out_frame_start
);

    // =========================================================================
    // 1. Coordinate Generation
    // =========================================================================
    reg [$clog2(N)-1:0] freq_m;
    reg [$clog2(N)-1:0] freq_n;
    
    always @(posedge clk) begin
        if (rst) begin
            freq_m <= 0;
            freq_n <= 0;
        end else if (in_valid) begin
            if (in_frame_start) begin
                freq_m <= 0;
                freq_n <= PPC; // Next cycle will be PPC
                // Current cycle is 0..PPC-1
            end else begin
                if (freq_n == N - PPC) begin
                    freq_n <= 0;
                    freq_m <= freq_m + 1; // Logic assumes N is multiple of PPC
                end else begin
                    freq_n <= freq_n + PPC;
                end
            end
        end
    end

    // Standard approach: Use counters that track current state.
    reg [$clog2(N)-1:0] cur_m;
    reg [$clog2(N)-1:0] cur_n;
    
    always @(posedge clk) begin
        if (rst) begin
             cur_m <= 0;
             cur_n <= 0;
        end else if (in_valid) begin
            if (in_frame_start) begin
                cur_m <= 0;
                cur_n <= PPC; // Next
            end else begin
                 // Same as above
                 if (cur_n == N - PPC) begin
                    cur_n <= 0;
                    cur_m <= cur_m + 1;
                end else begin
                    cur_n <= cur_n + PPC;
                end
            end
        end
    end
    
    // Wire signals for current cycle coordinates
    reg [$clog2(N)-1:0] m_wire;
    reg [$clog2(N)-1:0] n_wire;
    
    always @(*) begin
        if (in_frame_start) begin
            m_wire = 0;
            n_wire = 0;
        end else begin
            m_wire = cur_m;
            n_wire = cur_n;
        end
    end

    // =========================================================================
    // 2. ROM / LUT
    // =========================================================================
    
    (* rom_style = "block" *)
    reg signed [INVLAMBDA_WIDTH-1:0] rom [0:N*N-1];
    
    initial begin
        // Use absolute path for OpenLane
        $readmemh("/openlane/designs/phase_unwrap_frontend/src/invlambda.mem", rom);
    end
    
    // Pipeline Stage 1 Loop
    reg signed [INVLAMBDA_WIDTH-1:0] inv_lambda_s1 [0:PPC-1];
    reg signed [DATA_WIDTH-1:0]      gamma_s1      [0:PPC-1];
    reg                              valid_s1;
    reg                              frame_start_s1;
    
    integer g1;
    always @(posedge clk) begin
        if (in_valid) begin
            for (g1 = 0; g1 < PPC; g1 = g1 + 1) begin
                // Address: (m * N) + n + g
                inv_lambda_s1[g1] <= rom[{m_wire, n_wire} + g1]; 
                
                // Pack input into array for ease
                gamma_s1[g1]      <= in_pixels[(g1+1)*DATA_WIDTH-1 -: DATA_WIDTH];
            end
        end
        valid_s1       <= in_valid;
        frame_start_s1 <= in_frame_start;
        
        if (rst) begin
            valid_s1 <= 0;
            for (g1=0; g1<PPC; g1=g1+1) gamma_s1[g1] <= 0;
        end
    end
    
    // =========================================================================
    // 3. Multiplication & Scaling
    // =========================================================================
    
    // Pipeline Stage 2: Multiply
    reg signed [DATA_WIDTH + INVLAMBDA_WIDTH - 1 : 0] prod_s2 [0:PPC-1];
    reg                              valid_s2;
    reg                              frame_start_s2;
    
    // REMOVED $fopen and debug logic for Synthesis

    // Multiplication & Debug
    integer g2;
    always @(posedge clk) begin
        for (g2 = 0; g2 < PPC; g2 = g2 + 1) begin
             prod_s2[g2] <= gamma_s1[g2] * inv_lambda_s1[g2];
        end
        valid_s2       <= valid_s1;
        frame_start_s2 <= frame_start_s1;
        
        // Debug display removed
        
        if (rst) begin
            valid_s2 <= 0;
            // gamma_s1 reset removed from here, handled in Stage 1 block
        end
    end
    
    // Pipeline Stage 3: Shift, Round & Saturate
    
    reg signed [OUT_WIDTH-1:0]       pixel_s3 [0:PPC-1];
    reg                              valid_s3;
    reg                              frame_start_s3;
    
    integer g3;
    always @(posedge clk) begin
        for (g3 = 0; g3 < PPC; g3 = g3 + 1) begin
            // Rounding and Saturation Logic
            // We use an intermediate logical calculation then register it (NBS)
            // to avoid blocking assignments in sequential block.
            begin : rounding_blk
                reg signed [DATA_WIDTH + INVLAMBDA_WIDTH - 1 : 0] tmp_rounded;
                
                // Calc
                tmp_rounded = (prod_s2[g3] + (1 << (FRAC_BITS - 1))) >>> FRAC_BITS;
                
                // Saturate & Assign
                if (tmp_rounded >  (1 << (OUT_WIDTH-1)) - 1) 
                    pixel_s3[g3] <= (1 << (OUT_WIDTH-1)) - 1;
                else if (tmp_rounded < -(1 << (OUT_WIDTH-1))) 
                    pixel_s3[g3] <= -(1 << (OUT_WIDTH-1));
                else 
                    pixel_s3[g3] <= tmp_rounded[OUT_WIDTH-1:0];
            end
        end
        valid_s3       <= valid_s2;
        frame_start_s3 <= frame_start_s2;
        
        if (rst) valid_s3 <= 0;
    end
    
    // 4. Output Packing
    // =========================================================================
    integer k;
    reg [PPC*OUT_WIDTH-1:0] out_pixels_wire;
    
    always @(*) begin
        out_pixels_wire = 0;
        for (k = 0; k < PPC; k = k + 1) begin
            out_pixels_wire[(k+1)*OUT_WIDTH-1 -: OUT_WIDTH] = pixel_s3[k];
        end
    end
    
    always @(posedge clk) begin
        out_valid       <= valid_s3;
        out_frame_start <= frame_start_s3;
        out_pixels      <= out_pixels_wire;
        if (rst) out_valid <= 0;
    end

endmodule
