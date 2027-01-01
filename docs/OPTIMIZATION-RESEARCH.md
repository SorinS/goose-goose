# Optimization research for goose-goose

This report is a source and documentation examination. It records what
the compilers actually do, and where a document and the source disagree.
It is the evidence behind `OPTIMIZATION.md`.

Examination date: 2027-01-01. Nothing here was benchmarked on the
goose-goose gate. A vendor number is labeled as a vendor number. A
sentence from a manual is labeled as documentation. A pass order, a
level gate, or a refusal is taken from the source file named beside it.

Trees read:

| Project | Tree | Identity |
|---|---|---|
| TinyCC | `/tmp/src-exam/tinycc`, branch `mob` | `ec246b34fea6d0ff5851f954194a9cfa392067ce` |
| LLVM/Clang | sparse checkout of `llvm-project` | `86809b15475375c41a8e57dcad72f2ac1e469bfc` |
| GCC | sparse checkout of `gcc-mirror/gcc` | `dde2b51ec6dbdaaf44176253e3d27d0ccc715d20` |
| FTLC | `/tmp/research-compilers/ftlc` | tag 0.6.2, `af021ce8d042e0b0b31d5b407c3276de04aacd6b` |
| Zeus | `/tmp/research-compilers/zeus`, `zeuslang/zeus` | `f09d423184bf492f6ff283041fc41c35e1207c10` |
| RCC | `/tmp/src-exam/rcc` | `8bb448c8d6a0af3f4c31e768f2707b722eb98b10` |
| QBE | `/tmp/research-compilers/qbe-1.3` | release 1.3 |
| Kefir | extracted from `kefir-0.5.2.tar.gz` | 0.5.2 |
| chibicc, slimcc, cproc | clones under `/tmp/research-compilers` | as cloned |

The TypeScript-like language at `ameerthehacker/zeus` is a different
project and was not examined.

Documentation read alongside the source: TCC `tcc-doc.texi` in the
examined tree, and the older HTML manual at
`https://bellard.org/tcc/tcc-doc.html`; Clang
`clang/docs/CommandGuide/clang.md` in the LLVM tree, and the published
command guide; LLVM `MCSchedule.h`, `Passes.md`, `Vectorizers.md`, and
the X86 schedule files; GCC `gcc/doc/invoke.texi` in the examined tree,
cross-checked against the Sourceware snapshot of Optimize Options; FTLC
`readme.md`, `docs/command-line.md`, and `docs/differences.md`; Zeus
`README.md` and `docs/ARCHITECTURE.md`; RCC `docs/rcc.md`; the QBE site
`https://c9x.me/compile/`; the Kefir README; the chibicc and slimcc
READMEs; the CompCert manual, chapter 3.

## 1. TinyCC

### 1.1 Documentation

`tcc-doc.texi` says the parser does only one pass, with listed
exceptions (line 1540). The code-generation section says:

> The TCC code generator is register based. Optimization is only done at
> the expression level. No intermediate representation of expression is
> kept except the current values stored in the value stack.

That is lines 1758–1760. The same file says each target declares the
registers the generator may use in `reg_classes[]`, and that `NB_REGS`
is 25 on the architecture whose count the next lines give (lines
1762–1766).

The optimizations section, lines 1969–1985, lists constant propagation
for all operations, multiplications and divisions by a power of two
turned into shifts, no-op operations dropped, constants folded into a
symbol or local address, comparison operators cached in the processor
flags, and `&&`, `||`, and `!` handled by a jump-target value. It then
says: "No other jump optimization is currently performed because it
would require to store the code in a more abstract fashion."

The official documentation read for this examination publishes no
comparison with `gcc -O2`.

The HTML manual at `https://bellard.org/tcc/tcc-doc.html` documents
version 0.9.27. Its code-generation section still says that on x86 three
temporary registers are used. The local `tcc-doc.texi` at the commit
above is the documentation of this tree. Where the two disagree, the
local texi is the one cited here.

`README` says TCC "Compiles and links about 10 times faster than
`gcc -O0`" (lines 10–11). That is a compile-speed claim. The README
does not publish the measurement, and it is not a claim about the speed
of the generated code.

`tcc-doc.texi` lines 484–486 say `-O[n]` is the same as
`-D__OPTIMIZE__` except for `-O0`, and that `-Os` is treated the same
as `-O1`. `tcc.h` comments `optimize` as only defining `__OPTIMIZE__`.
An optimization level does not select a second code generator.

### 1.2 Source

`x86_64-gen.c` line 26 defines `NB_REGS` as 25. `RC_INT` is "generic
integer register" (line 33). `reg_classes[]` (lines 127–156) marks only
three integer registers with `RC_INT`:

- eax: `RC_INT | RC_RAX`
- ecx: `RC_INT | RC_RCX`
- edx: `RC_INT | RC_RDX`

RSI, RDI, and R8–R11 have their own classes and are not `RC_INT`. XMM
registers are the float class. This is the register file a generic
integer operation may allocate from.

`tccgen.c` asks for `RC_INT` when it loads a generic integer, including
`gv(RC_INT)` and `gv2(RC_INT, RC_INT)` (for example lines 881, 2039,
2052). `gen_opic` begins at line 2359. When both operands are constant
it folds the operation (lines 2372–2423). When the right operand is a
constant 1 or 0 it drops the no-op (lines 2446–2454). When the right
operand is a positive power of two, multiply becomes a left shift,
pointer division becomes an arithmetic shift, and unsigned division
becomes a logical shift (lines 2456–2475). Unsigned remainder by a
power of two becomes a mask (lines 2460–2463).

