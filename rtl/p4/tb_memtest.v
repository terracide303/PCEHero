// tb_memtest.v: sdram_memtest_top against the behavioural SDRAM model (8 MB, bank 0). Waits for one finished pass and reports.
`timescale 1ns/1ps
module tb_memtest;
    reg clk50 = 0; always #10 clk50 = ~clk50;
    wire O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n;
    wire [15:0] IO_sdram_dq; wire [12:0] O_sdram_addr; wire [1:0] O_sdram_ba, O_sdram_dqm; wire [4:0] led; wire uart_tx;
    sdram_memtest_top dut (.clk50(clk50), .O_sdram_clk(O_sdram_clk), .O_sdram_cke(O_sdram_cke), .O_sdram_cs_n(O_sdram_cs_n),
        .O_sdram_cas_n(O_sdram_cas_n), .O_sdram_ras_n(O_sdram_ras_n), .O_sdram_wen_n(O_sdram_wen_n), .IO_sdram_dq(IO_sdram_dq),
        .O_sdram_addr(O_sdram_addr), .O_sdram_ba(O_sdram_ba), .O_sdram_dqm(O_sdram_dqm), .led(led), .uart_tx(uart_tx));
    sdram_model #(.BANK_BITS(0)) sdram (.clk(O_sdram_clk), .cke(O_sdram_cke), .cs_n(O_sdram_cs_n), .ras_n(O_sdram_ras_n),
        .cas_n(O_sdram_cas_n), .we_n(O_sdram_wen_n), .ba(O_sdram_ba), .addr(O_sdram_addr), .dqm(O_sdram_dqm), .dq(IO_sdram_dq));
    always @(O_sdram_ba) if (O_sdram_ba !== 2'b00 && dut.reset_n) $display("note: bank %b used at %0t", O_sdram_ba, $time);
`ifdef BREAK
    initial begin wait (dut.phase == 2'd2); #1000; sdram.mem[22'h000100] = sdram.mem[22'h000100] ^ 16'h0008; end   // flip one bit in one word between the passes
`endif
    // UART monitor: 115200 8N1
    reg [7:0] rx; integer k;
    initial forever begin
        @(negedge uart_tx); #(8680/2 + 8680);
        for (k = 0; k < 8; k = k + 1) begin rx[k] = uart_tx; #8680; end
        $write("%c", rx);
    end
    initial begin
        wait (dut.passes >= 1);
        #6000000;   // let the UART line finish (53 characters at 115200 baud)
        $display("\npasses %0d  errors %0d  failed %b  first bad: addr %h got %h exp %h  (accesses per pass %0d)", dut.passes, dut.errs, dut.failed, dut.bad_addr, dut.bad_got, dut.bad_exp, 65580);
        $display("model timing violations: %0d", sdram.violations);
        if (dut.errs == 0 && sdram.violations == 0) $display("SDRAM MEMTEST: PASS"); else $display("SDRAM MEMTEST: FAIL");
        $finish;
    end
    initial begin #400000000 $display("TIMEOUT: no pass finished (phase %0d i %0d ready %b)", dut.phase, dut.i, dut.ready); $finish; end
endmodule
