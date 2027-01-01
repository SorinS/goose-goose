# Optimizing the assembly

This is the design for making goose-goose's assembly faster. It sits beside
`ARCHITECTURE.md`. That file says how a function moves to assembly and how
the speed gate judges it. This file says how the backend should choose
among legal writings of the same function, and why.

The research behind the design is in `OPTIMIZATION-RESEARCH.md`. That
report is a source and documentation examination: pass orders and level
gates are taken from the compiler sources, sentences from the manuals
are quoted as documentation, and vendor numbers are labeled as vendor
numbers. This file is the design those findings support.

Status as of 2027-01-01. B3 is coverage: get functions, including
goose-goose's own, through the x86-64 backend. The work in this file is
the speed pass after that.

## 1. The problem

A function the backend can compile has many legal writings: instruction
shapes, orders, register assignments, spill choices, unroll factors, and
layouts. The backend already tries some of them in dry runs and keeps one.
Further optimization is that search, made explicit and extended until the
assembly can meet the C that clang and GCC write at `-O2`.

The objective is measured time on the target CPU. A CPU model proposes and
prunes candidates. The speed gate decides.

A candidate is legal only if it:

- computes what the Goose and C semantics compute;
- keeps the calling convention;
- uses instruction forms Graken's reader and the allowed list accept;
- stays inside the proof contract, once that function is proved.

Those are hard constraints. Speed is the objective under them.

The shipping rule stays the one in `ARCHITECTURE.md`. A function moves to
assembly only if it is at least as fast as the C compilers' code for it.
Otherwise it stays in C, where clang or GCC optimize it as today.

## 2. What goose-goose does today

The search is already present, in pieces. The gap to `-O2` is specific.

### 2.1 Meaning, in `src/optimize.goose`

A lowered function is rebuilt from the values the result reads. The
rewrites compute what the C computes: 64-bit arithmetic, wrapped to the
type, a shift count taken modulo the width.

- Constants fold. Identities drop: `x + 0`, `x * 1`, `x - x`, `x ^ x`, a
  shift by a multiple of the width, a product by a power of two as a
  shift.
- The same operation on the same operands is computed once.
- Chains of `+` and `-`, of `^`, of `&`, and of `|` gather into terms,
  which cancel or combine.
- Products by constants are written as clang writes them: shifts, `lea`,
  and products by 3, 5, and 9, where that is cheaper than `imul`.
- Rotates are recognized. Comparisons fold against constants and type
  limits.
- A dead store is dropped when a later store of the block writes the same
  bytes and nothing between them may read those bytes or panic.
- A bounds check is dropped only when the index and the length prove it
  always passes, including a masked index such as `i & 15`.

What this layer does not yet do, and clang and GCC do: induction-variable
analysis, closed forms of known trip counts, strength reduction of
`i * K` into an addition, division by a constant through multiply-high,
and alias-aware load elimination beyond the conservative cases already
present.

### 2.2 Shape and place, in `src/x86.goose` and `src/flow.goose`

- 32-bit and narrow values stay in 32-bit registers and are extended only
  where read.
- Rotates are `rol`/`ror`. Sums and small products are `lea`.
- Results are computed into `rax`. Copies are coalesced.
- `cmov` and `setcc` are written for the patterns the backend takes.
- Dry runs compile many orders and shapes. Since B2.2 that is 144
  variants, and code that fits the µop cache wins over shorter code that
  does not. `flow_choose` keeps the best. On a tie of length and cache
  fit, order 6 wins where the Skylake model has the block done sooner.
- B2.5 places registers for loops. B2.6 spills inside a block by Belady's
  rule, hoists a loop's 64-bit constants, and unrolls a short counted
  loop 8 or 4 times.
- The list scheduler places a loop block of no memory operation and no
  division, cycle by cycle, four values a cycle, the value on the longest
  path of latencies first. The model is a simplified i7-8700: four µops
  allocated a cycle, each to its least loaded port as uiCA models
  Skylake, with uiCA's latencies. The estimate only orders code.

Across the 257 straight-line functions of the 2026-12-29 gate, the
assembly was 915 instructions against clang's 930 and GCC's 984.
ChaCha20's block was 175 against clang's 180 and GCC's 189.

### 2.3 What still stays in C

