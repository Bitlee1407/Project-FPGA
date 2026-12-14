// Receiver FPGA: laser sensor on PIN_103, Nokia 5110 on original pins.
// Transmitter protocol: 20 bits/s, idle laser OFF, START laser ON,
// 8 inverted HID bits LSB-first, STOP laser OFF.
// Light sensor must produce HIGH when illuminated, as in Senzor_Lumina.v.
module main (
    input  wire clk,                // 50 MHz, PIN_23
    input  wire sensor,             // Existing photoreceptor, PIN_103
    input  wire S1,                 // PIN_88 (reserved)
    input  wire S2,                 // PIN_89 (reserved)
    input  wire KEY3,               // PIN_90: clear screen (active LOW)
    input  wire KEY4,               // PIN_91 (reserved)
    output wire led1,              // PIN_87: LIGHT detected, active LOW
    output wire led2,              // PIN_86: valid HID frame, active LOW
    output wire led3,              // PIN_85: DARK detected, active LOW
    output wire buzzer,            // PIN_110: silent
    output reg  lcd_rst = 1'b0,    // PIN_144
    output reg  lcd_ce  = 1'b1,    // PIN_142
    output reg  lcd_dc  = 1'b0,    // PIN_138
    output reg  lcd_din = 1'b0,    // PIN_136
    output reg  lcd_clk = 1'b0     // PIN_133
);
    // ------------------------------------------------------------------
    // 1. Synchronize optical signal and suppress spikes shorter than 1 ms
    // ------------------------------------------------------------------
    reg [2:0] sensor_sync = 3'b000;
    reg sensor_level = 1'b0;
    reg [15:0] stable_count = 16'd0;

    always @(posedge clk) begin
        sensor_sync <= {sensor_sync[1:0], sensor};
        if (sensor_sync[2] == sensor_level)
            stable_count <= 16'd0;
        else if (stable_count == 16'd49999) begin // 1 ms at 50 MHz
            sensor_level <= sensor_sync[2];
            stable_count <= 16'd0;
        end else
            stable_count <= stable_count + 1'b1;
    end

    // ------------------------------------------------------------------
    // 2. Optical receiver, robust to delayed LOW transitions from the LDR
    // ------------------------------------------------------------------
    // Transmission protocol is unchanged: 20 bit/s, idle LOW, start HIGH,
    // 8 complemented HID bits LSB first, stop LOW.
    //
    // Strong illumination may make an LDR return slowly from HIGH to LOW.
    // The original decoder sampled just once, in the middle of each bit
    // (25 ms). An OFF pulse could therefore be present but not yet LOW at
    // the exact sampling time. In this receiver, any debounced LOW seen
    // during 30..47 ms of a data bit classifies that symbol as laser OFF.
    // The stop bit is assessed over 30..47 ms, to permit the receiver to
    // arm again before the next back-to-back start bit.
    //
    // Limits: no digital algorithm can reconstruct an OFF pulse if the
    // signal at PIN_103 never crosses the FPGA LOW threshold at all.
    localparam integer BIT_TICKS      = 2_500_000;  // 50 ms / 50 MHz
    localparam integer HALF_TICKS     = 1_250_000;  // 25 ms
    localparam integer LOW_WIN_BEGIN  = 1_500_000;  // 30 ms into bit
    localparam integer LOW_WIN_END    = 2_350_000;  // 47 ms, exclude boundary
    localparam integer STOP_TICKS     = 2_400_000;  // Stop decision at 48 ms

    localparam [2:0] RX_IDLE=0, RX_START=1, RX_ALIGN=2,
                     RX_DATA=3, RX_STOP=4;

    reg [2:0] rx_state = RX_IDLE;
    reg [21:0] rx_timer = 22'd0;
    reg [2:0] bit_index = 3'd0;
    reg [7:0] shift_data = 8'd0;
    reg [7:0] hid_code = 8'd0;
    reg hid_valid = 1'b0;
    reg sensor_prev = 1'b0;
    reg low_seen = 1'b0;

    // Rising edge is used, not a permanently illuminated HIGH level.
    wire start_edge = sensor_level && !sensor_prev;

    always @(posedge clk) begin
        sensor_prev <= sensor_level;
        hid_valid <= 1'b0;

        case (rx_state)
            RX_IDLE: begin
                low_seen <= 1'b0;
                if (start_edge) begin
                    rx_timer <= HALF_TICKS - 1;
                    rx_state <= RX_START;
                end
            end

            RX_START: begin
                // Qualify the HIGH start symbol at its midpoint.
                if (rx_timer != 0)
                    rx_timer <= rx_timer - 1'b1;
                else if (sensor_level) begin
                    // Wait to the start of the FIRST data-bit window.
                    rx_timer <= HALF_TICKS - 1;
                    rx_state <= RX_ALIGN;
                end else
                    rx_state <= RX_IDLE;
            end

            RX_ALIGN: begin
                if (rx_timer != 0)
                    rx_timer <= rx_timer - 1'b1;
                else begin
                    // First data bit starts 50 ms after observed start.
                    rx_timer <= BIT_TICKS - 1;
                    bit_index <= 3'd0;
                    low_seen <= 1'b0;
                    rx_state <= RX_DATA;
                end
            end

            RX_DATA: begin
                // Observe the late portion of the current 50 ms bit.
                // An OFF bit needs only ONE stable LOW in this window;
                // sensor_level has already passed the 1 ms glitch filter.
                if ((rx_timer <= (BIT_TICKS - LOW_WIN_BEGIN)) &&
                    (rx_timer >= (BIT_TICKS - LOW_WIN_END)) &&
                    !sensor_level)
                    low_seen <= 1'b1;

                if (rx_timer != 0)
                    rx_timer <= rx_timer - 1'b1;
                else begin
                    // TX sends complemented HID symbols; laser OFF = 1.
                    shift_data[bit_index] <= low_seen;
                    low_seen <= 1'b0;
                    if (bit_index == 3'd7) begin
                        rx_timer <= STOP_TICKS - 1;
                        rx_state <= RX_STOP;
                    end else begin
                        bit_index <= bit_index + 1'b1;
                        rx_timer <= BIT_TICKS - 1;
                    end
                end
            end

            RX_STOP: begin
                // Recognize an OFF stop bit even when LOW arrives AFTER
                // the 25 ms midpoint used by the original decoder.
                if ((rx_timer <= (STOP_TICKS - LOW_WIN_BEGIN)) &&
                    (rx_timer >= (STOP_TICKS - LOW_WIN_END)) &&
                    !sensor_level)
                    low_seen <= 1'b1;

                if (rx_timer != 0)
                    rx_timer <= rx_timer - 1'b1;
                else begin
                    if (low_seen) begin
                        hid_code <= shift_data;
                        hid_valid <= 1'b1;
                    end
                    low_seen <= 1'b0;
                    rx_state <= RX_IDLE;
                end
            end
            default: rx_state <= RX_IDLE;
        endcase
    end

    reg [23:0] rx_flash = 24'd0;
    always @(posedge clk) begin
        if (hid_valid)
            rx_flash <= 24'd9_999_999; // 200 ms confirmation pulse
        else if (rx_flash != 0)
            rx_flash <= rx_flash - 1'b1;
    end
    assign led1 = ~sensor_level; // Original source: light = LED on
    assign led2 = (rx_flash == 0);
    assign led3 = sensor_level;  // Original source: dark = LED on
    assign buzzer = 1'b1;        // Keep disabled like original project

    // ------------------------------------------------------------------
    // 3. USB HID keyboard code -> ASCII uppercase for LCD
    // ------------------------------------------------------------------
    function [7:0] hid_to_ascii;
        input [7:0] code;
        begin
            if (code >= 8'h04 && code <= 8'h1D)
                hid_to_ascii = code + 8'h3D;  // A-Z
            else if (code >= 8'h1E && code <= 8'h26)
                hid_to_ascii = code + 8'h13;  // 1-9
            else begin
                case (code)
                    8'h27: hid_to_ascii = "0";
                    8'h2C: hid_to_ascii = " ";
                    8'h2D: hid_to_ascii = "-";
                    8'h2E: hid_to_ascii = "=";
                    8'h33: hid_to_ascii = ";";
                    8'h36: hid_to_ascii = ",";
                    8'h37: hid_to_ascii = ".";
                    8'h38: hid_to_ascii = "/";
                    8'h28: hid_to_ascii = 8'h0D; // Enter
                    8'h2A: hid_to_ascii = 8'h08; // Backspace
                    default: hid_to_ascii = 8'h00;
                endcase
            end
        end
    endfunction

    // 84x48 pixels -> 14 characters per row, 6 text rows.
    reg [7:0] characters [0:83];
    reg [6:0] cursor = 7'd14;
    reg [6:0] clear_pos = 7'd0;
    reg clearing = 1'b0;
    reg [2:0] key3_sync = 3'b111;
    integer i;
    // Startup banner: visible as soon as the LCD has initialized.
    // Row 0 stays visible; received characters start on row 1.
    initial begin
        for (i=0; i<84; i=i+1)
            characters[i] = " ";
        characters[0]  = "L";
        characters[1]  = "A";
        characters[2]  = "S";
        characters[3]  = "E";
        characters[4]  = "R";
        characters[5]  = " ";
        characters[6]  = "R";
        characters[7]  = "X";
        characters[8]  = " ";
        characters[9]  = "R";
        characters[10] = "E";
        characters[11] = "A";
        characters[12] = "D";
        characters[13] = "Y";
    end

    wire [7:0] ascii_char = hid_to_ascii(hid_code);
    wire clear_button = (key3_sync[2:1] == 2'b10);

    always @(posedge clk) begin
        key3_sync <= {key3_sync[1:0], KEY3};
        if (clear_button) begin
            clearing <= 1'b1;
            clear_pos <= 7'd14; // Keep startup banner on row 0
        end else if (clearing) begin
            characters[clear_pos] <= " ";
            if (clear_pos == 7'd83) begin
                clearing <= 1'b0;
                cursor <= 7'd14;
            end else
                clear_pos <= clear_pos + 1'b1;
        end else if (hid_valid) begin
            if (ascii_char == 8'h08) begin   // Backspace
                if (cursor > 7'd14) begin
                    characters[cursor-1'b1] <= " ";
                    cursor <= cursor - 1'b1;
                end
            end else if (ascii_char == 8'h0D) begin // Enter
                if (cursor < 7'd28) cursor <= 7'd28;
                else if (cursor < 7'd42) cursor <= 7'd42;
                else if (cursor < 7'd56) cursor <= 7'd56;
                else if (cursor < 7'd70) cursor <= 7'd70;
                else                     cursor <= 7'd14;
            end else if (ascii_char != 0) begin
                characters[cursor] <= ascii_char;
                cursor <= (cursor == 7'd83) ? 7'd14 : cursor + 1'b1;
            end
        end
    end

    // ------------------------------------------------------------------
    // 4. Nokia 5110 LCD (PCD8544): SPI and original initialization values
    // ------------------------------------------------------------------
    function [7:0] init_byte;
        input [2:0] n;
        begin
            case (n)
                0: init_byte = 8'h21;
                1: init_byte = 8'hB8;
                2: init_byte = 8'h04;
                3: init_byte = 8'h14;
                4: init_byte = 8'h20;
                5: init_byte = 8'h0C;
                6: init_byte = 8'h80;
                7: init_byte = 8'h40;
                default: init_byte = 8'h00;
            endcase
        end
    endfunction

    // Standard 5x7 font; 5 vertical columns per character.
    // Packed bytes are col4..col0, accessed col0 first.
    function [39:0] glyph5;
        input [7:0] c;
        begin
            case (c)
            8'h20: glyph5 = 40'h0000000000; //  
            8'h21: glyph5 = 40'h00005F0000; // !
            8'h22: glyph5 = 40'h0007000700; // "
            8'h27: glyph5 = 40'h0000030500; // '
            8'h28: glyph5 = 40'h0041221C00; // (
            8'h29: glyph5 = 40'h001C224100; // )
            8'h2C: glyph5 = 40'h0000305000; // ,
            8'h2D: glyph5 = 40'h0808080808; // -
            8'h2E: glyph5 = 40'h0000606000; // .
            8'h2F: glyph5 = 40'h0204081020; // /
            8'h30: glyph5 = 40'h3E4549513E; // 0
            8'h31: glyph5 = 40'h00407F4200; // 1
            8'h32: glyph5 = 40'h4649516142; // 2
            8'h33: glyph5 = 40'h314B454121; // 3
            8'h34: glyph5 = 40'h107F121418; // 4
            8'h35: glyph5 = 40'h3945454527; // 5
            8'h36: glyph5 = 40'h3049494A3C; // 6
            8'h37: glyph5 = 40'h0305097101; // 7
            8'h38: glyph5 = 40'h3649494936; // 8
            8'h39: glyph5 = 40'h1E29494906; // 9
            8'h3A: glyph5 = 40'h0000363600; // :
            8'h3B: glyph5 = 40'h0000365600; // ;
            8'h3D: glyph5 = 40'h1414141414; // =
            8'h3F: glyph5 = 40'h0609510102; // ?
            8'h41: glyph5 = 40'h7E1111117E; // A
            8'h42: glyph5 = 40'h364949497F; // B
            8'h43: glyph5 = 40'h224141413E; // C
            8'h44: glyph5 = 40'h1C2241417F; // D
            8'h45: glyph5 = 40'h414949497F; // E
            8'h46: glyph5 = 40'h010909097F; // F
            8'h47: glyph5 = 40'h7A4949413E; // G
            8'h48: glyph5 = 40'h7F0808087F; // H
            8'h49: glyph5 = 40'h00417F4100; // I
            8'h4A: glyph5 = 40'h013F414020; // J
            8'h4B: glyph5 = 40'h412214087F; // K
            8'h4C: glyph5 = 40'h404040407F; // L
            8'h4D: glyph5 = 40'h7F020C027F; // M
            8'h4E: glyph5 = 40'h7F1008047F; // N
            8'h4F: glyph5 = 40'h3E4141413E; // O
            8'h50: glyph5 = 40'h060909097F; // P
            8'h51: glyph5 = 40'h5E2151413E; // Q
            8'h52: glyph5 = 40'h462919097F; // R
            8'h53: glyph5 = 40'h3149494946; // S
            8'h54: glyph5 = 40'h01017F0101; // T
            8'h55: glyph5 = 40'h3F4040403F; // U
            8'h56: glyph5 = 40'h1F2040201F; // V
            8'h57: glyph5 = 40'h3F4038403F; // W
            8'h58: glyph5 = 40'h6314081463; // X
            8'h59: glyph5 = 40'h0708700807; // Y
            8'h5A: glyph5 = 40'h4345495161; // Z
                default: glyph5 = 40'h0000000000;
            endcase
        end
    endfunction

    reg [1:0] phase = 2'd0;  // 0 init, 1 X=0, 2 Y=0, 3 framebuffer
    reg [2:0] init_index = 0;
    reg [2:0] page = 0;     // LCD Y: 0..5
    reg [3:0] char_x = 0;   // 14 cells horizontally
    reg [2:0] column = 0;   // 0..4 glyph; 5 separator

    wire [6:0] text_address = page * 7'd14 + char_x;
    wire [39:0] glyph = glyph5(characters[text_address]);
    wire [7:0] glyph_byte = (column == 3'd5) ? 8'h00 :
                                      (glyph >> {column,3'b000});
    wire [7:0] tx_byte =
        (phase == 0) ? init_byte(init_index) :
        (phase == 1) ? 8'h80 :
        (phase == 2) ? 8'h40 : glyph_byte;

    localparam [3:0] RESET_LOW=0, RESET_HIGH=1, LOAD=2,
                     CLOCK_UP=3, CLOCK_DOWN=4, BYTE_END=5,
                     ADVANCE=6;
    reg [3:0] state = RESET_LOW;
    reg [21:0] startup_timer = 0;
    reg [5:0] spi_div = 0;
    reg [7:0] shift_byte = 0;
    reg [2:0] spi_bit = 0;

    always @(posedge clk) begin
        case (state)
            RESET_LOW: begin
                lcd_rst <= 1'b0;
                lcd_ce  <= 1'b1;
                lcd_clk <= 1'b0;
                if (startup_timer == 22'd999999) begin
                    startup_timer <= 0;
                    lcd_rst <= 1'b1;
                    state <= RESET_HIGH;
                end else
                    startup_timer <= startup_timer + 1'b1;
            end
            RESET_HIGH: begin
                if (startup_timer == 22'd2499999) begin
                    startup_timer <= 0;
                    state <= LOAD;
                end else
                    startup_timer <= startup_timer + 1'b1;
            end
            LOAD: begin
                lcd_ce <= 1'b0;
                lcd_dc <= (phase == 3);
                lcd_clk <= 1'b0;
                lcd_din <= tx_byte[7];
                shift_byte <= tx_byte;
                spi_bit <= 7;
                spi_div <= 0;
                state <= CLOCK_UP;
            end
            CLOCK_UP: begin
                if (spi_div == 49) begin
                    spi_div <= 0;
                    lcd_clk <= 1'b1;
                    state <= CLOCK_DOWN;
                end else
                    spi_div <= spi_div + 1'b1;
            end
            CLOCK_DOWN: begin
                if (spi_div == 49) begin
                    spi_div <= 0;
                    lcd_clk <= 1'b0;
                    if (spi_bit == 0)
                        state <= BYTE_END;
                    else begin
                        spi_bit <= spi_bit - 1'b1;
                        lcd_din <= shift_byte[6];
                        shift_byte <= {shift_byte[6:0],1'b0};
                        state <= CLOCK_UP;
                    end
                end else
                    spi_div <= spi_div + 1'b1;
            end
            BYTE_END: begin
                lcd_ce <= 1'b1;
                state <= ADVANCE;
            end
            ADVANCE: begin
                state <= LOAD;
                if (phase == 0) begin
                    if (init_index == 3'd7)
                        phase <= 2'd1;
                    else
                        init_index <= init_index + 1'b1;
                end else if (phase == 1)
                    phase <= 2'd2;
                else if (phase == 2)
                    phase <= 2'd3;
                else begin
                    if (column == 3'd5) begin
                        column <= 0;
                        if (char_x == 4'd13) begin
                            char_x <= 0;
                            if (page == 3'd5) begin
                                page <= 0;
                                phase <= 2'd1;
                            end else
                                page <= page + 1'b1;
                        end else
                            char_x <= char_x + 1'b1;
                    end else
                        column <= column + 1'b1;
                end
            end
            default: state <= RESET_LOW;
        endcase
    end
endmodule
