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
make difftest           # tests/b1, tests/bench, tests/b2 and tests/b3 through goose run, goose-goose's C, and its C with assembly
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
build/stage1 [--tokens | --parse | --check | -o output.c [-s asmdir [--all]]] input.goose
```

With `-s asmdir` (a directory that exists), each function the x86-64
backend takes (src/lower.goose lowers it, src/optimize.goose simplifies
it, src/x86.goose selects its instructions) is written as
`asmdir/gg_function_<id>.asm`, NASM text in the form Graken's
`asm_text_nasm` reads (`section .text`, `global`, the label, the
instructions and `ret`), and the C declares it `extern` instead of defining
it. In B1 that was a function of up to five integer parameters that
returns an integer, and whose body is `let` and `var` bindings and a
return, of `+ - * & | ^ << >>`, unary `-` and `~`, and casts, fitting in the
registers the caller saves; B2.1 and B2.2 add what the next paragraphs
say. Every instruction is of a form Doppio's
allowed-instruction list marks `allowed`, and none is spelled the way nasm
assembles as another instruction (`imul r, imm`, `mov r64, n` for
n < 2^32, `movsxd rax, eax`, `movsx eax, ax`), so that the bytes are the
program the text says.

Since B2.1 the backend also takes functions with control flow
(src/flow.goose): `if` and `else` as statements and values, `== != < <= >
>=` at every width and signedness, booleans (parameters, results and
locals, `!`, short-circuit `&&` and `||`), `while`, `loop`, `for` over an
integer range and `for i in n`, `block`, `break`, `continue`, early
`return`, and the assignments (`/=` and `%=` since B2.2). The eligibility rule keeps in C what the C
compilers write faster (see the speed section): a function with a loop, one
that keeps two or more comparisons as values, one whose code still has a
conditional branch after the ifs that become selects, and one with three or
more cmov; since B2.2 also one that calls a goose function that cannot
call it back (which its C would inline) or the runtime (a signed `/` or
`%`), one that divides by a constant or in 8 or 16 bits, one some of whose
variables live in stack slots, and one that reads an argument from the
stack; `--all` after `-s asmdir` takes them too. Such a function is
lowered to basic blocks of the same IR, in which every local is a variable
with one register for the whole function: a parameter in its argument's
register where it can be, a returned one in rax, then the registers the
caller saves, then rbx and r12 to r15, which the function pushes on entry
and pops in the one epilogue every return reaches (rbp stays the frame
pointer). Each block goes through the optimizer and the selector as a
straight-line function with several results, the values its variables leave
with, which move into their registers at its end. A comparison is `cmp` or
`test` and a `jcc`; one kept as a value is `setcc` after its register is
zeroed before the comparison (`xor eax, eax; cmp edi, esi; setb al`), the
one write of part of a register besides the narrow rotate; a small `if` (an
`if` value of cheap arms, a chain of returns of cheap values, arms of a few
cheap assignments) is a select, `cmov`; loops are rotated as clang lays
them out, the test at the bottom and a copy of it before the loop; labels
are NASM local labels, `.L3`, which Graken's reader scopes as
`gg_function_<id>.L3`.

Since B2.2 the backend also takes calls, any number of parameters, more
variables than registers, and `/` and `%`. A call of a goose function
(not a builtin, a foreign or a nested one) ends its block: its arguments
are evaluated in order and converted to their parameters' types as the C
does, each kept across the calls of the arguments after it (and the left
operand of an operator across the calls of its right one), then moved
into rdi, rsi, rdx, rcx, r8 and r9 or stored to the stack as one parallel
move with the variables live across the call, and the call is `call
gg_function_<id>`, declared with an `extern` line, the result in rax at
the next block's start. Every call passes on the stack base, the argument
goose-goose's C gives every function after its own: an assembly function
uses none of the runtime's stack slots, so its callees' base is its own.
A variable live across a call takes rbx or r12 to r15; one that finds no
register lives in an 8-byte stack slot of its own, loaded just before each
reader and stored as soon as its value is computed (a register argument
there is stored on entry); an argument past the sixth stays in its slot of
the caller's frame, loaded in each block that reads it; a block that does
not fit beside the variables' registers is assembled again with fewer of
them for variables. The frame is the pushes of the callee-saved registers the code
uses, then `sub rsp, F` for the slots and the outgoing stack arguments,
with F such that rsp is a multiple of 16 at every call, undone by the one
epilogue. A function the assembly calls that stays in C is defined with
external linkage in the C, which the assembly's call reaches.

Unsigned `/` and `%` are computed in the function, as gg_udiv and gg_umod
compute them: the divisor tested (unless it is a constant or a value `|`
an odd constant, which is never 0) with a jump to the panic path, then
`div` of 32 bits for an 8-, 16- or 32-bit type and of 64 for a 64-bit one,
the dividend in rax and 0 in rdx; by a power of two the optimizer writes a
shift or a mask. A division whose value nothing reads is still computed
(it panics on 0, as the C's call of gg_udiv does). Signed ones call the
runtime's own gg_div and gg_mod (through gg_asm_div and gg_asm_mod,
wrappers with external linkage beside the runtime), so their semantics
are the C's exactly: quotients truncated, remainders never negative, the
most negative 8-, 16- or 32-bit value divided by -1 wrapping and the
64-bit one panicking with "division overflow"; idiv has no step rule in
X86WP yet, nor cdq and cqo any semantics in Kraken. The panic path is a
call of gg_asm_division_by_zero, from a 16-byte aligned stack: gg_fail
with the C's message, "goose runtime error: division by zero" on stderr
and exit status 1. `&&` and `||` whose right side may call or divide
branch over it, as the C's `if` does.

The functions follow SysV's calling convention, the arguments in rdi,
rsi, rdx, rcx and r8 and the result in rax, with the bits of each that
this table gives:

| type | an argument | the result |
|---|---|---|
| 8- or 16-bit | extended to 32 bits as its type is, sign- or zero-; nothing is assumed above bit 31 | its low 8 or 16 bits; nothing is promised above them |
| 32-bit | its low 32 bits; nothing is assumed of the upper half | zero-extended to 64 bits |
| 64-bit | the whole register | the whole register |
| boolean | 0 or 1, extended to 32 bits, as C passes a `uint8_t` | 0 or 1 in its low 8 bits |
| past the sixth (the stack base counted) | its 8-byte stack slot, of which only its type's bytes are read (movzx or movsx of a byte or a word; a signed one sign-extended to 64 bits) | |

The assembly calls other functions by the same table: an 8- or 16-bit
argument or a boolean extended to 32 bits as its type is (the register's
upper half, or the slot's, whatever it is), and of a callee's result
nothing is taken above its bits (a C callee need not extend a 32-bit
result). Clang's and GCC's callees read a stack argument's bytes alone,
and their callers store it extended to 32 bits, as the backend does.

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
form (local labels and jumps to them, `extern` lines naming the goose
functions and runtime helpers it calls, the callee-saved registers only
where the function pushes them and pops them before each ret, stack slots
only as `[rsp+n]` of mov, the frame by `sub` and `add` of rsp), then (d)
calls each function from C with random arguments as the convention allows
them, against its C version: a 32-bit argument with its upper half random,
an 8- or 16-bit one extended to 32 bits with bits 32 to 63 random, a
boolean 0 or 1, an argument on the stack with its bits above its type
random. The C version is a copy of the function whose callees are the
file's own, inlined as the C compiler inlines them, and the assembly's
callees in C come from the program's own C. A panic returns to the check
(gg_fail's exit is renamed so in both C files): the assembly and its C
must both panic or both give the same bits. make difftest builds with
`--all`, so that the code the eligibility rules keep in C is checked too.
It checks the bits of rax the convention promises, no less: C callers pass
32-bit arguments with a clean upper half too and extend what they read, so
the program run alone would not see a missing extension. A program that
ends in a panic says so (`// exit: 1`); goose-goose's C and its C with
assembly must then print the same error on stderr (goose's own message
names the file and line, so goose run is compared on stdout and the exit
status alone). tests/b3's calls checks the stack's alignment at calls: a
callee in C formats a float, and glibc's vararg snprintf saves xmm
registers with movaps, which faults on a misaligned stack (one push more
in one of its callers made the program die with SIGSEGV on the i7-8700).

