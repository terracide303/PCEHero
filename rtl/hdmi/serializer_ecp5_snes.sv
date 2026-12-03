// serializer_ecp5_snes.sv: ECP5 TMDS serializer, taken from MiSTle-Dev/snescore (src/hdmi2/serializer.sv, `elsif LATTICE branch; GPL-3), the HDMI path that
// runs on the Icepi Zero XL (45F). Only the interface changed: the module is named serializer_ecp5_snes, the data channels are one single-ended output each
// (`tmds[2:0]`, `tmds_clock`): the pads are declared LVCMOS33D in the pin file and the pin pair follows, as in snescore and MiniMig.
// Difference to the older serializer_ecp5.sv (MSXHero): the five-clock word load is locked to the pixel clock edge after every reset (pixel_toggle
// handshake), instead of a free-running counter whose phase against the pixel clock is arbitrary.
module serializer_ecp5_snes #(parameter int NUM_CHANNELS = 3) (
    input  logic clk_pixel,
    input  logic clk_pixel_x5,
    input  logic reset,
    input  logic [9:0] tmds_internal [NUM_CHANNELS-1:0],
    output logic [2:0] tmds,
    output logic tmds_clock
);
        // Flush all three marker-history registers before releasing control.
        (* ASYNC_REG = "TRUE" *) reg [2:0] reset_x5_sync = 3'b111;

        wire reset_x5 = reset_x5_sync[2];

        always_ff @(posedge clk_pixel_x5, posedge reset) begin
            if (reset)
                reset_x5_sync <= 3'b111;
            else
                reset_x5_sync <= {reset_x5_sync[1:0], 1'b0};
        end

        // Acquire the word phase from a pixel edge after every reset.
        logic pixel_toggle = 1'b0;
        always_ff @(posedge clk_pixel, posedge reset) begin
            if (reset)
                pixel_toggle <= 1'b0;
            else
                pixel_toggle <= ~pixel_toggle;
        end

        (* ASYNC_REG = "TRUE" *) logic [1:0] pixel_toggle_sync = 2'b00;
        logic pixel_toggle_prev = 1'b0;

        // Keep the marker pipeline running during reset so phase acquisition
        // sees a fresh pixel edge after reset_x5 releases.
        always_ff @(posedge clk_pixel_x5) begin
            pixel_toggle_sync <= {pixel_toggle_sync[0], pixel_toggle};
            pixel_toggle_prev <= pixel_toggle_sync[1];
        end

        wire pixel_event = pixel_toggle_sync[1] ^ pixel_toggle_prev;

        logic phase_locked  = 1'b0;
        logic [2:0] bit_cnt = 3'd0;
        logic periodic_load = 1'b0;

        wire load_word = phase_locked ? periodic_load : pixel_event;

        // Capture about 2-3 fast ticks after the pixel edge.
        // Once acquired, keep exactly five ticks per word.
        always_ff @(posedge clk_pixel_x5, posedge reset_x5) begin
            if (reset_x5)
                phase_locked <= 1'b0;
            else if (load_word)
                phase_locked <= 1'b1;
        end

        // Acquisition initializes the counter, and the unlocked phase forces
        // the registered load low before it is selected. Neither needs reset.
        always_ff @(posedge clk_pixel_x5) begin
            // Decode one tick early so the shift-register load path
            // starts at a flip-flop, preserving the count-4 load edge.
            periodic_load <= phase_locked && (bit_cnt == 3'd3);
            bit_cnt <= bit_cnt + 3'd1;

            if (load_word)
                bit_cnt <= 3'd0;
        end

        // ----------------------------------------------------
        // Data channels
        // ----------------------------------------------------
        genvar i;
        generate
        for (i = 0; i < NUM_CHANNELS; i++) begin : g_ser
            logic [9:0] shift;
            logic [1:0] out;

            // The first word load overwrites every bit; startup contents
            // are irrelevant while acquiring the serializer phase.
            always_ff @(posedge clk_pixel_x5) begin
                if (load_word)
                    shift <= tmds_internal[i];
                else
                    shift <= {2'b0, shift[9:2]}; // shift by 2: DDR outputs 2 bits per cycle
            end

            always_ff @(posedge clk_pixel_x5)
                out <= shift[1:0];

            ODDRX1F u_oddr (
                .Q    (tmds[i]),
                .D0   (out[0]),     // bit on rising edge
                .D1   (out[1]),     // bit on falling edge
                .SCLK (clk_pixel_x5),
                .RST  (reset_x5)
            );
        end
        endgenerate

        // ----------------------------------------------------
        // TMDS clock channel (50% duty cycle at pixel rate)
        // ----------------------------------------------------
        logic [9:0] clk_shift;
        logic [1:0] clk_out;

        always_ff @(posedge clk_pixel_x5) begin
            if (load_word)
                clk_shift <= 10'b0000011111;
            else
                clk_shift <= {2'b0, clk_shift[9:2]};
        end

        always_ff @(posedge clk_pixel_x5)
            clk_out <= clk_shift[1:0];

        ODDRX1F u_clk (
            .Q    (tmds_clock),
            .D0   (clk_out[0]),
            .D1   (clk_out[1]),
            .SCLK (clk_pixel_x5),
            .RST  (reset_x5)
        );
endmodule
