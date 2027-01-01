# Optimizing the assembly

This document is the design for making goose-goose's assembly faster. It
sits beside `ARCHITECTURE.md`: that file says how a function moves to
assembly and how the speed gate judges it; this one says how the backend
should choose among legal ways of writing the same function.

Status as of 2027-01-01. The backend already searches. What follows is the
rule set and the optimization loop that search should become. B3 is
coverage: get functions, including goose-goose's own, through the x86-64
backend. This design is the speed pass after that. It is not a change to
the current B3 work.

## The problem

A function that the backend can compile has many legal writings: different
instruction shapes, orders, register assignments, spill choices, unroll
factors, and layouts. The backend already tries some of them in dry runs
and keeps one. Further optimization is the same search, made explicit.

The objective is measured time on the target CPU. A CPU model proposes and
prunes candidates. It does not replace the gate.

A candidate is legal only if it:

- computes what the Goose and C semantics compute;
- keeps the calling convention;
- uses instruction forms Graken's reader and the allowed list accept;
- stays inside the proof contract, once that function is proved.

Those are hard constraints. Speed is the objective under them. A shorter
listing, a lower model score, or a cleverer shape is not a reason to ship
code that fails any of them.

## What the backend already does

The search is already there, in pieces.

- `src/optimize.goose` folds constants, applies identities, numbers values,
  reassociates chains, writes products by constants as clang does, and
  recognizes rotates.
- `src/x86.goose` selects instructions at clang's level: 32-bit work in
  32-bit registers, `lea`, `rol`/`ror`, `cmov` and `setcc`, results in
  `rax`, copies coalesced.
- Dry runs compile many orders and shapes of each block and keep the best.
  Since B2.2 that is 144 variants, and code that fits the µop cache before
  shorter code that does not. `flow_choose` scores a loop block's variants
  and, on a tie of length and cache fit, lets order 6 win where the
  Skylake model has it done sooner.
- B2.5 and B2.6 place registers for loops, spill inside a block by
  Belady's rule, hoist a loop's 64-bit constants, and unroll a short
  counted loop 8 or 4 times.
- The list scheduler places a loop block of no memory operation cycle by
  cycle. The model is a simplified i7-8700: four µops allocated a cycle,
  each to its least loaded port as uiCA models Skylake, with uiCA's
  latencies. The estimate only orders code. Real timing decides what
  ships.
- The speed gate times each assembly function against its C, compiled by
  the same compiler and flags with `noinline`, on a pinned CPU of a quiet
  Linux box, in 8 layouts. A function moves to assembly only if it is at
  least as fast as that C. Otherwise it stays in C, where clang or GCC
  optimize it as today.

Across the 257 straight-line functions of the 2026-12-29 gate, the
assembly was 915 instructions against clang's 930 and GCC's 984. ChaCha20's
block was 175 against clang's 180 and GCC's 189. The remaining gap is not
one missing peephole. It is the rest of this search: memory in the
scheduler, closed forms, strength reduction, a real allocator, division by
constants, and a model that matches the box the gate runs on.

## The models, and what each is for

The project has several models. They answer different questions.

| Model | Question it answers | Question it does not answer |
|---|---|---|
| Kraken's x86-64 semantics | Does this instruction sequence compute the spec's result and keep the calling convention? | Which of two legal schedules is faster? |
| DeepMind's AArch64 model | The same, for the later AArch64 backend | The same: it is a correctness model |
| The i7-8700 µop-cache model in `x86.goose` | Does this layout fit the cache's 32-byte windows, or fall to the legacy decoders? | Port pressure, memory, or a different core |
| The simplified Skylake port and latency model | Of two loop-block orders of the same length and cache fit, which does this core finish sooner? | Blocks with memory, straight-line code, another target, or a verdict the gate should trust alone |
| uiCA-style tables | Accurate port and latency costs on Intel up to Rocket Lake, once the simplified model is replaced | A substitute for timing on the quiet box |
| tinyemu-go | Does the code run, and what does it do, instruction by instruction? | Cycle cost. It is a functional emulator |
| The speed gate | Is this assembly at least as fast as the C, on this target, in these layouts? | Why a candidate lost, or which of a hundred variants to time |

Kraken and DeepMind stay on the correctness side of the pipeline. A
performance model that disagreed with them would still be wrong to ship.
A correctness model that says nothing about ports would still be right to
prove with.

The performance models prune. The gate decides.

## The rule set

Four layers. A rule in a later layer may not undo a rule in an earlier
one.

### 1. Meaning

These rewrite the IR. They must compute what the C computes: in 64 bits,
wrapped to the type, a shift's count taken modulo the width.

- Fold an operation on constants.
- Apply identities: `x + 0`, `x * 1`, `x - x`, `x ^ x`, a shift by a
  multiple of the width, a product by a power of two as a shift.
- Number the same operation on the same operands once.
- Reassociate a chain of `+` and `-`, of `^`, of `&` or of `|`, so terms
  cancel or combine.
- Strength-reduce: an induction variable's `i * K` becomes an addition;
  a product of an affine sum gathers into its terms.
- Replace a division by a constant with multiply-high, once that form is
  in the allowed list and proved.
- Drop a bounds check only with a proof. goose's optimizer already marks
  checks it can drop (`bce:elide`). Each claim becomes a Lean obligation
  through hiss. The assembly drops the check only when that obligation is
  proved.

A rewrite that the gate would like, and that changes the result on any
input, is not a candidate.

### 2. Shape

These choose how a legal IR value is written.

