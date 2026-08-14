// ro_puf_tb.v
`timescale 1ns/1ps

module ro_puf_tb;

    localparam NUM_BITS     = 8;
    localparam MEASURE_CLKS = 50;

    reg                   clk;
    reg                   rst_n;
    reg                   start;
    reg  [NUM_BITS-1:0]   challenge;
    wire [NUM_BITS-1:0]   response;
    wire                  busy;
    wire                  done;

    ro_puf #(
        .NUM_BITS     (NUM_BITS),
        .COUNT_WIDTH  (20),
        .MEASURE_CLKS (MEASURE_CLKS)
    ) dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .start     (start),
        .challenge (challenge),
        .response  (response),
        .busy      (busy),
        .done      (done)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    task run_challenge(input [NUM_BITS-1:0] c);
        begin
            challenge = c;
            @(posedge clk);
            start = 1'b1;
            @(posedge clk);
            start = 1'b0;
            wait (done);
            $display("Challenge = %b  ->  Response = %b", c, response);
            @(posedge clk);
        end
    endtask

    initial begin
        rst_n     = 0;
        start     = 0;
        challenge = 0;
        #20;
        rst_n = 1;
        #10;

        run_challenge(8'h00);
        run_challenge(8'hFF);
        run_challenge(8'hAA);
        run_challenge(8'h55);
        run_challenge(8'h3C);

        #50;
        $display("Simulation complete.");
        $finish;
    end

endmodule