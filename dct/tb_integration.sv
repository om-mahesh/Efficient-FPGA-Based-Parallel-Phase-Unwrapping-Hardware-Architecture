`timescale 1ns / 1ps

module tb_integration;

    // Parameters
    parameter N = 128;
    parameter DATA_WIDTH = 16;
    parameter PPC = 2; // Pixels Per Clock
    
    // Clock and Reset
    reg clk;
    reg rst;
    
    // Laplacian Inputs
    reg             in_valid;
    reg [PPC*DATA_WIDTH-1:0] in_pixels;
    reg             in_frame_start;
    
    // Intermediate Signals (Laplacian -> DCT)
    wire            mid_valid;
    wire [PPC*DATA_WIDTH-1:0] mid_pixels;
    wire            mid_frame_start;
    
    // DCT Outputs
    wire            out_valid;
    wire [PPC*DATA_WIDTH-1:0] out_pixels;
    wire            out_frame_start;
    
    // File Handles
    integer f_in, f_out;
    integer scan_res;
    integer i;
    
    // Clock Generation
    initial clk = 0;
    always #5 clk = ~clk; // 100MHz
    
    // -------------------------------------------------------------------------
    // DUT INSTANTIATION
    // -------------------------------------------------------------------------
    
    // 1. Laplacian Unit (Improved/Parallel)
    laplacian_unit_improved #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH),
        .PPC(PPC)
    ) u_laplace (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_pixels(in_pixels),
        .in_frame_start(in_frame_start),
        .out_valid(mid_valid),
        .out_pixels(mid_pixels),
        .out_frame_start(mid_frame_start)
    );
    
    // 2. DCT Unit (Baseline)
    dct2d_unit_baseline #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH),
        .PPC(PPC)
    ) u_dct (
        .clk(clk),
        .rst(rst),
        .in_valid(mid_valid),
        .in_pixels(mid_pixels),
        .in_frame_start(mid_frame_start),
        .out_valid(out_valid),
        .out_pixels(out_pixels),
        .out_frame_start(out_frame_start)
    );

    // -------------------------------------------------------------------------
    // TEST STIMULUS
    // -------------------------------------------------------------------------
    initial begin
        rst = 1;
        in_valid = 0;
        in_frame_start = 0;
        in_pixels = 0;
        
        // Reset Pulse
        #100;
        rst = 0;
        #20;
        
        // Open Output File
        f_out = $fopen("output_integration.mem", "w");
        
        // Open Input File
        // We expect input_integration.mem to contain N*N pixels.
        // Format: Hex, 1 pixel per line? Or PPC pixels?
        // Let's assume standard 1 pixel per line in file, we pack them.
        f_in = $fopen("input_integration.mem", "r");
        if (f_in == 0) begin
            $display("Error: Could not open input_integration.mem");
            $finish;
        end
        
        $display("Starting Integration Test...");
        
        // Drive Input
        // PPC=2. We read 2 lines from file per clock.
        // Also wait for mid_valid to trigger DCT if needed? No, purely pipelined.
        
        @(posedge clk);
        in_frame_start = 1;
        
        // Read loop
        // We assume file has N*N lines.
        // If file short, scan warning.
        
        for (i = 0; i < (N*N)/PPC; i = i + 1) begin
            reg [DATA_WIDTH-1:0] p0, p1;
            
            // Read next 2 pixels
            // Assuming file is text hex: 
            // 00AB
            // 00CD
            // ...
            scan_res = $fscanf(f_in, "%h\n", p0);
            scan_res = $fscanf(f_in, "%h\n", p1);
            
            in_pixels[DATA_WIDTH-1:0] = p0;
            in_pixels[2*DATA_WIDTH-1:DATA_WIDTH] = p1;
            
            in_valid = 1;
            @(posedge clk);
            in_frame_start = 0; // Only high for first cycle
        end
        
        // FLUSH PIPELINE (Laplacian Unit requires in_valid to shift)
        // Depth is N/PPC = 64. We add safety margin.
        in_pixels = 0;
        in_frame_start = 0;
        repeat(70) begin
            in_valid = 1;
            @(posedge clk);
        end
        
        in_valid = 0;
        in_pixels = 0;
        $fclose(f_in);
        
        $display("Input Stream Complete. Waiting for output...");
        
        // Monitor Valid Signals
        fork
            forever @(posedge clk) begin
                if (mid_valid) $display("TIME %t: MID VALID (Laplace Out)", $time);
                if (out_valid) $display("TIME %t: OUT VALID (DCT Out)", $time);
            end
        join_none
        
        // Wait for processing
        // Latency = Laplace Latency + DCT Row + DCT Col.
        // DCT is slow (~32k cycles per frame).
        // Timeout after 200,000 cycles
        repeat(200000) begin
            @(posedge clk);
        end
        
        $display("Timeout waiting for completion.");
        $fclose(f_out);
        $finish;
    end
    
    // -------------------------------------------------------------------------
    // OUTPUT CAPTURE
    // -------------------------------------------------------------------------
    // Capture valid output pixels to file
    always @(posedge clk) begin
        if (out_valid) begin
            $fdisplay(f_out, "%h", out_pixels[DATA_WIDTH-1:0]);
            if (PPC > 1) $fdisplay(f_out, "%h", out_pixels[2*DATA_WIDTH-1:DATA_WIDTH]);
        end
    end

endmodule
