// Cyclone IV EP4CE6E22C8
// main.v: application layer. USB HID driver is in usb_keyboard_all.v.
// Optical serial format: idle = OFF, start = ON, 8 complemented HID
// data bits LSB-first, stop = OFF. 20 bits/s for slow photoresistor RX.
module main (
    input  wire clk,
    inout  wire usb_dp,
    inout  wire usb_dm,
    output wire LED1,
    output wire LED2,
    output wire LED3,
    output wire LED4,
    output reg  laser_tx = 1'b0
);
    wire hid_clk;
    wire key_press;
    wire [7:0] key_code;
    wire [7:0] key_modifiers;

    usb_keyboard keyboard (
        .clk(clk),
        .usb_dp(usb_dp),
        .usb_dm(usb_dm),
        .LED1(LED1), .LED2(LED2), .LED3(LED3), .LED4(LED4),
        .hid_clk(hid_clk),
        .key_press(key_press),
        .key_code(key_code),
        .key_modifiers(key_modifiers)
    );

    // One 10-bit frame takes 0.5 s. Queue stores up to 16 pending keys.
    localparam integer CLOCK_HZ = 60000000;
    localparam integer BAUD = 20;
    localparam integer TICKS_PER_BIT = CLOCK_HZ / BAUD;

    reg [7:0] fifo [0:15];
    reg [3:0] wr_ptr = 0;
    reg [3:0] rd_ptr = 0;
    reg [4:0] fifo_count = 0;

    reg sending = 0;
    reg [31:0] timer_count = 0;
    reg [9:0] frame_shift = 0;
    reg [3:0] bits_left = 0;

    wire pop_byte = !sending && (fifo_count != 0);
    wire push_byte = key_press && ((fifo_count < 5'd16) || pop_byte);

    always @(posedge hid_clk) begin
        if (push_byte) begin
            fifo[wr_ptr] <= key_code;
            wr_ptr <= wr_ptr + 1'b1;
        end
        if (pop_byte)
            rd_ptr <= rd_ptr + 1'b1;

        case ({push_byte, pop_byte})
            2'b10: fifo_count <= fifo_count + 1'b1;
            2'b01: fifo_count <= fifo_count - 1'b1;
            default: fifo_count <= fifo_count;
        endcase

        if (!sending) begin
            laser_tx <= 1'b0; // Laser off between characters.
            if (pop_byte) begin
                laser_tx <= 1'b1; // Start bit: laser on.
                frame_shift <= {1'b0, ~fifo[rd_ptr], 1'b1} >> 1;
                bits_left <= 4'd9;
                timer_count <= TICKS_PER_BIT - 1;
                sending <= 1'b1;
            end
        end else begin
            if (timer_count != 0)
                timer_count <= timer_count - 1'b1;
            else if (bits_left != 0) begin
                laser_tx <= frame_shift[0];
                frame_shift <= frame_shift >> 1;
                bits_left <= bits_left - 1'b1;
                timer_count <= TICKS_PER_BIT - 1;
            end else begin
                sending <= 1'b0;
                laser_tx <= 1'b0;
            end
        end
    end
endmodule
