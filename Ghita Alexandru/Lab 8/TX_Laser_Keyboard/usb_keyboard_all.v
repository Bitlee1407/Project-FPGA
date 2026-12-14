// USB HID KEYBOARD DRIVER: all USB logic in one source
// Device: Cyclone IV E EP4CE6E22C8, CLK 50 MHz -> PLL 60 MHz
// Top-level entity: usb_keyboard
// Includes: USB HID host, firmware ROM embedded, USB PLL, LEDs, HID code outputs.
// No external .v, .mem, or .hex files needed. Quartus generates ALTPLL IP.
// The USB interface still requires an electrically compliant host connection.

// Cyclone IV EP4CE6E22C8 + m1nl USB HID host (60 MHz)
// LED1: keyboard HID recognized
// LED2: at least one key or modifier held
// LED3: 100 ms pulse on a NEW key press
// LED4: independent heartbeat (~1 Hz)
module usb_keyboard (
    input  wire clk,
    inout  wire usb_dp,
    inout  wire usb_dm,
    output wire LED1,
    output wire LED2,
    output wire LED3,
    output wire LED4,
    output wire hid_clk,
    output wire key_press,
    output wire [7:0] key_code,
    output wire [7:0] key_modifiers
);
    wire usb_clk;
    wire pll_locked;
    usb_pll pll_inst(.clk50(clk), .clk60(usb_clk), .locked(pll_locked));

    wire dp_o, dm_o, oe;
    wire [1:0] typ;
    wire full_report, connerr, busy;
    wire [7:0] mod_keys;
    wire [7:0] key0, key1, key2, key3, key4, key5;
    wire [9:0] rom_addr;
    wire [3:0] rom_data;
    wire rom_en;

    // Tristate only on the FPGA pads, not inside the USB core.
    assign usb_dp = oe ? dp_o : 1'bz;
    assign usb_dm = oe ? dm_o : 1'bz;

    usb_hid_host #(
        .FULL_SPEED(1),
        .KEYBOARD_SUPPORT(1),
        .MOUSE_SUPPORT(0),
        .GAME_SUPPORT(0)
    ) host (
        .clk(usb_clk),
        .reset(~pll_locked),
        .cs(1'b1),
        .usb_dm_i(usb_dm), .usb_dp_i(usb_dp),
        .usb_dm_o(dm_o),  .usb_dp_o(dp_o),
        .usb_oe(oe),
        .typ(typ), .full_report(full_report),
        .connerr(connerr), .busy(busy),
        .key_modifiers(mod_keys),
        .key_0(key0), .key_1(key1), .key_2(key2),
        .key_3(key3), .key_4(key4), .key_5(key5),
        .rom_addr(rom_addr), .rom_dout(rom_data), .rom_en(rom_en)
    );

    usb_hid_host_rom host_rom (
        .clk(usb_clk), .addr(rom_addr),
        .dout(rom_data), .en(rom_en)
    );

    // These LEDs are presumed active LOW, as in the previous test.
    wire is_keyboard = (typ == 2'd1);
    wire any_key = is_keyboard &&
        ((mod_keys != 8'b0) || (key0 != 8'b0) || (key1 != 8'b0) ||
         (key2 != 8'b0) || (key3 != 8'b0) || (key4 != 8'b0) ||
         (key5 != 8'b0));

    reg [7:0] last_key = 0;
    reg [7:0] last_mod = 0;
    reg [22:0] event_hold = 0;
    reg [24:0] tick = 0;
    reg heartbeat = 0;

    always @(posedge usb_clk) begin
        if (!pll_locked) begin
            last_key <= 0;
            last_mod <= 0;
            event_hold <= 0;
            tick <= 0;
            heartbeat <= 0;
        end else begin
            if (tick == 25'd29_999_999) begin
                tick <= 0;
                heartbeat <= ~heartbeat;
            end else tick <= tick + 1'b1;

            if (event_hold != 0)
                event_hold <= event_hold - 1'b1;

            if (!is_keyboard) begin
                last_key <= 0;
                last_mod <= 0;
            end else if (full_report) begin
                // A fresh code (or Shift/Ctrl/Alt) triggers a visible 100ms pulse.
                if ((key0 != 0 && key0 != last_key) ||
                    (mod_keys != 0 && mod_keys != last_mod))
                    event_hold <= 23'd6_000_000;
                last_key <= key0;
                last_mod <= mod_keys;
            end
        end
    end

    assign LED1 = ~is_keyboard;
    assign LED2 = ~any_key;
    assign LED3 = ~(event_hold != 0);
    assign LED4 = ~heartbeat;


    // Public interface for applications implemented in main.v.
    // key_press is a one-cycle pulse in the 60 MHz hid_clk domain.
    // key_code is the USB HID usage code (not ASCII).
    assign hid_clk = usb_clk;
    assign key_code = key0;
    assign key_modifiers = mod_keys;
    assign key_press = pll_locked && is_keyboard && full_report &&
                       (key0 != 8'h00) && (key0 != last_key);
endmodule


// Cyclone IV E ALTPLL: 50 MHz -> 60 MHz (multiply 6 / divide 5)
module usb_pll (
    input wire clk50,
    output wire clk60,
    output wire locked
);
    wire [5:0] pll_clks;

    altpll pll (
        .inclk({1'b0, clk50}),
        .areset(1'b0),
        .clk(pll_clks),
        .locked(locked)
    );
    assign clk60 = pll_clks[0];

    defparam
        pll.operation_mode = "NORMAL",
        pll.intended_device_family = "Cyclone IV E",
        pll.inclk0_input_frequency = 20000,
        pll.clk0_multiply_by = 6,
        pll.clk0_divide_by = 5,
        pll.compensate_clock = "CLK0",
        pll.port_inclk0 = "PORT_USED",
        pll.port_clk0 = "PORT_USED",
        pll.port_locked = "PORT_USED",
        pll.port_areset = "PORT_USED";
endmodule


// ---------------------------------------------------------------------------
// Copyright 2023 nand2mario
// Copyright 2026 Mateusz Nalewajski
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//
// SPDX-License-Identifier: Apache-2.0
// ---------------------------------------------------------------------------

`default_nettype none
`timescale 1ns / 1ps
module usb_hid_host #(
  parameter FULL_SPEED = 1,
  parameter KEYBOARD_SUPPORT = 1,
  parameter MOUSE_SUPPORT = 1,
  parameter GAME_SUPPORT = 1,
  parameter XINPUT_SWAP_AB_XY = 0,  // swap A/B and X/Y for all XInput devices
  parameter FORCE_ARDUINO_KEYBOARD = 0  // assume CDC + Keyboard for Arduino/SparkFun VIDs
) (
  input wire clk,    // 60MHz clock when FULL_SPEED=1, otherwise 12MHz
  input wire reset,  // reset
  input wire cs,     // chip select

  input  wire usb_dm_i, usb_dp_i,  // USB D- and D+
  output wire usb_dm_o, usb_dp_o,  // USB D- and D+
  output wire usb_oe,              // USB OE

  // key_*, mouse_*, game_* valid depending on typ
  output reg  [1:0] typ,    // device type. 0: no device, 1: keyboard, 2: mouse, 3: gamepad
  output reg  full_report,  // pulse after full report received from device
  output wire connerr,      // connection or protocol error
  output wire busy,

  // keyboard
  output reg [7:0] key_modifiers,
  output reg [7:0] key_0, key_1, key_2, key_3, key_4, key_5,

  // mouse
  output reg [2:0] mouse_btn,        // middle, right, left
  output reg signed [7:0] mouse_dx,  // signed 8-bit, valid during full_report pulse
  output reg signed [7:0] mouse_dy,  // signed 8-bit, valid during full_report pulse

  // gamepad
  output reg       game_l, game_r, game_u, game_d,                      // left right up down
  output reg       game_a, game_b, game_x, game_y, game_sel, game_sta,  // buttons
  output reg [3:0] game_extra,                                          // extra buttons

  // debug
  output wire [63:0] dbg_hid_report,  // last HID report
  output wire [63:0] dbg_hid_regs,    // internal regs

  // rom
  output wire [9:0] rom_addr,
  input  wire [3:0] rom_dout,
  output wire       rom_en
);

wire       ukprdy;
wire       ukpstb;
wire       ukpstart;
wire [7:0] ukpdat;
wire [3:0] addra;
wire [3:0] addrb;
wire       save;
wire       load;
wire       connected;
wire       full_speed;

reg [7:0] load_data;

ukp #(
  .FULL_SPEED(FULL_SPEED)
) ukp (
  .reset(reset),
  .clk(clk),
  .cs(cs),
  .usb_dp_i(usb_dp_i),
  .usb_dm_i(usb_dm_i),
  .usb_dp_o(usb_dp_o),
  .usb_dm_o(usb_dm_o),
  .usb_oe(usb_oe),
  .ukprdy(ukprdy),
  .ukpstb(ukpstb),
  .ukpstart(ukpstart),
  .ukpdat(ukpdat),
  .addra(addra),
  .addrb(addrb),
  .save(save),
  .load(load),
  .load_data(load_data),
  .connected(connected),
  .full_speed(full_speed),
  .connerr(connerr),
  .busy(busy),
  .rom_addr(rom_addr),
  .rom_dout(rom_dout),
  .rom_en(rom_en)
);

reg        hid_device;         // indicates if device is a valid HID device
reg  [7:0] in_payload  [0:1];  // USB IN request payload data for endpoint specific to a given VID, PID
reg  [7:0] out_payload [0:1];  // USB OUT request payload data for endpoint specific to a given VID, PID
reg        x_input;            // indicates if pad should be polled in X-Input mode
reg  [3:0] polling_interval;   // polling interval in ms
reg [15:0] report_mask;        // bit mask which allows to selectively pick bytes from report

reg [7:0] dat  [0:7];          // data in last response (up to 8 bytes, wraps-around)
reg [7:0] regs [0:7];          // 0 (VID_L), 1 (VID_H), 2 (PID_L), 3 (PID_H), 4 (INTERFACE_CLASS), 5 (INTERFACE_SUBCLASS), 6 (INTERFACE_PROTOCOL), 7 (UNUSED)
reg [3:0] rcvct;
reg [2:0] dat_idx;
reg [1:0] crc_tail;
reg [1:0] typ_next;
reg       ukprdy_r;
reg       connected_r;

wire [15:0] vid = {regs[1], regs[0]};
wire [15:0] pid = {regs[3], regs[2]};

// Assume standard AVR CDC + Keyboard firmware for Arduino/SparkFun VIDs.
// HID uses IN endpoint 4 and report ID 2 followed by an eight-byte key report.
// The captured CDC IAD bytes distinguish this layout from Caterina's 02/02/01.
// Sample before endpoint loads, which follow descriptor saving and recovery.
reg arduino_keyboard;
always @(posedge clk) begin
  arduino_keyboard <= FORCE_ARDUINO_KEYBOARD && KEYBOARD_SUPPORT &&
                      (vid == 16'h2341 || vid == 16'h1b4f) &&
                      {regs[4], regs[5], regs[6]} == 24'h020000;
end

assign dbg_hid_report = {dat[7], dat[6], dat[5], dat[4], dat[3], dat[2], dat[1], dat[0]};
assign dbg_hid_regs   = {regs[7], regs[6], regs[5], regs[4], regs[3], regs[2], regs[1], regs[0]};

integer i;

// handle save and load instructions
always @(posedge clk) begin
  if (reset || connerr) begin
    for (i = 0; i < 8; i = i + 1)
      regs[i] <= 8'b0;

  end else if (save) begin
    regs[addra[2:0]] <= dat[addrb[2:0]];

  end else if (load) begin
    case (addra)
      4'd8: load_data <= in_payload[0];
      4'd9: load_data <= in_payload[1];
      4'd10: load_data <= out_payload[0];
      4'd11: load_data <= out_payload[1];
      4'd12: load_data <= x_input ? 8'b1 : 8'b0;
      4'd13: load_data <= {4'b0, polling_interval};
      4'd14: load_data <= {7'b0, hid_device};
      default: load_data <= regs[addra[2:0]];
    endcase
  end
end

integer j;

// handle ukp data from packets
always @(posedge clk) begin
  if (reset || connerr) begin
    for (j = 0; j < 8; j = j + 1)
      dat[j] <= 8'b0;

    ukprdy_r    <= 0;
    connected_r <= 0;
    typ         <= 0;
    full_report <= connerr;  // send empty report on connection error
    rcvct       <= 0;
    dat_idx     <= 0;
    crc_tail    <= 0;

  end else if (ukpstart) begin
    rcvct       <= 0;  // mark start of read transaction
    dat_idx     <= 0;
    crc_tail    <= 0;
    full_report <= 0;

  end else if (ukprdy) begin
    ukprdy_r    <= ukprdy;
    full_report <= 0;

    if (ukpstb) begin
      rcvct <= rcvct + 1;

      if (crc_tail != 0)
        crc_tail <= crc_tail - 1;

      // record byte from a packet
      if (report_mask[rcvct]) begin
        dat[dat_idx] <= ukpdat;
        dat_idx      <= dat_idx + 1;
        crc_tail     <= crc_tail != 2 ? crc_tail + 1 : 2;
      end
    end
  end else begin
    ukprdy_r    <= ukprdy;
    connected_r <= connected;
    full_report <= 0;

    // individual packet received, ukprdy is not asserted
    if (ukprdy_r) begin
      // ignore CRC16, important when packets are split
      rcvct   <= rcvct - 2;
      // adjust dat index and cut-off CRC bytes
      dat_idx <= dat_idx - crc_tail;

      if (connected) begin  // change typ after a first valid report
        typ         <= typ_next;
        full_report <= 1;
      end
    end

    // send empty report on connection state change
    if (connected && !connected_r) begin
      for (j = 0; j < 8; j = j + 1)
        dat[j] <= 8'b0;

      full_report <= 1;
    end
  end
end

// classify by INTERFACE_CLASS, INTERFACE_SUBCLASS, INTERFACE_PROTOCOL
reg x_input_i;

always @(*) begin
  typ_next = 0;
  x_input_i  = 0;

  casez ({regs[4], regs[5], regs[6]})
    {8'h03, 8'h01, 8'h01}: if (KEYBOARD_SUPPORT) typ_next = 1;  // keyboard
    {8'h03, 8'h01, 8'hzz}: if (MOUSE_SUPPORT)    typ_next = 2;  // mouse
    {8'h03, 8'hzz, 8'hzz}: if (GAME_SUPPORT)     typ_next = 3;  // other (incl. 8BitDo, D-Input)
    {8'hff, 8'h5d, 8'h01},
    {8'hff, 8'h5d, 8'h81}: begin
      if (GAME_SUPPORT) typ_next = 3;
      x_input_i  = 1;
    end  // Xbox 360 (incl. 8BitDo, X-Input); wired - protocol 1, wireless - protocol 129
  endcase

  // The fixed configuration read sees CDC's IAD instead of the HID interface.
  if (arduino_keyboard) begin
    typ_next = 1;
    x_input_i = 0;
  end
end

// sample values to improve timing and optimize resource usage
always @(posedge clk) begin
  hid_device <= (typ_next != 0);
  x_input    <= x_input_i;
end

// set in_payload and out_payload payload depending on VID, PID
// ref: https://rayslogic.com/Propeller/USB.htm#USB%20Token
always @(*) begin
  casez ({vid, pid})
    {16'h2dc8, 16'h301c},
    {16'h2dc8, 16'h310a}: begin
      in_payload[0] = 8'h01;   // IN endpoint 4 (01 ba)
      in_payload[1] = 8'hba;

      out_payload[0] = 8'h81;  // OUT endpoint 5 (81 0a)
      out_payload[1] = 8'h0a;
    end  // 8BitDo Ultimate 2C
    default: begin
      in_payload[0] = arduino_keyboard ? 8'h01 : 8'h81;  // IN endpoint 4 or default 1
      in_payload[1] = arduino_keyboard ? 8'hba : 8'h58;

      out_payload[0] = 8'h01;  // OUT endpoint 2 (01 c1) - default
      out_payload[1] = 8'hc1;
    end
  endcase
end

// set report_mask
always @(posedge clk) begin
  if (!connected || reset) begin  // Wrap-around when enumeration didn't finish
      report_mask <= 16'b1111111111111111;

  end else if (arduino_keyboard) begin
    report_mask <= 16'b0000000111111110;  // skip report ID; pack modifiers/reserved/six keys

  end else begin
    casez ({typ_next, x_input, vid, pid})
      {2'b11, 1'b0, 16'h2dc8, 16'h9020}: begin  // 8BitDo Micro in D-Input mode
        report_mask <= 16'b0000001100000010;
      end
      {2'b11, 1'b1, 16'hzzzz, 16'hzzzz}: begin  // X-Input
        report_mask <= 16'b0000001010111101;
      end
      default: begin                            // By default assume only 8 bytes in HID report
        report_mask <= 16'b0000000011111111;
      end
    endcase
  end
end

// set polling interval depending on typ_next, full_speed, x_input, VID, PID
always @(posedge clk) begin
  casez ({typ_next, full_speed, x_input, vid, pid})
    {2'bzz, 1'b0, 1'bz, 16'hzzzz, 16'hzzzz}: begin
      polling_interval <= 4'd10;  // 10ms for low-speed devices
    end
    {2'b10, 1'b1, 1'b0, 16'hzzzz, 16'hzzzz}: begin
      polling_interval <= 4'd2;   // 2ms for full-speed mouse
    end
    {2'b01, 1'b1, 1'b0, 16'hzzzz, 16'hzzzz}: begin
      polling_interval <= 4'd1;   // 1ms for full-speed keyboard
    end
    {2'b11, 1'b1, 1'bz, 16'h2dc8, 16'hzzzz}: begin
      polling_interval <= 4'd2;   // 2ms for 8BitDo
    end
    {2'b11, 1'b1, 1'b1, 16'hzzzz, 16'hzzzz}: begin
      polling_interval <= 4'd4;   // 4ms for other Xbox-compatible controllers
    end
    default: begin
      polling_interval <= 4'd8;   // 8ms by default
    end
  endcase
end

// module outputs
reg [2:0] hat;

always @(*) begin
  {key_modifiers, key_0, key_1, key_2, key_3, key_4, key_5} = {8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00};
  {mouse_btn, mouse_dx, mouse_dy} = {3'b000, 8'h00, 8'h00};
  {game_l, game_r, game_u, game_d} = {1'b0, 1'b0, 1'b0, 1'b0};
  {game_y, game_x, game_b, game_a} = {1'b0, 1'b0, 1'b0, 1'b0};
  {game_sel, game_sta} = {1'b0, 1'b0};
  game_extra = 4'b0;
  hat = 3'b0;

  if (KEYBOARD_SUPPORT && typ == 1) begin
    {key_modifiers, key_0, key_1, key_2, key_3, key_4, key_5} = {dat[0], dat[2], dat[3], dat[4], dat[5], dat[6], dat[7]};

  end else if (MOUSE_SUPPORT && typ == 2) begin
    {mouse_btn, mouse_dx, mouse_dy} = {dat[0][2:0], dat[1], dat[2]};

  end else if (GAME_SUPPORT && typ == 3) begin
    casez ({x_input, vid, pid})
      {1'b0, 16'h2dc8, 16'h9020}: begin  // 8BitDo Micro in D-Input mode
        {game_y, game_x, game_b, game_a} = {dat[1][4:3], dat[1][1:0]};  // buttons
        {game_sel, game_sta} = {dat[2][2], dat[2][3]};                  // - +

        if (dat[0][3] == 1'b0) begin
          hat = dat[0][2:0];  // circular pattern
          game_u = (hat == 3'd0 || hat == 3'd1 || hat == 3'd7);
          game_d = (hat == 3'd3 || hat == 3'd4 || hat == 3'd5);
          game_l = (hat == 3'd5 || hat == 3'd6 || hat == 3'd7);
          game_r = (hat == 3'd1 || hat == 3'd2 || hat == 3'd3);
        end

        // L2, L, R2, R
        game_extra = {dat[2][0], dat[1][6], dat[2][1], dat[1][7]};
      end
      {1'b0, 16'h2dc8, 16'hzzzz}: begin  // 8BitDo, assume generic D-Input
        {game_y, game_x, game_b, game_a} = {dat[1][4:3], dat[1][1:0]};  // buttons
        {game_sel, game_sta} = {dat[2][2], dat[2][3]};                  // - +

        if (dat[3][3:0] != 4'hf) begin
          hat = dat[3][2:0];  // circular pattern
          game_u = (hat == 3'd0 || hat == 3'd1 || hat == 3'd7);
          game_d = (hat == 3'd3 || hat == 3'd4 || hat == 3'd5);
          game_l = (hat == 3'd5 || hat == 3'd6 || hat == 3'd7);
          game_r = (hat == 3'd1 || hat == 3'd2 || hat == 3'd3);
        end

        // lt, lb, rt, rb
        game_extra = {dat[2][0], dat[1][6], dat[2][1], dat[1][7]};
      end
      {1'b1, 16'hzzzz, 16'hzzzz}: begin  // Xbox 360 - compatible (X-Input)
        if (dat[0] == 8'h00) begin  // valid pad data
          if (XINPUT_SWAP_AB_XY)
            {game_x, game_y, game_a, game_b} = dat[2][7:4];  // swap X/Y and A/B
          else
            {game_y, game_x, game_b, game_a} = dat[2][7:4];  // buttons
          {game_sel, game_sta} = {dat[1][5], dat[1][4]};   // - +

          {game_r, game_l, game_d, game_u} = {dat[1][3:0]};  // d-pad

          // map analog stick as d-pad
          game_r = game_r || (dat[5][7] == 1'b0 &&  |dat[5][6:5]);
          game_l = game_l || (dat[5][7] == 1'b1 && ~&dat[5][6:5]);
          game_u = game_u || (dat[6][7] == 1'b0 &&  |dat[6][6:5]);
          game_d = game_d || (dat[6][7] == 1'b1 && ~&dat[6][6:5]);

          // l2, l1, r2, r1
          game_extra = {(|dat[3]), dat[2][0], (|dat[4]), dat[2][1]};
        end
      end
      {1'b0, 16'h0738, 16'h2217}: begin  // SpeedLink COMPETITION PRO Extra
        {game_y, game_x, game_b, game_a} = {dat[0][2], dat[0][0], dat[0][3], dat[0][1]};

        {game_l, game_r} = {dat[1][7:6] == 2'b00, dat[1][7:6] == 2'b11};
        {game_u, game_d} = {dat[2][7:6] == 2'b00, dat[2][7:6] == 2'b11};
      end
      default: begin
        // A typical report layout:
        // - d[3] is X axis (0: left, 255: right)
        // - d[4] is Y axis
        // - d[5][7:4] is buttons YBAX
        // - d[6][5:4] is buttons START, SELECT

        {game_l, game_r} = {dat[3][7:6] == 2'b00, dat[3][7:6] == 2'b11};
        {game_u, game_d} = {dat[4][7:6] == 2'b00, dat[4][7:6] == 2'b11};

        {game_a, game_b} = {dat[5][5], dat[5][6]};
        {game_x, game_y} = {dat[5][4], dat[5][7]};

        {game_sel, game_sta} = {dat[6][4], dat[6][5]};
      end
    endcase
  end
end

endmodule

module ukp #(
  parameter FULL_SPEED = 1
) (
  input wire clk,
  input wire reset,
  input wire cs,

  input  wire usb_dm_i, usb_dp_i, // USB D- and D+
  output wire usb_dm_o, usb_dp_o, // USB D- and D+
  output wire usb_oe,             // USB OE

  output reg        ukprdy,   // data frame is outputing
  output reg        ukpstb,   // strobe for a byte within the frame
  output reg        ukpstart, // marks start of read transaction
  output reg  [7:0] ukpdat,   // output data when ukpstb = 1

  output reg  [3:0] addra,
  output reg  [3:0] addrb,
  output reg        save,
  output reg        load,
  input  wire [7:0] load_data,

  output wire [9:0] rom_addr,
  input  wire [3:0] rom_dout,
  output wire       rom_en,

  output reg  connected,
  output reg  full_speed,
  output wire connerr,
  output wire busy
);

// input filter parameters
localparam RX_FILTER  = 3;  // last 3 samples
localparam EOP_FILTER = 3;
localparam SUM_WIDTH  = $clog2(RX_FILTER + 1) + 1;  // +/- 3 range

wire [3:0] inst;
wire       polarity;
wire       sample;
wire       transmission;
wire       data01;
wire       payload;
wire       di;
wire       dbit;
wire       timing_0, timing_1, timing_rx;

reg  [3:0] insth;  // current instruction
reg  [7:0] wk;  // W register
reg  [7:0] sb;  // out value
reg  [2:0] sadr;  // out4 / outb write ptr
reg  [3:0] lb4;  // instruction operand
reg  [7:0] data;  // received data
reg  [2:0] nrztxct, nrzrxct;  // NRZI trans/recv count for bit stuffing
reg  [8:0] bitaddr;  // 0~512
reg  [2:0] timing;  // T register (0~7)
reg  [2:0] prescaler;  // clock prescaler for low-speed
reg [15:0] interval = 1;  // frame interval counter
reg  [7:0] delay    = 1;  // inter-packet delay counter
reg  [9:0] conct;  // watchdog counter

reg eop, ug, up, um, did, dis, cond, eot, nak, stall;

reg [RX_FILTER-1:0] dpi, dmi;

reg signed [SUM_WIDTH-1:0] dsum, sum;

reg [4:0] state, state_next;
reg [9:0] pc, pc_next;
reg [1:0] pc_step;
reg pc_override;
reg [9:0] wpc [0:1];

`ifdef VERILATOR
wire interval_frame = interval == 30;
`else
wire interval_frame = interval == (FULL_SPEED ? 60000 : 12000);
`endif

`ifdef VERILATOR
wire timeout = 0;
`else
wire timeout = delay >= (FULL_SPEED && full_speed ? 90 : 144);  // 18 x bit time
`endif

assign polarity = full_speed;

assign usb_dp_o = up;
assign usb_dm_o = um;
assign usb_oe   = ug;

assign connerr = (&conct) && (di || connected);

integer i;

always @(*) begin
  sum = 0;

  for (i = 0; i < RX_FILTER; i = i + 1)
    sum = sum
      + {{(SUM_WIDTH-1){1'b0}}, dpi[i]}
      - {{(SUM_WIDTH-1){1'b0}}, dmi[i]};
end

always @(posedge clk) begin
  dpi <= {dpi[RX_FILTER-2:0], usb_dp_i};
  dmi <= {dmi[RX_FILTER-2:0], usb_dm_i};

  dsum <= sum;
  eop  <= dpi[EOP_FILTER-1:0] == dmi[EOP_FILTER-1:0];
end

assign di   = (dsum < 0) ^ polarity;
assign dbit = sb[7 - sadr[2:0]];

// state machine
localparam S_OPCODE = 0;
localparam S_SYNC   = 1;
localparam S_WAIT   = 2;
localparam S_LDI0   = 3;
localparam S_LDI1   = 4;
localparam S_BX     = 5;
localparam S_B0     = 6;
localparam S_B1     = 7;
localparam S_B2     = 8;
localparam S_HIZ    = 9;
localparam S_RX0    = 10;
localparam S_RX1    = 11;
localparam S_TX0    = 12;
localparam S_TX1    = 13;
localparam S_TX2    = 14;
localparam S_SAVE0  = 15;
localparam S_SAVE1  = 16;
localparam S_LOAD0  = 17;
localparam S_LOAD1  = 18;
localparam S_LOAD2  = 19;

assign inst     = rom_dout;
assign rom_addr = pc_next;
assign rom_en   = state_next != S_SYNC &&
                  state_next != S_WAIT &&
                  state_next != S_HIZ &&
                  state_next != S_RX0 &&
                  state_next != S_RX1 &&
                  state_next != S_TX2 &&
                  state_next != S_LOAD1 &&
                  state_next != S_LOAD2;

assign timing_0  = timing == 0 && prescaler == 0;
assign timing_1  = timing == 1 && prescaler == 0;
assign timing_rx = timing == 2 && prescaler == 0;

assign sample       = state == S_RX1 && timing_rx;
assign transmission = state == S_TX2 && timing_0;

// following flags have to be combined with sample
assign data01  = bitaddr == 16 && (data[3:0] == 4'b0011 || data[3:0] == 4'b1011);
assign payload = nrzrxct != 6 && bitaddr > 15 && !eop;

assign busy = insth != 14;  // op!=WAIT

// branch condition
always @(*) begin
  case (inst)
    0: cond = eop || (connected && !di) || (!FULL_SPEED && (|dpi));  // op=BE
    1: cond = connected;  // op=BC
    2: cond = nak;  // op=BNAK
    3: cond = stall;  // op=BSTALL
    4: cond = wk > 0;  // op=BNZ
    5: cond = wk == 0;  // op=BZ
    6: cond = !FULL_SPEED || !full_speed;  // op=BNF
    7: cond = 1;  // op=BJMP
    default: cond = 0;
  endcase
end

// state machine sequential
always @(posedge clk) begin
  state <= state_next;
  pc    <= pc_next;
end

// state machine combinational
always @(*) begin
  pc_step = 2'd1;
  pc_override = 0;
  pc_next = 0;
  if (reset || (&conct)) begin
    state_next = S_OPCODE;
    pc_override = 1;
    pc_next    = 0;

  end else begin
    state_next = state;


    case (state)
      S_OPCODE: begin
        case (inst)
          0: ;  // op=NOP
          1: state_next = S_LDI0;  // op=LDI
          2: ;  // op=START
          3: state_next = S_TX0;  // op=OUT4
          4: ;
          5: begin
            state_next = S_HIZ;
            pc_step = 2'd0;
          end  // op=HIZ
          6: state_next = S_TX0;  // op=OUTB
          7: begin pc_override = 1; pc_next = wpc[0]; end  // op=RET
          8: state_next = S_B0;  // op=CALL
          9: state_next = S_BX;  // op=BX
          10: state_next = S_LOAD0;  // op=OUTR
          11: ;  // op=DEC
          12: state_next = S_SAVE0;  // op=SAVE
          13: begin
            state_next = S_RX0;
            pc_step = 2'd0;
          end  // op=IN
          14: begin
            state_next = S_WAIT;
            pc_step = 2'd0;
          end  // op=WAIT
          15: state_next = S_LOAD0;  // op=LOAD
          default: ;
        endcase
      end
      S_SYNC: begin
        if (timing_1)
          state_next = S_OPCODE;
        else
          pc_step = 2'd0;
      end
      S_WAIT: begin
        if (interval_frame)
          state_next = S_OPCODE;
        else
          pc_step = 2'd0;
      end
      S_LDI0: state_next = S_LDI1;
      S_LDI1: state_next = S_OPCODE;
      S_BX: begin
        if (cond)
          state_next = S_B0;
        else begin
          state_next = S_OPCODE;
          pc_step = 2'd3;
        end
      end
      S_B0: state_next = S_B1;
      S_B1: begin
        state_next = S_OPCODE;
        pc_override = 1;
        pc_next    = {inst, lb4, 2'b0};
      end
      S_RX0: begin
        // dsum == 0 is undefined
        if (!di && dsum != 0)
          state_next = S_RX1;
        else if (timeout)  // timeout
          state_next = S_SYNC;
        else
          pc_step = 2'd0;
      end
      S_HIZ: begin
        pc_step = 2'd0;
        if (timing_0)
          state_next = S_SYNC;
      end
      S_RX1: begin
        if (timing_rx && eop)
          state_next = S_SYNC;
        else
          pc_step = 2'd0;
      end
      S_TX0: state_next = S_TX1;
      S_TX1: begin
        state_next = S_TX2;
        pc_step = 2'd0;
      end
      S_TX2: begin
        if (sadr == 0 && timing_0)
          state_next = S_OPCODE;
        else
          pc_step = 2'd0;
      end
      S_SAVE0: state_next = S_SAVE1;
      S_SAVE1: state_next = S_OPCODE;
      S_LOAD0: begin
        state_next = S_LOAD1;
        pc_step = 2'd0;
      end
      S_LOAD1: begin
        state_next = S_LOAD2;
        pc_step = 2'd0;
      end
      S_LOAD2: begin
        if (insth == 10) begin  // op=OUTR
          state_next = S_TX2;
          pc_step = 2'd0;
        end else
          state_next = S_OPCODE;
      end
      default: state_next = S_OPCODE;
    endcase
  end
  if (!pc_override)
    pc_next = pc + {8'b0, pc_step};
end

always @(posedge clk) begin
  if (reset || (&conct)) begin
    conct <= 0;
    connected <= 0;
    timing <= 0;
    prescaler <= 0;
    bitaddr <= 0;
    nak <= 0;
    stall <= 1;
    eot <= 0;
    ug <= 0;
    interval <= 1;
    delay <= 1;
    full_speed <= FULL_SPEED;
    save <= 0;
    load <= 0;
    ukpstb <= 0;
    ukprdy <= 0;
    ukpstart <= 0;

  end else if (cs) begin
    // ensure strobe
    save <= 0;
    load <= 0;
    ukpstb <= 0;
    ukpstart <= 0;

    // div-5 prescaler for low-speed (60MHz -> 12MHz)
    if (FULL_SPEED && !full_speed)
      prescaler <= (prescaler == 4) ? 0 : prescaler + 1;
    else
      prescaler <= 0;

    // oversampling - 8 for low-speed, 5 for high-speed
    // dsum == 0 is undefined
    did <= di;
    if (!ug && did != di && dsum != 0)
      timing <= 1;
    else if (prescaler == 0) begin
      timing <= timing + 1;

      if (FULL_SPEED && full_speed && timing == 4)
        timing <= 0;
    end

    // framing
    if (interval_frame)
      interval <= 1;
    else
      interval <= interval + 1;

    // inter-packet delay
    if (!timeout && prescaler == 0)
      delay <= delay + 1;

    // WDT (data byte valid or connected and NAK)
    if (ukpstb || (connected && nak))
      conct <= 0;
    else if (interval_frame)
      conct <= conct + 1;

    // state machine register outputs
    case (state)
      S_OPCODE: begin
        insth <= inst;
        case (inst)
          0: ;  // op=NOP
          1: ;  // op=LDI
          2: begin
            ukpstart <= 1;
          end  // op=START
          3: begin
            sadr <= 3;
          end  // op=OUT4
          4: ;
          5: ;  // op=HIZ
          6: begin
            sadr <= 7;
          end  // op=OUTB
          7: begin
            wpc[0] <= wpc[1];
          end  // op=RET
          8: begin
            wpc[0] <= pc + 3;
            wpc[1] <= wpc[0];
          end  // op=CALL
          9: ;  // op=BX
          10: begin
            sadr <= 7;
          end  // op=OUTR
          11: begin
            if (wk > 0)
              wk <= wk - 1;
          end  // op=DEC
          12: ;  // op=SAVE
          13: ;  // op=IN
          14: ;  // op=WAIT
          15: ;  // op=LOAD
          default: ;
        endcase
      end
      S_SYNC: begin
        if (timing_0)
          ukprdy <= 0;
      end
      S_WAIT: ;
      S_LDI0: begin
        wk[3:0] <= inst;
      end
      S_LDI1: begin
        wk[7:4] <= inst;
      end
      S_BX: begin
        case (inst)
          0: begin
            if (!cond && !connected && FULL_SPEED)
              full_speed <= dpi[0];
          end  // op=BE
          default: ;
        endcase
      end
      S_B0: begin
        lb4 <= inst;
      end
      S_B1: ;
      S_HIZ: begin
        if (timing_0) begin
          ug <= 0;
        end
      end
      S_RX0: begin
        bitaddr <= 0;
        nak     <= 0;
        stall   <= 1;
        eot     <= 0;
        nrzrxct <= 0;
        timing  <= 0;
        ukprdy  <= 0;
        dis     <= 1;
      end
      S_RX1: begin
        if (timing_rx) begin
          if (data01) begin
            wk     <= wk - 1 + 16;  // increase by size of CRC16
            ukprdy <= 1;            // mark valid packet bytes
          end else if (payload && wk > 0)
            wk <= wk - 1;
          else if (eot) begin
            ukprdy <= 0;
            delay  <= 1;
          end
        end
      end
      S_TX0: begin
        sb[3:0] <= inst;
      end
      S_TX1: begin
        sb[7:4] <= inst;
      end
      S_TX2: begin
        delay <= 1;
      end
      S_SAVE0: begin
        addra <= inst;
      end
      S_SAVE1: begin
        addrb <= inst;
        if (addra == 15) begin
          connected <= inst != 0;
          conct     <= 0;
        end else
          save <= 1;
      end
      S_LOAD0: begin
        addra <= inst;
        load  <= 1;
      end
      S_LOAD1: ;
      S_LOAD2: begin
        wk <= load_data;
        sb <= load_data;
      end
      default: ;
    endcase

    // Sampling
    if (sample) begin
      ug <= 0;
      dis <= di;
      eot <= (eop || wk == 0);  // eop or packet length
      if (bitaddr == 16) begin
        nak   <= data[3:0] == 4'b1010;
        stall <= data[3:0] == 4'b1110;
      end
      if (nrzrxct != 6 && !(&bitaddr)) begin  // ensure bitaddr won't overflow
        data[6:0] <= data[7:1];
        data[7]   <= dis == di;  // testing bit equality
        bitaddr   <= bitaddr + 1;
      end
      if (dis == di)
        nrzrxct <= nrzrxct + 1;
      else
        nrzrxct <= 0;
      // A stuffed bit holds bitaddr; defer the byte strobe to the next data bit.
      if (ukprdy && nrzrxct != 6 && bitaddr[2:0] == 3'b000) begin
        ukpdat <= data;
        if (wk >= 15)  // ignore last two bytes (CRC of last part-packet)
          ukpstb <= 1;
      end
    end

    // Transmission
    if (transmission) begin
      ug <= 1;
      if (!ug)  // clear nrztxct when packet is initiated
        nrztxct <= 0;
      else if (dbit)
        nrztxct <= nrztxct + 1;
      else
        nrztxct <= 0;
      if (insth == 6 || insth == 10) begin  // op=OUTB, op=OUTR
        if (nrztxct != 6) begin
          up <= dbit ?  up : ~up;
          um <= dbit ? ~up :  up;
        end else begin
          up <= ~up;
          um <= up;
          nrztxct <= 0;
        end
      end else begin  // op=OUT4
        up <= sb[{sadr[2] | ~polarity, sadr[1:0]}];
        um <= sb[{sadr[2] |  polarity, sadr[1:0]}];
      end
      if (nrztxct != 6 && sadr > 0)
        sadr <= sadr - 1;
    end
  end
end

endmodule
`default_nettype wire
// vim:ts=2 sw=2 tw=120 et


`default_nettype none
`timescale 1ns / 1ps
module usb_hid_host_rom(
  input  wire       clk,

  input  wire [9:0] addr,
  output reg  [3:0] dout,
  input  wire       en
);

reg [3:0] mem [0:1023];

initial begin
    mem[0] = 4'h5;
    mem[1] = 4'hf;
    mem[2] = 4'hd;
    mem[3] = 4'h0;
    mem[4] = 4'he;
    mem[5] = 4'h9;
    mem[6] = 4'h1;
    mem[7] = 4'hc;
    mem[8] = 4'h3;
    mem[9] = 4'h9;
    mem[10] = 4'h0;
    mem[11] = 4'h1;
    mem[12] = 4'h0;
    mem[13] = 4'hc;
    mem[14] = 4'hf;
    mem[15] = 4'h0;
    mem[16] = 4'h1;
    mem[17] = 4'h8;
    mem[18] = 4'hc;
    mem[19] = 4'h0;
    mem[20] = 4'he;
    mem[21] = 4'hb;
    mem[22] = 4'h9;
    mem[23] = 4'h4;
    mem[24] = 4'h5;
    mem[25] = 4'h0;
    mem[26] = 4'h8;
    mem[27] = 4'h6;
    mem[28] = 4'h4;
    mem[29] = 4'h8;
    mem[30] = 4'ha;
    mem[31] = 4'hf;
    mem[32] = 4'h8;
    mem[33] = 4'he;
    mem[34] = 4'h5;
    mem[35] = 4'h1;
    mem[36] = 4'h0;
    mem[37] = 4'h8;
    mem[38] = 4'h2;
    mem[39] = 4'h8;
    mem[40] = 4'he;
    mem[41] = 4'he;
    mem[42] = 4'hc;
    mem[43] = 4'h0;
    mem[44] = 4'h0;
    mem[45] = 4'hc;
    mem[46] = 4'h1;
    mem[47] = 4'h1;
    mem[48] = 4'hc;
    mem[49] = 4'h2;
    mem[50] = 4'h2;
    mem[51] = 4'hc;
    mem[52] = 4'h3;
    mem[53] = 4'h3;
    mem[54] = 4'h8;
    mem[55] = 4'he;
    mem[56] = 4'h4;
    mem[57] = 4'h8;
    mem[58] = 4'ha;
    mem[59] = 4'hf;
    mem[60] = 4'h8;
    mem[61] = 4'h9;
    mem[62] = 4'h6;
    mem[63] = 4'h1;
    mem[64] = 4'h0;
    mem[65] = 4'h9;
    mem[66] = 4'h2;
    mem[67] = 4'h8;
    mem[68] = 4'he;
    mem[69] = 4'he;
    mem[70] = 4'hc;
    mem[71] = 4'h4;
    mem[72] = 4'h6;
    mem[73] = 4'hc;
    mem[74] = 4'h5;
    mem[75] = 4'h7;
    mem[76] = 4'hc;
    mem[77] = 4'h6;
    mem[78] = 4'h0;
    mem[79] = 4'h8;
    mem[80] = 4'he;
    mem[81] = 4'h4;
    mem[82] = 4'hf;
    mem[83] = 4'he;
    mem[84] = 4'h9;
    mem[85] = 4'h5;
    mem[86] = 4'h0;
    mem[87] = 4'h0;
    mem[88] = 4'h8;
    mem[89] = 4'h6;
    mem[90] = 4'h4;
    mem[91] = 4'h8;
    mem[92] = 4'ha;
    mem[93] = 4'hf;
    mem[94] = 4'h8;
    mem[95] = 4'h4;
    mem[96] = 4'h7;
    mem[97] = 4'h0;
    mem[98] = 4'h0;
    mem[99] = 4'h0;
    mem[100] = 4'h8;
    mem[101] = 4'he;
    mem[102] = 4'hf;
    mem[103] = 4'h8;
    mem[104] = 4'h0;
    mem[105] = 4'hd;
    mem[106] = 4'h8;
    mem[107] = 4'he;
    mem[108] = 4'hb;
    mem[109] = 4'h9;
    mem[110] = 4'h2;
    mem[111] = 4'h9;
    mem[112] = 4'h1;
    mem[113] = 4'h8;
    mem[114] = 4'he;
    mem[115] = 4'hd;
    mem[116] = 4'h8;
    mem[117] = 4'he;
    mem[118] = 4'hf;
    mem[119] = 4'h8;
    mem[120] = 4'he;
    mem[121] = 4'hf;
    mem[122] = 4'h8;
    mem[123] = 4'hc;
    mem[124] = 4'hf;
    mem[125] = 4'h8;
    mem[126] = 4'hf;
    mem[127] = 4'h7;
    mem[128] = 4'h1;
    mem[129] = 4'h0;
    mem[130] = 4'h4;
    mem[131] = 4'h8;
    mem[132] = 4'h8;
    mem[133] = 4'he;
    mem[134] = 4'h9;
    mem[135] = 4'h3;
    mem[136] = 4'h4;
    mem[137] = 4'h4;
    mem[138] = 4'hf;
    mem[139] = 4'hc;
    mem[140] = 4'h9;
    mem[141] = 4'h4;
    mem[142] = 4'h2;
    mem[143] = 4'h3;
    mem[144] = 4'h8;
    mem[145] = 4'hc;
    mem[146] = 4'hf;
    mem[147] = 4'h8;
    mem[148] = 4'ha;
    mem[149] = 4'h8;
    mem[150] = 4'h1;
    mem[151] = 4'h0;
    mem[152] = 4'h4;
    mem[153] = 4'h8;
    mem[154] = 4'h8;
    mem[155] = 4'he;
    mem[156] = 4'h8;
    mem[157] = 4'hc;
    mem[158] = 4'hf;
    mem[159] = 4'h8;
    mem[160] = 4'h0;
    mem[161] = 4'ha;
    mem[162] = 4'h1;
    mem[163] = 4'h8;
    mem[164] = 4'h4;
    mem[165] = 4'h2;
    mem[166] = 4'h0;
    mem[167] = 4'h0;
    mem[168] = 4'h8;
    mem[169] = 4'h8;
    mem[170] = 4'he;
    mem[171] = 4'h9;
    mem[172] = 4'h3;
    mem[173] = 4'he;
    mem[174] = 4'h2;
    mem[175] = 4'h9;
    mem[176] = 4'h4;
    mem[177] = 4'ha;
    mem[178] = 4'h2;
    mem[179] = 4'h8;
    mem[180] = 4'h6;
    mem[181] = 4'h5;
    mem[182] = 4'h0;
    mem[183] = 4'h0;
    mem[184] = 4'h8;
    mem[185] = 4'hc;
    mem[186] = 4'hf;
    mem[187] = 4'h8;
    mem[188] = 4'h5;
    mem[189] = 4'h9;
    mem[190] = 4'h1;
    mem[191] = 4'h0;
    mem[192] = 4'h4;
    mem[193] = 4'h8;
    mem[194] = 4'h8;
    mem[195] = 4'he;
    mem[196] = 4'h9;
    mem[197] = 4'h7;
    mem[198] = 4'ha;
    mem[199] = 4'h3;
    mem[200] = 4'h8;
    mem[201] = 4'he;
    mem[202] = 4'hf;
    mem[203] = 4'h8;
    mem[204] = 4'hc;
    mem[205] = 4'hc;
    mem[206] = 4'h8;
    mem[207] = 4'hb;
    mem[208] = 4'ha;
    mem[209] = 4'h8;
    mem[210] = 4'hc;
    mem[211] = 4'hf;
    mem[212] = 4'h8;
    mem[213] = 4'h3;
    mem[214] = 4'hb;
    mem[215] = 4'h1;
    mem[216] = 4'h0;
    mem[217] = 4'ha;
    mem[218] = 4'h2;
    mem[219] = 4'h0;
    mem[220] = 4'h8;
    mem[221] = 4'h8;
    mem[222] = 4'he;
    mem[223] = 4'h9;
    mem[224] = 4'h3;
    mem[225] = 4'ha;
    mem[226] = 4'h3;
    mem[227] = 4'h9;
    mem[228] = 4'h4;
    mem[229] = 4'h7;
    mem[230] = 4'h3;
    mem[231] = 4'h0;
    mem[232] = 4'hc;
    mem[233] = 4'hf;
    mem[234] = 4'h1;
    mem[235] = 4'h9;
    mem[236] = 4'h7;
    mem[237] = 4'h0;
    mem[238] = 4'h0;
    mem[239] = 4'h0;
    mem[240] = 4'h8;
    mem[241] = 4'h1;
    mem[242] = 4'he;
    mem[243] = 4'hb;
    mem[244] = 4'h9;
    mem[245] = 4'h4;
    mem[246] = 4'h1;
    mem[247] = 4'h0;
    mem[248] = 4'h2;
    mem[249] = 4'h8;
    mem[250] = 4'ha;
    mem[251] = 4'hd;
    mem[252] = 4'h1;
    mem[253] = 4'h0;
    mem[254] = 4'h8;
    mem[255] = 4'h8;
    mem[256] = 4'hf;
    mem[257] = 4'hb;
    mem[258] = 4'h9;
    mem[259] = 4'h2;
    mem[260] = 4'h0;
    mem[261] = 4'h0;
    mem[262] = 4'h8;
    mem[263] = 4'he;
    mem[264] = 4'hd;
    mem[265] = 4'h9;
    mem[266] = 4'h7;
    mem[267] = 4'h0;
    mem[268] = 4'h0;
    mem[269] = 4'h0;
    mem[270] = 4'h0;
    mem[271] = 4'h0;
    mem[272] = 4'hc;
    mem[273] = 4'hf;
    mem[274] = 4'h0;
    mem[275] = 4'h9;
    mem[276] = 4'h7;
    mem[277] = 4'h0;
    mem[278] = 4'h0;
    mem[279] = 4'h0;
    mem[280] = 4'h3;
    mem[281] = 4'h0;
    mem[282] = 4'h0;
    mem[283] = 4'h1;
    mem[284] = 4'h4;
    mem[285] = 4'h1;
    mem[286] = 4'h0;
    mem[287] = 4'h0;
    mem[288] = 4'he;
    mem[289] = 4'hb;
    mem[290] = 4'h9;
    mem[291] = 4'h4;
    mem[292] = 4'h8;
    mem[293] = 4'h4;
    mem[294] = 4'h5;
    mem[295] = 4'h1;
    mem[296] = 4'h8;
    mem[297] = 4'h2;
    mem[298] = 4'h0;
    mem[299] = 4'h0;
    mem[300] = 4'h8;
    mem[301] = 4'he;
    mem[302] = 4'hf;
    mem[303] = 4'hb;
    mem[304] = 4'h9;
    mem[305] = 4'h4;
    mem[306] = 4'hb;
    mem[307] = 4'h4;
    mem[308] = 4'h7;
    mem[309] = 4'h0;
    mem[310] = 4'h0;
    mem[311] = 4'h0;
    mem[312] = 4'h8;
    mem[313] = 4'he;
    mem[314] = 4'hf;
    mem[315] = 4'h6;
    mem[316] = 4'h0;
    mem[317] = 4'h8;
    mem[318] = 4'h6;
    mem[319] = 4'h1;
    mem[320] = 4'he;
    mem[321] = 4'h6;
    mem[322] = 4'h0;
    mem[323] = 4'h0;
    mem[324] = 4'h6;
    mem[325] = 4'h0;
    mem[326] = 4'h1;
    mem[327] = 4'h3;
    mem[328] = 4'h3;
    mem[329] = 4'h0;
    mem[330] = 4'h5;
    mem[331] = 4'h8;
    mem[332] = 4'h5;
    mem[333] = 4'hf;
    mem[334] = 4'h9;
    mem[335] = 4'h2;
    mem[336] = 4'he;
    mem[337] = 4'h4;
    mem[338] = 4'h9;
    mem[339] = 4'h3;
    mem[340] = 4'h4;
    mem[341] = 4'h4;
    mem[342] = 4'h7;
    mem[343] = 4'h0;
    mem[344] = 4'h8;
    mem[345] = 4'he;
    mem[346] = 4'hf;
    mem[347] = 4'h6;
    mem[348] = 4'h0;
    mem[349] = 4'h8;
    mem[350] = 4'h6;
    mem[351] = 4'h1;
    mem[352] = 4'he;
    mem[353] = 4'h6;
    mem[354] = 4'h1;
    mem[355] = 4'h0;
    mem[356] = 4'h6;
    mem[357] = 4'h8;
    mem[358] = 4'he;
    mem[359] = 4'h3;
    mem[360] = 4'h3;
    mem[361] = 4'h0;
    mem[362] = 4'h5;
    mem[363] = 4'h8;
    mem[364] = 4'h5;
    mem[365] = 4'hf;
    mem[366] = 4'h9;
    mem[367] = 4'h2;
    mem[368] = 4'h6;
    mem[369] = 4'h5;
    mem[370] = 4'h9;
    mem[371] = 4'h3;
    mem[372] = 4'h4;
    mem[373] = 4'h4;
    mem[374] = 4'h7;
    mem[375] = 4'h0;
    mem[376] = 4'h6;
    mem[377] = 4'h0;
    mem[378] = 4'h8;
    mem[379] = 4'h6;
    mem[380] = 4'h3;
    mem[381] = 4'hc;
    mem[382] = 4'h6;
    mem[383] = 4'h0;
    mem[384] = 4'h8;
    mem[385] = 4'h6;
    mem[386] = 4'h6;
    mem[387] = 4'h0;
    mem[388] = 4'h6;
    mem[389] = 4'h0;
    mem[390] = 4'h0;
    mem[391] = 4'h6;
    mem[392] = 4'h1;
    mem[393] = 4'h0;
    mem[394] = 4'h6;
    mem[395] = 4'h0;
    mem[396] = 4'h0;
    mem[397] = 4'h6;
    mem[398] = 4'h0;
    mem[399] = 4'h0;
    mem[400] = 4'h6;
    mem[401] = 4'h0;
    mem[402] = 4'h1;
    mem[403] = 4'h6;
    mem[404] = 4'h0;
    mem[405] = 4'h0;
    mem[406] = 4'h6;
    mem[407] = 4'h1;
    mem[408] = 4'he;
    mem[409] = 4'h6;
    mem[410] = 4'h4;
    mem[411] = 4'h9;
    mem[412] = 4'h3;
    mem[413] = 4'h3;
    mem[414] = 4'h0;
    mem[415] = 4'h5;
    mem[416] = 4'h9;
    mem[417] = 4'h7;
    mem[418] = 4'he;
    mem[419] = 4'hb;
    mem[420] = 4'h6;
    mem[421] = 4'h0;
    mem[422] = 4'h8;
    mem[423] = 4'h6;
    mem[424] = 4'h3;
    mem[425] = 4'hc;
    mem[426] = 4'h6;
    mem[427] = 4'h0;
    mem[428] = 4'h8;
    mem[429] = 4'h6;
    mem[430] = 4'h6;
    mem[431] = 4'h0;
    mem[432] = 4'h6;
    mem[433] = 4'h0;
    mem[434] = 4'h0;
    mem[435] = 4'h6;
    mem[436] = 4'h2;
    mem[437] = 4'h0;
    mem[438] = 4'h6;
    mem[439] = 4'h0;
    mem[440] = 4'h0;
    mem[441] = 4'h6;
    mem[442] = 4'h0;
    mem[443] = 4'h0;
    mem[444] = 4'h6;
    mem[445] = 4'h2;
    mem[446] = 4'h1;
    mem[447] = 4'h6;
    mem[448] = 4'h0;
    mem[449] = 4'h0;
    mem[450] = 4'h6;
    mem[451] = 4'h4;
    mem[452] = 4'ha;
    mem[453] = 4'h6;
    mem[454] = 4'h4;
    mem[455] = 4'hf;
    mem[456] = 4'h3;
    mem[457] = 4'h3;
    mem[458] = 4'h0;
    mem[459] = 4'h5;
    mem[460] = 4'h9;
    mem[461] = 4'h7;
    mem[462] = 4'he;
    mem[463] = 4'hb;
    mem[464] = 4'h6;
    mem[465] = 4'h0;
    mem[466] = 4'h8;
    mem[467] = 4'h6;
    mem[468] = 4'h3;
    mem[469] = 4'hc;
    mem[470] = 4'h6;
    mem[471] = 4'h0;
    mem[472] = 4'h0;
    mem[473] = 4'h6;
    mem[474] = 4'h5;
    mem[475] = 4'h0;
    mem[476] = 4'h6;
    mem[477] = 4'h1;
    mem[478] = 4'h0;
    mem[479] = 4'h6;
    mem[480] = 4'h0;
    mem[481] = 4'h0;
    mem[482] = 4'h6;
    mem[483] = 4'h0;
    mem[484] = 4'h0;
    mem[485] = 4'h6;
    mem[486] = 4'h0;
    mem[487] = 4'h0;
    mem[488] = 4'h6;
    mem[489] = 4'h0;
    mem[490] = 4'h0;
    mem[491] = 4'h6;
    mem[492] = 4'h0;
    mem[493] = 4'h0;
    mem[494] = 4'h6;
    mem[495] = 4'hb;
    mem[496] = 4'he;
    mem[497] = 4'h6;
    mem[498] = 4'h5;
    mem[499] = 4'h2;
    mem[500] = 4'h3;
    mem[501] = 4'h3;
    mem[502] = 4'h0;
    mem[503] = 4'h5;
    mem[504] = 4'h9;
    mem[505] = 4'h7;
    mem[506] = 4'he;
    mem[507] = 4'hb;
    mem[508] = 4'h6;
    mem[509] = 4'h0;
    mem[510] = 4'h8;
    mem[511] = 4'h6;
    mem[512] = 4'h3;
    mem[513] = 4'hc;
    mem[514] = 4'h6;
    mem[515] = 4'h0;
    mem[516] = 4'h0;
    mem[517] = 4'h6;
    mem[518] = 4'h9;
    mem[519] = 4'h0;
    mem[520] = 4'h6;
    mem[521] = 4'h1;
    mem[522] = 4'h0;
    mem[523] = 4'h6;
    mem[524] = 4'h0;
    mem[525] = 4'h0;
    mem[526] = 4'h6;
    mem[527] = 4'h0;
    mem[528] = 4'h0;
    mem[529] = 4'h6;
    mem[530] = 4'h0;
    mem[531] = 4'h0;
    mem[532] = 4'h6;
    mem[533] = 4'h0;
    mem[534] = 4'h0;
    mem[535] = 4'h6;
    mem[536] = 4'h0;
    mem[537] = 4'h0;
    mem[538] = 4'h6;
    mem[539] = 4'h7;
    mem[540] = 4'h2;
    mem[541] = 4'h6;
    mem[542] = 4'h5;
    mem[543] = 4'h2;
    mem[544] = 4'h3;
    mem[545] = 4'h3;
    mem[546] = 4'h0;
    mem[547] = 4'h5;
    mem[548] = 4'h9;
    mem[549] = 4'h7;
    mem[550] = 4'he;
    mem[551] = 4'hb;
    mem[552] = 4'h6;
    mem[553] = 4'h0;
    mem[554] = 4'h8;
    mem[555] = 4'h6;
    mem[556] = 4'h3;
    mem[557] = 4'hc;
    mem[558] = 4'h6;
    mem[559] = 4'h1;
    mem[560] = 4'h2;
    mem[561] = 4'h6;
    mem[562] = 4'ha;
    mem[563] = 4'h0;
    mem[564] = 4'h6;
    mem[565] = 4'h0;
    mem[566] = 4'h0;
    mem[567] = 4'h6;
    mem[568] = 4'h0;
    mem[569] = 4'h0;
    mem[570] = 4'h6;
    mem[571] = 4'h0;
    mem[572] = 4'h0;
    mem[573] = 4'h6;
    mem[574] = 4'h0;
    mem[575] = 4'h0;
    mem[576] = 4'h6;
    mem[577] = 4'h0;
    mem[578] = 4'h0;
    mem[579] = 4'h6;
    mem[580] = 4'h0;
    mem[581] = 4'h0;
    mem[582] = 4'h6;
    mem[583] = 4'h6;
    mem[584] = 4'hd;
    mem[585] = 4'h6;
    mem[586] = 4'h0;
    mem[587] = 4'h2;
    mem[588] = 4'h3;
    mem[589] = 4'h3;
    mem[590] = 4'h0;
    mem[591] = 4'h5;
    mem[592] = 4'h9;
    mem[593] = 4'h7;
    mem[594] = 4'he;
    mem[595] = 4'hb;
    mem[596] = 4'h6;
    mem[597] = 4'h0;
    mem[598] = 4'h8;
    mem[599] = 4'h6;
    mem[600] = 4'h3;
    mem[601] = 4'hc;
    mem[602] = 4'h6;
    mem[603] = 4'h1;
    mem[604] = 4'h2;
    mem[605] = 4'h6;
    mem[606] = 4'hb;
    mem[607] = 4'h0;
    mem[608] = 4'h6;
    mem[609] = 4'h0;
    mem[610] = 4'h0;
    mem[611] = 4'h6;
    mem[612] = 4'h0;
    mem[613] = 4'h0;
    mem[614] = 4'h6;
    mem[615] = 4'h0;
    mem[616] = 4'h0;
    mem[617] = 4'h6;
    mem[618] = 4'h0;
    mem[619] = 4'h0;
    mem[620] = 4'h6;
    mem[621] = 4'h0;
    mem[622] = 4'h0;
    mem[623] = 4'h6;
    mem[624] = 4'h0;
    mem[625] = 4'h0;
    mem[626] = 4'h6;
    mem[627] = 4'h6;
    mem[628] = 4'hc;
    mem[629] = 4'h6;
    mem[630] = 4'h0;
    mem[631] = 4'he;
    mem[632] = 4'h3;
    mem[633] = 4'h3;
    mem[634] = 4'h0;
    mem[635] = 4'h5;
    mem[636] = 4'h9;
    mem[637] = 4'h7;
    mem[638] = 4'he;
    mem[639] = 4'hb;
    mem[640] = 4'h6;
    mem[641] = 4'h0;
    mem[642] = 4'h8;
    mem[643] = 4'h6;
    mem[644] = 4'h3;
    mem[645] = 4'hc;
    mem[646] = 4'h6;
    mem[647] = 4'h1;
    mem[648] = 4'h8;
    mem[649] = 4'h6;
    mem[650] = 4'h6;
    mem[651] = 4'h0;
    mem[652] = 4'h6;
    mem[653] = 4'h0;
    mem[654] = 4'h0;
    mem[655] = 4'h6;
    mem[656] = 4'h2;
    mem[657] = 4'h2;
    mem[658] = 4'h6;
    mem[659] = 4'h0;
    mem[660] = 4'h0;
    mem[661] = 4'h6;
    mem[662] = 4'h0;
    mem[663] = 4'h0;
    mem[664] = 4'h6;
    mem[665] = 4'h9;
    mem[666] = 4'h0;
    mem[667] = 4'h6;
    mem[668] = 4'h0;
    mem[669] = 4'h0;
    mem[670] = 4'h6;
    mem[671] = 4'he;
    mem[672] = 4'he;
    mem[673] = 4'h6;
    mem[674] = 4'hf;
    mem[675] = 4'h0;
    mem[676] = 4'h3;
    mem[677] = 4'h3;
    mem[678] = 4'h0;
    mem[679] = 4'h5;
    mem[680] = 4'h9;
    mem[681] = 4'h7;
    mem[682] = 4'he;
    mem[683] = 4'hb;
    mem[684] = 4'h6;
    mem[685] = 4'h0;
    mem[686] = 4'h8;
    mem[687] = 4'h6;
    mem[688] = 4'h3;
    mem[689] = 4'hc;
    mem[690] = 4'h6;
    mem[691] = 4'h1;
    mem[692] = 4'h0;
    mem[693] = 4'h6;
    mem[694] = 4'h3;
    mem[695] = 4'h0;
    mem[696] = 4'h6;
    mem[697] = 4'h2;
    mem[698] = 4'h0;
    mem[699] = 4'h6;
    mem[700] = 4'he;
    mem[701] = 4'h5;
    mem[702] = 4'h6;
    mem[703] = 4'he;
    mem[704] = 4'hc;
    mem[705] = 4'h3;
    mem[706] = 4'h3;
    mem[707] = 4'h0;
    mem[708] = 4'h5;
    mem[709] = 4'h9;
    mem[710] = 4'h7;
    mem[711] = 4'he;
    mem[712] = 4'hb;
    mem[713] = 4'h0;
    mem[714] = 4'h0;
    mem[715] = 4'h0;
    mem[716] = 4'h6;
    mem[717] = 4'h0;
    mem[718] = 4'h8;
    mem[719] = 4'h6;
    mem[720] = 4'h3;
    mem[721] = 4'hc;
    mem[722] = 4'h6;
    mem[723] = 4'h1;
    mem[724] = 4'hc;
    mem[725] = 4'h6;
    mem[726] = 4'h1;
    mem[727] = 4'h0;
    mem[728] = 4'h6;
    mem[729] = 4'h0;
    mem[730] = 4'h0;
    mem[731] = 4'h6;
    mem[732] = 4'h1;
    mem[733] = 4'h0;
    mem[734] = 4'h6;
    mem[735] = 4'h0;
    mem[736] = 4'h0;
    mem[737] = 4'h6;
    mem[738] = 4'h0;
    mem[739] = 4'h0;
    mem[740] = 4'h6;
    mem[741] = 4'h4;
    mem[742] = 4'h1;
    mem[743] = 4'h6;
    mem[744] = 4'h0;
    mem[745] = 4'h0;
    mem[746] = 4'h6;
    mem[747] = 4'h0;
    mem[748] = 4'h5;
    mem[749] = 4'h6;
    mem[750] = 4'h8;
    mem[751] = 4'h6;
    mem[752] = 4'h3;
    mem[753] = 4'h3;
    mem[754] = 4'h0;
    mem[755] = 4'h5;
    mem[756] = 4'h9;
    mem[757] = 4'h7;
    mem[758] = 4'he;
    mem[759] = 4'hb;
    mem[760] = 4'h1;
    mem[761] = 4'h0;
    mem[762] = 4'h4;
    mem[763] = 4'h0;
    mem[764] = 4'hd;
    mem[765] = 4'h0;
    mem[766] = 4'h0;
    mem[767] = 4'h0;
    mem[768] = 4'h5;
    mem[769] = 4'h9;
    mem[770] = 4'h0;
    mem[771] = 4'h0;
    mem[772] = 4'hc;
    mem[773] = 4'h5;
    mem[774] = 4'h7;
    mem[775] = 4'h0;
    mem[776] = 4'h6;
    mem[777] = 4'h0;
    mem[778] = 4'h8;
    mem[779] = 4'h6;
    mem[780] = 4'hd;
    mem[781] = 4'h2;
    mem[782] = 4'h6;
    mem[783] = 4'h0;
    mem[784] = 4'h0;
    mem[785] = 4'h6;
    mem[786] = 4'h0;
    mem[787] = 4'h1;
    mem[788] = 4'h3;
    mem[789] = 4'h3;
    mem[790] = 4'h0;
    mem[791] = 4'h5;
    mem[792] = 4'h7;
    mem[793] = 4'h0;
    mem[794] = 4'h0;
    mem[795] = 4'h0;
    mem[796] = 4'h6;
    mem[797] = 4'h0;
    mem[798] = 4'h8;
    mem[799] = 4'h6;
    mem[800] = 4'hd;
    mem[801] = 4'h2;
    mem[802] = 4'h6;
    mem[803] = 4'h1;
    mem[804] = 4'h0;
    mem[805] = 4'h6;
    mem[806] = 4'h8;
    mem[807] = 4'he;
    mem[808] = 4'h3;
    mem[809] = 4'h3;
    mem[810] = 4'h0;
    mem[811] = 4'h5;
    mem[812] = 4'h7;
    mem[813] = 4'h0;
    mem[814] = 4'h0;
    mem[815] = 4'h0;
    mem[816] = 4'h6;
    mem[817] = 4'h0;
    mem[818] = 4'h8;
    mem[819] = 4'h6;
    mem[820] = 4'h1;
    mem[821] = 4'he;
    mem[822] = 4'ha;
    mem[823] = 4'ha;
    mem[824] = 4'ha;
    mem[825] = 4'hb;
    mem[826] = 4'h3;
    mem[827] = 4'h3;
    mem[828] = 4'h0;
    mem[829] = 4'h5;
    mem[830] = 4'h7;
    mem[831] = 4'h0;
    mem[832] = 4'h6;
    mem[833] = 4'h0;
    mem[834] = 4'h8;
    mem[835] = 4'h6;
    mem[836] = 4'h9;
    mem[837] = 4'h6;
    mem[838] = 4'h6;
    mem[839] = 4'h0;
    mem[840] = 4'h0;
    mem[841] = 4'h6;
    mem[842] = 4'h0;
    mem[843] = 4'h1;
    mem[844] = 4'h3;
    mem[845] = 4'h3;
    mem[846] = 4'h0;
    mem[847] = 4'h5;
    mem[848] = 4'h7;
    mem[849] = 4'h0;
    mem[850] = 4'h0;
    mem[851] = 4'h0;
    mem[852] = 4'h6;
    mem[853] = 4'h0;
    mem[854] = 4'h8;
    mem[855] = 4'h6;
    mem[856] = 4'h9;
    mem[857] = 4'h6;
    mem[858] = 4'h6;
    mem[859] = 4'h1;
    mem[860] = 4'h0;
    mem[861] = 4'h6;
    mem[862] = 4'h8;
    mem[863] = 4'he;
    mem[864] = 4'h3;
    mem[865] = 4'h3;
    mem[866] = 4'h0;
    mem[867] = 4'h5;
    mem[868] = 4'h7;
    mem[869] = 4'h0;
    mem[870] = 4'h0;
    mem[871] = 4'h0;
    mem[872] = 4'h6;
    mem[873] = 4'h0;
    mem[874] = 4'h8;
    mem[875] = 4'h6;
    mem[876] = 4'h9;
    mem[877] = 4'h6;
    mem[878] = 4'ha;
    mem[879] = 4'h8;
    mem[880] = 4'ha;
    mem[881] = 4'h9;
    mem[882] = 4'h3;
    mem[883] = 4'h3;
    mem[884] = 4'h0;
    mem[885] = 4'h5;
    mem[886] = 4'h7;
    mem[887] = 4'h0;
    mem[888] = 4'h6;
    mem[889] = 4'h0;
    mem[890] = 4'h8;
    mem[891] = 4'h6;
    mem[892] = 4'h2;
    mem[893] = 4'hd;
    mem[894] = 4'h3;
    mem[895] = 4'h3;
    mem[896] = 4'h0;
    mem[897] = 4'h5;
    mem[898] = 4'h7;
    mem[899] = 4'h0;
    mem[900] = 4'h9;
    mem[901] = 4'h0;
    mem[902] = 4'h4;
    mem[903] = 4'h4;
    mem[904] = 4'h9;
    mem[905] = 4'h6;
    mem[906] = 4'h6;
    mem[907] = 4'he;
    mem[908] = 4'h6;
    mem[909] = 4'h0;
    mem[910] = 4'h8;
    mem[911] = 4'h6;
    mem[912] = 4'h5;
    mem[913] = 4'ha;
    mem[914] = 4'h6;
    mem[915] = 4'h0;
    mem[916] = 4'h0;
    mem[917] = 4'h6;
    mem[918] = 4'h0;
    mem[919] = 4'h1;
    mem[920] = 4'h3;
    mem[921] = 4'h3;
    mem[922] = 4'h0;
    mem[923] = 4'h5;
    mem[924] = 4'h7;
    mem[925] = 4'h0;
    mem[926] = 4'h0;
    mem[927] = 4'h0;
    mem[928] = 4'h8;
    mem[929] = 4'he;
    mem[930] = 4'hf;
    mem[931] = 4'h8;
    mem[932] = 4'h5;
    mem[933] = 4'hd;
    mem[934] = 4'h8;
    mem[935] = 4'hf;
    mem[936] = 4'hb;
    mem[937] = 4'h9;
    mem[938] = 4'h2;
    mem[939] = 4'h8;
    mem[940] = 4'he;
    mem[941] = 4'h9;
    mem[942] = 4'h3;
    mem[943] = 4'hd;
    mem[944] = 4'he;
    mem[945] = 4'h8;
    mem[946] = 4'he;
    mem[947] = 4'hd;
    mem[948] = 4'h7;
    mem[949] = 4'h0;
    mem[950] = 4'h0;
    mem[951] = 4'h0;
    mem[952] = 4'h8;
    mem[953] = 4'he;
    mem[954] = 4'hf;
    mem[955] = 4'h8;
    mem[956] = 4'h0;
    mem[957] = 4'hd;
    mem[958] = 4'h8;
    mem[959] = 4'hf;
    mem[960] = 4'hb;
    mem[961] = 4'h9;
    mem[962] = 4'h2;
    mem[963] = 4'he;
    mem[964] = 4'he;
    mem[965] = 4'h9;
    mem[966] = 4'h3;
    mem[967] = 4'h4;
    mem[968] = 4'h4;
    mem[969] = 4'h8;
    mem[970] = 4'he;
    mem[971] = 4'hd;
    mem[972] = 4'h9;
    mem[973] = 4'h4;
    mem[974] = 4'he;
    mem[975] = 4'he;
    mem[976] = 4'h7;
    mem[977] = 4'h0;
    mem[978] = 4'h0;
    mem[979] = 4'h0;
    mem[980] = 4'h6;
    mem[981] = 4'h0;
    mem[982] = 4'h8;
    mem[983] = 4'h6;
    mem[984] = 4'hb;
    mem[985] = 4'h4;
    mem[986] = 4'h6;
    mem[987] = 4'h0;
    mem[988] = 4'h0;
    mem[989] = 4'h6;
    mem[990] = 4'h0;
    mem[991] = 4'h0;
    mem[992] = 4'h3;
    mem[993] = 4'h3;
    mem[994] = 4'h0;
    mem[995] = 4'h5;
    mem[996] = 4'h9;
    mem[997] = 4'h7;
    mem[998] = 4'he;
    mem[999] = 4'hb;
    mem[1000] = 4'h8;
    mem[1001] = 4'he;
    mem[1002] = 4'hf;
    mem[1003] = 4'h8;
    mem[1004] = 4'h2;
    mem[1005] = 4'hc;
    mem[1006] = 4'h7;
    mem[1007] = 4'h0;
    mem[1008] = 4'h8;
    mem[1009] = 4'he;
    mem[1010] = 4'hf;
    mem[1011] = 4'h8;
    mem[1012] = 4'h7;
    mem[1013] = 4'hc;
    mem[1014] = 4'h7;
    mem[1015] = 4'h0;
    mem[1016] = 4'he;
    mem[1017] = 4'h9;
    mem[1018] = 4'h7;
    mem[1019] = 4'h1;
    mem[1020] = 4'he;
    mem[1021] = 4'h0;
    mem[1022] = 4'h0;
    mem[1023] = 4'h0;
end

always @(posedge clk)
  if (en)
    dout <= mem[addr];

endmodule
`default_nettype wire
// vim:ts=2 sw=2 tw=120 et
