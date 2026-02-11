`timescale 1ns/1ps

module tb_system;

    parameter N = 128;
    parameter DATA_WIDTH = 16;
    parameter PPC = 2; // Pixels per Clock

    reg clk;
    reg rst;

    // Input Interface
    reg in_valid;
    reg [PPC*DATA_WIDTH-1:0] in_pixels;
    reg in_frame_start;

    // Output Interface
    wire out_valid;
    wire [PPC*DATA_WIDTH-1:0] out_pixels;
    wire out_frame_start;

    // File Handles
    integer f_in;
    integer f_gamma, f_dct, f_freq, f_phi;
    integer f_timing;

    // Simulation Control
    integer start_time;
    integer time_gamma, time_dct, time_freq, time_phi;
    reg first_valid_in;

    // Input Buffer
    reg signed [DATA_WIDTH-1:0] mem_in [0:N*N-1];
    integer i, k;

    // DUT Instantiation
    phase_unwrap_frontend #(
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

    // Clock Generation
    always #5 clk = ~clk; // 100MHz

    // =========================================================================
    // Capture Intermediates & Timing
    // =========================================================================
    
    // Tap into hierarchical signals
    // Note: Depends on internal naming in phase_unwrap_frontend.v
    // Based on previous code:
    // Gamma -> dut.gamma_valid, dut.gamma_pixels
    // DCT   -> dut.dct_valid,   dut.dct_pixels
    // Freq  -> dut.freq_valid,  dut.freq_pixels
    
    initial begin
        f_gamma = $fopen("hw_gamma.mem", "w");
        f_dct   = $fopen("hw_dct.mem", "w");
        f_freq  = $fopen("hw_freq.mem", "w");
        f_phi   = $fopen("hw_phi.mem", "w");
        f_timing= $fopen("timing_full.log", "w");
        
        first_valid_in = 0;
        time_gamma = 0;
        time_dct = 0;
        time_freq = 0;
        time_phi = 0;
    end

    // Monitor Input Start Time
    always @(posedge clk) begin
        if (in_valid && !first_valid_in) begin
            start_time = $time;
            first_valid_in = 1;
            $display("DTO: Start Input at %t", $time);
        end
    end

    // Monitor Gamma
    always @(negedge clk) begin
        if (dut.gamma_valid) begin
            for (k=0; k<PPC; k=k+1) begin
                $fdisplay(f_gamma, "%h", dut.gamma_pixels[(k+1)*DATA_WIDTH-1 -: DATA_WIDTH]); // Hex signed
            end
            time_gamma = $time;
        end
    end

    // Monitor DCT
    always @(negedge clk) begin
        if (dut.dct_valid) begin
            for (k=0; k<PPC; k=k+1) begin
                $fdisplay(f_dct, "%h", dut.dct_pixels[(k+1)*DATA_WIDTH-1 -: DATA_WIDTH]);
            end
            time_dct = $time;
        end
    end

    // Monitor Freq
    always @(negedge clk) begin
        if (dut.freq_valid) begin
            for (k=0; k<PPC; k=k+1) begin
                $fdisplay(f_freq, "%h", dut.freq_pixels[(k+1)*DATA_WIDTH-1 -: DATA_WIDTH]);
            end
            time_freq = $time;
        end
    end

    // Monitor IDCT (Final Output)
    always @(negedge clk) begin
        if (out_valid) begin
            for (k=0; k<PPC; k=k+1) begin
                $fdisplay(f_phi, "%h", out_pixels[(k+1)*DATA_WIDTH-1 -: DATA_WIDTH]);
            end
            time_phi = $time;
        end
    end

    // =========================================================================
    // Simulation Flow
    // =========================================================================
    initial begin
        clk = 0;
        rst = 1;
        in_valid = 0;
        in_pixels = 0;
        in_frame_start = 0;

        // Load Input
        // Note: Run script will produce 'input_case.mem'
        $readmemh("input_case.mem", mem_in);

        #100;
        rst = 0;
        #100;

        // Drive Frame
        $display("TB: Driving Frame...");
        drive_frame();

        // Wait for drain (~300k cycles)
        $display("TB: Waiting for drain...");
        repeat(300000) @(posedge clk);

        // Report Timing
        $fdisplay(f_timing, "Start: %0d", start_time);
        $fdisplay(f_timing, "Last_Gamma: %0d", time_gamma);
        $fdisplay(f_timing, "Last_DCT: %0d", time_dct);
        $fdisplay(f_timing, "Last_Freq: %0d", time_freq);
        $fdisplay(f_timing, "Last_Phi: %0d", time_phi);
        
        // Cycles Calculation (10ns period)
        if (time_phi > start_time)
            $display("TB: Total Cycles = %0d", (time_phi - start_time)/10);
        else
            $display("TB: Simulation Timed Out or No Output.");

        $fclose(f_gamma);
        $fclose(f_dct);
        $fclose(f_freq);
        $fclose(f_phi);
        $fclose(f_timing);
        $finish;
    end

    task drive_frame;
        integer i, k;
        reg [PPC*DATA_WIDTH-1:0] packed_pix;
        begin
            for (i=0; i<N*N; i=i+PPC) begin
                in_valid = 1;
                in_frame_start = (i==0);
                
                packed_pix = 0;
                for (k=0; k<PPC; k=k+1) begin
                    packed_pix[(k+1)*DATA_WIDTH-1 -: DATA_WIDTH] = mem_in[i+k];
                end
                in_pixels = packed_pix;
                
                @(posedge clk);
            end
            
            // Flush
            in_frame_start = 0;
            in_pixels = 0;
            for (i=0; i<1000; i=i+1) begin
                in_valid = 1; // Flush Valid
                @(posedge clk);
            end
            in_valid = 0;
        end
    endtask

endmodule
