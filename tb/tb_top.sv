module tb_top;
  import timer_tb_pkg::*;

  logic pclk = 0;
  always #5 pclk = ~pclk;                 // 100 MHz

  apb_if bus (pclk);

  apb_timer dut (
    .pclk, .presetn(bus.presetn), .psel(bus.psel), .penable(bus.penable), .pwrite(bus.pwrite),
    .paddr(bus.paddr), .pwdata(bus.pwdata), .prdata(bus.prdata), .pready(bus.pready),
    .pslverr(bus.pslverr), .irq(bus.irq));

  apb_assertions checks (
    .pclk, .presetn(bus.presetn), .psel(bus.psel), .penable(bus.penable), .pwrite(bus.pwrite),
    .paddr(bus.paddr), .pwdata(bus.pwdata), .prdata(bus.prdata), .pready(bus.pready),
    .pslverr(bus.pslverr), .irq(bus.irq));

  initial begin : run
    environment env;
    static string name = "random_test";
    static int    n    = 2000;
    void'($value$plusargs("TEST=%s", name));
    void'($value$plusargs("N=%d", n));
    if ($test$plusargs("WAVES")) begin $dumpfile("waves.vcd"); $dumpvars(0, tb_top); end
    env = new(bus);
    env.run(name, n);
    $finish;
  end

  initial begin #50ms; $display("TEST FAILED: timeout"); $finish; end
endmodule
