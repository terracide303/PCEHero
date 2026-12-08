//
// pce_companion.v: PCEHero's glue to the MiSTle FPGA Companion (the MCU on the IcePi Zero 45F carrier).
// Derived from MiSTle-Dev/snescore src/mistle/companion.v (GPL-3): same SPI targets (SYS, HID, OSD, SDC), same SD card engine. What is different: the SNES
// cartridge header search is gone. A HuCard image is a plain ROM, with an optional 512-byte header (the file size is then 512 mod 1024): this module streams the
// payload, sector by sector, as bytes (dout/dout_valid), with `loading` high while it does, and reports the payload size in bytes (rom_bytes).
//
module pce_companion (
    input	  clk,
    input	  resetn,

    // sd card
    output	  sd_clk,
    inout	  sd_cmd,
    inout [3:0]	  sd_dat,

`ifdef VERILATOR
    // This interface is only exposed in simulation when there
    // is no spi bus and the sd card interface is driven directly
    input	  mcu_sdc_strobe,
    input	  mcu_data_start,
    input [7:0]	  mcu_data_out,	// from mcu
    output [7:0]  sdc_data_out,	// to mcu
    output	  sdc_int,
    input	  sdc_iack,
`else
    // FPGA Companion
    input	  mcu_din,
    output	  mcu_dout,
    input	  mcu_clk,
    input	  mcu_ss,
    output	  mcu_intn,
    input	  mcu_spare,

`ifdef MCU_ALT
    // Alternate Companion SPI interface
    // e.g. for the bl616 on the tang nano 20k
    input   mcu_alt_din,
    output  mcu_alt_dout,
    input   mcu_alt_clk,
    input   mcu_alt_ss,
    output  mcu_alt_intn,
`endif

     // OSD video overlay
    input	  osd_clk,
    output	  osd_enable,
    input [7:0]	  osd_x,
    input [7:0]	  osd_y,
    output [14:0] osd_color,

    input [1:0]	  buttons,

    output [11:0] joy1_btns,
    output [11:0] joy2_btns,

    output	  system_reset,
    output	  menu_ac, menu_scan, menu_bars, menu_tap, menu_over, menu_border, menu_sp64,      // OSD toggles: Arcade Card, CRT scanlines, 4:3 bars, Turbo Tap, Overscan visible, Border black, Extra sprites
    output [1:0] menu_pad,               // OSD list Controller: 0 = 2 Buttons, 1 = 2 Turbo, 2 = 6 Buttons
    output [5:0] menu_gp, menu_gc, menu_ga,   // OSD mixer levels (PSG, CD audio, ADPCM), 1/16 steps
    output [6:0] menu_gm,                      // OSD main volume, 1/16 steps
`endif

    // CD drive link (SPI target 5): the byte interface for rtl/cd/cd_spi.vhd, and its interrupt
    output	  cd_strobe,
    output	  cd_start,
    output [7:0]  cd_data_to_cd,
    input  [7:0]  cd_data_from_cd,
    input	  cd_int,

    // rom loader interface
    output [7:0]  dout,
    output	  dout_valid,
    output reg	  loading,
    output reg [23:0] rom_bytes,      // payload size of the image being loaded, valid from the start of the load
    output reg    loaded               // one pulse when the whole image has been streamed
);

`ifndef VERILATOR
`ifdef LATTICE
// filter companion SPI clock
wire [15:0] mcu_clk_i_d = { mcu_clk_i_d[14:0], mcu_clk } /* synthesis syn_keep=1 */ /* synthesis syn_dont_touch=1 */;
wire        mcu_clk_i   = ( mcu_clk_i && mcu_clk_i_d != 16'h0000) ||
                          (!mcu_clk_i && mcu_clk_i_d == 16'hffff) /* synthesis syn_keep=1 */ /* synthesis syn_dont_touch=1 */;
`else
wire mcu_clk_i = mcu_clk;
`endif

// 0=xy/ab, 1=yx/ba
wire       system_buttons_order;

wire       mcu_data_strobe;
wire	   mcu_data_start;
wire [7:0] mcu_data_in;
wire [7:0] mcu_data_out;

wire       mcu_sys_strobe;        // mcu message byte valid for sysctrl
wire       mcu_hid_strobe;        // -"- hid
wire       mcu_osd_strobe;        // -"- osd

wire [7:0] sys_data_out;
wire [7:0] hid_data_out;
wire [7:0] osd_data_out = 8'h55;  // OSD actually has no data output

`ifndef VERILATOR
// these are driven externally in simulation
wire       mcu_sdc_strobe;        // -"- sdc
wire [7:0] sdc_data_out;
`endif

`ifdef MCU_ALT
// intn and dout are outputs driven by the FPGA to the MCU
// din, ss and clk are inputs coming from the MCU
// onboard connection to on-board BL616 only newer 3921 assemblies
assign mcu_alt_intn = mcu_intn;
assign mcu_alt_dout = mcu_dout;

// by default the alternate mcu is being used. Once there is
// a select from the main mcu, then the connection is
// being switched
reg mcu_active_main;
always @(posedge clk) begin
    if(!resetn)
        mcu_active_main = 1'b0;
    else begin
        // mcu_active_main is activated once the regulatar/external companion
        // drives ss low. This means that the external companion
        // is connected and the FPGA switches its inputs to the
        // main ones. Until then the inputs of the alternate companion are
        // being used.
        if(mcu_ss == 1'b0)
            mcu_active_main = 1'b1;
    end
end

// switch between internal SPI connected to the on-board bl616
// or to the external one possibly connected to a M0S Dock
wire mcu_active_din = mcu_active_main?mcu_din:mcu_alt_din;
wire mcu_active_ss = mcu_active_main?mcu_ss:mcu_alt_ss;
wire mcu_active_clk = mcu_active_main?mcu_clk:mcu_alt_clk;
`endif

mcu_spi mcu (
  .clk(clk),
  .reset(!resetn),

  // SPI interface to FPGA Companion
`ifdef MCU_ALT
  .spi_io_ss (mcu_active_ss),
  .spi_io_clk(mcu_active_clk),
  .spi_io_din(mcu_active_din),
`else
  .spi_io_ss (mcu_ss),
  .spi_io_clk(mcu_clk),
  .spi_io_din(mcu_din),
`endif
  .spi_io_dout(mcu_dout),

  // byte wide data in/out to the submodules
  .mcu_sys_strobe(mcu_sys_strobe),
  .mcu_hid_strobe(mcu_hid_strobe),
  .mcu_osd_strobe(mcu_osd_strobe),
  .mcu_sdc_strobe(mcu_sdc_strobe),
  .mcu_cd_strobe(cd_strobe),
  .mcu_start(mcu_data_start),
  .mcu_dout(mcu_data_out),
  .mcu_sys_din(sys_data_out),
  .mcu_hid_din(hid_data_out),
  .mcu_osd_din(osd_data_out),
  .mcu_sdc_din(sdc_data_out),
  .mcu_cd_din(cd_data_from_cd)
);

assign cd_start = mcu_data_start;
assign cd_data_to_cd = mcu_data_out;
wire [7:0] int_ack;
`ifndef VERILATOR
// these are provided externally in simulation
wire sdc_iack = int_ack[3];
wire sdc_int;
`endif

hid hid (
  .clk(clk),
  .reset(!resetn),

  .data_in_strobe(mcu_hid_strobe),
  .data_in_start(mcu_data_start),
  .data_in(mcu_data_out),
  .data_out(hid_data_out),

  .buttons_order(system_buttons_order),
  .joystick0(joy1_btns),
  .joystick1(joy2_btns)
);


// the osd can be opened via select+start
wire osd_combo = joy1_btns == 12'b0000_0000_1100;

sysctrl sysctrl (
        .clk(clk),
        .reset(!resetn),

         // interface to send and receive generic system control
        .data_in_strobe(mcu_sys_strobe),
        .data_in_start(mcu_data_start),
        .data_in(mcu_data_out),
        .data_out(sys_data_out),

        // values controlled by the OSD
        .system_reset(system_reset),
	.system_buttons_order(system_buttons_order),
        .menu_ac(menu_ac), .menu_scan(menu_scan), .menu_bars(menu_bars), .menu_pad(menu_pad), .menu_tap(menu_tap), .menu_over(menu_over), .menu_border(menu_border), .menu_sp64(menu_sp64), .menu_gp(menu_gp), .menu_gc(menu_gc), .menu_ga(menu_ga), .menu_gm(menu_gm),

        .int_out_n(mcu_intn),
        .int_in( { 3'b000, cd_int, sdc_int, 3'b000 }),
        .int_ack( int_ack ),

        .buttons( { buttons[1] || osd_combo, buttons[0] } ),
        .color()
);

osd_u8g2 osd_u8g2 (
        .clk(clk),
        .reset(!resetn),

        .data_in_strobe(mcu_osd_strobe),
        .data_in_start(mcu_data_start),
        .data_in(mcu_data_out),

        // OSD video overlay
        .osd_clk(osd_clk),
        .osd_enable(osd_enable),
        .osd_x(osd_x),
        .osd_y(osd_y),
        .osd_color(osd_color)
);

`endif

// -------------------------- rom loader --------------------------
// image_mounted pulses when the MCU has told the FPGA which file (a contiguous run of sectors on the SD card) the user picked.
reg        streaming;
reg        has_header;

wire [23:0] image_size;     // image file size in bytes
wire image_mounted;

// IO requests to the sd card engine
reg	   sd_rd;
reg [31:0] sd_sector;
wire	   sd_busy;
wire	   sd_done;

// data from the sd card engine: one byte per sd_outen, address within the 512-byte sector
wire sd_outen;
wire [8:0] sd_outaddr;
wire [7:0] sd_outdata;

reg [14:0] sectors_left;

assign dout = sd_outdata;
assign dout_valid = streaming && sd_outen;

always @(posedge clk) begin
   loaded <= 1'b0;
   if(!resetn) begin
      streaming <= 1'b0;
      sd_rd <= 1'b0;
      loading <= 1'b0;
      rom_bytes <= 24'd0;
   end else begin
      if(sd_busy) sd_rd <= 1'b0;

      if(image_mounted) begin
         // size 512 mod 1024: a 512-byte header sits in front of the ROM, skip its sector
         has_header <= image_size[9];
         rom_bytes <= image_size[9] ? (image_size - 24'd512) : image_size;
         sectors_left <= image_size[9] ? (image_size[23:9] - 15'd1) : image_size[23:9];
         sd_sector <= image_size[9] ? 32'd1 : 32'd0;
         sd_rd <= 1'b1;
         streaming <= 1'b1;
         loading <= 1'b1;
      end

      if(sd_done && streaming) begin
         sectors_left <= sectors_left - 15'd1;
         if(sectors_left > 1) begin
            sd_sector <= sd_sector + 32'd1;
            sd_rd <= 1'b1;
         end else begin
            streaming <= 1'b0;
            loading <= 1'b0;
            loaded <= 1'b1;
         end
      end
   end
end

sd_card #(
    .CLK_DIV(3'd0)                  // for 21 Mhz clock
`ifdef VERILATOR
    , .SIMULATE(1)
`endif
) sd_card (
    .rstn(resetn),                  // rstn active-low, 1:working, 0:reset
    .clk(clk),                      // clock

    // SD card signals
    .sdclk(sd_clk),
    .sdcmd(sd_cmd),
    .sddat(sd_dat),

    // mcu interface
    .data_strobe(mcu_sdc_strobe),
    .data_start(mcu_data_start),
    .data_out(sdc_data_out),
    .data_in(mcu_data_out),

    .irq(sdc_int),
    .iack(sdc_iack),

    .image_mounted(image_mounted),
    .image_size(image_size),           // length of image file

    // user read sector command interface (sync with clk32)
    .rstart(sd_rd),
    .wstart(1'b0),
    .rsector(sd_sector),
    .rbusy(sd_busy),
    .rdone(sd_done),

    // sector data output interface (sync with clk32)
    .inbyte(),
    .outen(sd_outen),       // when outen=1, a byte of sector content is read out from outbyte
    .outaddr(sd_outaddr),   // outaddr from 0 to 511, because the sector size is 512
    .outbyte(sd_outdata)    // a byte of sector content
);

endmodule
