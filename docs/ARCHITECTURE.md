# From Goose to proved machine code

This document describes how a Goose program becomes a binary whose
assembly parts are proved correct. It covers how each step is checked, how
the result is debugged and profiled, how the binary is made, and how the
code gets fast. It spans six repositories; goose-goose, the compiler, is
where it starts.

Status as of 2026-12-30. Milestones are named as in goose-goose's plan (B1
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
- **The byte check** decodes the linked program's bytes back into
  instructions and compares them with the proved ones, so neither the
  assembler nor the linker needs to be trusted.

So the assembly can come from anywhere: goose-goose today, and hand-tuned
or agent-tuned kernels later. Whoever writes it, the same proof decides
whether it is right, and the same speed gate decides whether it ships.

## The pieces

| Repository | What it is | State |
|---|---|---|
| goose (upstream) | Goose's compiler: Goose to C, `goose check`, `goose run` (in-process), `goose build` | v2026.7; `-g` debug info and `goose run -g` backtraces merged |
| goose-goose | The compiler this pipeline grows from: goose's self-hosting fixture with an x86-64 NASM backend | B1 to B2.6 done: loops and `main` move where the gate shows them at least as fast; chacha20, fnv and mix run as fast with assembly as in C, or faster; B2.6 spills inside blocks, keeps loops' 64-bit constants in registers, unrolls short loops and schedules loop blocks; the front end (F1 to F5) reads goose-crypto, its C at the extern boundary goose's (F5) and its BigInt goose's frame object; B3: with `--all` the tests compile through the assembly backend (1,602 functions, main in all 49 programs) and so do goose-goose's own sources (3,432 functions in assembly; the seven `extern fn` with no Goose body stay in C) |
| hiss | Goose to Lean: the specifications | Upstream 0.7.x, with our fixes going in PR by PR |
| goose-lean (`asm/`) | The proofs of emitted functions, the statement audit, the link test | 5 functions proved |
| goose-graken | The semantics and logic: Kraken's x86-64 model; DeepMind's AArch64 model; X86WP; AsmRead; the NASM code reader; the byte decoder; the byte check; `bv_kernel` | x86 in use; the AArch64 model lifted and checked on an Apple M1 and on Graviton4, SVE2 included |
| goose-asm | A NASM-compatible assembler in Goose: flat binaries, ELF64, Mach-O, win64 and win32 COFF; DWARF line tables (`-g -F dwarf`) and unwind information (`--cfi`); `goose-asm-arm64` for AArch64 (ELF64 and Mach-O) | 1.0.0, goose-goose's default assembler on every platform |
| goose-debugger, goose-profiler | lldb integration with a DAP adapter written in Goose, and goose-pprof, a sampling CPU profiler | 0.6.0 |

## Step by step

### 1. Check that the source typechecks and compiles

| Check | Command | What it shows |
|---|---|---|
| goose's own checker | `goose check prog.goose` | The program is valid Goose (the reference checker) |
| goose-goose's front end | `build/stage1 --check prog.goose` | goose-goose accepts it: the subset it compiles |
| Translatable to Lean | `hiss check prog.goose` | hiss can translate it, or says what it can't (our fork's dev branch reports every declaration it leaves out; that change is on its way upstream) |
| The spec builds | `hiss lean prog.goose -o Spec.lean`, then `lake build` | The translation is well-typed Lean |
| It compiles and runs the same | `make difftest` (goose-goose) | `goose run`, goose-goose's C, and its C with assembly (on x86-64 Linux) print the same |
| The compiler compiles itself | `make bootstrap` | Stages 2 and 3 emit identical C, and a self-check |
| goose's test suite | `make goosetests` | How many of goose's own test programs go through, and that none regresses |

`make difftest` is the main correctness net for the compiler.
- **Three builds:** every test program runs through the three builds above
  (the assembly build on x86-64 Linux).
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
functions `extern` and calls them. A function's symbol, in the C and in the
assembly, is `gg_<name>_<id>`: its Goose name and its specialization
(`gg_qr_step_3`), which debuggers, profilers and linkers show.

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
- adjacent narrow loads combined, dead stores dropped;
- loops whose variables live in registers, or in a crowded loop in stack
  slots placed as clang places its spills (B2.5);