## Speed: make bench

"We can't be slower than the C version": a function may move from the C
file to assembly only if it is at least as fast as its C version. `make
bench` (tests/bench.go) times each function the backend takes in tests/b1,
tests/bench, tests/b2 and tests/b3 against its C version: a copy of
goose-goose's C for it, never inlined and in a file of its own, whose
callees are the file's own, which the C compiler inlines into it where it
would into the function, built by the same compiler with the same flags;
the assembly's callees that stay in C come from the program's own C,
linked after the timed code. A
loop calls each through a function pointer over
random arguments, as independent calls and as a chain through the result,
and a function's time is the median of 7 runs. Every function sits at a
64-byte boundary and every loop at a 32-byte one, since a call takes about
five cycles and placement alone moved the same code by one. A second copy
of the C, timed the same way, measures the noise. The gate fails if a
function's assembly is slower than its C by more than 5% after a recheck.
bench also times each program built from its C alone and with the assembly;
that is reported, not gated. On Linux, `BENCH_FLAGS=-cpu N` pins the timed
runs to a CPU, and `-report-only` reports without failing (CI does that,
since a shared runner cannot hold a five-cycle call still enough to gate
on).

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
constant first or not) and writes the shortest (since B2.2, 144 variants,
and code that fits the µop cache before shorter code that does not: see
B2.2).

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

### B2.1: control flow

On 2026-12-29, on the same machine and in one run, the 230 functions of
tests/b2 and of tests/b1/shapes.goose that B2.1 moves to assembly, as the
backend ships them (what the eligibility rule keeps in C is not timed):

| | clang 17.0.6 -O2 | GCC 14.1 -O2 |
|---|---|---|
| functions within 5% of their C | 225 | 206 |
| slower by more than 5% | 0 | 0 |
| faster by more than 5% | 5 | 24 |
| instructions in all, assembly against C | 1,126 against 1,067 | 1,126 against 1,065 |

The same run times B1's functions as before: of the 257, none slower
against clang, and against GCC parens, as before, and count4_u64 (6.6% in
throughput; the same code was within 5% in the two runs before).

The eligibility rule keeps in C what the C compilers write faster, in four
parts, each read off the gate; with `--all` the backend takes 301
functions of these programs, and the rule keeps 71 in C:

- **A loop** (53). Timed with `--all`, 40 are slower than clang's C and 29
  than GCC's. clang leaves no loop, or one with products of the trip count
  beside it, where a sum has a closed form or the trips are constant
  (sum_range is 107 times faster than the backend's loop; sum_squares,
  count_down, while_sum, const_trip, for_neg), vectorizes ten (count_mult,
  skip_odd, crc_bits, ...) and unrolls others (triangle is 74
  instructions); loops whose exit depends on the data are slower too
  (loop_break 16% and 31% in latency against clang's and GCC's code,
  early_return 92% and 106%). Nine come out even or faster against both,
  but which nine changes from one run to the next.
- **Two or more comparisons kept as values** (7). The C compilers combine
  such booleans in byte registers (`setl cl; setl al; and al, cl`),
  writing part of a register, which the backend does only after zeroing
  it: in_range and val_and timed 16% and 17% slower than clang's code.
- **A conditional branch left after the ifs that become selects** (5).
  The C compilers' layout and their choice of branch or cmov win:
  block_break 20% and 38% slower than clang's and GCC's code, early_nested
  up to 31% and 19%, nested up to 7%.
