# host test of the CD drive: make -C firmware/pcecd/host test
CXX ?= c++
test: test_pcecd
	cd work && ../test_pcecd
test_pcecd: test_pcecd.cpp ../shim_host.cpp ../pcecd_poll.cpp ../support/pcecd/pcecdd.cpp ../support/pcecd/seektime.cpp
	mkdir -p work
	$(CXX) -std=c++14 -O1 -g -Wno-everything -I.. -o $@ $^
# a real disc from the PC: make -C firmware/pcecd/host realdisc DISC=/path/to/game.cue
realdisc: ../shim_host.cpp ../pcecd_poll.cpp ../support/pcecd/pcecdd.cpp ../support/pcecd/seektime.cpp test_real_disc.cpp
	$(CXX) -std=c++14 -O1 -g -Wno-everything -Dprivate=public -I.. -o test_real_disc test_real_disc.cpp ../shim_host.cpp ../pcecd_poll.cpp ../support/pcecd/pcecdd.cpp ../support/pcecd/seektime.cpp
	./test_real_disc "$(DISC)"
