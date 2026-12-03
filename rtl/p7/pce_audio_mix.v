// pce_audio_mix.v: the three sound sources of the PC Engine (PSG, CD-DA, ADPCM) mixed to one 16-bit stereo sample and handed to the HDMI transmitter's clock domain. New for PCEHero.
// Levels are NOT tuned by ear (no hardware yet). PSG goes through at full level, exactly as in PCEHeroTN, whose HDMI sound reached a TV (pcehero_nano_top.v passes o_psg_sl/sr unchanged as the HDMI sample);
// CD-DA at 1/2 and ADPCM (mono) at 1/2 on both sides are guesses, the sum is clamped to 16 bit. Change the shifts below after listening.
// Hand-over: the sample is made in clk_sys; a toggle handshake moves it to clk_pixel and it is copied into audio_l / audio_r only on `tick` (the clock after an edge of the 48 kHz clk_audio),
// so the word the HDMI packet logic samples at the next clk_audio edge has been stable for half an audio period.
module pce_audio_mix #(
    parameter PSG_SHIFT = 0, CDDA_SHIFT = 1, ADPCM_SHIFT = 1      // right shifts (1 = half)
) (
    input  wire               clk_sys,
    input  wire signed [15:0] psg_l, psg_r, cdda_l, cdda_r, adpcm,
    input  wire               clk_pixel,
    input  wire               tick,
    output reg  [15:0]        audio_l, audio_r
);
    initial begin audio_l = 16'd0; audio_r = 16'd0; end
    function signed [15:0] sat(input signed [18:0] v);
        sat = (v > 19'sd32767) ? 16'sd32767 : (v < -19'sd32768) ? -16'sd32768 : v[15:0];
    endfunction
    wire signed [18:0] sl = (psg_l >>> PSG_SHIFT) + (cdda_l >>> CDDA_SHIFT) + (adpcm >>> ADPCM_SHIFT);
    wire signed [18:0] sr = (psg_r >>> PSG_SHIFT) + (cdda_r >>> CDDA_SHIFT) + (adpcm >>> ADPCM_SHIFT);
    reg req = 0, ack_m = 0, ack_s = 0, ack_p = 0, rq_m = 0, rq_s = 0; reg [31:0] hold = 0;
    always @(posedge clk_sys) begin
        ack_m <= ack_p; ack_s <= ack_m;
        if (req == ack_s) begin hold <= {sat(sr), sat(sl)}; req <= ~req; end
    end
    always @(posedge clk_pixel) begin
        rq_m <= req; rq_s <= rq_m;
        if (tick && rq_s != ack_p) begin audio_l <= hold[15:0]; audio_r <= hold[31:16]; ack_p <= rq_s; end
    end
endmodule