- **Three or more cmov** (6). A chain of selects runs every arm and every
  cmov, where the C compilers keep a test as a branch, which the gate's
  random inputs let the processor predict (a 32-bit value is almost never
  under 1,000,000): steps 49% slower than GCC's code, else_if 10%, both_or
  9%, cond_mixed 6% than clang's. None of the 202 functions with one cmov
  or none timed slower.

Three of the optimizer's rules came from the gate too. `c ? y op k : y`
is `y op (c ? k : 0)` where that is a value already (`if f { n += 1; }` is
`n + f`), and `c ? ~y : y` for a test of one bit is `y ^` the bit spread
by `shl` and `sar`, as clang and GCC write them: bump_u16 went from 28%
slower than GCC's code in latency to 14% faster. `p == q ? k : e` is `e`
where `e` is `k` wherever `p == q`, which neither C compiler sees:
chain_mixed, 16% slower than GCC's code with two cmov, is even with it
with one, and 41% faster than clang's two branches.

Against clang the assembly is longer than the C in 94 of the 230 and
shorter in 19. In 61 the one instruction more is the `xor` that zeroes a
setcc's register, which clang leaves out where only the low byte is the
result, and 18 more have it among their differences; the others mostly
have a `test` or `cmp` where clang reads the flags an arithmetic
instruction left, or a `mov` more.

### B2.2: calls, spills, / and %

Step 0 of B2.2 set out to make the whole bench pass first, and it did
not: in the final gate below, one function times slower than clang's
code in each run (shapes' live8) and three slower than GCC's (shapes'
parens and sums_live in both runs, counts' rcx_masked and fold's mulp_u16
in one each). Of the functions B2.1's runs left slower than their C (all
with code unchanged since `parity`), these changed and now time even or
faster against both compilers: conv_two (a u16 argument widened by `mov eax,
edi`, which the renamer eliminates, not `movzx eax, di`), mul's sum_i16
(7x beside a deeper term computed apart, and 17x as two leas),
rcx_negated (shifts by one count combined across `^ & |`: `(a ^ c) >>
n`), arrives (the fourth argument kept in rcx until cl changes, not copied
dead), fac_minus (`(a * y) * y` as `a * (y * y)`, the leaf multiplied
last), rcx_value (a leaf combined first with a term that does not read
it, where shorter) and once_u8 (an extension the renamer eliminates
written into another register).

Intel's cores from Sandy Bridge to Coffee Lake keep decoded instructions
in a µop cache of ways of 6 µops, each way holding instructions that
start in one 32-byte window of code; a window takes at most three ways,
and code that needs more is decoded by the legacy decoders on every pass.
rcx_masked's code needed four ways in its first window (three shifts by
cl, of 3 µops each, among nine instructions), and so did types' once the
fourth argument stayed in rcx: on b2-control types timed 13% faster than
clang's code, and with that change, two instructions shorter, 1% slower
than clang's and 10% to 14% slower than GCC's. The same instructions with
one `and` encoded 3 bytes longer, or placed 16 bytes further on, time
faster than both compilers' code (bench's `-override`, one run):

| counts, time against the C's (throughput, latency) | clang | GCC |
|---|---|---|
| types as it was | 1.04, 0.99 | 1.11, 1.09 |
| the same instructions, one `and` 3 bytes longer | 0.83, 0.82 | 0.89, 0.88 |
| the same instructions, 16 bytes further on | 0.83, 0.83 | 0.89, 0.88 |
| rcx_masked as it was | 0.89, 0.88 | 1.08, 1.15 |
| the same instructions, 16 bytes further on | 0.78, 0.78 | 0.95, 1.01 |

So src/x86.goose now measures each instruction as nasm assembles it (the
model matches nasm's listing on every instruction of the 30 test programs
with `--all`), counts its µops as Skylake's (3 for a shift by cl, 2 for a
rotate by cl or 1, for cmova and cmovbe, seta and setbe, mul, call and a
64-bit immediate, 4 for div, 1 for the others, none for a jcc fused with
its cmp or test), and in the dry runs of a straight-line function prefers
code that fits three ways in every window, from a start at offset 0 and
at 16 of a window (an object's .text is 16-byte aligned), to shorter code
that does not. That changed types (to b2-control's registers, less the
dead copy), rcx_masked and mask_up; turns has no variant that fits, and
times even with clang's code, which does not fit either. In the final
gate types times 0.83 and 0.84 of clang's time and 0.90 and 0.93 of
GCC's, mask_up 0.76 to 0.95 of both; rcx_masked 0.80 to 0.85 of clang's,
and against GCC's 1.01 and 1.03 in throughput but 1.05 and 1.08 in
latency. That is an order again: rcx_masked with both shifts by cl first,
before cl changes, fits too and timed 0.97 and 1.00 of GCC's time, but
the dry runs do not try that order.

Two remain slower than GCC's code (not clang's) in every run: shapes'
parens (5% and 7% in latency) and sums_live (8%). Their instructions are
as few as GCC's or fewer, and fit the cache; GCC's own
instructions, in GCC's order, timed in place of the backend's, are even
with GCC's C, and a generic reordering that evened parens (each register
copy first) made three others slower, so it was reverted. Their order,
not their instructions, is what the machine rewards here. No rule yet
tells which order wins, and a rule that kept these two in C would only
name them, so none was added.

The others over the line, in the final gate or in the two before it,
are placement and noise. Their code, the assembly and the C, is byte for
byte what it was on b2-control, where each timed within 5%; between the
columns only other functions' code changed, which moves where each one
lands:

| two runs each, time against the C's | b2-control | `9dda5d1` | `22feac1` | final (`7ecd6f1`) |
|---|---|---|---|---|
| shapes live8, clang, throughput | 1.01, 1.04 | 0.98, 0.98 | 1.07, 1.06 | 1.07, 1.06 |
| target live_chain, clang, throughput | 1.00, 1.00 | 1.05, 1.04 | 1.06, 1.06 | 1.03, 1.01 |
| compare bk2_u64, clang, throughput | 1.04, 1.05 | 1.04, 1.03 | 1.05, 1.06 | 1.04, 1.03 |
| logic two_i32, clang, latency | 0.96, 0.99 | 1.03, 1.01 | 1.08, 0.97 | 1.03, 0.99 |
| shapes sums_live, clang, throughput | 0.97, 0.96 | 1.08, 1.07 | 0.96, 0.95 | 0.95, 0.95 |
| branch flip_u64, clang, throughput | 0.98, 1.02 | 1.00, 1.10 | 1.04, 1.02 | 0.97, 1.03 |
| fold mulp_u16, GCC, throughput | 0.91, 0.97 | 1.00, 1.00 | 0.99, 0.95 | 1.07, 0.95 |

The 64-byte alignment does not hold placement still on this machine. The
bench's second copy of the C, the same bytes at another address, timed
more than 5% slower than the first in 3 to 11 functions a run (17% to 99%
at most); in `22feac1`'s runs live_chain's assembly tied with that second
copy (1.02 and 1.00) while the first ran 4% to 6% faster; and mulp_u16
flipped between two runs of one build. bk2_u64 also has a small real
gap, 3% to 6% in all eight runs (11 instructions against clang's 9: two
64-bit constants where clang loads one and compares with `<=`, and a last
`mov`), at the threshold since B2.1. The bench now links the program's
own C, which nothing times, after the timed code (`22feac1`), so that its
size, which changes with every program, does not move the timed code;
that evened sums_live and flip_u64 and moved live8, live_chain and
two_i32 over the line instead. Either order has the problem; a gate that
times each function in two layouts would settle it.

