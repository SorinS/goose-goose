# From Goose to proved machine code

This document describes how a Goose program becomes a binary whose
assembly parts are proved correct. It covers how each step is checked, how
the result is debugged and profiled, how the binary is made, and how the
code gets fast. It spans six repositories; goose-goose, the compiler, is
where it starts.

Status as of 2026-12-29. Milestones are named as in goose-goose's plan (B1
to B4) and Graken's (A5).

## The picture

One Goose source goes two ways. One way says what it means; the other
makes what runs. Two checks tie them together.

```
                         ┌─ hiss ───────▶ Lean spec ──────────┐
                         │               (what it means)      │ the result it must give
  Goose source ──────────┤                                    ▼
                         │                               ┌──────────┐   theorem, re-checked by
                         │                               │  proof   │── con-leche, con-ron,
                         │                               │ (Graken) │   Doppio
                         │                               └──────────┘
                         │                                    ▲ read by asm_text_nasm
                         └─ goose-goose ─▶ NASM text ─────────┘
                              │             │
                              │             └─ goose-asm ─▶ object ─┐
                              │                    ▲                ├─ linker ─▶ binary
                              └─▶ C file ── cc ────┼─▶ object ──────┘
                                  (the rest)       │
                                       byte check: the bytes decode to the proved code
```

- **hiss** translates the Goose source to a Lean function: the
  specification. Nothing compiles that Lean code. It is the yardstick.
- **goose-goose** compiles the same source. A function its assembly backend
  can compile, and that is at least as fast as the C compilers' code for
  it, becomes a NASM file. Everything else stays in the C file, as with
  goose's own C backend.
- **The proof:** Graken reads the NASM text, and X86WP's rules step
  through it in Kraken's model of the processor. The theorem states that
  for every input, the code returns the spec's result and keeps the
  calling convention.
- **goose-asm** assembles the same NASM text into an object file. Its
  objects are byte-identical to nasm's.
- **The byte check** decodes the object's bytes back into instructions and
  compares them with the proved ones, so the assembler needn't be
  trusted.

So the assembly can come from anywhere: goose-goose today, and hand-tuned
or agent-tuned kernels later. Whoever writes it, the same proof decides
whether it is right, and the same speed gate decides whether it ships.

## The pieces

| Repository | What it is | State |
|---|---|---|
| goose (upstream) | Goose's compiler: Goose to C, `goose check`, `goose run` (in-process), `goose build` | v2026.7; `-g` debug info and `goose run -g` backtraces merged |
| goose-goose | The compiler this pipeline grows from: goose's self-hosting fixture with an x86-64 NASM backend | B1 to B2.4 done; loops stay in C; B3 next |
| hiss | Goose to Lean: the specifications | Upstream 0.7.x, with our fixes going in PR by PR |
| goose-lean (`asm/`) | The proofs of emitted functions, the statement audit, the link test | 5 functions proved |
| goose-graken | The semantics and logic: Kraken's x86-64 model; DeepMind's AArch64 model; X86WP; AsmRead; the NASM reader; the byte decoder; `bv_kernel` | x86 in use; the AArch64 model lifted and checked on an Apple M1 and on Graviton4, SVE2 included |
| goose-asm | A NASM-compatible assembler in Goose: flat binaries, ELF64, win64 and win32 COFF | 0.3.x |
| goose-debugger, goose-profiler | lldb integration with a DAP adapter written in Goose, and goose-pprof, a sampling CPU profiler | 0.6.0 |

## Step by step

### 1. Check that the source typechecks and compiles

| Check | Command | What it shows |
|---|---|---|
| goose's own checker | `goose check prog.goose` | The program is valid Goose (the reference checker) |
| goose-goose's front end | `build/stage1 --check prog.goose` | goose-goose accepts it: the subset it compiles |
| Translatable to Lean | `hiss check prog.goose` | hiss can translate it, or says what it can't (our fork's dev branch reports every declaration it leaves out; that change is on its way upstream) |
| The spec builds | `hiss lean prog.goose -o Spec.lean`, then `lake build` | The translation is well-typed Lean |
| It compiles and runs the same | `make difftest` (goose-goose) | `goose run`, goose-goose's C, and its C with assembly print the same |
| The compiler compiles itself | `make bootstrap` | Stages 2 and 3 emit identical C, and a self-check |
| goose's test suite | `make goosetests` | How many of goose's own test programs go through, and that none regresses |

