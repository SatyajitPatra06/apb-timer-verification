// APB signals plus the interrupt. The clocking blocks keep the testbench free
// of races: inputs are sampled just before the clock edge, outputs are driven
// just after it.
interface apb_if (input logic pclk);
  logic        presetn;
  logic        psel, penable, pwrite;
  logic [7:0]  paddr;
  logic [31:0] pwdata, prdata;
  logic        pready, pslverr, irq;

  clocking drv_cb @(posedge pclk);
    default input #1step output #1;
    output psel, penable, pwrite, paddr, pwdata;
    input  prdata, pready, pslverr, irq;
  endclocking

  clocking mon_cb @(posedge pclk);
    default input #1step;
    input presetn, psel, penable, pwrite, paddr, pwdata, prdata, pready, pslverr, irq;
  endclocking
endinterface
