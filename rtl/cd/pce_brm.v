// pce_brm.v: the backup memory of the PC Engine CD unit (2 KB, page $F7 of the core, BRM_* port of pce_top), kept in logic cells (LUT RAM) because all 108 block RAMs are used. New for PCEHero.
// Two copies of the memory are written together: one is read by the core, one by the MCU (cd_spi commands 5 and 6), so neither read can disturb the other. Writes: the core wins if both write
// in the same clock (the MCU loads the saved data while the core is held in reset, so this does not happen). `dirty` = the core wrote since the MCU last started reading (cd_spi STATUS bit 1).
module pce_brm (
    input  wire        clk,
    input  wire [10:0] a,            // core port
    input  wire [7:0]  di,
    input  wire        we,
    output wire [7:0]  dout,
    input  wire [10:0] m_wa,         // MCU port: write address and data
    input  wire [7:0]  m_wd,
    input  wire        m_we,
    input  wire [10:0] m_ra,         // MCU read address (asynchronous read)
    output wire [7:0]  m_rd,
    input  wire        dirty_clr,
    output reg         dirty
);
    (* ram_style = "distributed" *) reg [7:0] mem_core [0:2047];
    (* ram_style = "distributed" *) reg [7:0] mem_mcu  [0:2047];
    wire        w_en = we | m_we;
    wire [10:0] w_a  = we ? a  : m_wa;
    wire [7:0]  w_d  = we ? di : m_wd;
    integer i;
    initial begin dirty = 1'b0; for (i = 0; i < 2048; i = i + 1) begin mem_core[i] = 8'h00; mem_mcu[i] = 8'h00; end end
    always @(posedge clk) begin
        if (w_en) begin mem_core[w_a] <= w_d; mem_mcu[w_a] <= w_d; end
        if (we) dirty <= 1'b1; else if (dirty_clr) dirty <= 1'b0;
    end
    // registered reads (one clock of latency, as the dual-port RAM of MiSTer's top level had): keeps the 128:1 read multiplexer out of the CPU's long paths. The core holds BRM_A for several clocks.
    reg [7:0] dq = 8'h00, mq = 8'h00;
    always @(posedge clk) begin dq <= mem_core[a]; mq <= mem_mcu[m_ra]; end
    assign dout = dq;
    assign m_rd = mq;
endmodule
