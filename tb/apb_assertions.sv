// APB protocol rules, checked on every clock of every test.
module apb_assertions (
  input logic        pclk, presetn,
  input logic        psel, penable, pwrite,
  input logic [7:0]  paddr,
  input logic [31:0] pwdata, prdata,
  input logic        pready, pslverr, irq
);
  default clocking cb @(posedge pclk); endclocking
  default disable iff (!presetn);

  // Master side
  a_setup_first:    assert property ($rose(psel) |-> !penable)
    else $error("PENABLE high in the first cycle of a transfer");
  a_setup_1_cycle:  assert property (psel && !penable |=> psel && penable)
    else $error("SETUP phase not followed by ACCESS phase");
  a_enable_sel:     assert property (penable |-> psel)
    else $error("PENABLE without PSEL");
  a_enable_drops:   assert property (psel && penable && pready |=> !penable)
    else $error("PENABLE stayed high after the transfer completed");
  a_ctrl_stable:    assert property (psel && !penable |=> $stable(paddr) && $stable(pwrite))
    else $error("PADDR or PWRITE changed between SETUP and ACCESS");
  a_wdata_stable:   assert property (psel && !penable && pwrite |=> $stable(pwdata))
    else $error("PWDATA changed between SETUP and ACCESS");

  // Slave side
  a_no_wait:        assert property (psel && penable |-> pready)
    else $error("this slave must never insert wait states");
  a_err_in_access:  assert property (pslverr |-> psel && penable)
    else $error("PSLVERR outside the ACCESS phase");
  a_err_data_zero:  assert property (psel && penable && !pwrite && pslverr |-> prdata == 0)
    else $error("failed read must return zero");

  // The interrupt can only be dropped by a completed register write.
  a_irq_held:       assert property ($fell(irq) |-> $past(psel && penable && pwrite))
    else $error("IRQ dropped without a register write");
endmodule