Without `--all`, a function stays in C when the gate has shown the
backend's code slower. The rules in `flow_assemble` name the cases:

- a loop the C compilers close, vectorize, or unroll, except the
  recurrence loops `flow_loops_why` admits;
- a division by a constant, or a division of 8 or 16 bits;
- stack slots, except a crowded loop whose slot traffic is small and
  spills inside a block;
- a conditional branch the backend does not yet lay out as the C
  compilers do;
- three or more `cmov`s;
- a call the C would inline;
- a stack argument the C reads as a memory operand;
- a constant local array the C reads from `.rodata`;
- an unrolled loop the C then folds further;
- an inlined callee with an 8- or 16-bit parameter or result.

`--all` lifts these rules so coverage can be measured. It does not change
the shipping rule.

## 3. What the other compilers do

The full account, with sources and the distinction between a vendor claim
and an independent measurement, is in `OPTIMIZATION-RESEARCH.md`. The
design uses the following facts.

### 3.1 TCC

TCC generates code in one pass. Optimization is at the expression level.
The current developer guide says no intermediate representation of an
expression is kept except the value stack. Constant propagation, powers
of two as shifts, identities, a flags cache for comparisons, and jump
targets for `&&`, `||`, and `!` are the documented optimizations. Jump
optimization beyond that is declined because it would need a more
abstract representation.

On x86-64, generic integer arithmetic asks for `RC_INT`, which
`x86_64-gen.c` sets only on RAX, RCX, and RDX. Locals live in stack
slots. After a statement the value stack is dropped, and the next
statement reloads the local. TCC is the floor. Matching TCC is not the
goal. The goal is the C that clang and GCC write at `-O2`.

### 3.2 Clang and GCC

Both promote locals out of memory, build SSA, and run a function-wide
optimizer before instruction selection.

The Clang command guide says `-O` is equivalent to `-O1`. Clang `-O1`
already runs SROA, EarlyCSE, InstCombine, LICM, loop rotate,
induction-variable simplification, SCCP, and inlining. GVN is in the
O2 function pipeline, not the O1 function pipeline. The loop and SLP
vectorizers are added later in the module pipeline. The Clang driver
enables the loop vectorizer at `-O2` and above and at `-Os`, and at
`-Oz` enables only SLP. Clang `-Os` and `-Oz` enter the O2 IR
pipeline; the vectorizer decision is separate. Clang `-O2` is the
quality bar this backend is timed against, together with GCC `-O2`.
That bar is the gate's choice. It is not Clang's meaning of a bare
`-O`.

GCC documents `-O` and `-O1` together. The `-O1` flag list includes
SSA constant propagation, FRE, SRA, if-conversion, `-fivopts`,
loop-invariant motion, and inlining of functions called once. `-O2`
adds inlining of small functions, PRE, loop and SLP vectorization, and
post-reload instruction scheduling. In this GCC checkout, `opts.cc`
enables the two vectorizers only for a speed-oriented level of at
least 2, so `-Os` does not take those defaults. The manual's `-Os`
paragraph says `-Os` enables all `-O2` optimizations except a short
list that does not name the vectorizers. The flag pages say the
vectorizers are enabled by default at `-O2`. Those three texts are
not the same sentence. The gate compares against `-O2`, where the
source, the `-O2` list, and the flag pages agree that both vectorizers
are on.

GCC's manual says pre-reload scheduling is disabled on x86 at every
level, and `i386-common.cc` turns `-fschedule-insns` off at every
level. LLVM's Skylake client model sets `CompleteModel = 0` and models
instructions as single micro-ops. GCC's processor table schedules
Skylake with the Haswell automaton. LLVM's `X86.td` has a Skylake
model and no Coffee Lake name. A schedule from either model is a
ranking.

Both compilers decide three things separately: which instructions, which
registers, and which order. Register allocation in optimized LLVM is the
greedy allocator, with live-range splitting. GCC's IRA is a regional
allocator whose coloring is Chaitin-Briggs, with coalescing and
live-range splitting during coloring. Neither uses
TCC's rule of three integer registers and a spill of the oldest temporary.