`make difftest` is the main correctness net for the compiler.
- **Three builds:** every test program runs through the three builds above.
- **Random calls:** each assembly function is called 20,000 times against
  its C version, with random arguments, including random bits above
  what the calling convention defines.
- **Forms:** every emitted instruction form must be in Graken's allowed
  list, and none may be spelled in a way nasm re-encodes.
- **Panics:** a panic must produce the same message, exit status and
  output in every build.

### 2. Compile

```
build/stage1 -o out.c -s asmdir prog.goose           # C, plus one NASM file per function that moves
build/stage1 -o out.c -s asmdir --leaves prog.goose  # also those a caller in C would inline (what the gate times)
build/stage1 -o out.c -s asmdir --all prog.goose     # also the functions the eligibility rules keep in C
build/stage1 -o out.c -s asmdir --why prog.goose     # why each function stays in C, on stderr
build/stage1 -o out.c -s asmdir --lines prog.goose   # %line before the instructions of each Goose line
```

Each NASM file holds one function, in the form Graken reads: a header comment
naming the Goose function, its signature and line, then `section .text`,
`global`, the label and the instructions. The C file declares those
functions `extern` and calls them.

**What the backend compiles today:**
- straight-line integer code;
- `if`/`else`, comparisons and booleans (`cmp`, `setcc`, `cmov`);
- calls under the System V ABI, with spills to the stack;
- unsigned division inline, and signed division through the runtime;
- panics;
- memory: arrays, slices (pointer and length), struct fields at the C's
  offsets, loads and stores of every width, and bounds checks that fail
  as the C's do, in the same order;
- struct results, in `rax:rdx` or through the hidden pointer, as the
  System V ABI classifies them;
- calls with memory arguments and results, structs of both System V
  classes among them;
- goose-goose's own inlining of the callees the C compilers would inline,
  and tail calls;
- local arrays (in registers, or in the frame), global constants,
  `for x in` over slices and arrays, short loops unrolled;
- adjacent narrow loads combined, dead stores dropped.

For example, ChaCha20's quarter round over a `u32[16]` state compiles to 29
instructions, against clang's 30, and its whole block function, quarter
rounds inlined, to 180, against clang's 180 (with `--all`: it has a loop).

**The callers rule:** assembly can't be inlined into C, so a function
moves only if no caller that stays in C would inline it, and only once
its own callees are inlined or in assembly too. As shipped, none of
goose-goose's test functions moves today: each is called from `main`,
which stays in C. `--leaves` lifts this rule alone, and the speed gate
times every function that way.

**Eligibility rules** keep a function in C when measurement shows the C
compilers win:
- loops, and short loops unrolled (the C compilers close, unroll or
  vectorize them);
