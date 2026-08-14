// ro_puf.v
// Ring Oscillator PUF - ro_cell + ro_puf top module
`timescale 1ns/1ps
module ro_cell #(
    parameter NUM_STAGES = 5   // must be ODD for oscillation
)(
    input  wire enable,
    output wire osc_out
);

    wire [NUM_STAGES-1:0] stage;

    nand #1 (stage[0], stage[NUM_STAGES-1], enable);

    genvar i;
    generate
        for (i = 1; i < NUM_STAGES; i = i + 1) begin : inv_chain
            not #1 (stage[i], stage[i-1]);
        end
    endgenerate

    assign osc_out = stage[NUM_STAGES-1];
// synthesis translate_off
    // Simulation-only jitter injection so RO_A and RO_B don't tick in
    // perfect lockstep (models real silicon process variation).
    initial begin
        forever begin
            #(10 + ($random % 7));
            force stage[0] = $random;
            #1;
            release stage[0];
        end
    end
// synthesis translate_on

endmodule


module ro_puf #(
    parameter NUM_BITS      = 8,
    parameter COUNT_WIDTH   = 20,
    parameter MEASURE_CLKS  = 1000
)(
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  start,
    input  wire [NUM_BITS-1:0]   challenge,
    output reg  [NUM_BITS-1:0]   response,
    output reg                   busy,
    output reg                   done
);

    wire [NUM_BITS-1:0] osc_a;
    wire [NUM_BITS-1:0] osc_b;
    reg  osc_enable;
    reg  clr_cnt;
    reg  measuring;

    reg [COUNT_WIDTH-1:0] count_a [0:NUM_BITS-1];
    reg [COUNT_WIDTH-1:0] count_b [0:NUM_BITS-1];
    reg [31:0] measure_cnt;

    integer idx;

    genvar g;
    generate
        for (g = 0; g < NUM_BITS; g = g + 1) begin : ro_pairs
            ro_cell #(.NUM_STAGES(5)) ro_a_inst (
                .enable  (osc_enable),
                .osc_out (osc_a[g])
            );
            ro_cell #(.NUM_STAGES(7)) ro_b_inst (
                .enable  (osc_enable),
                .osc_out (osc_b[g])
            );
        end
    endgenerate

    generate
        for (g = 0; g < NUM_BITS; g = g + 1) begin : counters
            always @(posedge osc_a[g] or posedge clr_cnt) begin
                if (clr_cnt)
                    count_a[g] <= {COUNT_WIDTH{1'b0}};
                else if (measuring)
                    count_a[g] <= count_a[g] + 1'b1;
            end

            always @(posedge osc_b[g] or posedge clr_cnt) begin
                if (clr_cnt)
                    count_b[g] <= {COUNT_WIDTH{1'b0}};
                else if (measuring)
                    count_b[g] <= count_b[g] + 1'b1;
            end
        end
    endgenerate

    localparam IDLE = 2'd0, CLEAR = 2'd1, MEASURE = 2'd2, EVAL = 2'd3;
    reg [1:0] state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= IDLE;
            osc_enable  <= 1'b0;
            clr_cnt     <= 1'b0;
            measuring   <= 1'b0;
            measure_cnt <= 32'd0;
            busy        <= 1'b0;
            done        <= 1'b0;
            response    <= {NUM_BITS{1'b0}};
        end else begin
            case (state)
                IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        state      <= CLEAR;
                        busy       <= 1'b1;
                        osc_enable <= 1'b1;
                        clr_cnt    <= 1'b1;
                    end
                end

                CLEAR: begin
                    clr_cnt     <= 1'b0;
                    measure_cnt <= 32'd0;
                    measuring   <= 1'b1;
                    state       <= MEASURE;
                end

                MEASURE: begin
                    if (measure_cnt >= MEASURE_CLKS) begin
                        measuring  <= 1'b0;
                        osc_enable <= 1'b0;
                        state      <= EVAL;
                    end else begin
                        measure_cnt <= measure_cnt + 1'b1;
                    end
                end

                EVAL: begin
                    for (idx = 0; idx < NUM_BITS; idx = idx + 1) begin
                        response[idx] <= (count_a[idx] > count_b[idx]) ? 1'b1 : 1'b0;
                    end
                    done  <= 1'b1;
                    busy  <= 1'b0;
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule