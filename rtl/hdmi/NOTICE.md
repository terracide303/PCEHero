# rtl/hdmi: origin and licence

The ten HDMI files here were copied unchanged on 2026-12-03 from MSXHero (`fpga/tn_vdp_v3_v9958/src/hdmi/`, GPL-3, same owner) and PCEHeroTN (`source/hdmi/`, "hdl-util/hdmi, proven on this board").

- `hdmi.sv`, `tmds_channel.sv`, `packet_*.sv`, `audio_*.sv`, `auxiliary_video_information_info_frame.sv`, `source_product_description_info_frame.sv`: the HDMI 1.4a encoder by Sameer Puri, https://github.com/hdl-util/hdmi. Upstream licence: dual MIT / Apache-2.0 (to be re-checked against the upstream repo when these are published; this repo is private).
- `serializer_ecp5.sv`: the ECP5 replacement for the Gowin OSER10 and ELVDS_OBUF primitives, written for MSXHero (ODDRX1F, pseudo-differential LVCMOS33 pairs).