- calls the C would inline, recursion the C turns into a loop among them;
- inlined callees of 8- or 16-bit types;
- constant local tables (the C reads them from `.rodata`);
- global variables (no form Graken reads reaches the C's globals);
- division by a constant;
- several comparisons kept as values;
- stack slots;
- and a few more, each backed by timings in goose-goose's README.

`--all` lifts them, so difftest still checks that code.

**`--lines`** puts nasm's `%line N+0 file.goose` before each run of
instructions from Goose line N, for goose-asm's line tables. It is off by
default; without it the files are byte for byte the same. The file name is
the source path as given, so files kept elsewhere should be generated
from a relative path, or with `--line-prefix=OLD=NEW`.

**Conventions,** stated in goose-goose's README and assumed by the proofs'
contracts:
- 32-bit arguments are read only in their low halves;
- 8- and 16-bit arguments arrive extended to 32 bits, the rule clang and
  GCC callers follow;
- narrow results promise only their own bits, and 32-bit results come
  zero-extended.

### 3. Specify

`hiss lean prog.goose -o Spec.lean --namespace …` writes the Lean
translation. In goose-lean, `asm/text/regen.sh <goose-goose>[@ref] <hiss>`
regenerates each proved function's NASM file and spec from its Goose
source, pinned by SHA-256.

### 4. Prove

```lean
asm_text_nasm text from "../text/qr_step/MANIFEST" sha256 "…" allowed "../text/allowed-instructions.tsv"
theorem qr_step_meets_code {k : Nat} (hk : XInfixAt code k) :
    qrC.Meets 0 (Kraken.Labels.label! "gg_function_1")
```

**Reading the code:**
- `asm_text_nasm` reads the NASM file when the module builds, pinned by
  the MANIFEST's SHA-256.
- Graken's NASM reader gives each line's instruction, and Kraken's own
  parser must give the same term for the line's AT&T spelling. A reader
  bug can therefore only refuse a program, never change one.
- AsmRead admits only the instruction forms the allowed list marks
  `allowed`: those with Kraken semantics and an X86WP step rule.

**The contract** (`qrC` above) says:
- what the arguments are, at exactly the widths the conventions give;
- that the result in `rax` is hiss's spec;
- that the callee-saved registers and the stack are kept.

**The proof** steps through the code with X86WP's rules: `xrun` for
straight-line code, cut points for loops, contracts for calls, and
separation logic for memory.

**After the proof:**
- **The statement audit:** `asm/statements.sh --check`, run in CI, pins
  in `asm/statements.txt` what every theorem claims: its type, contract,
  code hashes and spec. It fails on any change that isn't committed
  together with the new file. It also checks the shape: one placement
  hypothesis, arguments at the conventions' widths, `res` naming hiss's
  spec, no conclusion assumed in a precondition, and a stack reservation
  below 2^32. That last check exists because X86WP's `Meets` holds for
  every contract once the reservation reaches 2^64.
- **Axioms:** every theorem must rest on Lean's three standard axioms
  (propext, Classical.choice, Quot.sound). `native_decide` and
  `bv_decide`, which trust the compiler, are not used.
- **Independent re-check:** `asm/recheck.sh` exports each theorem with
  everything it depends on, and three kernels independent of Lean's own
  check it:
  - con-leche, which has a Lean proof that it never accepts a proof of
    False;
  - con-ron, written in Rust;
  - Doppio, whose own machine code is proved.

### 5. Assemble

```
goose-asm -f elf64 --before "section .note.GNU-stack noalloc noexec nowrite progbits" -o f.o f.asm
```

- **Byte-identical:** goose-asm's output is nasm 3.02's, byte for byte,
  for every instruction form outside APX. Its listings match too.
- **Formats:** flat binaries, ELF64, win64 and win32 COFF objects.
- **In a Goose package,** a CMake part assembles the NASM files with
  goose-asm or nasm, chosen through `ASM_NASM`.
- **The stack:** `--before` puts the non-executable-stack note in front
  of the file, so the files stay exactly as the proofs read them.

### 6. Check the bytes (A5)

The byte check decodes the object's bytes, with Graken's copy of Doppio's
decoder, back into the instructions the proof is about. Today it runs on
every line of the proved files (`nasm-bytes-check.sh`), and every line
decodes.
- **The decoder:** its rows for the shift and rotate group and for
  `movsx` were cross-checked against llvm-mc and GNU objdump on 48,144
  instructions, with no disagreement.
- **Still open:**
  - calls to symbols outside the file, which are relocations, need their
    relocations applied before decoding;
  - the whole linked binary, rather than file by file;
  - 146 forms of the allowed list the decoder can't read yet, none of
    them emitted by goose-goose.

### 7. Link

The C objects, the assembly objects and goose's runtime are linked by the
system linker. That is cc with ld or gold, or lld. The link test in
goose-lean links every proved file into a Goose program and checks it
against Goose's own code on a million random inputs. It runs with clang
and GCC, under `goose build` and `goose run`, with nasm or goose-asm as
the assembler.

## Debugging

- **Goose programs:** `goose build -g` writes debug information (upstream
  since #396), and `goose run -g` prints backtraces (#459). goose-debugger
  adds lldb formatters for Goose's types, `goose-*` commands, and a DAP
  adapter written in Goose, for editors that speak the Debug Adapter
  Protocol. The goose-idea plugin for IntelliJ has a debugger branch built
  on it.
- **Assembly functions:** each NASM file's header names the Goose function
  and its line, and goose-asm's listings (`-l`, nasm's format) map every
  byte to its source line. In a debugger, an assembly function shows as its
  label (`gg_function_N`). Both are known gaps:
  - **No debug information** (DWARF line tables, CFI) is written for
    assembly functions yet. goose-goose's `--lines` writes the `%line`
    directives that goose-asm's `-g` line tables will read (Graken's reader
    takes them); unwind information is still to come.
  - **Labels** should be derived from the Goose name (`gg_<name>_<id>`),
    so that debuggers, profilers and linkers show what they are.
