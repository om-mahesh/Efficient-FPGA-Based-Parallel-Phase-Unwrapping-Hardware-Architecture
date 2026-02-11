`timescale 1ns / 1ps

module tb_freq_op;

    // Parameters
    parameter N = 128;
    parameter DATA_WIDTH = 16;
    parameter PPC = 2; // Testing with PPC=2
    parameter INVLAMBDA_WIDTH = 32;
    parameter FRAC_BITS = 20;
    parameter OUT_WIDTH = 16;
    
    // Signals
    reg clk;
    reg rst;
    
    reg in_valid;
    reg [PPC*DATA_WIDTH-1:0] in_pixels;
    reg in_frame_start;
    
    wire out_valid;
    wire [PPC*OUT_WIDTH-1:0] out_pixels;
    wire out_frame_start;
    
    // File Handles
    integer f_in, f_out, scan_res;
    
    // Clock Generation
    always #5 clk = ~clk; // 100MHz
    
    // DUT
    freq_op_unit_baseline #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH),
        .PPC(PPC),
        .INVLAMBDA_WIDTH(INVLAMBDA_WIDTH),
        .FRAC_BITS(FRAC_BITS),
        .OUT_WIDTH(OUT_WIDTH)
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
    
    // Input/Output Memories
    reg signed [DATA_WIDTH-1:0] mem_in [0:N*N-1];
    
    initial begin
        // Init
        clk = 0;
        rst = 1;
        in_valid = 0;
        in_pixels = 0;
        in_frame_start = 0;
        
        // Open Files
        f_in = $fopen("gamma_input.mem", "r");
        if (f_in == 0) begin
            $display("Error: Could not open gamma_input.mem");
            $finish;
        end
        f_out = $fopen("phi_output.mem", "w");
        
        // Load Input
        $readmemh("gamma_input.mem", mem_in);
        
        // Reset
        #100;
        rst = 0;
        #100;
        
        // Drive Input
        $display("TB DEBUG: First Pixel from Mem = %h", mem_in[0]);
        drive_frame();
        
        // Wait for pipeline drain
        repeat(100) @(posedge clk);
        
        $fclose(f_in);
        $fclose(f_out);
        $display("Simulation Complete.");
        $finish;
    end
    
    task drive_frame;
        integer i, k;
        reg [PPC*DATA_WIDTH-1:0] packed_pix;
        begin
            $display("TB DEBUG: calling drive_frame at %t", $time);
            $display("Driving Frame...");
            for (i = 0; i < N*N; i = i + PPC) begin
                in_valid = 1;
                if (i == 0) begin
                     in_frame_start = 1;
                     $display("TB DEBUG: Asserting in_frame_start at %t", $time);
                end else in_frame_start = 0;
                
                // Pack PPC pixels
                packed_pix = 0;
                for (k = 0; k < PPC; k = k + 1) begin
                    packed_pix[(k+1)*DATA_WIDTH-1 -: DATA_WIDTH] = mem_in[i+k];
                end
                if (i < 4) $display("TB DEBUG: Driving i=%d Pixels=%h (Low=%h)", i, packed_pix, mem_in[i]);
                in_pixels = packed_pix;
                
                @(posedge clk);
            end
            in_valid = 0;
            in_pixels = 0;
            in_frame_start = 0;
        end
    endtask
    
    // Monitor Output
    always @(negedge clk) begin
        if (out_valid) begin
            // Write to file
            for (integer k = 0; k < PPC; k = k + 1) begin
                $fdisplay(f_out, "%h", out_pixels[(k+1)*OUT_WIDTH-1 -: OUT_WIDTH]); 
            end
        end
    end

endmodule
