`timescale 1ns / 1ps
`ifndef PHASE_WRAPPER_V
`define PHASE_WRAPPER_V

module phase_wrapper #(
    parameter DATA_WIDTH = 16,
    parameter PI_VAL = 12868,
    parameter TWO_PI_VAL = 25736
)(
    input  wire signed [DATA_WIDTH-1:0] diff_in,
    output reg  signed [DATA_WIDTH-1:0] diff_wrapped
);

    always @(*) begin
        if (diff_in > $signed(PI_VAL)) begin
            diff_wrapped = diff_in - $signed(TWO_PI_VAL);
        end else if (diff_in < -$signed(PI_VAL)) begin
            diff_wrapped = diff_in + $signed(TWO_PI_VAL);
        end else begin
            diff_wrapped = diff_in;
        end
    end

endmodule
`endif
