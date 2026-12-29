# goose-goose

A compiler for Goose, written in Goose, on its way to emitting x86-64 and
AArch64 assembly directly, with each step checked in Lean.

It began as goose's own bootstrap fixture, `test/goose_in_goose` (see
NOTICE): a compiler for a subset of the language that parses, type-checks,
specializes generics and emits C for enough of Goose to compile itself. That
C backend stays as the reference the assembly backend is tested against.
Its original README, kept as docs/goose_in_goose.md, runs it through goose.git's
test suite (`test/run_tests.py`); here `make bootstrap` makes the same check.

## Building and testing

```bash
make                    # build/stage1: goose-goose built by the host goose
make bootstrap          # stages 2 and 3 from goose-goose's own C: identical C, and a self-check
make difftest           # tests/b1 and tests/bench through goose run, goose-goose's C, and its C with assembly
make goosetests         # goose's own test suite through stage 1, against tests/goosetests.baseline
make bench              # each function in assembly timed against its C version: the speed gate
make clean
```

The host compiler is `GOOSE` (default `goose` on the PATH), the C compiler
`CC` (default `cc`), and `GO` runs the tools in tests/. The assembler is
`ASM`: `nasm` (the default; `NASM` names its binary) or `goose-asm`
(`GOOSE_ASM` names its binary), with `-f elf64` on Linux and `-f macho64
--gprefix _` on macOS (`ASM_FLAGS`). The compiler itself:

```bash
build/stage1 [--tokens | --parse | --check | -o output.c [-s asmdir]] input.goose
```

With `-s asmdir` (a directory that exists), each function the x86-64
backend takes (src/lower.goose lowers it, src/optimize.goose simplifies
it, src/x86.goose selects its instructions) is written as
`asmdir/gg_function_<id>.asm`, NASM text in the form Graken's
`asm_text_nasm` reads (`section .text`, `global`, the label, the
instructions and `ret`), and the C declares it `extern` instead of defining
it. So far that is a function of up to five integer parameters that returns
an integer, and whose body is `let` and `var` bindings and a return, of
`+ - * & | ^ << >>`, unary `-` and `~`, and casts; it must also fit in the
registers the caller saves. Every instruction is of a form Doppio's
allowed-instruction list marks `allowed`, and none is spelled the way nasm
assembles as another instruction (`imul r, imm`, `mov r64, n` for
n < 2^32, `movsxd rax, eax`, `movsx eax, ax`), so that the bytes are the
program the text says.

The functions follow SysV's calling convention, the arguments in rdi,
rsi, rdx, rcx and r8 and the result in rax, with the bits of each that
this table gives:

| type | an argument | the result |
|---|---|---|
| 8- or 16-bit | extended to 32 bits as its type is, sign- or zero-; nothing is assumed above bit 31 | its low 8 or 16 bits; nothing is promised above them |
| 32-bit | its low 32 bits; nothing is assumed of the upper half | zero-extended to 64 bits |
| 64-bit | the whole register | the whole register |

The first row's arguments are the de facto rule both C compilers follow,
not the written psABI, which leaves an argument's bits above its type
undefined: callers built by clang and by GCC, on Linux and on macOS,
extend an 8- or 16-bit argument to 32 bits at every call site, and
clang's callees rely on it, as the backend does. The Lean contracts of
such functions assume it of their arguments. Callers built by clang (on
Linux and on macOS) and by GCC extend an 8- or 16-bit result themselves,
so the backend leaves it as it was computed, as both compilers do on
Linux. A
32-bit result zero-extended is the proofs' contract, and costs nothing:
writing a 32-bit register zeroes its upper half. Inside a function, a
value of fewer than 64 bits is the low bits of its register, computed in
32 bits, and its bits above are made what the value needs only where
something reads them: an 8- or 16-bit value shifted right is zero- or
sign-extended first, a value converted to a wider type is extended as the
C extends it, and a 32-bit result leaves rax zero-extended. What each
register's bits are known to be (a mask, a right shift and an extension
leave some bits known) saves an extension where they already are. No
instruction writes part of a register, but one: an 8- or 16-bit rotate,
`rol dil, cl` or `rol di, 7`, since 32 bits have no rotate of 8 or 16 and
a rotate's operand is its destination anyway (rot_u8 and rot_u16 time 5%
faster than GCC's code with it).

difftest assembles those files with `ASM` and links them, as ELF on Linux
x86-64 and as Mach-O, run under Rosetta, on macOS. It checks each file's
form, then (d) calls each function from C with random arguments as the
convention allows them, against its C version: a 32-bit argument with its
upper half random, an 8- or 16-bit one extended to 32 bits with bits 32 to
63 random. It checks the bits of rax the convention promises, no less: C
callers pass 32-bit arguments with a clean upper half too and extend what
they read, so the program run alone would not see a missing extension.

## Speed: make bench

"We can't be slower than the C version": a function may move from the C
file to assembly only if it is at least as fast as its C version. `make
bench` (tests/bench.go) times each function the backend takes in tests/b1
and tests/bench against its C version: goose-goose's C for it, renamed,
never inlined and in a file of its own, built by the same compiler with the
same flags. A loop calls each through a function pointer over random
arguments, as independent calls and as a chain through the result, and a
function's time is the median of 7 runs. Every function sits at a 64-byte
boundary and every loop at a 32-byte one, since a call takes about five
cycles and placement alone moved the same code by one. A second copy of the
C, timed the same way, measures the noise. The gate fails if a function's
assembly is slower than its C by more than 5% after a recheck. bench also
times each program built from its C alone and with the assembly; that is
reported, not gated. On Linux, `BENCH_FLAGS=-cpu N` pins the timed runs to
a CPU, and `-report-only` reports without failing (CI does that, since a
shared runner cannot hold a five-cycle call still enough to gate on).

On 2026-12-29, on an i7-8700 with the runs pinned to one CPU and nasm
2.14.02, the 257 functions of tests/b1 and tests/bench that the backend took
on 2026-12-28, with 8- and 16-bit arguments taken as extended to 32 bits
(before that, and on 2026-12-28, in parentheses):

| | clang 17.0.6 -O2 | GCC 14.1 -O2 |
|---|---|---|
| functions within 5% of their C | 256 (255, 191) | 253 (252, 200) |
| slower by more than 5% | 0 (2, 66) | 1 (3, 57) |
| faster by more than 5% | 1 (0, 0) | 3 (2, 0) |
| instructions in all, assembly against C | 915 against 930 (923, 1,501) | 915 against 984 (923, 1,501) |

Against clang none of them times slower: shrc_u16 and rot_i16 carried a
movzx or movsx of an argument that clang leaves out, and so does the
backend now. Against GCC, parens (7.4% in latency) has GCC's instructions
in another order, which the machine runs faster though neither is
shorter. Of the 621 functions of the tests added since (tests/b1's fold,
narrow, target, lea, rotate, counts, mul, logic and algebra, and
sums_live), 5 time slower against clang and 5 against GCC; none of their
code changed when the arguments did, and they are those nearest the
threshold from one run to the next. Of the 50 functions whose code the
argument convention changed, none times slower than before by more than
the noise: where two runs disagreed (types, imp_u16_i32, neg_masked),
both versions timed side by side are even. Against clang the assembly is
as long as the C in 243 of the 257, shorter in 13 and longer in 1
(wnot_mix); against GCC as long in 215, shorter in 40 and longer in 2
(lin_i8 and lin_u8, where GCC writes a lea of three parts, which the
backend avoids as slow on Intel).

How it got there: src/optimize.goose folds constants, applies identities,
numbers values, reassociates chains of + - ^ & | (terms cancel, combine
and fold), writes & | ^ ~ of one value as (x & a) ^ b, recognizes rotates,
decomposes products by constants as clang does, factors x * y + c * x, and
narrows 64-bit values read only below bit 32; src/x86.goose keeps 8- and
16-bit values in 32-bit registers, extended only where read, computes
values where they are read (the result in rax), and writes lea, rol and
ror, movzx for masks, counts kept in cl, and the first 64-bit constant
first; and it tries 36 variants of each function in dry runs (orders,
which operand takes a register, extensions once or per reader, the
constant first or not) and writes the shortest.

Whole programs, the median wall time of 7 runs each:

