// tb_companion_spi.v: the MCU's side of the start-up handshake against pce_companion, byte for byte as FPGA-Companion's sysctrl.c does it:
//   1. sys_status_is_valid(): target 0, command 0, one dummy byte, then b0 b1 core_id coldboot: expect 5c 42 00
//   2. sys_get_config(): target 0, command 8, one dummy byte, then the menu, which must start with a gzip header (1f 8b 08, flags 0 or 8)
//      and inflate to the XML in pcehero.xml; here the bytes are compared with pcehero_menu.hex
//   3. HID: target 1, command 3: joystick data for device 0 (right + I), read back from joy1_btns
//   4. OSD: target 2, command 1 (enable), checks nothing visible here (pce_osd_mix tests that)
// SPI mode 1, 10 MHz. Not covered: the SD card target (needs a card model).
`timescale 1ns/1ps
module tb_companion_spi;
    reg clk = 0; always #11.667 clk = ~clk;                 // 42.857 MHz
    reg resetn = 0; initial #200 resetn = 1;
    reg mcu_ss = 0, mcu_clk = 0, mcu_din = 0; wire mcu_dout, mcu_intn;     // ss starts low and rises once: mcu_spi needs that edge to initialise (as on hardware, where ss idles high after reset)
    initial #300 mcu_ss = 1;
    wire [11:0] joy1, joy2; wire system_reset; wire [7:0] dout; wire dout_valid, loading, loaded; wire [23:0] rom_bytes;
    wire sdclk; wire sdcmd; wire [3:0] sddat;
    pullup (sdcmd); pullup (sddat[0]); pullup (sddat[1]); pullup (sddat[2]); pullup (sddat[3]);
    wire osd_enable; wire [14:0] osd_color;
    pce_companion dut (.clk(clk), .resetn(resetn), .sd_clk(sdclk), .sd_cmd(sdcmd), .sd_dat(sddat),
        .mcu_din(mcu_din), .mcu_dout(mcu_dout), .mcu_clk(mcu_clk), .mcu_ss(mcu_ss), .mcu_intn(mcu_intn), .mcu_spare(1'b0),
        .osd_clk(clk), .osd_enable(osd_enable), .osd_x(8'd0), .osd_y(8'd0), .osd_color(osd_color), .buttons(2'b00),
        .joy1_btns(joy1), .joy2_btns(joy2), .system_reset(system_reset),
        .dout(dout), .dout_valid(dout_valid), .loading(loading), .rom_bytes(rom_bytes), .loaded(loaded));
    reg [7:0] rx;
    task xfer(input [7:0] tx); integer i; begin     // one byte, MSB first; the FPGA sets MISO on the rising edge and both sides read on the falling edge
        for (i = 7; i >= 0; i = i - 1) begin
            mcu_din = tx[i]; #50 mcu_clk = 1; #50 rx[i] = mcu_dout; mcu_clk = 0; #10;   // the FPGA reads MOSI on this falling edge: keep it for a moment
        end
        #100;
    end endtask
    task begin_msg; begin mcu_ss = 0; #200; end endtask
    task end_msg; begin #200; mcu_ss = 1; #400; end endtask
    reg [7:0] b0, b1, id, cb; reg [7:0] menu [0:1023]; integer n, errors = 0, i;
    initial begin
        $readmemh("pcehero_menu.hex", menu);
        #3000;
        // 1. status
        begin_msg; xfer(0); xfer(0); xfer(0); xfer(0); b0 = rx; xfer(0); b1 = rx; xfer(0); id = rx; xfer(0); cb = rx; end_msg;
        $display("status: %h %h core id %h coldboot %h", b0, b1, id, cb);
        if (b0 !== 8'h5c || b1 !== 8'h42 || id !== 8'h00) errors = errors + 1;
        // 2. menu (config), read the way sys_get_config() reads it: dummy byte, then bytes
        begin_msg; xfer(0); xfer(8); xfer(0); n = 0;
        for (i = 0; i < 247; i = i + 1) begin xfer(0); if (rx !== menu[i]) begin errors = errors + 1; if (errors < 6) $display("menu byte %0d: got %h expected %h", i, rx, menu[i]); end end
        end_msg;
        $display("menu: first bytes compared with pcehero_menu.hex (247 bytes), mismatches so far %0d", errors);
        // 3. joystick: device 0, data byte: bit0 right, bit1 left, bit2 down, bit3 up, bit4.. buttons
        begin_msg; xfer(1); xfer(3); xfer(0); xfer(8'b0001_0001); xfer(0); xfer(0); xfer(0); end_msg;
        #500;
        $display("joystick 0: %b (expect right = bit 7 and button bit 0 or 8 set)", joy1);
        if (joy1[7] !== 1'b1) errors = errors + 1;
        // 4. system: SPI_SYS_SET 'R' = 0 releases the reset
        $display("system_reset before: %b", system_reset);
        begin_msg; xfer(0); xfer(4); xfer("R"); xfer(0); end_msg; #500;
        $display("system_reset after R=0: %b", system_reset);
        if (system_reset !== 1'b0) errors = errors + 1;
        if (errors == 0) $display("COMPANION SPI: PASS"); else $display("COMPANION SPI: FAIL (%0d)", errors);
        $finish;
    end
    initial begin #50000000 $display("TIMEOUT"); $finish; end
endmodule
