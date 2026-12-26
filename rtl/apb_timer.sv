// Programmable down-counting timer with an AMBA APB (APB3) slave interface.
//
// Register map (32-bit registers, byte addresses)
//   0x00 CTRL      RW   [0] EN  [1] PERIODIC  [2] IRQ_EN
//   0x04 LOAD      RW   start value of the counter
//   0x08 VALUE     RO   current count
//   0x0C STATUS    W1C  [0] DONE, set on expiry, cleared by writing 1
//   0x10 PRESCALE  RW   [7:0] the counter moves once every PRESCALE+1 clocks
//
// The timer expires (LOAD+1) * (PRESCALE+1) clocks after it is started.
module apb_timer (
  input  logic        pclk,
  input  logic        presetn,
  input  logic        psel,
  input  logic        penable,
  input  logic        pwrite,
  input  logic [7:0]  paddr,
  input  logic [31:0] pwdata,
  output logic [31:0] prdata,
  output logic        pready,
  output logic        pslverr,
  output logic        irq
);
  localparam logic [7:0] A_CTRL     = 8'h00;
  localparam logic [7:0] A_LOAD     = 8'h04;
  localparam logic [7:0] A_VALUE    = 8'h08;
  localparam logic [7:0] A_STATUS   = 8'h0C;
  localparam logic [7:0] A_PRESCALE = 8'h10;

  logic        en, periodic, irq_en, done;
  logic [31:0] load, value;
  logic [7:0]  prescale, pre_cnt;

  // ---------------------------------------------------------------- APB slave
  logic access, addr_ok, wr;

  assign pready  = 1'b1;                       // no wait states
  assign access  = psel && penable;            // ACCESS phase
  assign addr_ok = paddr inside {A_CTRL, A_LOAD, A_VALUE, A_STATUS, A_PRESCALE};
  assign pslverr = access && (!addr_ok || (pwrite && paddr == A_VALUE));
  assign wr      = access && pwrite && !pslverr;

  always_comb begin
    prdata = '0;
    if (psel && !pwrite)
      case (paddr)
        A_CTRL:     prdata = {29'b0, irq_en, periodic, en};
        A_LOAD:     prdata = load;
        A_VALUE:    prdata = value;
        A_STATUS:   prdata = {31'b0, done};
        A_PRESCALE: prdata = {24'b0, prescale};
        default:    prdata = '0;
      endcase
  end

  // -------------------------------------------------------------- timer events
  logic ctrl_wr, tick, expire, start;

  assign ctrl_wr = wr && paddr == A_CTRL;
  assign tick    = en && pre_cnt == 0;
  assign expire  = tick && value == 0;
  // Writing EN=1 starts a stopped timer. If the write lands on the very clock
  // where a one-shot expires, it counts as a new start.
  assign start   = ctrl_wr && pwdata[0] && (!en || (expire && !periodic));

  // ----------------------------------------------------------------- registers
  always_ff @(posedge pclk or negedge presetn)
    if (!presetn) begin
      en       <= 1'b0;
      periodic <= 1'b0;
      irq_en   <= 1'b0;
      load     <= '0;
      prescale <= '0;
    end else begin
      if (ctrl_wr)                  {irq_en, periodic, en} <= pwdata[2:0];
      else if (expire && !periodic) en <= 1'b0;   // one-shot stops itself
      if (wr && paddr == A_LOAD)     load     <= pwdata;
      if (wr && paddr == A_PRESCALE) prescale <= pwdata[7:0];
    end

  // Prescaler and main counter. New LOAD and PRESCALE values are picked up at
  // the next reload, so changing them never cuts a running period short.
  always_ff @(posedge pclk or negedge presetn)
    if (!presetn) begin
      value   <= '0;
      pre_cnt <= '0;
    end else if (start) begin
      value   <= load;
      pre_cnt <= prescale;
    end else if (tick) begin
      pre_cnt <= prescale;
      if (value != 0)    value <= value - 1;
      else if (periodic) value <= load;
    end else if (en) begin
      pre_cnt <= pre_cnt - 1;
    end

  // Expiry wins over a clear on the same clock, so no event is ever lost.
  always_ff @(posedge pclk or negedge presetn)
    if (!presetn)                                 done <= 1'b0;
    else if (expire)                              done <= 1'b1;
    else if (wr && paddr == A_STATUS && pwdata[0]) done <= 1'b0;

  assign irq = done && irq_en;
endmodule
