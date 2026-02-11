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

    // Need current coordinates for the *incoming* pixel to generate address
    // Since freq_m/n update for the *next* cycle, we need the *current* values.
    // Actually, logic above updates at posedge. So for the current posedge, 
    // we should use the values *before* update?
    // Let's use combinatorial next or register alignment.
    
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
    
    // For address generation in cycle 0:
    // If frame_start, addr is 0..PPC-1.
    // If not, addr is cur_m*N + cur_n.
    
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
    // Infer ROM. 
    // Size N*N. 
    // We need PPC read ports. 
    // If PPC is small (2), dual port BRAM is fine.
    // If PPC is large, synthesis might duplicate RAMs.
    
    (* rom_style = "block" *)
    reg signed [INVLAMBDA_WIDTH-1:0] rom [0:N*N-1];
    
    initial begin
        $readmemh("invlambda.mem", rom);
    end
    
    // Pipeline Stage 1 Loop
    reg signed [INVLAMBDA_WIDTH-1:0] inv_lambda_s1 [0:PPC-1];
    reg signed [DATA_WIDTH-1:0]      gamma_s1      [0:PPC-1];
    reg                              valid_s1;
    reg                              frame_start_s1;
    
    integer g;
    always @(posedge clk) begin
        if (in_valid) begin
            for (g = 0; g < PPC; g = g + 1) begin
                // Address: (m * N) + n + g
                // Assuming N is power of 2, m*N is shift.
                inv_lambda_s1[g] <= rom[{m_wire, n_wire} + g]; 
                
                // Pack input into array for ease
                gamma_s1[g]      <= in_pixels[(g+1)*DATA_WIDTH-1 -: DATA_WIDTH];
            end
        end
        valid_s1       <= in_valid;
        frame_start_s1 <= in_frame_start;
        
        if (rst) valid_s1 <= 0;
    end
    
    // =========================================================================
    // 3. Multiplication & Scaling
    // =========================================================================
    
    // Pipeline Stage 2: Multiply
    reg signed [DATA_WIDTH + INVLAMBDA_WIDTH - 1 : 0] prod_s2 [0:PPC-1];
    reg                              valid_s2;
    reg                              frame_start_s2;
    
    reg [31:0] cyc_cnt;
    always @(posedge clk) if (rst) cyc_cnt <= 0; else cyc_cnt <= cyc_cnt + 1;

    integer f_debug;
    initial begin
        f_debug = $fopen("debug_rtl.log", "w");
    end

    // Debug Reset
    always @(posedge clk) begin
        if (rst && in_valid) $display("RTL ERROR: in_valid asserted while rst is active!");
    end

    // Multiplication & Debug
    always @(posedge clk) begin
        for (g = 0; g < PPC; g = g + 1) begin
             prod_s2[g] <= gamma_s1[g] * inv_lambda_s1[g];
        end
        valid_s2       <= valid_s1;
        frame_start_s2 <= frame_start_s1;
        
        if (valid_s1) begin
             if (frame_start_s1 || (cyc_cnt < 200)) begin
                $fdisplay(f_debug, "RTL DEBUG [%0d]: valid_s1=1 frame_start_s1=%b", cyc_cnt, frame_start_s1);
                $fdisplay(f_debug, "Lane 0 Addr (Last Cycle): m=%d n=%d Addr=%d", 
                    frame_start_s1 ? 0 : cur_m, 
                    frame_start_s1 ? 0 : cur_n, 
                    (frame_start_s1 ? 0 : (cur_m*N + cur_n)) + 0);
                $fdisplay(f_debug, "Lane 0: Gamma=%h (%d) InvLambda=%h (%d) Prod=%h", 
                    gamma_s1[0], gamma_s1[0], inv_lambda_s1[0], inv_lambda_s1[0],
                    gamma_s1[0] * inv_lambda_s1[0]);
             end
        end
        
        if (rst) begin
            valid_s2 <= 0;
            for (g=0; g<PPC; g=g+1) gamma_s1[g] <= 0;
        end
    end
    
    // Pipeline Stage 3: Shift, Round & Saturate
    // Output is Q(OUT_WIDTH).
    // Prod is Q(Gamma_Frac + InvLambda_Frac).
    // InvLambda is Q12.20 (Frac=20).
    // Gamma is Q3.13 (Frac=13) (Assumption).
    // Total Frac = 33.
    // We want Output Q3.13 (Frac=13).
    // Shift Right assumed FRAC_BITS (parameter 20).
    // Wait. If Gamma has X frac bits, and Inv has Y. Prod has X+Y.
    // If output needs X frac bits. Shift by Y.
    // Parameter FRAC_BITS = 20 (InvLambda fractional bits).
    // So shifting by 20 preserves Gamma's scale. Correct.
    
    reg signed [OUT_WIDTH-1:0]       pixel_s3 [0:PPC-1];
    reg                              valid_s3;
    reg                              frame_start_s3;
    
    reg signed [DATA_WIDTH + INVLAMBDA_WIDTH - 1 : 0] rounded;
    
    always @(posedge clk) begin
        for (g = 0; g < PPC; g = g + 1) begin
            // Rounding: Add 1 << (FRAC_BITS - 1)
            rounded = prod_s2[g] + (1 << (FRAC_BITS - 1));
            // Shift
            rounded = rounded >>> FRAC_BITS;
            
            // Saturation
            if (rounded >  (1 << (OUT_WIDTH-1)) - 1) 
                pixel_s3[g] <= (1 << (OUT_WIDTH-1)) - 1;
            else if (rounded < -(1 << (OUT_WIDTH-1))) 
                pixel_s3[g] <= -(1 << (OUT_WIDTH-1));
            else 
                pixel_s3[g] <= rounded[OUT_WIDTH-1:0];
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