- Prefer `lea` for a sum or a small product, and `rol`/`ror` for a rotate.
- Keep 8- and 16-bit values in 32-bit registers, and extend only where
  read.
- Read a spilled word as an operation's memory operand, as clang does.
- Hoist a loop's 64-bit constants before the loop.
- Unroll a short counted loop 8 or 4 times, as clang lays it out, unless
  the trips are known to be at most the factor.
- Unroll a loop of few known trips whole, with its exits.
- Write a closed form where the trips are known: a summation loop becomes
  the formula clang writes, not the turns.
- Vectorize to SSE or AVX2 only with the integer SIMD forms Graken already
  has step rules for, so the loop stays provable through X86WP's cut
  points.

Shape rules propose. They do not ship a form the gate has not timed, or a
form the reader cannot take.

### 3. Place

These choose registers, order, and layout. This is where a CPU model pays
off.

- Assign registers so a load or a copy lands where it is read. A variable
  avoids a register that a block still reads after computing the value the
  variable keeps.
- Keep out of `rax` and `rdx` only a variable live across a division.
- In a crowded loop, give a free register to the slot variable the loop
  reads most. Let another slot variable borrow, over the run of blocks
  that reads it, the register of a variable none of them reads.
- When every register holds a value read later, spill the register whose
  values are read furthest ahead, and load it back before its next reader.
- Schedule a block cycle by cycle from the dependency graph: the value on
  the longest path of latencies first, independent chains interleaved,
  each µop on its least loaded port.
- Prefer a layout that fits the µop cache's windows to a shorter layout
  that does not. More than 18 µops in one 32-byte window sends the code to
  the slower legacy decoders.
- Break a remaining tie by the model's cycle count, then by the source's
  order.

Place rules use the model of the target the gate will time. A Skylake
score is not a verdict for Sapphire Rapids, and neither is a verdict for
AArch64.

### 4. Ship

These decide whether the winner leaves C.

- A function moves to assembly only if the gate says it is at least as
  fast as the C compilers' code for it.
- A function whose caller stays in C, where the C would inline it, stays
  in C too: the assembly would cost that caller a call the C does not
  make.
- `--all` and `--leaves` lift eligibility for measurement. They do not
  change the shipping rule.
- A whole program's C-and-assembly build may not run longer than its C
  alone by more than the whole-program gate allows. Since B2.4 that is 3%
  for chacha20, fnv and mix.
- Profiles from goose-pprof decide which functions to move and tune first.
  The gate still decides each function.

## The optimization loop

For one function, on one target:

1. **Generate.** Apply the meaning rules, then emit a small set of legal
   variants from the shape and place rules. The source's order stays in
   the set. A variant the reader cannot take is discarded here.
2. **Score.** Run each variant through the target's performance model:
   µop-cache fit first, then ports and latencies, including memory once
   the scheduler covers it. Drop a variant the model has clearly slower
   than another of the same length and cache fit.
3. **Keep the best few.** Not one. The model is a pruner, and two close
   scores can reverse on the box.
4. **Time.** Measure those few on the quiet box, against the C, in the
   gate's layouts.
5. **Ship** only if the winner is at least as fast as the C, and the
   callers rule still holds.

The same loop, with DeepMind's semantics on the correctness side and an
AArch64 performance model on the pruning side, is the later AArch64
backend. The layers do not change. The tables do.

## What to do next, in order

`ARCHITECTURE.md` already lists the speed work. This is that list, read as
the optimization problem above.

1. **Measurement first.** Time the gate per target. Every other change is
   judged by it. A model fitted to the i7-8700 does not speak for
   Sapphire Rapids or Graviton4.
2. **Finish the scheduler.** Blocks with memory, then straight-line code,
   then a model per target, then uiCA-style tables in place of the
   simplified Skylake model. The model stays a pruner.
3. **Loops.** Closed forms of known trips, loops of few known trips
   unrolled whole, strength reduction, then vectorization of the forms
   Graken can step. Sums, reductions, and loops over memory still stay in
   C until those land and the gate agrees.
4. **Bounds-check elimination with proofs.** The claim, the Lean
   obligation, then the drop.
5. **Division by constants** through multiply-high. Clang wins these 2 to
   4.6 times today, and they stay in C.
6. **Register allocation** beyond B2.6: per-block places for every
   function, SSA allocation with coalescing and rematerialization, and
   spill choice by how often a loop's block reads the variable.
7. **Profile-guided choices.** goose-pprof picks the functions. The gate
   picks the variant.
8. **Agent-written kernels for hot code.** For crypto, an agent proposes
   assembly, the gate measures it, and the proof against hiss's spec
   decides correctness. The statement audit keeps the claims honest. This
   is how proved code beats the compiler outright. The proposal is one
   more candidate in the same loop, under the same four layers.
9. **AArch64.** The same backend, the same loop, DeepMind's model for
   correctness, and a performance model for that core.

B3 stays in front of this list until the compiler's own functions go
through the x86-64 backend. Coverage first, then this search.

## What not to do

- Do not ship on a model score alone. The gate is the arbiter.
- Do not treat Kraken, DeepMind, or tinyemu-go as a cycle model.
- Do not add an instruction form the reader and the allowed list do not
  take, however fast the model says it is.
- Do not drop a bounds check, or any other check, without the proof.
- Do not let `--all` become the shipping rule. It is for seeing what the
  backend can compile.
- Do not mix this speed pass into a coverage pass. A function that newly
  compiles is not yet a function that should ship.
