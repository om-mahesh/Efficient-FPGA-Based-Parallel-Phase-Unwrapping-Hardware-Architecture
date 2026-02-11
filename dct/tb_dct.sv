`timescale 1ns / 1ps

module tb_dct;

    parameter N = 128;
    parameter DATA_WIDTH = 16;
    parameter PPC = 2; // Testing Baseline with PPC=2 interface
    
    reg clk;
    reg rst;
    
    // Inputs
    reg in_valid;
    reg [PPC*DATA_WIDTH-1:0] in_pixels;
    reg in_frame_start;
    
    // Outputs
    wire out_valid;
    wire [PPC*DATA_WIDTH-1:0] out_pixels;
    wire out_frame_start;
    
    // DUT
    dct2d_unit_baseline #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH),
        .PPC(PPC)
    ) dut (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_pixels(in_pixels),
        .in_frame_start(in_frame_start),
        .out_valid(out_valid),
        .out_pixels(out_pixels),
        .out_frame_start(out_frame_start)
    );
    
    // Files
    integer f_in, f_out;
    integer i, j;
    reg [DATA_WIDTH-1:0] mem_in [0:N*N-1];
    
    // Clock
    always #5 clk = ~clk; // 100MHz
    
    initial begin
        clk = 0;
        rst = 1;
        in_valid = 0;
        in_pixels = 0;
        in_frame_start = 0;
        
        // Load Data
        $readmemh("gamma_input.mem", mem_in);
        f_out = $fopen("dct_output.mem", "w");
        
        #100;
        rst = 0;
        #20;
        
        // Stream Input
        // Raster order, PPC=2
        $display("Starting Stream...");
        in_frame_start = 1;
        
        for (i=0; i < (N*N)/PPC; i=i+1) begin
             // Pack 2 pixels
             // Pixel 2*i and 2*i+1
             // Note: Little Endian packing usually [Low, High] or [1, 0]?
             // Baseline used: [DATA-1:0] is index 0. [2*DATA:DATA] is index 1.
             in_pixels[DATA_WIDTH-1 : 0] = mem_in[i*2];
             in_pixels[2*DATA_WIDTH-1 : DATA_WIDTH] = mem_in[i*2+1];
             
             in_valid = 1;
             
             @(posedge clk);
             in_frame_start = 0; // Pulse only
        end
        
        in_valid = 0;
        $display("Input Done. Waiting for processing...");
        
        // Wait for outputs
        // Timeout 
        repeat(1000000) @(posedge clk) begin
             if (out_valid) begin
                 // Capture
                 // Write hex
                 $fwrite(f_out, "%04x\n", out_pixels[DATA_WIDTH-1:0]);
                 $fwrite(f_out, "%04x\n", out_pixels[2*DATA_WIDTH-1:DATA_WIDTH]);
             end
        end
        
        $display("Timeout or Done.");
        $fclose(f_out);
        $finish;
    end

endmodule