The transforms that make clang and GCC faster than a scalar backend on
the loops goose-goose still leaves in C are the ones both enable by
`-O2`: induction variables and strength reduction, closed forms where the
trip count is known, unrolling with a remainder, and vectorization of
reductions and loops over memory. Division by a constant becomes a
multiply-high, a shift, and sometimes an add. LLVM takes the magic
numbers from *Hacker's Delight*, chapter 10. GCC's `choose_multiplier`
states the same identity.

### 3.3 FTLC

FTLC is a C23 and C++23 compiler. `-O3` is the default. `-O1`, `-O2`,
`-Ofast`, and `-Og` are `-O3`. `-Os` and `-Oz` are the size mode, which
turns unrolling off. An object from `-c` holds source. Machine code is
produced at link, and the compiler sees the whole program.

The 0.6.2 source has a multi-pass SSA pipeline in `src/ir/pipeline.cpp`:
inlining, alloca promotion, SROA, local value numbering, LICM,
dead-store elimination, unswitching, unroll-and-jam, loop
vectorization, and SLP. Unrolling is skipped when the internal level
is below 3, which is the size mode. `--facts` writes, for each
function, what was inlined, why a call was left, and whether each loop
was vectorized or why not. `--diff-opt` compiles `-O0` and the
optimized level, `-O3` unless another `-O` is given, and compares the
runs.

Register allocation in that source is a linear scan with range
splitting. The driver accepts `-fschedule-insns` and
`-fschedule-insns2`. A search of `src/backend` and `src/arch/x64` for
`schedul` found no scheduler. A 16-byte inline-asm move is still
written with the mnemonic `movups`. The x64 assembler can emit that
helper as VEX or as legacy SSE, depending on `vex_mode`. Whether 0.6.2
still pays the stall Lemire measured on 0.4.24 was not remeasured.

The vendor page claims 405× faster builds, 1.21× faster runtime, and
1.74× smaller binaries than GCC 16 `-O3`. Those figures are not
independent, and the runtime claim points the opposite way from the one
independent measurement. Daniel Lemire, 2026-12-26, measured FTLC 0.4.24
against GCC 16.2 on a Xeon Gold 6548N: about 41× faster to compile, and
about 8% slower to run across 13 libraries. One CRoaring intersection was
about 20× slower, which he traced to a legacy SSE encoding used while
wide register state was live. A geomean hid that outlier.

What to take from FTLC is the method: record why a transform was refused,
keep a whole-program view where the product allows it, measure outliers,
and treat mixed SSE and AVX encodings as a performance hazard. What not
to take is the product shape: source-in-object, static-only linking, and
a runtime claim that an independent run did not reproduce.

### 3.4 Zeus

Zeus here is `zeuslang/zeus`, the C11 compiler. The TypeScript-like
language of the same name is a different project.

The README claims an SSA `-O2` optimizer: mem2reg, SROA, constant
folding, GVN/CSE, DCE, inlining, tail merge, switch-to-LUT, LICM, loop
rotation and unrolling, auto-vectorization, SLP, and linear-scan
allocation with coalescing. The optimizer driver confirms those passes
at `-O2`. A fresh context defaults to `-O1`. At `-O1` the driver still
runs mem2reg, constant folding, and GVN. SROA, inlining, LICM, and the
vectorizers wait until `-O2`. `docs/ARCHITECTURE.md` lists mem2reg,
inlining, and LICM at O1+, and its pass table does not list a
vectorizer. Section 10 of that document describes loop and SLP
vectorizers. The driver is the source fact. The CLI treats `-O3` as
`-O2`. `-Os` refuses vectorization.

The README claims 0.86× Apple Clang 21 `-O2` on 18 library benchmarks,
via `make bench-runtime`. That command builds Zeus runtime libraries and
benchmarks the JIT, the interpreter, and the VM. The native comparison
script, `make bench`, times eight kernels against clang and does not
implement the README's experiment. No raw result file for the 0.86× claim
was found, and no independent Zeus runtime measurement was found. The
pass list is usable as a description of the compiler. The benchmark
number is not usable as a quality bar.

### 3.5 RCC, QBE, Kefir, CompCert, and the unoptimized compilers

