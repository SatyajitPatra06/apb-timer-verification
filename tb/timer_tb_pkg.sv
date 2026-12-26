// Class-based testbench for apb_timer.
//
//   generator --mailbox--> driver --> [ DUT ] --> monitor --mailbox--> scoreboard
//                                                                  \-> coverage
package timer_tb_pkg;

  localparam bit [7:0] CTRL = 8'h00, LOAD = 8'h04, VALUE = 8'h08, STATUS = 8'h0C, PRESCALE = 8'h10;

  // ------------------------------------------------------------- transaction
  class apb_txn;
    rand bit        write;
    rand bit [7:0]  addr;
    rand bit [31:0] data;        // write data, or the read data once done
    rand int        idle;        // idle clocks before the transfer
    bit             slverr;

    constraint c_addr {
      addr dist {CTRL := 25, LOAD := 15, VALUE := 15, STATUS := 25, PRESCALE := 10,
                 [8'h11:8'hFF] :/ 6, [8'h01:8'h03] :/ 4};
    }
    // Small counts, so that a random test sees many expiries.
    constraint c_data {
      addr == CTRL     -> data dist {[0:7] :/ 90, [8:32'hFFFF_FFFF] :/ 10};
      addr == LOAD     -> data dist {0 := 20, [1:15] :/ 70, [16:200] :/ 10};
      addr == PRESCALE -> data dist {0 := 40, [1:4] :/ 50, [5:255] :/ 10};
      addr == STATUS   -> data inside {[0:3]};
    }
    constraint c_idle { idle dist {0 := 50, [1:4] :/ 35, [5:40] :/ 15}; }
    constraint c_order { solve addr before data; }
  endclass

  // What the monitor sees on one clock.
  class sample_t;
    bit        presetn, psel, penable, pwrite, pslverr, irq;
    bit [7:0]  paddr;
    bit [31:0] pwdata, prdata;
    int        cycle;
    function bit done(); return psel && penable; endfunction
  endclass

  // ------------------------------------------------------------------ driver
  class driver;
    virtual apb_if vif;
    mailbox #(apb_txn) req, rsp;
    function new(virtual apb_if vif, mailbox #(apb_txn) req, mailbox #(apb_txn) rsp);
      this.vif = vif; this.req = req; this.rsp = rsp;
    endfunction

    task reset();
      vif.psel = 0; vif.penable = 0; vif.pwrite = 0; vif.paddr = 0; vif.pwdata = 0;
      pulse_reset();
    endtask
    task pulse_reset();
      #2 vif.presetn = 0;
      repeat (3) @(vif.drv_cb);
      #2 vif.presetn = 1;
      @(vif.drv_cb);
    endtask

    task run();
      apb_txn t;
      forever begin
        req.get(t);
        repeat (t.idle) @(vif.drv_cb);
        // SETUP phase
        vif.drv_cb.psel    <= 1;
        vif.drv_cb.penable <= 0;
        vif.drv_cb.pwrite  <= t.write;
        vif.drv_cb.paddr   <= t.addr;
        vif.drv_cb.pwdata  <= t.write ? t.data : 0;
        @(vif.drv_cb);
        // ACCESS phase
        vif.drv_cb.penable <= 1;
        do @(vif.drv_cb); while (!vif.drv_cb.pready);
        if (!t.write) t.data = vif.drv_cb.prdata;
        t.slverr = vif.drv_cb.pslverr;
        vif.drv_cb.psel    <= 0;
        vif.drv_cb.penable <= 0;
        rsp.put(t);
      end
    endtask
  endclass

  // ----------------------------------------------------------------- monitor
  class monitor;
    virtual apb_if vif;
    mailbox #(sample_t) out;
    int cycle;
    int start_cycle, irq_cycle;      // used by the directed timing checks
    bit irq_q;
    function new(virtual apb_if vif, mailbox #(sample_t) out);
      this.vif = vif; this.out = out;
    endfunction

    task run();
      forever begin
        sample_t s = new;
        @(vif.mon_cb);
        cycle++;
        s.cycle   = cycle;
        s.presetn = vif.mon_cb.presetn;
        s.psel    = vif.mon_cb.psel;    s.penable = vif.mon_cb.penable;
        s.pwrite  = vif.mon_cb.pwrite;  s.paddr   = vif.mon_cb.paddr;
        s.pwdata  = vif.mon_cb.pwdata;  s.prdata  = vif.mon_cb.prdata;
        s.pslverr = vif.mon_cb.pslverr; s.irq     = vif.mon_cb.irq;
        if (s.done() && s.pwrite && s.paddr == CTRL && s.pwdata[0]) start_cycle = cycle;
        if (s.irq && !irq_q) irq_cycle = cycle;
        irq_q = s.irq;
        out.put(s);
      end
    endtask
  endclass

  // ---------------------------------------------------------------- coverage
  class coverage;
    // Bus activity
    bit [7:0]  addr;
    bit        write, err, running;
    bit [31:0] data;
    covergroup cg_bus;
      cp_addr: coverpoint addr { bins ctrl = {CTRL}; bins load = {LOAD}; bins value = {VALUE};
                                 bins status = {STATUS}; bins prescale = {PRESCALE};
                                 bins unaligned = {[8'h01:8'h03]}; bins unmapped = {[8'h11:8'hFF]}; }
      cp_dir:  coverpoint write   { bins rd = {0}; bins wr = {1}; }
      cp_run:  coverpoint running { bins stopped = {0}; bins running = {1}; }
      cp_err:  coverpoint err     { bins ok = {0}; bins error = {1}; }
      x_all:   cross cp_addr, cp_dir, cp_run;
    endgroup

    // Sampled when the timer expires
    bit        periodic, irq_en;
    bit [31:0] load;
    bit [7:0]  prescale;
    covergroup cg_expire;
      cp_mode: coverpoint periodic { bins one_shot = {0}; bins periodic = {1}; }
      cp_irq:  coverpoint irq_en   { bins off = {0}; bins on = {1}; }
      cp_load: coverpoint load     { bins zero = {0}; bins low = {[1:15]}; bins high = {[16:$]}; }
      cp_pre:  coverpoint prescale { bins zero = {0}; bins low = {[1:4]}; bins high = {[5:255]}; }
      x_mode_irq:  cross cp_mode, cp_irq;
      x_mode_load: cross cp_mode, cp_load;
    endgroup

    // Corner cases where two events meet on one clock, or a running timer is disturbed
    int corner;
    covergroup cg_corner;
      cp: coverpoint corner {
        bins clear_on_expiry   = {0};   // W1C and expiry on the same clock
        bins restart_on_expiry = {1};   // EN=1 written as a one-shot expires
        bins stop_on_expiry    = {2};   // EN=0 written as the timer expires
        bins stop_running      = {3};
        bins load_running      = {4};   // LOAD changed mid-count
        bins prescale_running  = {5};
        bins expire_while_done = {6};   // previous event not cleared yet
      }
    endgroup

    function new(); cg_bus = new; cg_expire = new; cg_corner = new; endfunction
    function void hit(int c); corner = c; cg_corner.sample(); endfunction
    function real total();
      return (cg_bus.get_inst_coverage() + cg_expire.get_inst_coverage() + cg_corner.get_inst_coverage()) / 3.0;
    endfunction
  endclass

  // -------------------------------------------------------------- scoreboard
  // A reference model of the specification that runs beside the DUT. Every
  // clock it predicts IRQ, PSLVERR and the read data, then moves on one clock.
  class scoreboard;
    mailbox #(sample_t) in;
    coverage cov;
    int errors, transfers, expiries;

    bit        en, periodic, irq_en, done;
    bit [31:0] load, value;
    bit [7:0]  prescale;
    int        wait_clks;            // clocks left before the counter moves

    function new(mailbox #(sample_t) in, coverage cov); this.in = in; this.cov = cov; endfunction

    function void check(string what, bit [31:0] got, bit [31:0] exp, int cycle);
      if (got !== exp) begin
        errors++;
        if (errors <= 10) $display("SCOREBOARD ERROR cycle %0d: %s got %0h expected %0h", cycle, what, got, exp);
      end
    endfunction

    function bit [31:0] read_reg(bit [7:0] a);
      case (a)
        CTRL:     return {29'b0, irq_en, periodic, en};
        LOAD:     return load;
        VALUE:    return value;
        STATUS:   return {31'b0, done};
        PRESCALE: return {24'b0, prescale};
        default:  return 0;
      endcase
    endfunction

    function void step(sample_t s);
      bit legal, wr, expired, was_one_shot;
      if (!s.presetn) begin
        {en, periodic, irq_en, done} = '0; load = 0; value = 0; prescale = 0; wait_clks = 0;
        check("irq in reset", 32'(s.irq), 0, s.cycle);
        return;
      end

      // 1. compare
      legal = s.paddr inside {CTRL, LOAD, STATUS, PRESCALE} || (s.paddr == VALUE && !s.pwrite);
      check("irq", 32'(s.irq), 32'(done && irq_en), s.cycle);
      check("pslverr", 32'(s.pslverr), 32'(s.done() && !legal), s.cycle);
      if (s.done()) begin
        transfers++;
        if (!s.pwrite) check($sformatf("read %02h", s.paddr), s.prdata, legal ? read_reg(s.paddr) : 0, s.cycle);
        cov.addr = s.paddr; cov.write = s.pwrite; cov.err = s.pslverr; cov.running = en; cov.data = s.pwdata;
        cov.cg_bus.sample();
      end
      wr = s.done() && s.pwrite && legal;

      // 2. let the timer run for one clock
      was_one_shot = !periodic;
      if (en) begin
        if (wait_clks > 0) wait_clks--;
        else begin
          wait_clks = int'(prescale);
          if (value > 0) value--;
          else begin
            expired = 1; expiries++;
            cov.periodic = periodic; cov.irq_en = irq_en; cov.load = load; cov.prescale = prescale;
            cov.cg_expire.sample();
            if (done) cov.hit(6);
            if (periodic) value = load;
          end
        end
      end

      // 3. apply the write
      if (wr) case (s.paddr)
        CTRL: begin
          if (expired && was_one_shot && s.pwdata[0]) cov.hit(1);
          if (expired && !s.pwdata[0])                cov.hit(2);
          if (en && !expired && !s.pwdata[0])         cov.hit(3);
          if (s.pwdata[0] && (!en || (expired && was_one_shot))) begin
            value = load; wait_clks = int'(prescale);
          end
          {irq_en, periodic, en} = s.pwdata[2:0];
        end
        LOAD:     begin load = s.pwdata;          if (en) cov.hit(4); end
        PRESCALE: begin prescale = s.pwdata[7:0]; if (en) cov.hit(5); end
        STATUS:   if (s.pwdata[0]) begin done = 0; if (expired) cov.hit(0); end
        default: ;
      endcase
      if (expired) begin
        done = 1;                                  // expiry wins over a clear
        if (was_one_shot && !(wr && s.paddr == CTRL)) en = 0;
      end
    endfunction

    task run();
      sample_t s;
      forever begin in.get(s); step(s); end
    endtask
  endclass

  // ------------------------------------------------------ environment + tests
  class environment;
    virtual apb_if vif;
    mailbox #(apb_txn)  req = new(1), rsp = new;
    mailbox #(sample_t) mon2sb = new;
    driver drv; monitor mon; scoreboard sb; coverage cov;
    int test_errors;

    function new(virtual apb_if vif);
      this.vif = vif;
      cov = new;
      drv = new(vif, req, rsp);
      mon = new(vif, mon2sb);
      sb  = new(mon2sb, cov);
    endfunction

    // Helpers for the directed tests
    task send(apb_txn t); req.put(t); rsp.get(t); endtask
    task wr(bit [7:0] a, bit [31:0] d, bit exp_err = 0, int idle = 0);
      apb_txn t = new; t.write = 1; t.addr = a; t.data = d; t.idle = idle; send(t);
      expect_eq($sformatf("error response of write %02h", a), 32'(t.slverr), 32'(exp_err));
    endtask
    task rd(bit [7:0] a, bit [31:0] exp, bit exp_err = 0);
      apb_txn t = new; t.addr = a; send(t);
      expect_eq($sformatf("read %02h", a), t.data, exp);
      expect_eq($sformatf("error response of read %02h", a), 32'(t.slverr), 32'(exp_err));
    endtask
    task idle(int n); repeat (n) @(vif.mon_cb); endtask
    // Wait for the interrupt. The extra clock lets the monitor record it first.
    task wait_irq(output int cycle);
      do idle(1); while (!vif.mon_cb.irq);
      idle(1);
      cycle = mon.irq_cycle;
    endtask
    function void expect_eq(string what, bit [31:0] got, bit [31:0] exp);
      if (got !== exp) begin test_errors++; $display("TEST ERROR: %s got %0h expected %0h", what, got, exp); end
    endfunction

    // ---- directed tests
    task register_test();
      rd(CTRL, 0); rd(LOAD, 0); rd(VALUE, 0); rd(STATUS, 0); rd(PRESCALE, 0);   // reset values
      wr(LOAD, 32'hA5A5_5A5A);     rd(LOAD, 32'hA5A5_5A5A);
      wr(LOAD, 32'h5A5A_A5A5);     rd(LOAD, 32'h5A5A_A5A5);
      wr(PRESCALE, 32'hFFFF_FF3C); rd(PRESCALE, 32'h3C);                         // upper bits ignored
      wr(CTRL, 32'hFFFF_FFFE);     rd(CTRL, 6);
      rd(VALUE, 0);                                                             // not started, not loaded
    endtask

    task error_test();
      wr(LOAD, 32'h1234);
      wr(VALUE, 32'hFFFF, 1);  rd(VALUE, 0);       // read-only register
      wr(8'h14, 1, 1);         rd(8'h14, 0, 1);    // unmapped
      wr(8'h05, 32'hDEAD, 1);  rd(8'h02, 0, 1);    // unaligned
      rd(LOAD, 32'h1234);                          // nothing was disturbed
    endtask

    // The interrupt must rise exactly (LOAD+1)*(PRESCALE+1) clocks after the start.
    task check_period(int l, int p);
      wr(STATUS, 1); wr(LOAD, l); wr(PRESCALE, p);
      wr(CTRL, 3'b101);
      idle((l + 1) * (p + 1) + 4);
      // +1 because the monitor sees a register one clock after it changes
      expect_eq($sformatf("one-shot clocks LOAD=%0d PRESCALE=%0d", l, p),
                mon.irq_cycle - mon.start_cycle, (l + 1) * (p + 1) + 1);
      rd(CTRL, 3'b100);                            // stopped by itself
      rd(STATUS, 1);
    endtask
    task oneshot_test();
      check_period(0, 0); check_period(9, 0); check_period(0, 7); check_period(5, 3); check_period(100, 255);
    endtask

    task periodic_test();
      int first, now;
      wr(LOAD, 9); wr(PRESCALE, 1); wr(CTRL, 3'b111);      // period 10 * 2 = 20 clocks
      wait_irq(first);
      for (int i = 1; i <= 5; i++) begin
        wr(STATUS, 1);
        wait_irq(now);
        expect_eq("clocks between periodic interrupts", now - first, i * 20);
      end
      wr(CTRL, 0);
    endtask

    // Reset in the middle of a count must stop the timer and clear everything.
    task reset_test();
      wr(LOAD, 50); wr(PRESCALE, 2); wr(CTRL, 3'b111); idle(20);
      drv.pulse_reset();
      rd(CTRL, 0); rd(LOAD, 0); rd(VALUE, 0); rd(STATUS, 0); rd(PRESCALE, 0);
      idle(200);
      rd(STATUS, 0);                                       // it really stopped
    endtask

    task irq_test();
      wr(LOAD, 3); wr(CTRL, 3'b001); idle(10);             // masked: DONE set, no interrupt
      rd(STATUS, 1); expect_eq("masked irq", 32'(vif.irq), 0);
      wr(CTRL, 3'b100); idle(1); expect_eq("irq once unmasked", 32'(vif.irq), 1);
      wr(STATUS, 0);    idle(1); expect_eq("writing 0 does not clear", 32'(vif.irq), 1);
      wr(STATUS, 1);    idle(1); expect_eq("irq after clear", 32'(vif.irq), 0);
    endtask

    // Writes that land on the very clock where the timer expires. With LOAD=9 the
    // expiry comes 10 clocks after the start; a transfer needs 2, so idle for 8.
    task start_and_collide(bit [31:0] ctrl, bit [7:0] a, bit [31:0] d, int which);
      wr(CTRL, 0); wr(STATUS, 1); wr(LOAD, 9); wr(PRESCALE, 0);
      cov.corner = -1;
      wr(CTRL, ctrl);
      wr(a, d, 0, 8);
      idle(1);
      expect_eq("collision really happened", cov.corner, which);
    endtask
    task collision_test();
      start_and_collide(3'b001, STATUS, 1, 0);             // clear: the new event must survive
      rd(STATUS, 1); rd(CTRL, 0);
      start_and_collide(3'b001, CTRL, 3'b001, 1);          // restart: a full new period
      rd(STATUS, 1); rd(CTRL, 1); rd(VALUE, 3);            // 9, minus the 6 clocks since
      start_and_collide(3'b011, CTRL, 3'b000, 2);          // stop: expiry is still recorded
      rd(STATUS, 1); rd(CTRL, 0); rd(VALUE, 9);
    endtask

    // ---- constrained-random test: the scoreboard does all the checking
    task random_test(int n);
      repeat (n) begin
        apb_txn t = new;
        if (t.randomize() == 0) $fatal(1, "randomize failed");
        send(t);
      end
    endtask

    task run(string name, int n);
      drv.reset();
      fork drv.run(); mon.run(); sb.run(); join_none
      case (name)
        "register_test": register_test();
        "error_test":    error_test();
        "oneshot_test":  oneshot_test();
        "periodic_test": periodic_test();
        "irq_test":      irq_test();
        "reset_test":    reset_test();
        "collision_test": collision_test();
        "random_test":   random_test(n);
        default:         $fatal(1, "unknown test %s", name);
      endcase
      idle(5);
      if (sb.transfers == 0) begin test_errors++; $display("TEST ERROR: nothing was checked"); end
      $display("%s: %0d transfers, %0d expiries checked, %0d errors", name, sb.transfers, sb.expiries,
               sb.errors + test_errors);
      $display("functional coverage: bus %.1f%%, expiry %.1f%%, corner cases %.1f%%, average %.1f%%",
               cov.cg_bus.get_inst_coverage(), cov.cg_expire.get_inst_coverage(),
               cov.cg_corner.get_inst_coverage(), cov.total());
      if (sb.errors + test_errors == 0) $display("TEST PASSED"); else $display("TEST FAILED");
    endtask
  endclass
endpackage