| program | in assembly | clang: C | C and assembly | GCC: C | C and assembly |
|---|---|---|---|---|---|
| chacha20 | 5 functions | 19.5 ms | 135.2 ms (6.9x; was 7.3x) | 22.4 ms | 157.8 ms (7.1x; was 7.3x) |
| fnv | 2 | 61.3 ms | 116.6 ms (1.9x; was 2.2x) | 61.3 ms | 121.6 ms (2.0x; was 2.0x) |
| mix | 3 | 60.7 ms | 77.7 ms (1.28x; was 1.35x) | 60.9 ms | 82.8 ms (1.36x; was 1.29x) |

mix built by GCC is the one program the round made slower, and by one
change: fmix64 and splitmix load their first constant first, which takes
them from 12% slower than GCC's code to even in the gate's timing loop,
and costs the whole program 13 ms (72.8 against 86.0 ms in one run, 68.4
to 72.4 ms in four runs without it); clang's build does not move. The
gate is the measure here, and the change stays, but the two disagree.

The argument convention left these three programs' code as it was (their
arguments are 32- and 64-bit), and their times after it are these within
noise: chacha20 7.1x and 7.4x, fnv 1.9x and 2.0x, mix 1.31x and 1.34x.
The C compiler inlines these leaves into the loops that call them, and the
assembly is a call each time: ChaCha20's block makes eight calls a quarter
round. The tests/b1 programs run in 1 to 4 ms, mostly printing, and their
differences are noise.

## goose's test suite

`make goosetests` runs goose's own test programs (goose.git's `test/`, at
`GOOSE_TESTS`, default `../goose.git/test`) through stage 1. Each program
goose-goose accepts is built through its C and run, and its output and exit
status are compared with goose's in `test/expected`; where the backend takes
some of its functions, it is built again with their `.asm` files and compared
the same way. Each of goose's rejection tests (`errors/`, `errors_tc/`) must
fail `--check`. tests/goosetests.go prints the outcomes by folder and why
programs are rejected, writes build/goosetests/results.tsv, and fails if
anything in tests/goosetests.baseline is lost; `-update` rewrites it.

At goose 55c1b442 (v2026.7-109), goose-goose accepts 54 of the 1,035
programs that run and matches goose's output on 46, four of them also with
assembly (nine functions). It accepts 98 of the 2,663 rejection tests. The
commonest reasons it rejects a program are an import of goose's standard
library (222), references (83) and variable-size arrays (77).

## Plan

1. **B1, straight-line integer functions** (done): the IR, the optimizer,
   x86-64 selection, NASM output, difftest and the gate; qr_step proved in
   goose-lean against hiss's translation of its source. A function moves to
   assembly only if it is at least as fast as its C version.
2. **B2, control flow, calls, the full ABI and memory**, in four steps,
   each with its tests, its gate and a proof pilot:
   - **B2.1 control flow:** `if`/`else`, comparisons and booleans (`&&`
     and `||` short-circuit), `while`, `loop`, `for` over integer ranges,
     `break`, `continue` and early `return`; basic blocks, liveness and a
     register allocator across them, callee-saved registers pushed and
     popped; `cmp`/`test` and `jcc`, `setcc`, `cmov`, loops rotated as
     clang lays them out. Tests: tests/b2. Gate: each function against its
     C, and a rule that keeps in C the loops the C compiler closes,
     unrolls or vectorizes. Proof pilot: a loop through X86WP's cut points.
   - **B2.2 calls:** assembly calling assembly and C (the runtime, the
     panic path), the full SysV ABI (callee-saved registers, 16-byte
     alignment, arguments past the sixth, results of more than one word as
     goose's C passes them), spills. Proof pilot: a call through its
     callee's contract.
   - **B2.3 memory:** arrays, slices as pointer and length, struct fields
     at goose's C offsets, bounds checks that reach the C backend's panic
     with its output. Proof pilot: a loop over a slice through X86WP's
     separation logic.
   - **B2.4 call trees:** goose-goose's own inlining of small assembly
     callees, so that moving a tree costs no call the C compiler would not
     make; ChaCha20's block and its quarter rounds wholly in assembly; a
     whole-program gate, C and assembly at least as fast as C alone.
3. **B3:** goose-goose compiles its own tests, then itself, through the
   assembly backend.
4. **B4:** a real register allocator and IR optimizations, and AArch64.

## License

Apache 2.0: see LICENSE and NOTICE.
