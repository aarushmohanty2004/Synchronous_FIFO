`timescale 1ns/1ps

module tb_sync_fifo;

parameter DATA_WIDTH = 8;
parameter DEPTH = 16;
parameter ADDR_WIDTH = 4;

reg clk, rst_n, wr_en, rd_en;
reg [DATA_WIDTH-1:0] wr_data;

wire wr_full, rd_empty;
wire [DATA_WIDTH-1:0] rd_data;
wire [ADDR_WIDTH:0] count;

reg [DATA_WIDTH-1:0] model_mem [0:DEPTH-1];
integer model_wr_ptr;
integer model_rd_ptr;
integer model_count;
reg [DATA_WIDTH-1:0] model_rd_data;

integer cov_full;
integer cov_empty;
integer cov_simul;
integer cov_overflow;
integer cov_underflow;

integer cycle;
reg [8*32:1] current_test;
integer seed;

// DUT
sync_fifo #(
    .DATA_WIDTH(DATA_WIDTH),
    .DEPTH(DEPTH),
    .ADDR_WIDTH(ADDR_WIDTH)
) dut (
    .clk(clk),
    .rst_n(rst_n),
    .wr_en(wr_en),
    .wr_data(wr_data),
    .wr_full(wr_full),
    .rd_en(rd_en),
    .rd_data(rd_data),
    .rd_empty(rd_empty),
    .count(count)
);

// Clk generation
always #5 clk = ~clk;

// Golden Model
always @(posedge clk) begin
    if (!rst_n) begin
        model_wr_ptr  <= 0;
        model_rd_ptr  <= 0;
        model_count   <= 0;
        model_rd_data <= 0;
    end 
    else begin
        // WRITE
        if (wr_en && (model_count < DEPTH)) begin
            model_mem[model_wr_ptr] <= wr_data;
            model_wr_ptr <= (model_wr_ptr + 1) % DEPTH;
        end

        // READ
        if (rd_en && (model_count > 0)) begin
            model_rd_data <= model_mem[model_rd_ptr];
            model_rd_ptr <= (model_rd_ptr + 1) % DEPTH;
        end

        // COUNT UPDATE
        if (wr_en && !rd_en && (model_count < DEPTH))
            model_count <= model_count + 1;
        else if (rd_en && !wr_en && (model_count > 0))
            model_count <= model_count - 1;

        // COVERAGE COUNTERS
        if (model_count == DEPTH)          cov_full      <= cov_full + 1;
        if (model_count == 0)              cov_empty     <= cov_empty + 1;
        if (wr_en && rd_en && (model_count > 0) && (model_count < DEPTH))
                                           cov_simul     <= cov_simul + 1;
        if (wr_en && model_count == DEPTH) cov_overflow  <= cov_overflow + 1;
        if (rd_en && model_count == 0)     cov_underflow <= cov_underflow + 1;
    end
end

// Scoreboard
always @(negedge clk) begin
    if (rst_n) begin
        cycle = cycle + 1;

        // Data Check
        if (rd_data !== model_rd_data) begin
            $display("ERROR at cycle %0d | Time: %0t | Test: %0s | Seed: %0d", cycle, $time, current_test, seed);
            $display("  rd_data mismatch -> Expected: %0h, Got: %0h", model_rd_data, rd_data);
            $display("  Inputs: wr_en=%b, rd_en=%b, wr_data=%0h | Model Ptrs: wr=%0d, rd=%0d", wr_en, rd_en, wr_data, model_wr_ptr, model_rd_ptr);
            $finish;
        end

        // Count Check
        if (count !== model_count) begin
            $display("ERROR at cycle %0d | Time: %0t | Test: %0s | Seed: %0d", cycle, $time, current_test, seed);
            $display("  count mismatch -> Expected: %0d, Got: %0d", model_count, count);
            $display("  Inputs: wr_en=%b, rd_en=%b, wr_data=%0h | Model Ptrs: wr=%0d, rd=%0d", wr_en, rd_en, wr_data, model_wr_ptr, model_rd_ptr);
            $finish;
        end

        // Flag Check
        if (rd_empty !== (model_count == 0)) begin
            $display("ERROR at cycle %0d | Time: %0t | Test: %0s | Seed: %0d", cycle, $time, current_test, seed);
            $display("  rd_empty mismatch -> Expected: %0b, Got: %0b", (model_count == 0), rd_empty);
            $display("  Inputs: wr_en=%b, rd_en=%b, wr_data=%0h | Model Ptrs: wr=%0d, rd=%0d", wr_en, rd_en, wr_data, model_wr_ptr, model_rd_ptr);
            $finish;
        end

        if (wr_full !== (model_count == DEPTH)) begin
            $display("ERROR at cycle %0d | Time: %0t | Test: %0s | Seed: %0d", cycle, $time, current_test, seed);
            $display("  wr_full mismatch -> Expected: %0b, Got: %0b", (model_count == DEPTH), wr_full);
            $display("  Inputs: wr_en=%b, rd_en=%b, wr_data=%0h | Model Ptrs: wr=%0d, rd=%0d", wr_en, rd_en, wr_data, model_wr_ptr, model_rd_ptr);
            $finish;
        end
    end
end

// helper task
task apply_reset;
    begin
        @(negedge clk);
        rst_n   = 0;
        wr_en   = 0;
        rd_en   = 0;
        wr_data = 0;
        @(negedge clk);
        rst_n   = 1;
    end
endtask

initial begin
    clk = 0;
    rst_n = 0;
    wr_en = 0;
    rd_en = 0;
    wr_data = 0;

    cov_full = 0;
    cov_empty = 0;
    cov_simul = 0;
    cov_overflow = 0;
    cov_underflow = 0;
    cycle = 0;
    seed = 42;
    current_test = "INIT";

    // Reset Test
    current_test = "RESET_TEST";
    apply_reset();
    @(negedge clk);
    if (count !== 0 || rd_empty !== 1'b1 || wr_full !== 1'b0) begin
        $display("RESET TEST FAILED at time %0t", $time);
        $finish;
    end
    $display("RESET TEST PASSED");

    // Single Write Test
    current_test = "SINGLE_WRITE_READ";
    apply_reset();
    @(negedge clk);
    wr_en = 1; wr_data = 8'hAA;
    @(negedge clk);
    wr_en = 0;
    if (count !== 1) begin
        $display("SINGLE TEST FAILED: count did not increment to 1");
        $finish;
    end
    rd_en = 1;
    @(negedge clk);
    rd_en = 0;
    if (count !== 0 || rd_data !== 8'hAA) begin
        $display("SINGLE TEST FAILED: count or rd_data mismatch");
        $finish;
    end
    $display("SINGLE TEST PASSED");

    // Fill Test
    current_test = "FILL_TEST";
    apply_reset();
    repeat (DEPTH) begin
        @(negedge clk);
        wr_en = 1;
        wr_data = $random(seed);
    end
    @(negedge clk);
    wr_en = 0;
    if (count !== DEPTH || wr_full !== 1'b1) begin
        $display("FILL TEST FAILED: FIFO did not reach full state");
        $finish;
    end
    $display("FILL TEST PASSED");

    // Overflow Test
    current_test = "OVERFLOW_TEST";
    repeat (3) begin
        @(negedge clk);
        wr_en = 1;
        wr_data = $random(seed);
    end
    @(negedge clk);
    wr_en = 0;
    if (count !== DEPTH || wr_full !== 1'b1) begin
        $display("OVERFLOW TEST FAILED: state changed on full write");
        $finish;
    end
    $display("OVERFLOW TEST PASSED");

    // Drain Test
    current_test = "DRAIN_TEST";
    repeat (DEPTH) begin
        @(negedge clk);
        rd_en = 1;
    end
    @(negedge clk);
    rd_en = 0;
    if (count !== 0 || rd_empty !== 1'b1) begin
        $display("DRAIN TEST FAILED: FIFO did not drain to empty");
        $finish;
    end
    $display("DRAIN TEST PASSED");

    // Underflow Test
    current_test = "UNDERFLOW_TEST";
    repeat (3) begin
        @(negedge clk);
        rd_en = 1;
    end
    @(negedge clk);
    rd_en = 0;
    if (count !== 0 || rd_empty !== 1'b1) begin
        $display("UNDERFLOW TEST FAILED: state changed on empty read");
        $finish;
    end
    $display("UNDERFLOW TEST PASSED");

    // Simultaneous Test
    current_test = "SIMULTANEOUS_TEST";
    apply_reset();
    repeat (4) begin
        @(negedge clk);
        wr_en = 1;
        wr_data = $random(seed);
    end
    repeat (8) begin
        @(negedge clk);
        wr_en = 1;
        rd_en = 1;
        wr_data = $random(seed);
    end
    @(negedge clk);
    wr_en = 0;
    rd_en = 0;
    if (count !== 4) begin
        $display("SIMULTANEOUS TEST FAILED: expected count 4, got %0d", count);
        $finish;
    end
    $display("SIMULTANEOUS TEST PASSED");

    // Coverage Summary
    @(negedge clk);
    $display("\n===== COVERAGE =====");
    $display("Full = %0d", cov_full);
    $display("Empty = %0d", cov_empty);
    $display("Simultaneous = %0d", cov_simul);
    $display("Overflow = %0d", cov_overflow);
    $display("Underflow = %0d", cov_underflow);

    $display("\nALL TESTS PASSED");
    $finish;
end

endmodule