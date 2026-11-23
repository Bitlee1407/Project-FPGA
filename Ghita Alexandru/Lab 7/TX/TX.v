module TX (
    input wire S1,
    output wire tx,
    output wire led1
);

assign tx = ~S1;
assign led1 = S1;

endmodule