- `main`, its prints islands of C: each print a call of a C function that
  runs it on the values of the locals it reads (B2.5);
- values spilled inside a block where every register holds one read
  later, the one read furthest ahead stored and loaded back before its
  next reader, and a variable's load from its slot read as an operation's
  memory operand, as clang reads a spilled word (B2.6);
- a loop's 64-bit constants in registers across it, hoisted before it
  from the bodies of the callees it inlines too (B2.6);
- short counted loops unrolled 8 or 4 times as clang lays them out, the
  remainder's turns first, and an affine step's copies folded into one
  product and one sum (B2.6);
- a loop block's values ordered by a list scheduler, independent chains
  interleaved, where a model of the core has them done sooner (B2.6).

For example, ChaCha20's quarter round over a `u32[16]` state compiles to 29
instructions, against clang's 30, and its whole block function, quarter
rounds inlined, to 175, against clang's 180: the loop is clang's 102
instructions, its two words that do not fit the registers stored and
loaded four times a turn.

**The callers rule:** assembly can't be inlined into C, so a function
moves only if no caller that stays in C would inline it, and only once
its own callees are inlined or in assembly too. Since B2.5 `main` moves
(fnv's and mix's, whose loops call their leaves, inlined), and ChaCha20's
block (called from main, which stays in C but would not inline it), so
the three benchmark programs ship their hot code in assembly; the other
test programs' functions are called from a `main` that stays in C.
`--leaves` lifts this rule alone, and the speed gate times every function
that way.

**Eligibility rules** keep a function in C when measurement shows the C
compilers win:
- loops, but since B2.5 those counted over an integer range that carry a
  recurrence the C compilers cannot close or vectorize, touch no memory,
  call nothing, spill little, and are long (24 instructions a turn or more)
  or run many turns (2^16 constant trips or more): fnv's and mix's main,
  ChaCha20's rounds; and since B2.6 short loops goose-goose unrolls whose
  copies fold, of unknown trips and a binding of 32 or 64 bits;