- **When difftest fails,** step (d) prints the function and the inputs
  that differ. `build/stage1 --all` and the per-function NASM files make
  the failing code easy to read.
- **When a proof fails,** Kraken's semantics is executable: the emitted
  code can be run inside Lean, and `xrun` shows the symbolic machine state
  after each instruction. The byte check prints each line's bytes and
  decoded instruction.
- **When a model disagrees with hardware,** the Apple silicon and
  Graviton harnesses for DeepMind's AArch64 model log every mismatch with
  its inputs.

## Profiling

- **Goose programs:** `goose-pprof record prog.goose` builds the program
  with a sampling profiler compiled in, using frame pointers, and reports
  per function (top, peek, tree). Assembly functions show under their
  labels; the naming gap above applies.
- **The speed gate:** `make bench` in goose-goose times each assembly
  function against its C version, compiled by the same C compiler and
  flags with `noinline`.
  - **How:** throughput and latency on a pinned CPU of a quiet Linux
    box. Each function and its C are timed in 8 code layouts (4 offsets
    in a cache line, each with either linked first), because placement
    alone moved identical code by 5% or more. Each side is judged by its
    best layout's median.
  - **Verdict:** fails if any function is slower than its C beyond the
    threshold. Identical code no longer changes verdict between runs.
- **Why code is slow:** the backend models the i7-8700's µop cache. More
  than 18 µops in one 32-byte window send the code to the slower legacy
  decoders, and that alone made the same instructions, placed
  differently, 10–14% slower.
  `goose-goose-uop-cache.py` checks instruction lengths and µop counts;
  valgrind/callgrind gives instruction counts where perf isn't available.
- **Machines:** an Intel i7-8700 (Coffee Lake) for the gate. EC2 boxes
  for Sapphire Rapids (AVX-512) and Graviton4 (SVE2), started only for a
  run, and an Apple M1 for macOS.
- **Whole programs:** the C-only build against the C-and-assembly build of
  real programs (chacha20, fnv, mix), gated since B2.4 to 3%. That is where
  inlining shows: with its small steps in assembly chacha20 ran about 7
  times slower, a call each time where C inlines them; the callers rule
  now keeps such leaves in C. With its block function wholly in assembly
  (`--all`), chacha20 is 1.4–3.5% slower than clang's C and 9% faster than
  GCC's, so the loop stays in C.

## Binary generation

| Target | Path today | Notes |
|---|---|---|
| Linux x86-64 | goose-goose's C + NASM, goose-asm or nasm → ELF64, linked by cc/ld/gold/lld | The tested path, with clang 17 and GCC 14.1 |
| macOS (Apple silicon) | goose-goose's C | x86-64 assembly runs only under Rosetta, for tests (nasm `-f macho64`); the AArch64 backend is later |
| Windows x64 | goose-goose's C; goose-asm writes win64 COFF, linked by lld-link | Not yet run on Windows |
| Bare metal | goose-asm `-f bin` | Builds the BareMetal kernel and the Pure64 bootloader byte-identically to nasm |
| Linux arm64 | goose-goose's C, which bootstraps there with clang and GCC | The AArch64 backend is later; DeepMind's model, checked on Graviton4, is its semantics |

The proved code is the same bytes in every build: the byte check ties the
object to the proof, and the link test runs the linked result.

## Optimization

The rule: a function moves to assembly only if it is at least as fast as
the C compilers' code for it. Otherwise it stays in C, where clang or GCC
optimize it as today, so the program can't get slower.

### What the backend does today

