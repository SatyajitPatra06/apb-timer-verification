# Study guide

## Reading order

1. The register table in the README, then `rtl/apb_timer.sv` (about 110 lines).
2. `make waves TEST=oneshot_test`. Find SETUP, ACCESS, the start, each tick and the IRQ.
3. `tb/apb_assertions.sv`. Say each rule in plain English.
4. `tb/timer_tb_pkg.sv`, in this order: `apb_txn`, `driver`, `monitor`, `scoreboard`, `coverage`, tests.

## Questions to answer without notes

**APB**
1. What are the SETUP and ACCESS phases? Which signals must stay stable, and why?
2. What would PREADY=0 do? How would you change this slave to add one wait state?
3. Why is a write done only when PSEL and PENABLE are both high?
4. Why use APB here and not AXI?

**Design**
5. Why is the period (LOAD+1) × (PRESCALE+1) and not LOAD × PRESCALE?
6. Why does expiry win over a clear on the same clock? What could software miss otherwise?
7. Why does the prescaler count down? What could happen with an up-counter compared against PRESCALE
   if software lowers PRESCALE in the middle of a count?
8. Why is STATUS write-1-to-clear and not a plain read/write bit?
9. What does an asynchronous reset need when it is released, and why?

**Verification**
10. What is the job of each class? Why does the monitor watch the pins instead of trusting the driver?
11. What does the clocking block prevent?
12. What is the difference between code coverage and functional coverage?
13. Coverage is 100%. Does that prove there are no bugs?
14. What can a scoreboard miss if the design and the model share the same misunderstanding?
    How do the directed tests help with that?
15. Why is `collision_test` needed when random traffic can hit the same cases?

## Rebuild it yourself

Close this repository and write your own, in this order. Compare only after each step works.

1. APB slave with CTRL, LOAD and PRESCALE only. Test it with a few plain writes and reads.
2. Counter in one-shot mode, no prescaler. Check the exact number of clocks.
3. Periodic mode, prescaler, STATUS and IRQ.
4. PSLVERR.
5. Assertions, one at a time. Break the driver on purpose to see each one fire.
6. Classes: transaction, driver, monitor, then scoreboard, then coverage.

## Exercises

- Plant a bug (for example, make a clear win over expiry). Predict which tests fail, then run them.
- Add an input that pauses the count, and extend the model, assertions and coverage for it.
- Add one wait state to reads, and find which assertion has to change.