`VT_CMP` is the flags cache. The comment at line 1024 says
`vtop->r = VT_CMP` means the CPU flags have been set from a comparison
or test. `vset_VT_CMP` is at line 1027.

`get_reg` (lines 1486–1523) returns a free register whose class
intersects the requested class. When none is free, it walks the value
stack from the bottom and spills the first occupant of a suitable
class. The comment says the walk starts from the bottom so that
registers used by the operation being generated are not taken away.
Named locals are not members of that temporary pool. After a statement
the value stack is empty, and the next statement reloads the local.

A search of `tccgen.c` and `x86_64-gen.c` for a function-wide register
allocator, a common-subexpression pass across statements, and an
instruction scheduler found none of those names. The documentation's
statement that optimization is only at the expression level matches
that search. Locals are addressed as stack values; the next statement
reloads them. That is the structural gap between TCC and a compiler
that promotes locals to registers.

## 2. Clang and LLVM

### 2.1 Documentation

The Clang command guide in the examined tree,
`clang/docs/CommandGuide/clang.md` lines 450–493, defines the levels as
follows. `-O0` means no optimization. `-O1` is somewhere between `-O0`
and `-O2`. `-O2` enables most optimizations. `-O3` is like `-O2`, plus
optimizations that take longer or may generate larger code. `-Os` is
like `-O2` with extra optimizations to reduce code size. `-Oz` reduces
size further. **`-O` is equivalent to `-O1`** (line 491). `-O4` and
higher are currently equivalent to `-O3`. `-Ofast` has been deprecated
since Clang 19. The published command guide fetched on 2027-01-01 says
the same thing about `-O`.

The earlier draft of this report said `-O2` is the default for
`clang -O`. The command guide read for this examination says `-O` is
`-O1`. The goose-goose gate still compares against `-O2`. Those are
different facts.

### 2.2 The pipeline in source

`llvm/lib/Passes/PassBuilderPipelines.cpp` at the commit above is the
pipeline.

`buildFunctionSimplificationPipeline` sends `OptimizationLevel::O1` to
a separate function (lines 513–514). The `-O2` and `-O3` path is the
rest of that function. GVN is added there, at lines 662–664: `NewGVN`
if enabled, otherwise `GVNPass`.

`buildO1FunctionSimplificationPipeline` (lines 370–503) adds, among
other passes:

- `SROAPass` (line 380)
- `EarlyCSEPass` with memory SSA (line 383)
- `InstCombinePass` (line 388)
- `ReassociatePass` (line 400)
- `LICMPass`, twice, around `LoopRotatePass` (lines 425–432)
- `SimpleLoopUnswitchPass` (line 433)
- `IndVarSimplifyPass` (line 438)
- `LoopFullUnrollPass` (lines 451–455)
- `SCCPPass` (line 478)
- `ADCEPass` (line 497)

A search of that O1 function for `GVNPass` found no call. GVN is in the
pipeline that O1 does not enter. EarlyCSE is the redundancy pass O1
does run.

Vectorization is not inside the O1 simplification function.
`addVectorPasses` (lines 1252–1256) adds `LoopVectorizePass`. The
module pipeline calls `addVectorPasses` at line 1556. Whether the
Clang driver asks for those passes is a separate decision, below.

`buildPerModuleDefaultPipeline` sends `O0` to a separate pipeline
(lines 1663–1664). Every other level runs module simplification and
then module optimization (lines 1694–1697). The inliner is added from
`buildModuleSimplificationPipeline` (lines 1229–1232). Clang `-O1`
therefore inlines. The function simplification it runs is the O1
function, which does not add GVN.

`clang/lib/Frontend/CompilerInvocation.cpp` was not in the sparse
checkout. The file fetched at the same commit maps `-Os` and `-Oz` to
integer level 2 (lines 2795–2797) and `-Og` to 1 (lines 2798–2799).
Clang `-Os` and `-Oz` therefore enter the O2 IR pipeline. Size is a
separate attribute. Loop vectorization at those levels is the driver
decision in the next subsection, not a separate LLVM optimization
level.

`llvm/docs/Passes.md` lines 15–16 say the pass list "is not updated
frequently" and "is most likely incomplete." Pipeline claims in this
report follow `PassBuilderPipelines.cpp`.

`llvm/docs/Vectorizers.md` lines 3–12 say LLVM has a loop vectorizer
and an SLP vectorizer, and that both "are enabled by default." That
sentence is the LLVM pass default. The Clang driver can leave the
passes off. The driver decision is the one that matters for `clang
-O1`.

### 2.3 When Clang enables the vectorizers

`clang/lib/Driver/ToolChains/CommonArgs.cpp`,
`shouldEnableVectorizerAtOLevel` (lines 3354–3381):

- `-O4` and `-Ofast` enable it.
- `-O0` disables it.
- `-Os` enables it, including the loop vectorizer.
- `-Oz` enables only the SLP vectorizer.
- otherwise the numeric level must be greater than 1.

