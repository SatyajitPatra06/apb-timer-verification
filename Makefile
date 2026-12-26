# make lint | make test | make random SEEDS=20 | make waves TEST=oneshot_test
SEEDS ?= 10
N     ?= 2000
TEST  ?= oneshot_test
SIM   := build/tb_top
SRC   := rtl/apb_timer.sv tb/apb_if.sv tb/apb_assertions.sv tb/timer_tb_pkg.sv tb/tb_top.sv
DIRECTED := register_test error_test oneshot_test periodic_test irq_test reset_test collision_test

all: lint test

lint:
	verilator --lint-only -Wall rtl/apb_timer.sv

$(SIM): $(SRC)
	verilator --binary --timing --assert --coverage --trace --timescale 1ns/1ps -Wno-WIDTHEXPAND -j 0 --Mdir build --top-module tb_top -o tb_top $(SRC)

test: $(SIM)
	@SEEDS=$(SEEDS) N=$(N) ./run_tests.sh $(DIRECTED)

random: $(SIM)
	@SEEDS=$(SEEDS) N=$(N) ./run_tests.sh

waves: $(SIM)
	./$(SIM) +TEST=$(TEST) +WAVES && gtkwave waves.vcd

clean:
	rm -rf build waves.vcd

.PHONY: all lint test random waves clean
