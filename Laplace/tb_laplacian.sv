`timescale 1ns / 1ps

module tb_laplacian;

    // Parameters
    parameter N = 128; // Must match Python script
    parameter DATA_WIDTH = 16;
    parameter PPC = 2; // Pixels per Cycle for Improved
    
    // Clock and Reset
    reg clk;
    reg rst;
    
    // Signals
    reg [DATA_WIDTH-1:0] test_image [0:N*N-1];
    reg [DATA_WIDTH-1:0] golden_ref [0:N*N-1];
    
    // Baseline Interface
    reg b_in_valid;
    reg b_start;
    reg signed [DATA_WIDTH-1:0] b_in_pixel;
    wire b_out_valid;
    wire b_out_start;
    wire signed [DATA_WIDTH-1:0] b_out_pixel;
    
    // Improved Interface
    reg i_in_valid;
    reg i_start;
    reg [PPC*DATA_WIDTH-1:0] i_in_pixels;
    wire i_out_valid;
    wire i_out_start;
    wire [PPC*DATA_WIDTH-1:0] i_out_pixels;

    // Simulation Stats
    integer errors_baseline = 0;
    integer errors_improved = 0;
    integer output_cnt_baseline = 0;
    integer output_cnt_improved = 0;
    
    // Instantiation
    laplacian_unit_baseline #(
        .N(N), .DATA_WIDTH(DATA_WIDTH)
    ) dut_baseline (
        .clk(clk), .rst(rst),
        .in_valid(b_in_valid), .in_pixel(b_in_pixel), .in_frame_start(b_start),
        .out_valid(b_out_valid), .out_pixel(b_out_pixel), .out_frame_start(b_out_start)
    );
    
    laplacian_unit_improved #(
        .N(N), .DATA_WIDTH(DATA_WIDTH), .PPC(PPC)
    ) dut_improved (
        .clk(clk), .rst(rst),
        .in_valid(i_in_valid), .in_pixels(i_in_pixels), .in_frame_start(i_start),
        .out_valid(i_out_valid), .out_pixels(i_out_pixels), .out_frame_start(i_out_start)
    );

    // Clock Gen
    always #5 clk = ~clk; // 100MHz equivalent

    // Load Data
    initial begin
        $readmemh("input.mem", test_image);
        $readmemh("golden.mem", golden_ref);
        
        // DEBUG CHECK
        $display("TB DEBUG: Image[0]=%h, Image[1]=%h, Image[128]=%h", test_image[0], test_image[1], test_image[128]);
    end

    // Main Stimulus
    initial begin
        clk = 0; rst = 1;
        b_in_valid = 0; b_start = 0; b_in_pixel = 0;
        i_in_valid = 0; i_start = 0; i_in_pixels = 0;
        
        $dumpfile("laplacian.vcd");
        $dumpvars(0, tb_laplacian);
        
        #100;
        rst = 0;
        #20;
        
        $display("Starting Simulation for N=%d...", N);
        
        // Drive Baseline (1 pixel / clk)
        fork
            // Thread 1: Drive Baseline
            begin : thread_baseline
                integer k_b;
                @(posedge clk);
                for (k_b=0; k_b<N*N; k_b=k_b+1) begin
                    b_in_valid <= 1;
                    b_in_pixel <= test_image[k_b];
                    if (k_b==0) b_start <= 1; else b_start <= 0;
                    @(posedge clk);
                end
                b_in_valid <= 0; b_start <= 0;
                
                // FLUSH PIPELINE (Baseline need ~N cycles to push last row out)
                repeat(N+5) begin
                     @(posedge clk);
                     b_in_valid <= 1;
                     b_in_pixel <= 0;
                end
                b_in_valid <= 0;
            end
            
            // Thread 2: Drive Improved (PPC pixels / clk)
            begin : thread_improved
                integer k_i, m_i;
                @(posedge clk);
                // Improved needs to wait a bit or run in parallel
                for (k_i=0; k_i<N*N; k_i=k_i+PPC) begin
                    i_in_valid <= 1;
                    if (k_i==0) i_start <= 1; else i_start <= 0;
                    
                    // Pack inputs
                    for (m_i=0; m_i<PPC; m_i=m_i+1) begin
                         if (k_i+m_i < N*N)
                            i_in_pixels[(m_i+1)*DATA_WIDTH-1 -: DATA_WIDTH] <= test_image[k_i+m_i];
                         else
                            i_in_pixels[(m_i+1)*DATA_WIDTH-1 -: DATA_WIDTH] <= 0;
                    end
                    
                    @(posedge clk);
                end
                i_in_valid <= 0; i_start <= 0;
                
                // FLUSH PIPELINE (Improved needs ~N/PPC)
                repeat((N/PPC)+5) begin
                     @(posedge clk);
                     i_in_valid <= 1;
                     i_in_pixels <= 0;
                end
                i_in_valid <= 0;
            end
        join
        
        // Wait for pipeline to drain
        repeat(N*5) @(posedge clk);
        
        $display("Simulation Completed.");
        $display("Baseline Outputs: %d, Errors: %d", output_cnt_baseline, errors_baseline);
        $display("Improved Outputs: %d, Errors: %d", output_cnt_improved, errors_improved);
        
        if (errors_baseline == 0 && errors_improved == 0) 
            $display("SUCCESS: Both designs match golden reference.");
        else
            $display("FAILURE: Mismatches found.");
            
        $finish;
    end

    // File Handles
    integer f_base, f_imp;
    initial begin
        f_base = $fopen("output_baseline.mem", "w");
        f_imp  = $fopen("output_improved.mem", "w");
    end

    // Monitor Baseline
    integer b_idx = 0;
    always @(posedge clk) begin
        if (b_out_valid) begin
            $fwrite(f_base, "%04x\n", b_out_pixel & 16'hFFFF); // Write hex
            
            if (b_out_pixel !== golden_ref[b_idx]) begin
                if (errors_baseline < 10) 
                    $display("Mismatch Baseline @ %d: Got %h, Exp %h", b_idx, b_out_pixel, golden_ref[b_idx]);
                errors_baseline = errors_baseline + 1;
            end
            b_idx = b_idx + 1;
            output_cnt_baseline = output_cnt_baseline + 1;
        end
    end
    
    // Monitor Improved
    integer i_idx = 0;
    integer lane;
    reg signed [DATA_WIDTH-1:0] val_lane;
    reg signed [DATA_WIDTH-1:0] val_gold;
    
    always @(posedge clk) begin
        if (i_out_valid) begin
            for (lane=0; lane<PPC; lane=lane+1) begin
                if (i_idx + lane < N*N) begin
                    val_lane = i_out_pixels[(lane+1)*DATA_WIDTH-1 -: DATA_WIDTH];
                    val_gold = golden_ref[i_idx+lane];
                    
                    $fwrite(f_imp, "%04x\n", val_lane & 16'hFFFF); // Write hex
                    
                    if (val_lane !== val_gold) begin
                        if (errors_improved < 10) 
                            $display("Mismatch Improved @ %d: Got %h, Exp %h", i_idx+lane, val_lane, val_gold);
                        errors_improved = errors_improved + 1;
                    end
                    output_cnt_improved = output_cnt_improved + 1;
                end
            end
            i_idx = i_idx + PPC;
        end
    end

    final begin
        $fclose(f_base);
        $fclose(f_imp);
    end

endmodule