RCC's documentation describes constant-divisor strength reduction by
the same magic-number method GCC and Clang use, on by default and off
only under an explicit `-O0`. The source agrees: the default `opt_O`
is -1, and the divide lowering takes the strength-reduced path unless
the compile is exactly `-O0`. The SSA backend is separate. It runs
only when `opt_O >= 2`, so a default compile does not enter it. At
`-O2` that backend does same-translation-unit inlining, tail
recursion, `ir_opt`, and linear-scan allocation. A function the IR
cannot represent falls back. RCC's published tables are the project's
own, and the README's Linux execute figures do not agree with each
other.

QBE is a backend, not a C compiler. It aims at 70% of the performance of
industrial compilers in a small codebase. Its documented optimizations
are SSA, copy elimination, sparse conditional constant propagation, dead
instructions, promotion of small stack slots, a split spiller and
allocator, loop-aware spilling, and linear allocation with hints. cproc
uses QBE. The cproc README does not claim an optimizer of its own.
This examination found no project measurement of cproc against GCC.

Kefir 0.5.2 documents an SSA pipeline at `-O1`: mem2reg, constant
folding, GVN, LICM with memory SSA, SROA, inlining, and tail calls.
The precise pipelines are the three spec strings in
`source/driver/driver.c`. `-O0` and the default use the mini spec,
which does not run mem2reg, GVN, or LICM. `-Os` uses a size spec
without GVN or LICM. The README says the inliner has no heuristics.
`inline_func.c` inlines by `always_inline` in the base pass, and by
instruction-count limits in the full pass. The source is the inliner.
A search of the optimizer sources found no vectorizer pass.

CompCert is the existing verified optimizing C compiler. Its manual says
`-O` is the default and includes constant propagation, CSE, if-conversion,
inlining, tail calls, and register allocation. The manual does not list
unrolling, LICM, or vectorization among the stock optimizations. A proved
optimizer can include the scalar core and still omit the loop and SIMD
transforms that dominate `-O2` and `-O3` code. That is the conservative
baseline this design starts from, and then leaves, one proved transform
at a time.

chibicc's README says it has no optimization pass. slimcc added local
codegen optimizations and does not inline. Neither is a model for the
speed pass.

### 3.6 What the comparison implies

TCC shows the cost of keeping locals in memory and allocating only inside
an expression. QBE, Kefir, and CompCert show that a small optimizer can
cover the scalar core: promotion, folding, CSE, dead code, and a
function-wide allocator. Clang and GCC show what `-O2` adds on top:
alias-aware redundancy elimination, inlining, induction variables,
unrolling, vectorization, and a machine-model schedule. FTLC and Zeus
show that a newer compiler can implement that list and still lose on a
single encoding or a single loop. The speed gate has to see those losses.

## 4. The models

| Model | What it can decide | What it cannot decide |
|---|---|---|
| Kraken's x86-64 semantics | Whether a sequence computes the spec's result and keeps the calling convention | Which of two legal schedules is faster |
| DeepMind's AArch64 model | The same, for the later AArch64 backend | The same |
| The i7-8700 µop-cache model in `x86.goose` | Whether a layout fits the cache's 32-byte windows | Port pressure, memory, or another core |
| The simplified Skylake port and latency model | Which of two loop-block orders of the same length and cache fit this model finishes sooner | Blocks with memory, another target, or a verdict the gate should trust alone |
| uiCA | Basic-block throughput on Intel cores from Sandy Bridge through Rocket Lake, assuming cache hits | Cache misses, branch misses, or a core after Rocket Lake. Its Skylake evaluation machine in the paper is an i7-6500U |
| llvm-mca | A static estimate from LLVM's scheduling model | Fetch, decode, and the µop cache. The manual says the quality of the analysis follows the quality of the model |
| tinyemu-go | Whether the code runs, and what it does | Cycle cost |
| The speed gate | Whether this assembly is at least as fast as the C, on this target, in the gate's layouts | Why a candidate lost |

uiCA's paper reports that earlier predictors had mean absolute percentage
errors between 9% and 36% against hardware, and that uiCA's own
remeasured Skylake errors were under 1% on that suite. Those figures are
the paper's, on its benchmarks. They are not a measurement of goose-goose
output on the i7-8700. The same paper says inaccurate cost models
misguide optimizations. The model ranks. The gate accepts.

