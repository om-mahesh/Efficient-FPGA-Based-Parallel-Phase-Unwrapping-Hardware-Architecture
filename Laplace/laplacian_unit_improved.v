`timescale 1ns / 1ps

module laplacian_unit_improved #(
    parameter N = 128,
    parameter DATA_WIDTH = 16,
    parameter PPC = 2,
    parameter PI_VAL = 12868,
    parameter TWO_PI_VAL = 25736
)(
    input  wire                            clk,
    input  wire                            rst,
    input  wire                            in_valid,
    input  wire [PPC*DATA_WIDTH-1:0]       in_pixels,   // {P_k, ... P_0}
    input  wire                            in_frame_start,

    output reg                             out_valid,
    output reg [PPC*DATA_WIDTH-1:0]        out_pixels,  // {Gam_k, ... Gam_0}
    output reg                             out_frame_start
);

    // Buffer Depth (Rows are processed in N/PPC cycles)
    localparam DEPTH = N / PPC;
    
    // Internal Signals
    wire [DATA_WIDTH-1:0] in_pixel_lane [0:PPC-1];
    
    // Unpack input
    genvar g;
    generate
        for (g=0; g<PPC; g=g+1) begin : unpack_in
            assign in_pixel_lane[g] = in_pixels[(g+1)*DATA_WIDTH-1 : g*DATA_WIDTH];
        end
    endgenerate

    // ========================================================================
    // 1. Shift Register 1: Psi (Depth N/PPC)
    // ========================================================================
    
    reg [PPC*DATA_WIDTH-1:0] shift_reg_psi [0:DEPTH-1];
    integer k;
    
    always @(posedge clk) begin
        if (rst) begin
            for (k=0; k<DEPTH; k=k+1) shift_reg_psi[k] <= 0;
        end else if (in_valid) begin
            for (k=DEPTH-1; k>0; k=k-1) shift_reg_psi[k] <= shift_reg_psi[k-1];
            shift_reg_psi[0] <= in_pixels;
        end
    end
    
    wire [DATA_WIDTH-1:0] psi_center [0:PPC-1];
    wire [DATA_WIDTH-1:0] psi_right_neighbor [0:PPC-1];
    
    // Center is at max delay (Tap DEPTH-1)
    wire [PPC*DATA_WIDTH-1:0] vec_center = shift_reg_psi[DEPTH-1];
    // Right is at delay DEPTH-1 (Tap DEPTH-2)
    wire [PPC*DATA_WIDTH-1:0] vec_right_block = shift_reg_psi[DEPTH-2];
    
    // Extract per lane
    generate
        for (g=0; g<PPC; g=g+1) begin : extract_psi
            assign psi_center[g] = vec_center[(g+1)*DATA_WIDTH-1 : g*DATA_WIDTH];
            
            if (g < PPC-1) begin
                assign psi_right_neighbor[g] = vec_center[(g+2)*DATA_WIDTH-1 : (g+1)*DATA_WIDTH];
            end else begin
                assign psi_right_neighbor[g] = vec_right_block[DATA_WIDTH-1 : 0];
            end
        end
    endgenerate

    // ========================================================================
    // 2. AGU & Control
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
            if (startup_cnt < DEPTH-2) begin // CHANGED -2 to align with Data 0
                startup_cnt <= startup_cnt + 1;
                op_valid <= 0;
            end else begin
                op_valid <= 1;
                // Increment op coords
                // Only increment if we were valid in previous cycle OR we have just started?
                // Wait. op_j starts at 0.
                // With op_valid <= 1, we are now valid.
                // If we increment NOW, op_j becomes 2 (for next cycle).
                // So First Valid Output has op_j=0?
                // Register update: op_j (0) -> op_j (2).
                // op_j register output at next cycle is 2.
                // op_valid register output at next cycle is 1.
                // So First valid cycle has op_j=2? NO.
                // We want First Valid Cycle to have op_j=0.
                // If op_valid logic is `else op_valid <= 1`.
                // Then at next cycle, op_valid=1.
                // We want op_j to BE 0.
                // Since op_j reset to 0. It is 0.
                // So we should NOT increment op_j in the cycle `op_valid` BECOMES 1.
                // We should increment only if `op_valid` WAS 1.
                
                if (op_valid) begin 
                    if (op_j >= N-PPC) begin 
                        op_j <= 0;
                        op_i <= op_i + 1;
                    end else begin
                        op_j <= op_j + PPC;
                    end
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
    
    // ========================================================================
    // 3. Logic Lanes
    // ========================================================================
    
    wire [DATA_WIDTH-1:0] dx_raw [0:PPC-1];
    wire [DATA_WIDTH-1:0] dy_raw [0:PPC-1];
    wire [DATA_WIDTH-1:0] dx_curr [0:PPC-1];
    wire [DATA_WIDTH-1:0] dy_curr [0:PPC-1];
    reg  [DATA_WIDTH-1:0] dx_curr_masked [0:PPC-1];
    reg  [DATA_WIDTH-1:0] dy_curr_masked [0:PPC-1];
    
    generate
        for (g=0; g<PPC; g=g+1) begin : lanes
            // Calculate Diffs
            assign dx_raw[g] = in_pixel_lane[g] - psi_center[g];
            assign dy_raw[g] = psi_right_neighbor[g] - psi_center[g];
            
            // Wrappers
            phase_wrapper #(.DATA_WIDTH(DATA_WIDTH), .PI_VAL(PI_VAL), .TWO_PI_VAL(TWO_PI_VAL))
                wx (.diff_in(dx_raw[g]), .diff_wrapped(dx_curr[g]));
            phase_wrapper #(.DATA_WIDTH(DATA_WIDTH), .PI_VAL(PI_VAL), .TWO_PI_VAL(TWO_PI_VAL))
                wy (.diff_in(dy_raw[g]), .diff_wrapped(dy_curr[g]));
                
            // Boundary Masks (Combinational)
            always @(*) begin
                // Row End 
                if (op_i == N-1) dx_curr_masked[g] = 0; else dx_curr_masked[g] = dx_curr[g];
                
                // Col End
                if (op_j + g == N-1) dy_curr_masked[g] = 0; else dy_curr_masked[g] = dy_curr[g];
            end
        end
    endgenerate

    // ========================================================================
    // 4. Reuse Logic
    // ========================================================================
    
    // Store dx_curr_masked vector for Vertical Reuse (Row Buffer)
    // Depth DEPTH.
    reg [PPC*DATA_WIDTH-1:0] shift_reg_dx [0:DEPTH-1];
    
    wire [PPC*DATA_WIDTH-1:0] dx_vec_packed;
    generate
        for (g=0; g<PPC; g=g+1) assign dx_vec_packed[(g+1)*DATA_WIDTH-1 : g*DATA_WIDTH] = dx_curr_masked[g];
    endgenerate
    
    always @(posedge clk) begin
        if (rst) begin
            for (k=0; k<DEPTH; k=k+1) shift_reg_dx[k] <= 0;
        end else if (in_valid) begin
             for (k=DEPTH-1; k>0; k=k-1) shift_reg_dx[k] <= shift_reg_dx[k-1];
             shift_reg_dx[0] <= dx_vec_packed;
        end
    end
    
    // Retrieve dx_prev_row
    wire [PPC*DATA_WIDTH-1:0] vec_dx_prev = shift_reg_dx[DEPTH-1];
    
    // Store dy for Horizontal Reuse (Register 1 cycle for next chunk)
    reg [DATA_WIDTH-1:0] dy_last_lane_delay;
    always @(posedge clk) begin
        if (rst) dy_last_lane_delay <= 0;
        else if (in_valid) dy_last_lane_delay <= dy_curr_masked[PPC-1];
    end
    
    // Assemble dy_prev_col
    reg [DATA_WIDTH-1:0] dy_prev_col [0:PPC-1];
    integer m_idx;
    always @(*) begin
        dy_prev_col[0] = dy_last_lane_delay;
        for (m_idx=1; m_idx<PPC; m_idx=m_idx+1) begin
            dy_prev_col[m_idx] = dy_curr_masked[m_idx-1];
        end
    end

    // Boundary conditions for Prev terms
    reg [DATA_WIDTH-1:0] dx_prev_masked [0:PPC-1];
    reg [DATA_WIDTH-1:0] dy_prev_masked [0:PPC-1];
    
    generate
        for (g=0; g<PPC; g=g+1) begin : mask_prev
             always @(*) begin
                 // Dx Prev: Row above. If i=0, 0.
                 if (op_i == 0) dx_prev_masked[g] = 0; 
                 else dx_prev_masked[g] = vec_dx_prev[(g+1)*DATA_WIDTH-1 : g*DATA_WIDTH];
                 
                 // Dy Prev: Col left. If effective j=0, 0.
                 if ((op_j + g) == 0) dy_prev_masked[g] = 0;
                 else dy_prev_masked[g] = dy_prev_col[g];
             end
        end
    endgenerate

    // ========================================================================
    // 5. Final Calculation
    // ========================================================================
    
    wire [DATA_WIDTH-1:0] gam_comb [0:PPC-1];
    generate
        for (g=0; g<PPC; g=g+1) begin : calc_gamma
            assign gam_comb[g] = dx_curr_masked[g] - dx_prev_masked[g] + dy_curr_masked[g] - dy_prev_masked[g];
        end
    endgenerate
    
    // Pack Output
    always @(posedge clk) begin
        if (rst) begin
            out_valid <= 0;
            out_pixels <= 0;
            out_frame_start <= 0;
        end else begin
            out_valid <= op_valid;
            
             out_pixels[DATA_WIDTH-1 : 0] <= gam_comb[0]; 
             if (PPC > 1) out_pixels[2*DATA_WIDTH-1 : DATA_WIDTH] <= gam_comb[1];
             if (PPC > 2) out_pixels[3*DATA_WIDTH-1 : 2*DATA_WIDTH] <= gam_comb[2];
             if (PPC > 3) out_pixels[4*DATA_WIDTH-1 : 3*DATA_WIDTH] <= gam_comb[3];
            
            if (op_valid && op_i==0 && op_j==0) out_frame_start <= 1;
            else out_frame_start <= 0;
            

        end
    end

endmodule