- **Instruction selection at clang's level:**
  - 32-bit and narrow values computed in 32-bit registers and extended
    only where read;
  - rotates as `rol`/`ror`, and `lea` for sums and small products;
  - results computed straight into `rax`, and copies coalesced;
  - constants folded, value numbering, reassociated chains, products by
    constants as clang writes them;
  - comparisons folded against constants and type limits;
  - `cmov` and `setcc` patterns.
- **Variants measured, not guessed:** dry runs compile several orders and
  shapes and keep the best. Layouts are chosen to fit the µop cache's
  windows.
- **Result:** across the 257 straight-line functions, 915 instructions
  against clang's 930 and GCC's 984.

### Suggestions, in the order I'd take them

1. **Measurement first.** The gate already resists placement (B2.3).
   Next, time it per target as well. Every other optimization is judged
   by it.
2. **Inlining and call trees (B2.4, done).** goose-goose inlines the
   callees the C would inline, and whole call trees (ChaCha20's block with
   its quarter rounds) compile together; tail calls too. The callers rule
   closed the 7× whole-program gap; what keeps the trees in C now is the
   allocator in loops (item 7).
3. **A scheduler with a machine model per target.** A list scheduler over
   the dependency graph with per-microarchitecture latencies and ports.
   uiCA-style tables are accurate on Intel up to Rocket Lake, and serve as
   a pruner, with real timing as the arbiter. This fixes the cases where
   GCC's instruction order wins with the same instructions.
4. **Loops.** Induction-variable analysis (closed forms like clang's for
   summation loops), unrolling, and vectorization to SSE/AVX2. Graken
   already has the step rules for the integer SIMD forms, so vectorized
   loops stay provable through X86WP's cut points. Today loops stay in C.
5. **Bounds-check elimination with proofs.** goose's optimizer already
   marks checks it can drop (its `bce:elide` claims). Each claim becomes a
   Lean proof obligation through hiss, and the assembly drops the check
   only with a proof.
6. **Division by constants** through multiply-high. Clang wins these
   2–4.6× today, and they stay in C.
7. **Register allocation** beyond linear scan for larger functions:
   SSA-based allocation with coalescing and rematerialization.
8. **Profile-guided choices.** goose-pprof's profiles decide which
   functions to move and tune first, and the gate decides between
   variants per function.
9. **Agent-written kernels for hot code.** For crypto (ChaCha20 AVX2,
   AES-GCM, SHA), agents propose assembly, the gate measures it, and the
   proof against hiss's spec decides correctness. The statement audit
   keeps the claims honest. This is how proved code beats the compiler
   outright.
10. **AArch64.** The same backend for Apple silicon and Linux arm64, with
    NEON and SVE2, on DeepMind's model.

## CPU instructions beyond the integer core

Goose has no intrinsics, vector types or inline assembly: it reaches a CPU
instruction the way it reaches any C function, through `extern fn`.
goose-crypto does so today, through the externs of its `cpu_detail`
namespace, implemented in `bignum/src/cpu.c`:
- AES one round at a time (`aes_enc` = `gslc_aes_enc`, `aes_enc_last`,
  `aes_dec`, `aes_dec_last`, `aes_imc`), and the carry-less multiply
  `clmul`;
- the wide multiply and carry chains of bignum (`mul_wide`, `add_carry`,
  `sub_borrow`);
- whole loops in C: the AES modes (GCM, CTR, CBC, CFB, OFB, XTS), ChaCha20,
  ChaCha20-Poly1305, and SHA-1, SHA-256 and SHA-512 blocks;
- constant-time helpers: barriers, zeroizing, stack scrubbing.

The plan keeps that interface and changes what goose-goose does with the
calls.

- **goose builds don't change:** each extern stays a call into `cpu.c`, so
  everything still builds without goose-goose.
- **goose-goose compiles the known externs to instructions.** It recognizes
  goose-crypto's C names, so the library doesn't change:
  - `aes_enc` becomes `aesenc` on x86-64 and the matching AESE/AESMC
    sequence on AArch64; likewise the other rounds, and `clmul` becomes
    `pclmulqdq` or `pmull`;
  - `mul_wide`, `add_carry` and `sub_borrow` become `mul`, `adc` and `sbb`
    (`umulh`, `adcs` and `sbcs` on AArch64);
  - there is no call, and the AES state stays in a vector register from one
    round to the next. This needs a 128-bit value in the IR and vector
    register allocation;
  - goose-crypto's runtime CPU check still chooses the path, so the
    instructions run only where the processor has them;
  - the constant-time helpers stay calls: their guarantee rests on the
    compiler not seeing inside them.