Coffee Lake, the i7-8700's generation, is treated as Skylake-derived by
uiCA: its `CFL` configuration is a copy of `SKL`. LLVM maps several
Coffee Lake and Kaby Lake CPUID models to the name `skylake`. A
Skylake-shaped model can rank candidates for this box. Frequency,
microcode, the loop-stream detector, and memory behavior stay outside
that ranking.

## 5. The rule set

Four layers. A rule in a later layer may not undo a rule in an earlier
one.

### 5.1 Meaning

These rewrite the IR. Each rewrite needs a statement of why it computes
the same result, in the same wrapping and the same panic order.

Already present, and to be kept:

- fold constants, apply identities, number values, reassociate chains;
- write products by constants as clang writes them;
- drop a dead store when the later store covers the same bytes and
  nothing between may read them or panic;
- drop a bounds check only when the check is proved to pass.

To add, each with its own obligation:

- **Induction variables.** Recognize a counted loop's index and the
  values derived from it. LLVM's ScalarEvolution writes an add recurrence
  `{start, +, step}` when the step is loop-invariant. GCC's IVOPTS
  strength-reduces uses of that index, including addresses.
- **Closed forms.** When the trip count is known and the recurrence has a
  closed form, replace the loop by the formula. countdown's `big_const`
  is the case the gate already recorded: clang folds `h * 33 + 5` forty
  times to one product.
- **Strength reduction.** `i * K` in a loop becomes an addition of `K`
  each turn, when the multiply is only that induction use.
- **Division by a constant.** Replace `div` by multiply-high, shift, and
  the correction the signed or unsigned algorithm requires. Power-of-two
  divisors stay shifts. The identity holds only for the width,
  signedness, and rounding the algorithm states. The form has to be on
  the allowed list, and X86WP has to step it.
- **Load elimination.** Reuse a load when no store, call, or check that
  may alias intervenes. The fact that makes the reuse legal is part of
  the rewrite.
- **Bounds checks.** goose's optimizer already marks checks it can drop
  (`bce:elide`). Each claim becomes a Lean obligation through hiss. The
  assembly drops the check only when that obligation is proved.

A rewrite that changes the result on any input is not a candidate, even
if the gate would like it.

### 5.2 Shape

These choose how a legal value is written.

- Prefer `lea` for a sum or a small product, and `rol`/`ror` for a
  rotate. LLVM's X86 backend still repairs LEA choices afterwards,
  because a three-component LEA is not always cheaper than ADD. The
  choice is a candidate, and the gate times it.
- Keep 8- and 16-bit values in 32-bit registers. Prefer the 32-bit form
  that zeroes the upper half. LLVM's `X86FixupBWInsts` and
  `X86FixupSetCC` exist because a partial write can stall.
- Read a spilled word as an operation's memory operand.
- Keep a compare next to the branch that uses its flags. Materialize
  `setcc` only when the boolean is a value. Two or more `setcc` results
  combined as bytes are a case the eligibility rule still leaves in C.
- If-convert a tiny diamond to `cmov` only as a candidate. GCC
  if-converts from `-O1`. LLVM may emit `cmov` and then turn it back
  into a branch. Three or more `cmov`s stay in C until the gate says
  otherwise.
- Hoist a loop's 64-bit constants.
- Unroll a short counted loop 8 or 4 times, with the remainder first,
  unless the trips are known to be at most the factor. A remainder loop
  is part of the shipped code. Timing only the unrolled body times a
  different program.
- Unroll a loop of few known trips whole, with its exits.
- Vectorize only with integer SIMD forms Graken already has step rules
  for, and only with a proof of the vector loop, the tail, and any alias
  check. Profitability is a separate question from legality. LLVM's
  vectorizer documentation separates the two.

### 5.3 Place

These choose registers, order, and layout.

- Allocate registers across the function. Locals stay in registers
  between statements. This is the structural difference between TCC and
  every `-O1` compiler above.
- A variable avoids a register that a block still reads after computing
  the value the variable keeps.
- Keep out of `rax` and `rdx` only a variable live across a division.
  Keep a variable shift count in `cl` only when the count is not already
  folded.
- In a crowded loop, give a free register to the slot variable the loop
  reads most.
- When every register holds a value read later, spill the register whose
  values are read furthest ahead. Belady's rule is a spill heuristic. It
  is not a complete allocator. The next allocator should state its live
  ranges, its coalescing, and its spill choice so the allocation can be
  checked: frame size, callee-saved registers, and spill slots.
