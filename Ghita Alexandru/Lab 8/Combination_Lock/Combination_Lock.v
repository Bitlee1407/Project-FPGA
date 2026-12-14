module Combination_Lock (
    input  wire clk,
    input  wire S1,
    input  wire S2,
    input  wire S3,
    input  wire S4,
    output reg  led1 = 1'b1,
    output reg  led2 = 1'b1,
    output reg  led3 = 1'b1,
    output reg  led4 = 1'b1,
    output reg  buzzer = 1'b1
);

    localparam [2:0] P0 = 3'd2;
    localparam [2:0] P1 = 3'd1;
    localparam [2:0] P2 = 3'd4;
    localparam [2:0] P3 = 3'd3;
    localparam [2:0] P4 = 3'd2;
    localparam [2:0] P5 = 3'd4;

    localparam [1:0] S_ENTRY    = 2'd0;
    localparam [1:0] S_WRONG    = 2'd1;
    localparam [1:0] S_LOCKOUT  = 2'd2;
    localparam [1:0] S_UNLOCKED = 2'd3;

    reg [1:0] s1_sync = 2'b11, s2_sync = 2'b11, s3_sync = 2'b11, s4_sync = 2'b11;
    reg [19:0] db1 = 0, db2 = 0, db3 = 0, db4 = 0;
    reg k1 = 1'b1, k2 = 1'b1, k3 = 1'b1, k4 = 1'b1;
    reg p1 = 1'b1, p2 = 1'b1, p3 = 1'b1, p4 = 1'b1;

    always @(posedge clk) begin
        s1_sync <= {s1_sync[0], S1};
        s2_sync <= {s2_sync[0], S2};
        s3_sync <= {s3_sync[0], S3};
        s4_sync <= {s4_sync[0], S4};

        if (s1_sync[1] == k1) db1 <= 0;
        else if (db1 == 20'd999_999) begin k1 <= s1_sync[1]; db1 <= 0; end
        else db1 <= db1 + 1'b1;

        if (s2_sync[1] == k2) db2 <= 0;
        else if (db2 == 20'd999_999) begin k2 <= s2_sync[1]; db2 <= 0; end
        else db2 <= db2 + 1'b1;

        if (s3_sync[1] == k3) db3 <= 0;
        else if (db3 == 20'd999_999) begin k3 <= s3_sync[1]; db3 <= 0; end
        else db3 <= db3 + 1'b1;

        if (s4_sync[1] == k4) db4 <= 0;
        else if (db4 == 20'd999_999) begin k4 <= s4_sync[1]; db4 <= 0; end
        else db4 <= db4 + 1'b1;

        p1 <= k1;
        p2 <= k2;
        p3 <= k3;
        p4 <= k4;
    end

    wire press1 = p1 & ~k1;
    wire press2 = p2 & ~k2;
    wire press3 = p3 & ~k3;
    wire press4 = p4 & ~k4;
    wire any_press = press1 | press2 | press3 | press4;

    wire [2:0] btn_val =
        press1 ? 3'd1 :
        press2 ? 3'd2 :
        press3 ? 3'd3 :
        press4 ? 3'd4 : 3'd0;

    function [2:0] expected_btn;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: expected_btn = P0;
                3'd1: expected_btn = P1;
                3'd2: expected_btn = P2;
                3'd3: expected_btn = P3;
                3'd4: expected_btn = P4;
                3'd5: expected_btn = P5;
                default: expected_btn = 3'd0;
            endcase
        end
    endfunction

    reg [1:0]  state = S_ENTRY;
    reg [2:0]  step = 0;
    reg        match = 1'b1;
    reg [1:0]  fail_count = 0;
    reg [28:0] timer = 0;
    reg [25:0] beep_timer = 0;
    reg [13:0] tone_div = 0;
    reg        tone = 1'b0;
    reg [24:0] blink_cnt = 0;

    wire step_ok = match && (btn_val == expected_btn(step));

    always @(posedge clk) begin
        blink_cnt <= blink_cnt + 1'b1;

        if (tone_div == 14'd12499) begin
            tone_div <= 0;
            tone <= ~tone;
        end else begin
            tone_div <= tone_div + 1'b1;
        end

        if (beep_timer > 0) begin
            beep_timer <= beep_timer - 1'b1;
            buzzer <= tone;
        end else begin
            buzzer <= 1'b1;
        end

        case (state)
            S_ENTRY: begin
                if (any_press) begin
                    if (step == 3'd5) begin
                        if (step_ok) begin
                            fail_count <= 0;
                            state <= S_UNLOCKED;
                        end else begin
                            if (fail_count == 2'd2) begin
                                fail_count <= 0;
                                timer <= 0;
                                beep_timer <= 26'd50_000_000;
                                state <= S_LOCKOUT;
                            end else begin
                                fail_count <= fail_count + 1'b1;
                                timer <= 0;
                                beep_timer <= 26'd25_000_000;
                                state <= S_WRONG;
                            end
                        end
                    end else begin
                        match <= step_ok;
                        step <= step + 1'b1;
                    end
                end
            end

            S_WRONG: begin
                if (timer == 29'd24_999_999) begin
                    timer <= 0;
                    step <= 0;
                    match <= 1'b1;
                    state <= S_ENTRY;
                end else begin
                    timer <= timer + 1'b1;
                end
            end

            S_LOCKOUT: begin
                if (timer == 29'd499_999_999) begin
                    timer <= 0;
                    step <= 0;
                    match <= 1'b1;
                    fail_count <= 0;
                    state <= S_ENTRY;
                end else begin
                    timer <= timer + 1'b1;
                end
            end

            S_UNLOCKED: begin
                if (any_press) begin
                    step <= 0;
                    match <= 1'b1;
                    state <= S_ENTRY;
                end
            end

            default: state <= S_ENTRY;
        endcase

        case (state)
            S_ENTRY: begin
                case (step)
                    3'd0: {led1, led2, led3, led4} <= 4'b1111;
                    3'd1: {led1, led2, led3, led4} <= 4'b0111;
                    3'd2: {led1, led2, led3, led4} <= 4'b0011;
                    3'd3: {led1, led2, led3, led4} <= 4'b0001;
                    3'd4: {led1, led2, led3, led4} <= {3'b000, blink_cnt[24]};
                    3'd5: {led1, led2, led3, led4} <= {3'b000, blink_cnt[22]};
                    default: {led1, led2, led3, led4} <= 4'b1111;
                endcase
            end
            S_WRONG:    {led1, led2, led3, led4} <= 4'b1111;
            S_LOCKOUT:  {led1, led2, led3, led4} <= {4{blink_cnt[23]}};
            S_UNLOCKED: {led1, led2, led3, led4} <= 4'b0000;
            default:    {led1, led2, led3, led4} <= 4'b1111;
        endcase
    end

endmodule