On 2026-12-29, on the same machine, pinned as before, two runs of the
gate on the final code over the 1,139 functions the backend takes in
tests/b1, tests/bench, tests/b2 and tests/b3 as it ships them:

| | clang 17.0.6 -O2, run 1 | run 2 | GCC 14.1 -O2, run 1 | run 2 |
|---|---|---|---|---|
| functions within 5% of their C | 1,117 | 1,119 | 1,075 | 1,076 |
| slower by more than 5% (after a recheck) | 1: live8 | 1: live8 | 3: sums_live, mulp_u16, parens | 3: rcx_masked, sums_live, parens |
| faster by more than 5% | 21 | 19 | 61 | 60 |
| instructions in all, assembly against C | 4,508 against 4,761 | the same | 4,508 against 4,932 | the same |

`make bench` therefore exits 1 on this machine with either compiler (CI
runs it with `-report-only`). B2.2 changes none of the whole programs'
code, and they time as on b2-control, within noise: chacha20 7.0x and
7.0x the C's time with clang, 7.1x and 7.2x with GCC; fnv 1.9x and 1.9x,
2.0x and 2.0x; mix 1.29x and 1.28x, 1.36x and 1.36x.

What B2.2 ships beyond B2.1 is unsigned division and leaves of up to six
parameters: shapes' divides and six_params; in tests/b3, calls' one to
six, small, smaller, flag and pick_flag, divide's udiv32, umod32, udiv64,
umod64, both, unused, assign_div, odd_div, nonzero and helper, div_zero's
quotient and remainder, spills' leaf, and each program's mix. None is
slower than its C in any run. The 32-bit divisions are clang's code and
63% to 64% faster in throughput than GCC's, which divides a 32-bit pair
with div of 64 bits; the 64-bit ones are GCC's code and 5% to 10% faster
than clang's, which tests whether both operands fit 32 bits first.

The eligibility rule grows by five parts, each read off the gate and
lifted by `--all` (the numbers below are tests/b3 with `--all`, one run
with each compiler):

- **A call of a goose function that cannot call this one back, or of the
  runtime.** The C compilers inline a static callee that is small or
  called once; assembly's call cannot be. calls' call_one, chain,
  nested_args and keeps_across time 1.8 to 4.4 times clang's code and 2.0
  to 3.6 times GCC's. The test is coarser than "would inline" (a big
  callee called from several places is a call in the C too: aligned_args,
  aligned_even and aligned_odd time even), and safe. Recursive functions
  are not kept in C by it, but each has a base case, a branch, which
  B2.1's third part keeps in C: no recursion ships yet (recurse's fib,
  ack, digits and is_even time 1.7 to 6.2 times clang's code). A signed
  `/` or `%` calls gg_div or gg_mod, which the C inlines: 7% to 19%
  slower at 32 and 64 bits with either compiler, 2.2 to 3.3 times clang's
  code at 8 and 16 bits.