- Schedule from the dependence graph. The value on the longest path of
  latencies first, independent chains interleaved, each µop on a port
  the model allows. Extend the scheduler to blocks with memory, then to
  straight-line code. GCC's post-reload schedule on x86 is the
  production analogue of ordering after registers are known.
- Prefer a layout that fits the µop cache. More than 18 µops in one
  32-byte window sends the code to the legacy decoders. A jump that
  crosses or ends on a 32-byte boundary can also keep a block out of the
  cache on Skylake-based cores with the JCC erratum workaround.
- Break a remaining tie by the model's cycle count, then by the source's
  order.

Place rules use the model of the target the gate will time.

### 5.4 Ship

- A function moves to assembly only if the gate says it is at least as
  fast as the C.
- A function whose caller stays in C, where the C would inline it, stays
  in C. `c_inlines` estimates that: no recursion, and either one call
  site or a body of at most `C_INLINE_LIMIT` nodes. Assembly cannot be
  inlined into C.
- `--all` and `--leaves` lift eligibility for measurement.
- A whole program's C-and-assembly build is judged by the whole-program
  gate. Since B2.4 that is 3% for chacha20, fnv, and mix.
- goose-pprof decides which functions to tune first. The gate decides
  each function.

## 6. The optimization loop

For one function, on one target:

1. **Generate.** Apply the meaning rules. Emit a small set of legal
   variants from the shape and place rules. Keep the source's order in
   the set. Discard a variant the reader cannot take.
2. **Record.** For every discarded or refused variant, write why: not on
   the allowed list, proof failed, ABI broken, or not generated. FTLC's
   `--facts` and the eligibility lines `--why` already prints are the
   same idea. A search of 144 writings cannot be audited without it.
3. **Score.** Run each remaining variant through the target's model:
   µop-cache fit first, then ports and latencies, including memory once
   the scheduler covers it. Drop a variant the model has clearly slower
   than another of the same length and cache fit. Keep more than one.
   Two close scores can reverse on the box.
4. **Time.** Measure the kept variants on the quiet box, against the C,
   in the gate's layouts.
5. **Ship** only if the winner is at least as fast as the C, and the
   callers rule still holds.

Search may propose a rewrite the rule set did not enumerate: a peephole,
a STOKE-style mutation of a loop-free sequence, or a Souper-style IR
replacement. The proposal is one more candidate. It is installed only if
the proof obligation is discharged and the gate accepts it. A failed
proof rejects a faster candidate. A passed proof does not accept a
slower one. STOKE, Souper, and Alive2 already separate proposal from
checking. The Lean proof is the checker here, and it has to state the
semantics those tools approximate: wrapping, panics, aliasing, and the
allowed instructions.

A differential run of the unoptimized and optimized builds, in the
manner of FTLC's `--diff-opt`, is a supplement. Agreement on stdout does
not prove the rewrite.

## 7. Measurement

The gate already times each assembly function against its C, compiled by
the same compiler and flags with `noinline`, on a pinned CPU of a quiet
Linux box, in 8 layouts. Each side is judged by its best layout's
median. That protocol stays.

The design adds four requirements the measurement literature supports:

- Time the code that ships, including remainder loops, spill code,
  alignment padding, and any runtime check the transform inserted.
- Report the worst function, not only the count within 5%. Lemire's 8%
  average concealed a 20× case.
- Treat an unstable measurement as no verdict. uiCA discards a
  throughput sample when the filtered minimum and maximum differ by more
  than 0.02 cycles. The gate should keep a stability rule and name it.
- Time per target. A model fitted to the i7-8700 does not speak for
  Sapphire Rapids or Graviton4. Apple silicon cannot run the x86-64
  assembly at all.

A kernel win is evidence about that kernel. The whole-program gate
remains the check that inlining, calls, and layout did not make the
program slower.

## 8. Work after B3, in order

B3 stays in front of this list until the compiler's own functions go
through the x86-64 backend.

1. **Why-not records for every refused rewrite and every refused
   variant.** Eligibility already prints a reason a function stayed in
   C. Extend that record to the optimizer and the variant search.