- calls the C would inline, recursion the C turns into a loop among them;
- inlined callees of 8- or 16-bit types;
- constant local tables (the C reads them from `.rodata`);
- global variables (no form Graken reads reaches the C's globals);
- division by a constant;
- several comparisons kept as values;
- stack slots, and spills inside a block;
- and a few more, each backed by timings in goose-goose's README.

`--all` lifts them, so difftest still checks that code.

**`--lines`** puts nasm's `%line N+0 file.goose` before each run of
instructions from Goose line N, for goose-asm's line tables. It is off by
default in the compiler (without it the files are byte for byte the same)
and on in the Makefile's builds and tests. The file name is the source
path as given, so files kept elsewhere should be generated from a
relative path, or with `--line-prefix=OLD=NEW`.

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
- Graken's NASM code reader gives each line's instruction, and Kraken's own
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
goose-asm -f elf64 -g -F dwarf --cfi -o f.o f.asm                 # goose-goose's builds and tests on Linux (make's default ASM)
goose-asm -f macho64 --gprefix _ -g -F dwarf --cfi -o f.o f.asm   # and on an Intel Mac, linked for x86-64
goose-asm -f elf64 --before "section .note.GNU-stack noalloc noexec nowrite progbits" -o f.o f.asm
```

- **Byte-identical:** goose-asm's output is nasm 3.02's, byte for byte,
  for every instruction form outside APX. Its listings match too.
- **Debug and unwind information:** `-g -F dwarf` writes DWARF line
  tables, which follow goose-goose's `%line` lines into the Goose source;
  `--cfi` writes `.eh_frame` (and `.debug_frame` with `-g`) for functions
  of goose-goose's shape, and in a Mach-O object `__TEXT,__eh_frame`.
  goose-goose's Makefile builds goose-asm v1.0.0 and assembles with both.
- **The default everywhere:** `ASM` is goose-asm on every platform: ELF
  on Linux, and Mach-O on an Intel Mac (`-f macho64 --gprefix _`, the
  tests' `-asm macho`), which the C links for x86-64. Apple silicon runs
  no x86-64 code, so there the tests take the C path alone (`-asm none`)
  and bench has nothing to time; its native assembly comes with the
  AArch64 backend, as arm64 Mach-O from `goose-asm-arm64 -f macho`.
  Nothing needs nasm: `ASM=nasm` is an opt-in, writing the same objects
  without unwind information.
- **Formats:** flat binaries, ELF64, Mach-O (x86-64), win64 and win32
  COFF objects; and for AArch64, `goose-asm-arm64` in GNU as's syntax:
  flat images, ELF64 and Mach-O objects, which a future AArch64 backend
  can use on Apple silicon (`goose-asm-arm64 -f macho --gprefix _`).
- **In a Goose package,** a CMake part assembles the NASM files with
  goose-asm, taken from PATH, as goose-lean's link package does; `ASM_NASM`
  can name another assembler.
- **The stack:** `--before` puts the non-executable-stack note in front
  of the file, so the files stay exactly as the proofs read them.

### 6. Check the bytes (A5)

Graken's `byte_check` reads the linked program itself: the executable
`goose build` writes, a position-independent one, or the JIT library
`goose run` loads. It checks every file each MANIFEST pins, with the
MANIFEST's SHA-256 pinned as the proof's `asm_text_nasm` line pins it.
- **The symbol:** the file's first label is a global whose symbol, with
  the assembler's `--prefix`, is in `.text` exactly once.
- **The instructions:** from that address, each instruction line's bytes,
  decoded by Graken's copy of Doppio's decoder, are exactly the
  instruction the proof is about: the one Graken's NASM code reader gives
  for the line, in order, with each label where the decoding reaches it.
  That is the placement each theorem assumes (`XInfixAt code k`), shown
  in the binary.
- **The calls out:** each `extern` name is its one symbol, and every call
  or jump naming it lands exactly there. The linker's relocations are
  checked, not trusted, and the panic routine an `ends` names is its
  symbol's address.
- **The tables:** a file's `.rodata` is in the program byte for byte,
  where its first use reaches, with its alignments holding there. The
  NASM code reader lays out each file's `.rodata` on its own, as nasm
  does.
- **As the loader maps it:**
  - Bytes come through `PT_LOAD` segments that are not writable, and that
    are executable, for code.
  - A program whose dynamic section lets the loader patch read-only
    segments (`DT_TEXTREL`) is refused, as is anything else unexpected.
  - Each failure names the file's line.
- **Where it runs:**
  - goose-lean's link test runs it on all eight programs it builds: clang
    17 and GCC 14.1, `goose build` and `goose run`, nasm and goose-asm.
  - CI's link job runs it on its program.
  - Copies with one byte of a function changed, one call pointed elsewhere
    or one jump made short must each fail at their line, and do.
- **The ELF reading** is cross-checked against readelf and objdump, GNU's
  and LLVM's: every symbol, instruction and table line read alike.
- **Still open:** the 14 EVEX forms of the allowed list, which the decoder
  can't read yet and the check refuses. goose-goose emits none.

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
- **Assembly functions** carry their Goose names and their Goose lines.
  - **Labels:** a function's symbol is `gg_<name>_<id>`, its Goose name and
    its specialization, in the C and the assembly, so debuggers, profilers
    and linkers show which function it is. A frame inside a loop shows the
    local label too (`gg_chacha_block_1.L1`): nasm and goose-asm keep local
    labels as local symbols.
  - **Line tables:** goose-goose's `--lines` writes `%line N+0 file.goose`
    before each run of instructions from Goose line N (an inlined callee's
    instructions carry the callee's lines), and goose-asm's `-g -F dwarf`
    turns them into a DWARF line table. goose-goose's Makefile builds and
    tests with both, the sources named relative to the tree.
  - **Unwind information:** goose-asm's `--cfi` writes `.eh_frame` (and
    `.debug_frame`) for every function of goose-goose's shape: pushes, one
    `sub rsp`, exact epilogues, panic paths. Unwinders, debuggers and C++
    exceptions walk through the assembly as through C.
  - **Shown working** (scripts/goose-goose-backtrace-remote.sh on the
    Linux box: gdb 9.2, clang 17, goose-asm 0.4.0; both programs as
    goose-goose ships them), stopped in a C function that fnv's `main`, in
    assembly, called, and inside ChaCha20's block:

    ```
    #0  gg_write (file=<optimized out>, text=...) at fnv.c:101
    #1  gg_island_0 (a0=8189048845021169709, base=0) at fnv.c:191
    #2  0x0000555555555514 in gg_main_0.L1 () at tests/bench/fnv.goose:15
    #3  0x000055555555549f in gg_program (argc=<optimized out>, ...) at fnv.c:198
    #4  main (argc=<optimized out>, argv=...) at fnv.c:208

    #0  gg_chacha_block_1.L1 () at tests/bench/chacha20.goose:16
    #1  0x000055555555526d in gg_main_0 (base=0) at chacha20.c:357
    #2  gg_program (argv=<optimized out>, argc=<optimized out>) at chacha20.c:460
    #3  main (argc=<optimized out>, argv=<optimized out>) at chacha20.c:470
    ```

    The first walks through fnv's `main`, in assembly, at the print on line
    15 whose island called C; the second stops inside ChaCha20's rounds, a
    function of six pushes and a frame, at line 16 (qr_step, inlined), and
    gdb's `info frame` finds every saved register where the CFI says.
  - **Still open:** no DWARF subprogram entries (a debugger names a frame
    by the nearest symbol), and no variable locations; the C's frames show
    the C file's lines, not Goose's.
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
  symbols, `gg_<name>_<id>`; a profiler that unwinds by DWARF (perf's
  `--call-graph dwarf`) walks through them by goose-asm's `--cfi`, and
  attributes their samples to Goose lines by its `-g`.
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
  keeps such leaves in C. Since B2.5 the three ship their hot code in
  assembly as goose-goose writes them: chacha20 its block (as fast as
  clang's C alone, within 0.5%, and 11% faster than GCC's), fnv and mix
  their `main` (as fast as their C with both compilers, within 0.5%).

## Binary generation

| Target | Path today | Notes |
|---|---|---|
| Linux x86-64 | goose-goose's C + NASM, goose-asm → ELF64, linked by cc/ld/gold/lld | The tested path, with clang 17 and GCC 14.1; nothing needs nasm |
| macOS, Apple silicon | goose-goose's C: difftest and goosetests take the C path alone (`-asm none`), and bench has nothing to time | No x86-64 code runs there; native assembly comes with the AArch64 backend, as arm64 Mach-O from `goose-asm-arm64 -f macho --gprefix _` |
| macOS, Intel | goose-goose's C + NASM, goose-asm → Mach-O for x86-64 (`-f macho64 --gprefix _`), linked by cc/ld | goose-asm 1.0.0's objects are nasm's byte for byte, and nothing needs nasm; not yet run on an Intel Mac |
| Windows x64 | goose-goose's C; goose-asm writes win64 COFF, linked by lld-link | Not yet run on Windows |
| Bare metal | goose-asm `-f bin` | Builds the BareMetal kernel and the Pure64 bootloader byte-identically to nasm |
| Linux arm64 | goose-goose's C, which bootstraps there with clang and GCC | The AArch64 backend is later; DeepMind's model, checked on Graviton4, is its semantics |

The proved code is the same bytes in every build: the byte check ties the
linked program to the proof, and the link test runs it.

## Optimization

The rule: a function moves to assembly only if it is at least as fast as
the C compilers' code for it. Otherwise it stays in C, where clang or GCC
optimize it as today, so the program can't get slower.

The design for choosing among legal writings of a function, the rule set, and the loop that uses the CPU models as a pruner and the gate as the arbiter, is in `OPTIMIZATION.md`. The research behind the design is in `docs/OPTIMIZATION-RESEARCH.md`.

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
  shapes and keep the best, the source's order among them in a loop's
  blocks (B2.5: in a loop of chains it computes each kept value in its
  variable's register).
  Layouts are chosen to fit the µop cache's windows.
- **Registers for loops (B2.5):** a variable avoids a register that a
  block still reads after computing the value the variable keeps, so loads
  and copies land where they go (roomy's 13 moves before its loop are
  gone); only variables live across a division are kept out of rax and
  rdx; a slot argument is read from its register at the entry; a nearby
  64-bit constant is `lea` of one a register holds; and in a crowded loop
  each block may hold a variable elsewhere than its own register or slot
  (flow_residency): a free register goes to the slot variable the loop
  reads most, another slot variable borrows, over the run of blocks that
  reads it, the register of a variable none of them reads, and the loop's
  exit frees a register by storing one. ChaCha20's rounds store and load
  four times a turn, as clang's do, where they did eight.
- **Spills inside a block (B2.6):** where every register holds a value
  read later, the register whose values are read furthest ahead is stored
  to a spill slot and loaded back before its next reader (Belady's rule);
  a block's result still in a slot moves from it at the block's end, and a
  cycle of moves with no free register goes through one. A function whose
  block did not fit is lowered with 14, 13 and 12 registers for its
  variables and these spills, and the cheapest of those (instructions
  weighted by their loops' depth) is kept where it costs less than the old
  ways (blocks split, fewer registers). A variable's load from its slot is
  an operation's memory operand, as clang reads a spilled word, and a
  count the optimizer folds keeps cl for nothing: tests/b5/crowded's crowd
  loops in 54 instructions, 11 of them touching slots, where it took 65
  and 21 (clang 52 and 8).
- **Loops' 64-bit constants (B2.6):** the constants an outermost loop's
  optimized blocks load each turn (an imul's factor), from the bodies of
  the callees it inlines too, are hoisted before it into variables that
  take registers after every other variable, or none.
- **Short loops (B2.6):** a counted loop of a short straight body is
  unrolled 8 or 4 times as clang lays it out (the remainder's turns one at
  a time first, then the unrolled turns), unless its trips are known to be
  at most the factor; the optimizer folds products of products by
  constants and gathers a product of an affine sum into its terms, so an
  affine step's copies become one product and one sum (countdown's
  range_u32, h * K + 1 eight times, one imul and one add, as clang's).
- **A list scheduler (B2.6):** order 6 places a loop block's values cycle
  by cycle, four a cycle, the one on the longest path of latencies first,
  so that independent chains interleave; it wins a tie with the other
  orders where a model of the i7-8700's core (four µops allocated a cycle,
  each to its least loaded port as uiCA models Skylake, uiCA's latencies)
  has it done sooner. tests/b5/crowded's roomy now interleaves its three
  chains as GCC does.
- **Result:** across the 257 straight-line functions, 915 instructions
  against clang's 930 and GCC's 984; ChaCha20's block 175 against clang's
  180 and GCC's 189.

### Suggestions, in the order I'd take them

1. **Measurement first.** The gate already resists placement (B2.3).
   Next, time it per target as well. Every other optimization is judged
   by it.
2. **Inlining and call trees (B2.4, done).** goose-goose inlines the
   callees the C would inline, and whole call trees (ChaCha20's block with
   its quarter rounds) compile together; tail calls too. The callers rule
   closed the 7× whole-program gap; B2.5's allocator (item 7) let the
   trees' loops move.
3. **A scheduler with a machine model per target (B2.6, started).** A
   list scheduler over the dependency graph with per-microarchitecture
   latencies and ports. uiCA-style tables are accurate on Intel up to
   Rocket Lake, and serve as a pruner, with real timing as the arbiter.
   B2.6's list scheduler and Skylake model order loop blocks of no memory
   operation: roomy's loop, clang's 30 instructions in the source's order,
   timed even with clang's code and 2% to 4% slower than GCC's, which
   interleaves its three chains; interleaved, it is as fast as GCC's code
   and faster than clang's. Next: blocks with memory, straight-line code,
   a model per target, and tables in place of the simplified model.
4. **Loops.** Induction-variable analysis (closed forms like clang's for
   summation loops, strength reduction: clang turns fnv's `i * K` into an
   addition and unrolls the loop by four), unrolling, and vectorization to
   SSE/AVX2. Graken already has the step rules for the integer SIMD forms,
   so vectorized loops stay provable through X86WP's cut points. B2.6
   unrolls short counted loops and folds affine steps; what clang still
   does better there: closed forms of known trips (countdown's big_const),
   loops of few known trips unrolled whole with exits (loops' for_i32), and
   strength reduction. Since B2.5
   loops of recurrences move; sums, reductions and loops over memory stay
   in C.
5. **Bounds-check elimination with proofs.** goose's optimizer already
   marks checks it can drop (its `bce:elide` claims). Each claim becomes a
   Lean proof obligation through hiss, and the assembly drops the check
   only with a proof.
6. **Division by constants** through multiply-high. Clang wins these
   2–4.6× today, and they stay in C.
7. **Register allocation** beyond B2.6's: per-block places for every
   function (B2.5 gives them to crowded loops), SSA-based allocation with
   coalescing and rematerialization, and the choice of the variables in
   slots by how often a loop's block reads them, as clang chooses its
   spills. B2.6 spills inside a block instead of failing, and reads a
   slot as an operation's memory operand (tests/b5/crowded's crowd: 1.06
   of clang's time, where it was 1.15; clang keeps three words in slots,
   crowd five, so the loop rule still keeps it in C).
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
namespace, implemented in `bignum/src/cpu.h`, a header of static functions
its sidecar puts in every program's C (and `bignum/src/cpu.c`, the same
compiled apart for `goose run`'s library). Since F5 goose-goose's C meets
it as goose's does: goose's names of the types the externs reach (`gs_u64`,
`sl_u8`, `r_u64`, ...), the header included where goose includes it, the
prototypes and arguments as goose writes them, and the sidecar's
`c_sources` and libraries linked (`--native`):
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

- **goose builds don't change:** each extern stays a call of `cpu.h`'s
  static function, inlined by the C compiler, in goose's C and in
  goose-goose's alike, so everything still builds without goose-goose.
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
- **First step,** after B2.4 and now that the front end reads
  goose-crypto's bignum (F5: its BigInt, a struct with a resizable tail,
  compiles as goose's frame object, and its cpu.h is included as goose
  includes it):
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
| The assembler | Not trusted: the byte check reads the linked program |
| The linker | Not trusted: the byte check reads the linked program and checks the relocations it applied |
| The byte check | Trusted: Graken's `Graken/ByteCheck/`, under 700 lines of Lean, compiled; its ELF reading cross-checked against GNU and LLVM readelf and objdump |
| The byte decoder | Cross-checked against llvm-mc and GNU objdump |
| The loader | Trusted to map the file's segments as they say; a program with `DT_TEXTREL` is refused |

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
- **B2.5 (done):** registers that win loops (loads and copies into their
  variables' registers, the source's order, per-block places in crowded
  loops as clang spills); the loop rule per function; `main` in assembly
  with its prints islands of C; symbols from Goose names; goose-asm 0.4.0
  with line tables and unwind information. chacha20, fnv and mix ship
  their hot code in assembly and run as fast as their C or faster, with
  clang and with GCC.
- **B2.6 (done):** spills inside a block and a slot read as a memory
  operand; loops' 64-bit constants in registers; short counted loops
  unrolled and affine steps folded, those whose copies fold moving; a
  list scheduler with a model of the core for loop blocks (roomy as fast
  as GCC's code).
- **B3:** goose-goose compiles its own tests, then itself, through the
  assembly backend. With `--all` the 49 test programs write 1,602
  assembly files, main in every one. goose-goose's sources compile with
  `-s --all` (3,432 functions in assembly; 174 specializations of the
  seven `extern fn` with no Goose body stay in C). Without `--all`
  globals stay in C.
- **B4:** a real register allocator and scheduler; AArch64.
- **A5 (done):** the byte check on whole linked binaries, with relocations.
- **Alongside:**
  - hiss coverage (every Goose file translatable);
  - proof pilots for each milestone (loops, calls, memory);
  - goose-lean's proved files regenerated with B2.5's symbols
    (`gg_<name>_<id>`).