- **What it buys:** because each instruction costs a call from Goose,
  goose-crypto's fast loops are C today, outside the proofs. With the
  instructions free, they can be Goose, which hiss translates and Graken
  proves.
- **Proofs:** hiss translates an `extern fn` as an opaque declaration (a
  pending hiss change). Each instruction-backed extern then gets a meaning
  in Lean: a reference definition, such as FIPS-197's AES round, proved
  once to equal the instruction's semantics.
  - Kraken's semantics define `AESENC`, `AESENCLAST`, `PCLMULQDQ` and
    `SHA256RNDS2`, and X86WP has step rules for AES-NI, `PCLMULQDQ`, SHA-NI
    and the SSE integer forms.
  - DeepMind's AArch64 model has AES, PMULL and SHA, among the forms
    checked on the M1 and Graviton4.
- **Data-parallel code is a different matter.** ChaCha20 over several
  blocks, base64 and hex are loops, written with Goose's `simd fn` and
  `simd for`. Every version computes exactly what the scalar code does, so
  the proofs target the scalar spec, and goose-goose vectorizes them later
  (Loops, under Optimization). Until then they stay in C, where the C
  compilers vectorize them.
- **Fallback:** proved assembly kernels (agent-written kernels, under
  Optimization) behind the same externs, for code the compiler can't match
  yet. The Goose source doesn't change either way.
- **First step,** after B2.4 and once the front end reads goose-crypto:
  AES-128 encryption, ten `aes_enc` rounds, compiled to inline
  instructions, timed against goose's call per round, and proved against
  FIPS-197.

## Trust

| Part | How it's checked |
|---|---|
| Each proof | Lean's kernel, then con-leche, con-ron and Doppio independently; standard axioms only |
| What each theorem says | The statement audit, pinned in CI |
| The x86-64 model (Kraken) | Kraken's tests and fuzzing against hardware (Sapphire Rapids), and nasm's encodings |
| The AArch64 model (DeepMind) | Sail, Unicorn, LLVM and qemu (DeepMind's own tests); then 243 instruction forms on an Apple M1, and the same forms plus 462 SVE and SVE2 forms on Graviton4, millions of random cases with no difference. It decodes nine SVE2.2 forms Graviton4 lacks, so an allowed list for that processor must leave them out |
| hiss's translation | Differential tests (Lean's evaluation against `goose run`), and review. The weakest link: it is trusted to mean what the Goose source means. It translates release-build semantics by default (signed overflow wraps, as goose-goose's assembly does); `--mode debug` gives debug builds' checked signed arithmetic |
| The assembler | Not trusted once the byte check covers the whole binary |
| The byte decoder | Cross-checked against llvm-mc and GNU objdump |

**Why not a proof kernel of our own?** A kernel only checks finished
proofs; the elaborator, the tactics and the libraries are how proofs get
written, and none of them is trusted. A Goose kernel would be a fourth
checker beside three, one of them proved. It wouldn't shrink what we
trust or let us drop Lean. It's a good later project as a showcase: a
real, performance-sensitive Goose program, compiled by goose-goose and
proved through hiss.

## Roadmap

- **B2.3 (done):** a placement-robust gate; memory (arrays, slices,
  structs, bounds checks); struct results.
- **B2.4 (done):** inlining and call trees, the callers rule; calls with
  memory arguments and results; tail calls; local arrays and global
  constants; loops over memory; ChaCha20's block wholly in assembly (with
  `--all`); a gate on whole programs; `--lines`. Loops still lose to the C
  compilers and stay in C.
- **B3:** goose-goose compiles its own tests, then itself, through the
  assembly backend.
- **B4:** a real register allocator and scheduler; AArch64.
- **A5:** the byte check on whole linked binaries, with relocations.
- **Alongside:**
  - hiss coverage (every Goose file translatable);
  - proof pilots for each milestone (loops, calls, memory);
  - debug and unwind information from goose-asm.