2. **Measurement per target.** Every later change is judged by the gate.
3. **Finish the scheduler.** Blocks with memory, then straight-line
   code, then a model per target, then uiCA-style tables in place of the
   simplified Skylake model. The model stays a pruner.
4. **Loops.** Induction variables, strength reduction, closed forms of
   known trips, loops of few known trips unrolled whole, then
   vectorization of the forms Graken can step. Sums, reductions, and
   loops over memory stay in C until those land and the gate agrees.
5. **Division by constants** through multiply-high, once the form is
   allowed and proved. Clang wins these 2 to 4.6 times today.
6. **Bounds-check elimination with proofs.** The claim, the Lean
   obligation, then the drop.
7. **Register allocation** beyond B2.6: per-block places for every
   function, coalescing, rematerialization, and spill choice by how
   often a loop reads the variable. The allocation must be checkable.
8. **Profile-guided choices.** goose-pprof picks the functions. The
   proof still holds on the unprofiled semantics. The gate picks the
   variant.
9. **Agent-written kernels for hot code.** An agent proposes assembly,
   the gate measures it, and the proof against hiss's spec decides
   correctness. The proposal is one more candidate in the loop above.
10. **AArch64.** The same layers, DeepMind's model for correctness, and
    a performance model for that core.

## 9. What this design refuses

- Shipping on a model score alone.
- Treating Kraken, DeepMind, or tinyemu-go as a cycle model.
- Adding an instruction form the reader and the allowed list do not
  take.
- Dropping a bounds check, or any other check, without the proof.
- Letting `--all` become the shipping rule.
- Mixing this speed pass into a coverage pass.
- Trusting a vendor geomean, including FTLC's 1.21× and Zeus's 0.86×,
  as a quality bar. The gate's own timings are the bar.
- Vectorizing, unrolling, or contracting floating-point operations
  without a proof of the shipped code, including tails and checks.
- Leaving mixed SSE and VEX encodings unconstrained if both are ever
  allowed. Lemire's measurement of FTLC 0.4.24 is the recorded cost of
  that omission. FTLC 0.6.2 still writes the mnemonic `movups` for a
  16-byte inline-asm move; that encoding was not remeasured here.

## 10. Sources

The research report lists the sources. The ones this design depends on
directly:

- TCC `tcc-doc.texi`, `tccgen.c`, and `x86_64-gen.c`.
- Clang command guide; `CommonArgs.cpp`; `CompilerInvocation.cpp`;
  LLVM `PassBuilderPipelines.cpp`, `Passes.md`, `Vectorizers.md`,
  `MCSchedule.h`, and `X86SchedSkylakeClient.td`.
- GCC `invoke.texi`, `opts.cc`, `passes.def`, `ira.cc`,
  `tree-ssa-loop-ivopts.cc`, `expmed.cc`, `i386-common.cc`, and
  `haswell.md`.
- FTLC `readme.md`, `docs/command-line.md`, `src/driver/main.cpp`,
  `src/ir/pipeline.cpp`, `src/backend/regalloc.cpp`,
  `src/front/parse_stmts.cpp`, and `src/arch/x64/x64_asm.h`; Daniel
  Lemire, 2026-12-26.
- Zeus `README.md`, `docs/ARCHITECTURE.md`, `src/opt/opt_driver.c`,
  `src/opt/opt_vec.c`, `src/backend/regalloc.c`, `scripts/bench.sh`,
  and `scripts/bench-runtime.sh`.
- RCC `docs/rcc.md`, `src/main.c`, `src/cg_opt.c`, `src/codegen.c`,
  `src/ir_opt.c`, and `src/ir_x86.c`.
- QBE 1.3 `main.c`, and https://c9x.me/compile/.
- Kefir 0.5.2 README, `source/driver/driver.c`, and
  `source/optimizer/pipeline/inline_func.c`.
- CompCert manual, chapter 3.
- uiCA paper and README; llvm-mca manual.
- Granlund and Montgomery, PLDI 1994; Warren, *Hacker's Delight*,
  chapter 10; LLVM `DivisionByConstantInfo.cpp`.
- Fog, *Optimizing subroutines in assembly language*; Mytkowicz et al.,
  ASPLOS 2009.
- STOKE, ASPLOS 2013; Souper, arXiv:1711.04422; Alive2, PLDI 2021.