So Clang `-O1` does not vectorize. Clang `-O2`, `-O3`, and `-Os` enable
the loop vectorizer. Clang `-Oz` keeps SLP and drops the loop
vectorizer. `handleVectorizeLoopsArgs` and `handleVectorizeSLPArgs`
(lines 3384–3397) turn those decisions into `-vectorize-loops` and
`-vectorize-slp`.

### 2.4 Code generation, allocation, and the machine model

`llvm/lib/CodeGen/RegAllocGreedy.cpp` opens by saying the file defines
the RAGreedy pass "for register allocation in optimized builds"
(lines 8–11).

`llvm/include/llvm/MC/MCSchedule.h` defines `MCSchedModel`.
`IssueWidth` is the maximum number of instructions that may be
scheduled in a cycle (lines 269–280). `MicroOpBufferSize` is the
micro-op buffer (lines 283–297). The comment says out-of-order
resources do not directly increase the latency the scheduler sees
between an instruction and its user; they bias the heuristics (lines
257–267).

`X86.td` line 2135 defines `ProcModel<"skylake", SkylakeClientModel,
...)`. A search of that file and of the X86 directory for
`coffeelake` found no processor model of that name.

`X86SchedSkylakeClient.td` lines 14–27 set the Skylake client model:
the comment says all x86 instructions are modeled as a single
micro-op; `IssueWidth = 6`; `MicroOpBufferSize = 224`;
`LoadLatency = 5`; `LoopMicroOpBufferSize = 50`, "based on the LSD
queue size"; `CompleteModel = 0`. The incomplete model and the
single-micro-op assumption are source facts. They are why a Skylake
schedule from this model is a ranking, not a measurement.

`X86FixupLEAs.cpp` lines 9–12 say the pass rewrites instructions as LEA
to reduce pipeline delays, and replaces LEAs with ADD, INC, or DEC when
that is better for size or speed.

`X86CmovConversion.cpp` lines 10–12 say the pass converts `cmov` into
branches when profitable, and that it is conservative: it transforms
only when it can guarantee a gain with high confidence. The conditions
that follow restrict the candidates to innermost loops.

### 2.5 Division by a constant

`llvm/lib/Support/DivisionByConstantInfo.cpp` lines 17–20 say the
signed magic-number calculation is taken from *Hacker's Delight*,
Henry S. Warren, Jr., Chapter 10, and that the divisor must not be 0,
1, or -1.

## 3. GCC

### 3.1 Documentation

The Optimize Options chapter of `gcc/doc/invoke.texi` in the examined
tree, cross-checked against the Sourceware snapshot fetched
2027-01-01:

- `-O0` is the default. Most optimization passes are disabled, even if
  named on the command line.
- `-O` and `-O1` are documented together. The `-O` flag list
  (`invoke.texi` lines 13635–13684) includes `-fif-conversion`,
  `-finline-functions-called-once`, `-fivopts`,
  `-fmove-loop-invariants`, `-ftree-ccp`, `-ftree-fre`, and
  `-ftree-sra`.
- `-fivopts` is documented as enabled by default at `-O1` and higher
  (lines 15423–15426).
- The `-O2` flag list includes `-ftree-loop-vectorize`,
  `-ftree-slp-vectorize`, `-fschedule-insns`, and `-fschedule-insns2`
  (lines 13726–13735).
- `-O3` adds unroll-and-jam, peeling, unswitching, and
  `-fvect-cost-model=dynamic`.
- `-Os` enables all `-O2` optimizations except a listed set:
  `-falign-functions`, `-falign-jumps`, `-falign-labels`,
  `-falign-loops`, `-fduplicate-switch-dispatch`,
  `-fprefetch-loop-arrays`, and `-freorder-blocks-algorithm=stc`.
- The flag page for `-ftree-loop-vectorize` says it is enabled by
  default at `-O2`, and by `-ftree-vectorize`, `-fprofile-use`, and
  `-fauto-profile` (lines 15498–15501). The SLP flag page says the
  same (lines 15506–15508).
- `-fschedule-insns` is "conventionally enabled at optimization levels
  `-O2` and `-O3`." The same paragraph says that on x86 it is disabled
  at all levels, while on AArch64 it is enabled only at `-O3`
  (lines 14606–14608).
- `-fschedule-insns2` is enabled at `-O2`, `-O3`, and `-Os`
  (line 14618).

`gcc.gnu.org` returned 403 earlier in this work. The in-tree
`invoke.texi` is the documentation source for the quotations above.
The Sourceware snapshot agrees with those sentences.

### 3.2 Source: defaults

`gcc/opts.cc` is the default-flag table.

- `-Os` sets `optimize_size = 1` and forces `optimize = 2` (lines
  784–788). `-Oz` sets `optimize_size = 2` and `optimize = 2` (lines
  793–797).
- `OPT_LEVELS_2_PLUS_SPEED_ONLY` is enabled only when
  `level >= 2 && !size && !debug` (lines 516–518).
- `-ftree-loop-vectorize` and `-ftree-slp-vectorize` are entered as
  `OPT_LEVELS_2_PLUS_SPEED_ONLY` (lines 692–693). In this checkout,
  those defaults are therefore on at `-O2` and `-O3`, and off at `-Os`
  and `-Oz`.
- `-fschedule-insns2` is `OPT_LEVELS_2_PLUS` (line 668).
- `-fschedule-insns` is `OPT_LEVELS_2_PLUS_SPEED_ONLY` in the generic
  table (line 698).
- `gcc/common/config/i386/i386-common.cc` lines 2251–2253 then turn
  `-fschedule-insns` off at every level, with the comment that it tends
  to make the shortage of registers worse.

The `-Os` paragraph of the manual says `-Os` enables all `-O2`
optimizations except the listed size-increasing flags. Vectorization is
not in that exception list. The flag pages say the vectorizers are
enabled by default at `-O2`, and do not say `-Os`. The source table in
this checkout does not enable them when `optimize_size` is set. This
examination did not run `gcc -Os -Q --help=optimizers`, so it does not
claim a runtime flag dump. For goose-goose the relevant comparison
remains `-O2`, where source, the `-O2` list, and the flag pages agree
that both vectorizers are on.

Profile use can still enable the vectorizers:
`opts.cc` lines 2175–2176 set `flag_tree_loop_vectorize` and
`flag_tree_slp_vectorize` when profile feedback is present.

### 3.3 Source: pass order

`gcc/passes.def` is the pass list.

Early optimizations include CCP, forward propagation, early SRA, FRE,
early VRP, and DSE (lines 84–99).

The tree loop pipeline (lines 294–341) runs, in order, loop init,
unswitching, loop splitting, SCEV constant propagation, loop
versioning, unroll-and-jam, IV canonicalization, loop distribution,
interchange, Graphite, copy-header for vectorization, if-conversion,
then `pass_vectorize`. The comment says `pass_vectorize` must
immediately follow `pass_if_conversion`. After that: predictive
commoning, complete unroll, SLP vectorization, prefetch, and
`pass_iv_optimize`. The comment on IVOPTS says it runs after the last
pass that uses data-reference analysis.

`gcc/tree-ssa-loop-ivopts.cc` lines 20–25 say the pass finds the
optimal set of induction variables, optimizes basic linear induction
variables, and includes strength reduction, induction-variable
coalescing, and induction-variable elimination.

RTL passes in `passes.def` include combine, then `pass_sched` (line
524), then `pass_ira` (line 528), then after reload `pass_sched2`
(line 557). The pass exists in the list. On x86 the pre-reload
scheduler is disabled by the target option table above. The post-reload
scheduler is the one `-O2` enables.

`gcc/ira.cc` lines 21–29 say IRA is a regional register allocator that
performs graph coloring on a top-down traversal of nested regions, that
the coloring is based on Chaitin-Briggs, and that coalescing, live-range
splitting, and hard-register preference happen during coloring.

### 3.4 Scheduling model and division

`gcc/config/i386/i386.md` line 1458 includes `haswell.md`. The
processor alias table in `i386-common.cc` maps `"skylake"` to
`PROCESSOR_SKYLAKE` with scheduling attribute `CPU_HASWELL` (lines
2485–2486). A search of `i386.md` and `i386-common.cc` for
`coffeelake` found no entry. GCC schedules a Skylake CPU with the
Haswell automaton.

Those schedule files also assign latencies. On the Skylake client
model, `WriteIDiv32` has latency 102
(`X86SchedSkylakeClient.td` line 160). On the Haswell automaton,
`hsw_idiv` has latency 23 (`haswell.md` lines 195–199). Those numbers
are scheduler models. They are not measured runtimes, and the two
latency fields are not a comparison of Clang and GCC.

`gcc/expmed.cc` `choose_multiplier` (lines 3966–3988) states the
identity: for unsigned division, `floor(x / D) = floor((x * M) / 2^K)`,
and `x / D` equals `(x * m) / 2^N >> post_shift`, where `m` is the full
`N + 1` bit multiplier.

## 4. FTLC 0.6.2

### 4.1 Documentation

`readme.md` calls FTLC a fast C23 and C++23 compiler. It says the
compiler optimizes by default and emits machine code directly.

`docs/command-line.md`:

- An object from `-c` holds the source text, absolute paths, and `-D`
  definitions (line 30).
- `--diff-opt` runs at `-O0` and `-O3` and compares the output (line
  42).
- `--facts=<file>` writes one JSON object (line 43).

`docs/differences.md` says FTLC links only what it compiles, compiles
all source files of one command together, and that `-ffast-math` has
no effect.

The driver help in `src/driver/main.cpp` lines 514–516 says `-O3` is
full optimization and the default, that `-O1`, `-O2`, `-Ofast`, and
`-Og` are `-O3`, and that `-Os` and `-Oz` are `-O3` without loop
unrolling, large inlining, or alignment padding.

### 4.2 Source: level mapping and pipeline

`src/driver/main.cpp`:

- `-Os` or `-Oz` sets `opt_level = 2` (line 1059).
- `-O`, `-Ofast`, or `-Og` sets level 3 (line 1060).
- any other `-O` that is not all zeros sets level 3; all zeros sets
  level 0 (line 1062).
- with sources and no level given, the default is 3 (line 1636).

`src/ir/pipeline.cpp` `optimize` sets `m.optimize_size = level == 2`
(line 1138). Level 0 takes a separate path (line 1149). Inlining runs
when `level >= 2` (line 1290).

`optimize_function` (lines 329–608) is the per-function pipeline at
`level >= 2`. The order actually written there includes:

- `promote_allocas`, `sroa`, switch tables, `thread_constant_branches`
- `local_value_numbering`
- loop constant propagation and `fold_counting_loops`
- `hoist_loop_invariants`, then value numbering again
- `promote_loop_loads`
- `unswitch_loops`
- `unroll_and_jam`
- `vectorize_loops`, gated on target vector bits and loops (lines
  506–507)
- `reciprocal_invariant_divisions`, gated on `target_ops().mulh`
  (line 515)
- `unroll_loops`, skipped when `level < 3` or the function is cold
  (lines 522–523)
- `eliminate_dead_stores`
- SLP: `slp_vectorize`, `slp_vectorize_f32x4`, `slp_vectorize_int`
  (lines 571–579)

This is a multi-pass optimizer. The public docs do not print this
order. The order above is from the source.

`src/ir/inline.cpp` sets `inline_limit = 60` (line 1697), with higher
limits for a single call site, a constant argument, and an
`always_inline` callee. `src/driver/facts.cpp` records an inlined call
and a refused call with a reason string (`inlined` at line 114,
`not_inlined` at line 119).

### 4.3 Backend

`src/backend/regalloc.cpp` defines `linear_scan` (line 1527) and
`local_scan` (line 1531). `local_scan` returns failure if splitting,
spill-at, or from-def is requested, or if an interval has copies, a
group, a parent, or a save cost (lines 1532–1542). The optimizing
allocator is the linear scan. `split_ranges` is at line 30.

A search of `src/backend` and `src/arch/x64` for `schedul` found no
match. That is a search result, not a proof that codegen never
reorders. It is proof that those directories contain no scheduler of
that name.

`src/front/parse_stmts.cpp` lines 793–797 choose the inline-asm
mnemonic by size: `movd` for 4 bytes, `movq` for 8, `movups` for 16,
and `vmovups` otherwise. The AT&T assembler table has both `movups`
(`src/arch/x64/att_asm.cpp` line 166) and `vmovups` (lines 311–312).
`assemble_att` is what turns that text into bytes
(`parse_stmts.cpp` line 1215).

The x64 assembler can encode an SSE helper as VEX or as legacy SSE.
`vex_mode` defaults to false (`src/arch/x64/x64_asm.h` line 467).
`sse_rm` emits VEX when `vex_mode` is true and legacy SSE otherwise
(lines 489–492). `movups_rm` and `movups_mr` call `sse_rm` (lines
501–502). The function generator sets `a_.vex_mode = vex()` before
emission (`src/arch/x64/codegen.cpp` lines 385–387). `vex()` is
`avx_ || has_ymm_` (line 3150). Runtime `memcpy`, `memset`, and
`memmove` set `vex_mode` from `opts.isa & Avx` (lines 8766–8778).

So 0.6.2 still writes the mnemonic `movups` for a 16-byte inline-asm
move. Whether that mnemonic becomes a legacy encoding depends on the
assembler path. This examination did not assemble a sample and did not
rerun the CRoaring benchmark. The Lemire measurement below is of
0.4.24.

### 4.4 Differential check

`src/driver/run.cpp` defaults the optimized side to `-O3` (line 107).
A `-O` flag on that command replaces it (line 125). It compiles one
executable at `-O0` and one at that level (lines 192–193), then runs
both. `docs/command-line.md` line 42 says `--diff-opt` runs at `-O0`
and `-O3`. That matches the default invocation. Agreement of stdout is
not a proof of the optimizer.

The accepted `-f` option table includes `-f[no-]schedule-insns` and
`-f[no-]schedule-insns2` (`src/driver/main.cpp` line 856). A search of
`src/backend` and `src/arch/x64` for `schedul` found no match. The
flags are accepted. Those directories contain no scheduler of that
name.

### 4.5 Performance claims

`https://rysana.com/ftlc` claims 405× faster builds, 1.21× faster
runtime, and 1.74× smaller binaries than GCC 16 `-O3`. Those are
vendor claims. The page, as fetched earlier in this work, did not
publish the project list, CPU, or raw timings.

Daniel Lemire, 2026-12-26, measured FTLC 0.4.24 against GCC 16.2 on a
Xeon Gold 6548N: about 41× faster to compile, and about 8% slower to
run across 13 libraries. One CRoaring intersection was about 20×
slower. He traced that case to a legacy SSE encoding. Those are his
measurements of 0.4.24, not of 0.6.2. The 0.6.2 source still writes
the mnemonic `movups` for a 16-byte inline-asm move. Whether that
mnemonic becomes a legacy encoding, and whether the stall remains,
are measurements this examination did not make.

## 5. Zeus, the C11 compiler

### 5.1 Documentation

`README.md` describes an SSA `-O2` optimizer and lists mem2reg, SROA,
constant folding, GVN/CSE, DCE, inlining, tail merge, switch-to-LUT,
LICM, loop rotation and unrolling, auto-vectorization, SLP, and
linear-scan allocation with coalescing.

The same README claims ARM64 `-O2` runtime of 0.86× Apple Clang 21,
geometric mean across 18 library benchmarks, and names the command
`make bench-runtime` (line 42).

`docs/ARCHITECTURE.md` section 6 lists scalar passes and the level at
which the document says each runs (lines 162–169). It lists `mem2reg`,
`gvn_cse`, `inline`, and `licm` at O1+, and `loop_opt` at O2. It does
not list a vectorizer in that table. Section 10 is titled "Post-M9
Capabilities & Ongoing Work". Item 2 of that section describes loop
and SLP vectorizers. The pass table and section 10 do not say the same
thing about when vectorization exists.

### 5.2 Source

`src/api/zeus.c` line 80 sets a new context's `opt_level` to
`ZEUS_OPT_O1`. `src/main.c` maps `-O0` to O0, `-O1`, `-O`, and `-Og`
to O1, `-O2`, `-O3`, and `-Ofast` to O2, and `-Os` and `-Oz` to the
size level (lines 1959–1970).

`src/opt/opt_driver.c` `zeus_opt_module_ex` returns immediately at
`ZEUS_OPT_O0` (the function starts at line 223). After that:

- `cfg_simplify` runs for a function with more than one block (lines
  274–275).
- SROA runs only when `level >= ZEUS_OPT_O2` and the function has an
  alloca (lines 286–288).
- mem2reg runs whenever the function has an alloca, with no O2 gate
  (lines 299–302).
- constant folding runs, then reassociation only at O2 (lines 316–320).
- GVN runs with no O2 gate (lines 407–408).
- a further O2 block begins at line 428 and ends at line 730. LICM is
  called inside that block (line 564). There is no LICM call outside an
  O2 gate.
- module inlining runs only when `level >= ZEUS_OPT_O2` and the module
  has at least two functions (line 749).
- auto-vectorization and SLP run at O2, unless the function is being
  optimized for size, has an indirect branch, or the target has no
  enabled SIMD (lines 1171–1202). The notes, when enabled, say either
  "vectorized loop" or "loop not vectorized (shape, aliasing, trip
  count, or unsupported op)".

`docs/ARCHITECTURE.md` says `inline` and `licm` are O1+. The driver
runs both only at O2. The driver is the source fact.

`src/opt/opt_vec.c` builds alias information and, when stores may
overlap, emits a runtime alias check (lines 2566–2577). The vectorizer
is implemented in this tree. The pass table does not list it. Section
10 describes it under a heading that includes ongoing work. The driver
call is the source fact.

`src/backend/regalloc.c` defines `linear_scan_class` (line 350) and
PHI coalescing through `coalesce_root` (line 297). Intervals carry
holes (lines 21–22) and hints (line 24).

### 5.3 The benchmark command

`scripts/bench-runtime.sh` builds Zeus runtime libraries and runs the
JIT, the interpreter, and the VM (lines 16 and 274–276). It does not
compare native Zeus output with Apple Clang. `scripts/bench.sh`
compares `zeus -O2` with clang on eight kernels and does not mention
Apple Clang 21 or 18 library benchmarks. The README's 0.86× claim is
not established by the command the README names. No raw result file
for that claim was found in the clone. No independent Zeus runtime
measurement was found.

## 6. RCC

`docs/rcc.md` and `src/main.c` agree on the level ladder.
`src/main.c` lines 265–266 and 685–688: `-O2` is `-O1` plus
`-finline` and `-funroll`; `-O3` adds the contract range prover.
`opt_O` starts at -1 when no `-O` flag is given (line 336). The
comment at lines 333–334 says `opt_O == 0` means an explicit `-O0`,
and that the absence of a `-O` flag is a different state. `-Os`,
`-Ofast`, `-Og`, and `-Oz` alias to `-O1` (lines 800–813).

`src/cg_opt.c` lines 3–14 say the file replaces a constant divisor
with shifts or a magic-number multiply, and that the magic-number math
is a port of LLVM's `DivisionByConstantInfo`, itself from *Hacker's
Delight* chapter 10. The comment says the sequences were checked
against real division for the ranges it names. That check is the
project's own statement in the source comment.

`src/codegen.c` `cg_ir_try_function` refuses the SSA backend when
`opt_O < 2` (line 20451). At `-O2` it builds IR, inlines unless
`-fno-ir-inline`, turns a self tail call into a loop, runs `ir_opt`,
and emits (lines 20448–20467). A default compile, with `opt_O == -1`,
does not take this backend.

Constant-divisor strength reduction is a separate path. The AST
divide lowering uses it when `opt_O != 0`, the size is 4 or 8, and the
divisor is a nonzero constant (`src/codegen.c` lines 18760–18765).
The default compile takes that path. Explicit `-O0` does not.
`docs/rcc.md` lines 281–283 say the same reduction is on by default
and at `-O1`/`-O2`/`-O3`, and off only under an explicit `-O0`.

`src/ir_opt.c` lines 3–18 name the passes: CFG cleanup, simplify, DCE,
GVN, memory optimization, SROA, LICM. The comment says trapping
divides are never removed, hoisted, or merged, and that no memory
access is moved across an access or call that may alias it.
`ir_opt` itself (lines 4103–4127) runs cleanup, scalar opts, loop
rotation, induction-variable widening, LICM, load hoisting, GVN, and
induction-variable strength reduction.

`src/ir_x86.c` lines 1–18 say emission does liveness, live ranges with
holes, and linear scan with loop-weighted spill costs and register
hints. `regalloc` sorts intervals by start and scans them (lines
1410–1423). rax and r11 are scratch and are never allocated (line 20).

The README benchmark tables are the project's own. This examination
read the optimizer source named above. It did not remeasure RCC
against GCC.

## 7. QBE, cproc, Kefir, CompCert, chibicc, slimcc

### 7.1 QBE 1.3

The QBE site says QBE aims at 70% of the performance of industrial
optimizing compilers in 10% of the code, and lists SSA, copy
elimination, sparse conditional constant propagation, dead-instruction
elimination, promotion of small stack slots, a split spiller and
allocator, loop-aware spilling, linear allocation with hinting, and
amd64 addressing modes. The site's example compiles with
`qbe -o out.s file.ssa && cc out.s`.

`qbe-1.3/main.c` `func` is the pass order (lines 64–108): ABI lowering,
CFG, SSA, alias fill, `loadopt`, `coalesce`, `gvn`, CFG simplification,
`gcm`, if-conversion when the target can select, instruction selection,
liveness, loop analysis, spill cost, `spill`, `rega`, jump
simplification, emission. There is no inliner in that function.

`rega.c` uses hints (`hint`, `sethint`, lines 36–49). `spill.c` folds
loop liveness into the header (`aggreg`, lines 4–13).

The 70% figure is the project's own claim. This examination did not
remeasure QBE against an industrial compiler.

### 7.2 cproc

cproc's README says it is a C compiler using QBE as a backend. cproc
does not advertise an optimizer of its own. Code quality is QBE's.
This examination found no project measurement of cproc against GCC.

### 7.3 Kefir 0.5.2

The README says development has been halted and maintenance continues.
It documents the `-O1` passes: annotation-guided inlining, mem2reg, phi
removal, constant folding, simplification, local allocation sinking,
memory SSA, SROA, conservative GVN, LICM with memory SSA, loop
removal, DCE, block merging, and tail calls (lines 760–819). It says
Kefir "does not implement any heuristics for inlining a function"
(lines 764–765). It says the levels are `-O0`
and `-O1`, and that anything else is `-O1`. It says both levels include
inlining, local allocation sinking, dead-code elimination, and
lowering, and that `-O1` adds the rest. It tells the reader to consult
`source/driver/driver.c` for the precise pipeline.

`source/driver/driver.c` is that pipeline:

- `-O0` and the default use `KEFIR_OPTIMIZER_PIPELINE_MINI_SPEC`:
  inline-asm untie, base inlining, local allocation sinking, DCE, dead
  allocations, lowering (line 79). No mem2reg, no GVN, no LICM.
- `-Os` uses the size spec (line 78): base inlining, mem2reg, constant
  folding, simplification, sinking, phi removal, DCE, lowering, block
  merging, tail calls. No GVN and no LICM.
- the full spec (lines 38–76) is the `-O1` pipeline: mem2reg, full
  inlining, SROA, memory SSA, GVN, LICM, loop removal, loop rotate,
  global code motion, rematerialization, tail calls.

`headers/kefir/optimizer/pipeline.h` declares those passes, including
`LoopRotate` and `GlobalCodeMotion`. A search of the optimizer headers
and sources for `vector` found no vectorizer pass. The pass list
matches that absence.

The README sentence about inlining heuristics does not match the
source. `source/optimizer/pipeline/inline_func.c` `inline-func-base`
inlines only `always_inline` (lines 98–102 and 259–268). The full
`inline-func` pass also accepts a callee whose instruction count is at
most 16, or at most 24 for a leaf, reduced to three quarters of those
limits when the callee has no inline hint (lines 129–138;
`headers/kefir/optimizer/configuration.h` lines 32–33). The source is
the inliner. The README sentence is stale relative to this tarball.

### 7.4 CompCert

The CompCert manual, chapter 3, read 2027-01-01:

- `-O` is the default and optimizes for speed.
- `-O1`, `-O2`, and `-O3` are synonyms for `-O`.
- `-Os` favors size.
- `-O0` turns off constant propagation, CSE, if-conversion, inlining,
  redundancy elimination, and tail calls. The optimizations that remain
  are integer constant propagation within expressions, register
  allocation, and dead-code elimination.
- constant propagation, CSE, if-conversion, inlining, redundancy
  elimination, and tail calls are enabled by default.

The manual's optimization section does not list loop unrolling, LICM,
or vectorization. A proved optimizer can ship the scalar core and omit
those transforms. That is the conservative baseline.

This examination read the manual. It did not remeasure CompCert
against GCC.

### 7.5 chibicc and slimcc

chibicc's README says there is no optimization pass, and that the code
is probably twice or more slower than GCC's.

slimcc's README says it started as a chibicc fork and added basic
codegen optimizations. It also says slimcc currently does not inline
functions. `main.c` sets `opt_optimize = true` by default (line 31).
`-O` handling changes function alignment: `-Os` and `-Oz` set alignment
1, `-O2` and `-O3` set alignment 16 (lines 615–626). That is not a
GCC-style pass pipeline.

## 8. What the source examination changes

The design already treated the speed gate as the verdict and the CPU
model as a pruner. The source examination adds these constraints.

1. TCC is an expression optimizer with three generic integer registers
   on x86-64. The source and the developer guide agree.
2. Clang `-O` is `-O1` in the current command guide. Clang `-O1` runs
   SROA, EarlyCSE, LICM, rotate, induction-variable simplification, and
   SCCP, and does not run GVN or the vectorizers. Clang `-O2` runs GVN.
   The driver enables the loop vectorizer above `-O1`, and at `-Os`,
   and disables the loop vectorizer at `-Oz`.
3. GCC's `-O2` path, in this checkout, enables loop and SLP
   vectorization, PRE, inlining, and post-reload scheduling. On x86,
   pre-reload scheduling is off at every level. Skylake is scheduled
   with the Haswell automaton. `-Os` sets size-optimization and, in
   `opts.cc`, does not take the speed-only vectorizer defaults. The
   manual's `-Os` paragraph is broader than that table. The gate
   compares against `-O2`, where the sources agree.
4. LLVM's Skylake client model sets `CompleteModel = 0` and models
   instructions as single micro-ops. GCC and LLVM do not name Coffee
   Lake. A model may rank. It may not decide.
5. FTLC 0.6.2 has the pipeline in `pipeline.cpp`, a linear-scan
   allocator, `--facts` refusal reasons, and `--diff-opt`. Its 16-byte
   inline-asm move is still written `movups`. Its published runtime
   claim is not an independent measurement.
6. Zeus implements the passes its driver calls, including
   auto-vectorization at `-O2` with a runtime alias check. A fresh
   context defaults to `-O1`. The README benchmark command does not run
   the comparison the README describes. `docs/ARCHITECTURE.md` says
   mem2reg, inlining, and LICM are O1+. The driver runs mem2reg at O1,
   and runs inlining, LICM, SROA, and the vectorizer at O2.
7. RCC's `-O2` backend is in the source: inlining, tail recursion,
   `ir_opt`, and linear scan. A default compile does not enter that
   backend. Constant division is strength-reduced in `cg_opt.c` unless
   the compile is an explicit `-O0`.
8. QBE 1.3's pass order is in `main.c` and includes GVN, GCM, and
   if-conversion, and does not include inlining. Kefir's precise
   pipelines are the three specs in `driver.c`. Kefir's README says the
   inliner has no heuristics; `inline_func.c` has size limits.
   CompCert's manual lists the scalar optimizations and does not list
   unrolling or vectorization.
9. A search proposes. The proof checks. The gate times. The source
   examination does not change that division.

## 9. Sources

### TinyCC

- `tcc-doc.texi`, sections Parser, Code generation, Optimizations done
- `README`, compile-speed sentence
- https://bellard.org/tcc/tcc-doc.html, older HTML manual
- `tccgen.c`: `gen_opic`, `VT_CMP`, `RC_INT` uses
- `x86_64-gen.c`: `NB_REGS`, `reg_classes`

### LLVM and Clang

- `clang/docs/CommandGuide/clang.md`, and
  https://clang.llvm.org/docs/CommandGuide/clang.html
- `clang/lib/Driver/ToolChains/CommonArgs.cpp`
- `clang/lib/Frontend/CompilerInvocation.cpp`, fetched at the same
  commit because the sparse checkout did not contain it
- `llvm/docs/Passes.md`
- `llvm/docs/Vectorizers.md`
- `llvm/lib/Passes/PassBuilderPipelines.cpp`
- `llvm/include/llvm/MC/MCSchedule.h`
- `llvm/lib/Target/X86/X86.td`
- `llvm/lib/Target/X86/X86SchedSkylakeClient.td`
- `llvm/lib/CodeGen/RegAllocGreedy.cpp`
- `llvm/lib/Target/X86/X86FixupLEAs.cpp`
- `llvm/lib/Target/X86/X86CmovConversion.cpp`
- `llvm/lib/Support/DivisionByConstantInfo.cpp`

### GCC

- `gcc/doc/invoke.texi`
- https://snapshots.sourceware.org/gcc/docs/latest/gcc/Optimize-Options.html
- `gcc/opts.cc`
- `gcc/config/i386/haswell.md`
- `gcc/passes.def`
- `gcc/ira.cc`
- `gcc/tree-ssa-loop-ivopts.cc`
- `gcc/expmed.cc`
- `gcc/config/i386/i386.md`
- `gcc/common/config/i386/i386-common.cc`

### FTLC, Zeus, RCC

- FTLC `readme.md`, `docs/command-line.md`, `docs/differences.md`,
  `src/driver/main.cpp`, `src/driver/facts.cpp`, `src/driver/run.cpp`,
  `src/ir/pipeline.cpp`, `src/ir/inline.cpp`,
  `src/backend/regalloc.cpp`, `src/front/parse_stmts.cpp`,
  `src/arch/x64/x64_asm.h`, `src/arch/x64/codegen.cpp`,
  `src/arch/x64/att_asm.cpp`
- https://rysana.com/ftlc
- https://lemire.me/blog/2026/12/26/a-c-compiler-that-is-40-times-faster-than-gcc/
- Zeus `README.md`, `docs/ARCHITECTURE.md`, `src/opt/opt_driver.c`,
  `src/opt/opt_vec.c`, `src/backend/regalloc.c`, `src/api/zeus.c`,
  `src/main.c`, `scripts/bench.sh`, `scripts/bench-runtime.sh`
- RCC `docs/rcc.md`, `src/main.c`, `src/cg_opt.c`, `src/codegen.c`,
  `src/ir_opt.c`, `src/ir_x86.c`

### Other compilers

- https://c9x.me/compile/
- QBE 1.3 `main.c`, `rega.c`, `spill.c`
- Kefir 0.5.2 `README.md`, `source/driver/driver.c`,
  `source/optimizer/pipeline/inline_func.c`,
  `headers/kefir/optimizer/configuration.h`,
  `headers/kefir/optimizer/pipeline.h`
- https://compcert.org/man/manual003.html
- chibicc `README.md`
- slimcc `README.md`, `main.c`
