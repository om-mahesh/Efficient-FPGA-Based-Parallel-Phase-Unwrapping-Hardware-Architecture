
`timescale 1ns / 1ps

module axis_phase_unwrap #(
    parameter N = 128,
    parameter DATA_WIDTH = 16,
    parameter PPC = 2
)(
    input  wire        aclk,
    input  wire        aresetn, // Active Low

    // AXI4-Stream Slave (Input from DMA)
    input  wire [31:0] s_axis_tdata,
    input  wire [3:0]  s_axis_tkeep,
    input  wire        s_axis_tlast,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,

    // AXI4-Stream Master (Output to DMA)
    output wire [31:0] m_axis_tdata,
    output wire [3:0]  m_axis_tkeep,
    output wire        m_axis_tlast,
    output wire        m_axis_tvalid,
    input  wire        m_axis_tready
);

    // =========================================================================
    // Signals & Logic
    // =========================================================================
    
    // Reset Logic
    wire rst = ~aresetn;

    // Backpressure / Flow Control
    // Ideally, we only accept input if the output is ready.
    // Since our core uses 'in_valid' as a pipeline enable, driving it low freezes the pipe.
    // This allows us to handle backpressure simply by gating the input validity.
    // Condition: We can accept data if (Output is Ready OR Pipeline is not Full?). 
    // Simplified: "System Ready" = m_axis_tready (Assuming downstream can sink).
    // Note: If downstream enters backpressure, we stop accepting input.
    
    wire core_in_valid;
    wire core_out_valid;
    wire [PPC*DATA_WIDTH-1:0] core_in_pixels;   // 32-bit
    wire [PPC*DATA_WIDTH-1:0] core_out_pixels;  // 32-bit
    wire core_in_frame_start;
    wire core_out_frame_start;

    // Assignment
    assign core_in_pixels = s_axis_tdata;
    
    // Handshake Logic
    // We are ready if downstream is ready.
    assign s_axis_tready = m_axis_tready;
    
    // We drive the core only if we have valid input AND we are allowed to push (downstream ready).
    assign core_in_valid = s_axis_tvalid && m_axis_tready;

    // TLAST Generation (Input Side - Optional, or just ignore?)
    // We use TLAST on output to signal frame end to DMA.
    
    // TLAST Generation (Output Side)
    // We need to count valid output pixels to assert TLAST at end of frame.
    // Size = N*N pixels. Throughput = PPC pixels/clk.
    // Total Cycles = (N*N) / PPC.
    localparam TOTAL_CHUNKS = (N * N) / PPC;
    
    reg [31:0] out_cnt;
    
    always @(posedge aclk) begin
        if (rst) begin
            out_cnt <= 0;
        end else if (core_out_valid && m_axis_tready) begin
            if (out_cnt == TOTAL_CHUNKS - 1) 
                out_cnt <= 0;
            else 
                out_cnt <= out_cnt + 1;
        end
    end
    
    assign m_axis_tlast = (core_out_valid && (out_cnt == TOTAL_CHUNKS - 1));
    
    // Master Output Assignments
    assign m_axis_tdata  = core_out_pixels;
    assign m_axis_tvalid = core_out_valid;
    assign m_axis_tkeep  = 4'b1111; // Always keep all bytes

    // Frame Start Logic
    // We can detect frame start on input via detection of 'First Valid' after reset?
    // Or external signal?
    // The core expects 'in_frame_start' for coordinate reset.
    // We can generate it on the very first valid beat of a stream?
    // Or use s_axis_user? 
    // Simple way: Counter on input too.
    
    reg [31:0] in_cnt;
    reg first_beat;
    
    always @(posedge aclk) begin
        if (rst) begin
            in_cnt <= 0;
            first_beat <= 1;
        end else if (core_in_valid) begin // s_axis_tvalid && s_axis_tready
            if (in_cnt == TOTAL_CHUNKS - 1) begin
                in_cnt <= 0;
                first_beat <= 1; // Prepare for next frame
            end else begin
                in_cnt <= in_cnt + 1;
                first_beat <= 0;
            end
        end
    end
    
    assign core_in_frame_start = first_beat && core_in_valid;

    // =========================================================================
    // Core Instantiation
    // =========================================================================
    phase_unwrap_frontend #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH),
        .PPC(PPC)
    ) u_core (
        .clk(aclk),
        .rst(rst),
        .in_valid(core_in_valid),
        .in_pixels(core_in_pixels),
        .in_frame_start(core_in_frame_start),
        .out_valid(core_out_valid),
        .out_pixels(core_out_pixels),
        .out_frame_start(core_out_frame_start)
    );

endmodule
