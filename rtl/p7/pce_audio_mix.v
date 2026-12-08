// pce_audio_mix.v: the three sound sources of the PC Engine (PSG, CD-DA, ADPCM) mixed to one 16-bit stereo sample and handed to the HDMI transmitter's clock domain. New for PCEHero.
// Levels are NOT tuned by ear (no hardware yet). PSG goes through at full level, exactly as in PCEHeroTN, whose HDMI sound reached a TV (pcehero_nano_top.v passes o_psg_sl/sr unchanged as the HDMI sample);
// CD-DA at 1/2 and ADPCM (mono) at 1/2 on both sides are guesses, the sum is clamped to 16 bit. Change the shifts below after listening.
// Hand-over: the sample is made in clk_sys; a toggle handshake moves it to clk_pixel and it is copied into audio_l / audio_r only on `tick` (the clock after an edge of the 48 kHz clk_audio),
// so the word the HDMI packet logic samples at the next clk_audio edge has been stable for half an audio period.
// 2026-12-08: GAINS = 1 turns the fixed shifts into the OSD mixer (owner request): a level for the PSG, the CD audio and the ADPCM and a main volume, each a 3-bit index from the menu. Source levels
// 0 / 25 / 50 / 75 / 100 / 150 / 200 / 200 %, main volume 25 / 50 / 75 / 100 / 150 / 200 / 300 / 400 % (the top two = MiSTer's Master Audio Boost 2x and 4x); defaults (PSG 100 %, CD 50 %, ADPCM 50 %,
// main 100 %) are the fixed shifts of before. Gains are in 1/8 steps, the source gain times the main gain is formed once (G, 1/64 steps), every source is multiplied by its G, the products are added
// and the sum is scaled back and clamped to 16 bit (a loud setting clips, it never wraps). Pipelined (the sample hand-over below takes many clocks per sample anyway). GAINS = 0 = as before.
module pce_audio_mix #(
    parameter PSG_SHIFT = 0, CDDA_SHIFT = 1, ADPCM_SHIFT = 1,     // right shifts (1 = half), GAINS = 0 only
    parameter GAINS = 0
) (
    input  wire               clk_sys,
    input  wire signed [15:0] psg_l, psg_r, cdda_l, cdda_r, adpcm,
    input  wire               clk_pixel,
    input  wire               tick,
    input  wire [2:0]         g_psg, g_cd, g_adpcm, g_main,       // OSD levels (GAINS = 1)
    output reg  [15:0]        audio_l, audio_r
);
    initial begin audio_l = 16'd0; audio_r = 16'd0; end
    function signed [15:0] sat(input signed [18:0] v);
        sat = (v > 19'sd32767) ? 16'sd32767 : (v < -19'sd32768) ? -16'sd32768 : v[15:0];
    endfunction
    wire signed [18:0] sl = (psg_l >>> PSG_SHIFT) + (cdda_l >>> CDDA_SHIFT) + (adpcm >>> ADPCM_SHIFT);
    wire signed [18:0] sr = (psg_r >>> PSG_SHIFT) + (cdda_r >>> CDDA_SHIFT) + (adpcm >>> ADPCM_SHIFT);
    // ---- the OSD mixer (GAINS = 1)
    function [4:0] gsrc(input [2:0] i);          // 1/8 steps: 0, 25, 50, 75, 100, 150, 200, 200 %
        case (i) 3'd0: gsrc = 5'd0; 3'd1: gsrc = 5'd2; 3'd2: gsrc = 5'd4; 3'd3: gsrc = 5'd6; 3'd4: gsrc = 5'd8; 3'd5: gsrc = 5'd12; default: gsrc = 5'd16; endcase
    endfunction
    function [5:0] gmain(input [2:0] i);         // 1/8 steps: 25, 50, 75, 100, 150, 200, 300, 400 %
        case (i) 3'd0: gmain = 6'd2; 3'd1: gmain = 6'd4; 3'd2: gmain = 6'd6; 3'd3: gmain = 6'd8; 3'd4: gmain = 6'd12; 3'd5: gmain = 6'd16; 3'd6: gmain = 6'd24; default: gmain = 6'd32; endcase
    endfunction
    reg [9:0] gp = 10'd64, gc = 10'd32, ga = 10'd32;                                   // source gain x main gain, 1/64 steps
    reg signed [26:0] pp_l = 0, pp_r = 0, pc_l = 0, pc_r = 0, pa = 0;                  // the products (16 bit sample x 10 bit gain)
    reg signed [28:0] sum_l = 0, sum_r = 0;
    reg signed [15:0] gl = 16'sd0, gr = 16'sd0;
    function signed [15:0] sat29(input signed [28:0] v);                               // v is in 1/64 steps
        reg signed [22:0] w;
        begin w = v >>> 6; sat29 = (w > 23'sd32767) ? 16'sd32767 : (w < -23'sd32768) ? -16'sd32768 : w[15:0]; end
    endfunction
    always @(posedge clk_sys) begin
        gp <= gsrc(g_psg) * gmain(g_main); gc <= gsrc(g_cd) * gmain(g_main); ga <= gsrc(g_adpcm) * gmain(g_main);
        pp_l <= psg_l * $signed({1'b0, gp});  pp_r <= psg_r * $signed({1'b0, gp});
        pc_l <= cdda_l * $signed({1'b0, gc}); pc_r <= cdda_r * $signed({1'b0, gc});
        pa   <= adpcm * $signed({1'b0, ga});
        sum_l <= pp_l + pc_l + pa; sum_r <= pp_r + pc_r + pa;
        gl <= sat29(sum_l); gr <= sat29(sum_r);
    end
    reg req = 0, ack_m = 0, ack_s = 0, ack_p = 0, rq_m = 0, rq_s = 0; reg [31:0] hold = 0;
    always @(posedge clk_sys) begin
        ack_m <= ack_p; ack_s <= ack_m;
        if (req == ack_s) begin hold <= GAINS ? {gr, gl} : {sat(sr), sat(sl)}; req <= ~req; end
    end
    always @(posedge clk_pixel) begin
        rq_m <= req; rq_s <= rq_m;
        if (tick && rq_s != ack_p) begin audio_l <= hold[15:0]; audio_r <= hold[31:16]; ack_p <= rq_s; end
    end
endmodule