- **A division by a constant** (not a power of two, which the optimizer
  makes a shift or a mask): the C compilers multiply by its reciprocal, a
  few cycles, where div takes some 26 (by_const: 2.0 and 4.6 times clang's
  code in throughput and latency, 1.7 and 3.9 times GCC's).
- **A division of 8 or 16 bits**: clang divides those with div of 8 or 16
  bits, some 3 cycles sooner than div of 32 (udiv8, umod8, udiv16 and
  umod16 timed 7% to 16% slower in latency than clang's code, and 2.4 to
  2.5 times as fast as GCC's, which divides them with div of 64 bits), and
  no X86WP rule steps div of 8 or 16 bits.
- **Variables in stack slots**: spills' twelve times 3.3 times its C,
  and shapes' too_many_live timed as much in an earlier run, where the C
  folds it to 0 (its two chains of twelve terms cancel); the backend's
  optimizer does not see through values read twice, and spills what it
  cannot fold. sixteen, across_call, keep_params and stack_params time
  1.1 to 2.4 times their C.
- **An argument read from the stack** (a seventh declared parameter or
  later): clang and GCC read it within the instruction that uses it (an
  add, a cmp of memory), which the backend's forms do not. With their
  loads made one instruction each and left in the caller's slot, calls'
  seven times 6% slower in throughput than clang's code and nine 4%
  (eight and ten even; against GCC's code all four are even or faster).

Two changes of B2.2's own came from the gate: a division nothing reads is
its test alone (unused timed 67% slower with the div), and a quotient and
a remainder of the same operands share one div (both, 74% slower with
two).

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
programs that run and matches goose's output on 46, six of them also with
assembly (15 functions; four and nine before B2.1, which adds
codegen/narrow_shift_sign and optimizer/reassoc_discarded_value; B2.2
adds none, with `-ggflags --all` or without). It accepts 98 of the 2,663
rejection tests. The commonest reasons it rejects a
program are an import of goose's standard library (222), references (83)
and variable-size arrays (77).

## Plan

1. **B1, straight-line integer functions** (done): the IR, the optimizer,
   x86-64 selection, NASM output, difftest and the gate; qr_step proved in
   goose-lean against hiss's translation of its source. A function moves to
   assembly only if it is at least as fast as its C version.
2. **B2, control flow, calls, the full ABI and memory**, in four steps,
   each with its tests, its gate and a proof pilot:
   - **B2.1 control flow** (done): `if`/`else`, comparisons and booleans
     (`&&` and `||` short-circuit), `while`, `loop`, `for` over integer
     ranges, `break`, `continue` and early `return`; basic blocks,
     liveness and a register allocator across them, callee-saved registers
     pushed and popped; `cmp`/`test` and `jcc`, `setcc`, `cmov`, loops
     rotated as clang lays them out. Tests: tests/b2. Gate: each function
     against its C, and the eligibility rule, which keeps in C every loop
     (the C compilers close, unroll or vectorize most) and three shapes of
     loop-free code they write faster. Its proof pilot, a loop through
     X86WP's cut points, moves to B2.2 with the first loops in assembly.
   - **B2.2 calls** (done, but results of more than one word): assembly
     calling assembly and C (callees that stay in C, the runtime's helpers,
     the panic path), recursion and mutual recursion, the SysV frame
     (callee-saved registers for values live across calls, rsp 16-byte
     aligned at every call, arguments past the sixth on the stack both
     ways), spills to stack slots, unsigned `/` and `%` with div and a
     zero divisor's panic, signed ones through the runtime's own gg_div
     and gg_mod. Tests: tests/b3. Gate: what ships (leaves of many
     parameters, unsigned division) against its C, and an eligibility rule
     grown by five parts (a call the C would inline, a division by a
     constant, an 8- or 16-bit division, spilled variables, an argument
     read from the stack). Open from it: the whole bench passing (an
     order for parens, sums_live and rcx_masked, which GCC finds, and a
     gate that times each function in two layouts). Its proof pilot, a call through its
     callee's contract, waits for B2.3 with the loop pilot.
   - **B2.3 memory:** arrays, slices as pointer and length, struct fields
     at goose's C offsets, bounds checks that reach the C backend's panic
     with its output; and B2.2's results of more than one word, the
     structs goose-goose's C returns by value (in rax and rdx when 16 bytes
     or fewer of naturally aligned fields, else through a hidden pointer,
     as clang and GCC classify a `#pragma pack(1)` struct). Proof pilot: a
     loop over a slice through X86WP's separation logic.
   - **B2.4 call trees:** goose-goose's own inlining of small assembly
     callees, so that moving a tree costs no call the C compiler would not
     make; ChaCha20's block and its quarter rounds wholly in assembly; a
     whole-program gate, C and assembly at least as fast as C alone.
3. **B3:** goose-goose compiles its own tests, then itself, through the
   assembly backend.
4. **B4:** a real register allocator and IR optimizations, and AArch64.

## License

Apache 2.0: see LICENSE and NOTICE.
