# goose-goose

A compiler for Goose, written in Goose, on its way to emitting x86-64 and
AArch64 assembly directly, with each step checked in Lean.
docs/ARCHITECTURE.md describes the whole pipeline, from Goose source to a
binary whose assembly is proved, and how each step is checked, debugged,
profiled and optimized.
`docs/OPTIMIZATION.md` is the design for making that assembly faster, and `docs/OPTIMIZATION-RESEARCH.md` is the research behind that design.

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
make difftest           # tests/b1 to tests/b5 and tests/bench through goose run, goose-goose's C, and its C with assembly
make frontend           # tests/f1 to tests/f5, the front end's tests, through goose run and goose-goose's C
make goosetests         # goose's own test suite through stage 1 (with --all), against tests/goosetests.baseline
make cryptotests        # goose-crypto (GOOSE_CRYPTO) through stage 1, layer by layer, against tests/cryptotests.baseline
make bench              # each function in assembly timed against its C version: the speed gate
make clean
```

The host compiler is `GOOSE` (default `goose` on the PATH), the C compiler
`CC` (default `cc`), and `GO` runs the tools in tests/. The assembler is
`ASM`, `goose-asm` on every platform (`GOOSE_ASM` names its binary; by
default `make` builds build/goose-asm from goose-asm's v0.5.0 tag,
`GOOSE_ASM_VERSION` and `GOOSE_ASM_GIT`), with DWARF line tables and
unwind information (`-g -F dwarf --cfi`), so that debuggers, profilers and
C++ exceptions walk through the assembly: ELF on Linux (`-f elf64`), and
on an Intel Mac Mach-O (`-f macho64 --gprefix _`, the tests' `-asm
macho`), which the C links for x86-64. Apple silicon runs no x86-64 code:
there difftest and goosetests take the C path alone (`-asm none`), bench
has nothing to time, and no assembler is built; its native assembly comes
with the AArch64 backend, as arm64 Mach-O from `goose-asm-arm64 -f macho`.
Nothing needs nasm: `ASM=nasm` (`NASM` names its binary) is an opt-in on
either Mac (on Apple silicon it runs under Rosetta), writing the same
objects without unwind information (`-g -F dwarf`). `ASM_FLAGS` overrides
the flags. difftest, goosetests and bench
build with `--lines` (`GG_LINES`), the sources named relative to the tree,
so that the line tables point at the Goose source. The compiler itself:

```bash
build/stage1 [--tokens | --parse | --check | -o output.c [--native file] [-s asmdir [--all] [--leaves] [--why] [--lines] [--line-prefix=OLD=NEW]]] input.goose
```

With `--native file`, stage 1 also writes the native parts the program
needs, for whatever compiles and links its C (the front end's F5 section
says what, and how the tests' tools build them).

With `-s asmdir` (a directory that exists), each function the x86-64
backend takes (src/lower.goose lowers it, src/optimize.goose simplifies
it, src/x86.goose selects its instructions) is written as
`asmdir/gg_<name>_<id>.asm` (its Goose name and its specialization, the
function's symbol in the C and in the assembly since B2.5: `gg_qr_step_3`;
a function named eq, render, equal_elements, type or frame, the C's own
families of that shape, is `gg_<name>_fn_<id>`), NASM text in the form Graken's
`asm_text_nasm` reads (`section .text`, `global`, the label, the
instructions and `ret`), and the C declares it `extern` instead of defining
it. With `--lines` each run of instructions that come from one Goose
source line N is preceded by nasm's `%line N+0 file.goose`, so that an
assembler's line tables (goose-asm's `-g`) point at the Goose source; the
header, `section`, `global`, `extern` and labels take none. The file is
the path the source was read by, exactly as given (an absolute path stays
absolute), written bare where it has no blank, quote, backquote or `%`
and in quotes otherwise; `--line-prefix=OLD=NEW` makes an OLD at its start
NEW. Files kept elsewhere, as goose-lean keeps them, are to be generated
from a relative path or with `--line-prefix`, so that they carry no local
path. `--lines` is off by default in the compiler (Graken's reader takes
`%line` since 572d501, and goose-lean's pinned files are written without
it; the Makefile's builds pass it), and without it the files are byte for
byte what they were; nasm and goose-asm both assemble the files with it
to the same bytes as without (all 1,520 of the tests' with `--all`). difftest's form check
(which checks each `%line`'s shape), bench and scripts/nasm-bytes-check.sh
leave `%line` lines out, and scripts/nasm-read-check.sh does unless
`READ_LINES=1`. In B1 that was a
function of up to five integer parameters that
returns an integer, and whose body is `let` and `var` bindings and a
return, of `+ - * & | ^ << >>`, unary `-` and `~`, and casts, fitting in the
registers the caller saves; B2.1 to B2.4 add what the next paragraphs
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
stack; `--all` after `-s asmdir` takes them too; since B2.3 also one of four or
more products of two registers (B2.3's section); since B2.4 also one that
a caller in C would inline, one that reads or writes a global variable,
one with a constant local table, one with a loop it unrolled and one that
inlines a callee of 8- or 16-bit parameters or result (B2.4's section;
`--leaves` takes the first, `--why` prints why each function stays in C).
Since B2.5 a loop moves where the gate shows such loops at least as fast
as the C compilers' code: counted over an integer range, none inside
another, its turns reading and writing no memory, calling nothing and
branching only to go round, carrying a value through a recurrence the C
compilers can neither close nor vectorize, of 24 instructions a turn or
more or 2^16 constant trips or more, and touching stack slots in at most a
sixteenth of its instructions (and then neither the stack-slot rule nor
the unrolled-loop rule keeps its function in C); and main moves, its
prints islands of C (B2.5's section). Since B2.6 a short loop that
goose-goose unrolls moves too where its unrolled copies fold into a
step (an affine recurrence), its trips unknown and its binding 32 or 64
bits wide, and a block that does not fit spills inside itself (B2.6's
section). Such a function is
lowered to basic blocks of the same IR, in which every local is a variable
with one register for the whole function: a parameter in its argument's
register where it can be, a returned one in rax, then the registers the
caller saves, then rbx and r12 to r15, which the function pushes on entry
and pops in the one epilogue every return reaches (rbp stays the frame
pointer, but in a function more of whose variables are live at once than
the other registers hold: B2.4). Each block goes through the optimizer and the selector as a
straight-line function with several results, the values its variables leave
with, which move into their registers at its end. A comparison is `cmp` or
`test` and a `jcc`; one kept as a value is `setcc` after its register is
zeroed before the comparison (`xor eax, eax; cmp edi, esi; setb al`), the
one write of part of a register besides the narrow rotate; a small `if` (an
`if` value of cheap arms, a chain of returns of cheap values, arms of a few
cheap assignments) is a select, `cmov`; loops are rotated as clang lays
them out, the test at the bottom and a copy of it before the loop; labels
are NASM local labels, `.L3`, which Graken's reader scopes as
`gg_<name>_<id>.L3`.

Since B2.2 the backend also takes calls, any number of parameters, more
variables than registers, and `/` and `%`. A call of a goose function
(not a builtin, a foreign or a nested one) ends its block: its arguments
are evaluated in order and converted to their parameters' types as the C
does, each kept across the calls of the arguments after it (and the left
operand of an operator across the calls of its right one), then moved
into rdi, rsi, rdx, rcx, r8 and r9 or stored to the stack as one parallel
move with the variables live across the call, and the call is `call
gg_<name>_<id>`, declared with an `extern` line, the result in rax at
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

Since B2.3 the backend also takes memory (src/memory.goose): references
to fixed arrays and to structs, which arrive as a pointer; slices, a
pointer and a length, as goose-goose's C passes a `gg_slice` (in two
registers, or both on the stack where one register is left, which then
takes the next argument); structs of integers and booleans by value, of 16
bytes or fewer with every field at its own alignment (in one or two
registers; each field is then a variable); struct locals and results (in
rax, or rax and rdx, or written through the hidden pointer as both C
compilers return goose's packed structs); and functions of no result. An
element or a field is a place at the offsets goose's C gives (its structs
are `#pragma pack(1)`); reads and writes are loads and stores of their
width; an index is checked as goose-goose's C checks it (gg_index, gg_sub),
with the C's panics. B2.3's section below has the details. Since B2.4 the
backend also takes calls with memory arguments and results, inlines the
callees the C would inline, makes tail calls, keeps local arrays in
variables or in the frame, reads global constants, and takes `for x in`
over slices and arrays; B2.4's section has those.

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
x86-64 and as Mach-O on an Intel Mac (Apple silicon, which runs no x86-64
code, compares goose run and goose-goose's C alone). It checks each file's form (local labels and
jumps to them, `extern` lines naming the goose functions and runtime
helpers it calls, the callee-saved registers only where the function
pushes them and pops them before each ret, stack slots only as `[rsp+n]`
of mov, the frame by `sub` and `add` of rsp), then (d)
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
bench` (tests/bench.go) times each function the backend takes in tests/b1
to tests/b5 and tests/bench (built with `--leaves`: those the callers rule
keeps in C too) against its C version: a copy of
goose-goose's C for it, never inlined and in a file of its own, whose
callees are the file's own, which the C compiler inlines into it where it
would into the function, built by the same compiler with the same flags;
the assembly's callees that stay in C come from the program's own C,
linked after the timed code. A
loop calls each through a function pointer over
random arguments, as independent calls and as a chain through the result
(B2.3: a function of memory over buffers of random bytes, its arguments
picked so that none panics, its chain through its first pointer). A call
takes about five cycles, and where code lands moves it by one: relative to
the µop cache's 32-byte windows (and Intel's JCC erratum) and at a larger
scale where the linker puts it. So each function is timed in eight
layouts: the assembly and both copies of its C start 0, 16, 32 or 48 bytes
past a 64-byte boundary (every place a 16-byte aligned function can land
in a line), each with the C copies or the assembly linked first; four runs
in each, in two passes. A side's time is its best layout's median: each
contender at the placement that suits it, so that where the linker
happened to put either decides nothing (Step A of B2.3 below has the
data). A second copy of the C, timed the same way, measures the noise. The
gate fails if a function's assembly is slower than its C by more than 5%
after a recheck.
bench also times each program built from its C alone and with the assembly
as goose-goose ships it; since B2.4 the gate holds chacha20, fnv and mix
to it (`-wholegate`): C and assembly may not run longer than C alone by
more than 3% (`-wholenoise`); the other programs are reported. On Linux, `BENCH_FLAGS=-cpu N` pins the timed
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

### B2.3: the gate's layouts, and memory

**Step A: a gate that placement cannot fool.** On b2-calls the gate timed
each function at one place (every function at a 64-byte boundary), and its
verdicts moved with the link: the second copy of the C, the same bytes at
another address, timed more than 5% slower than the first in 3 to 11
functions a run (up to 99%), and byte-identical code crossed the gate from
one build to the next. Timing every function in layouts showed why. The
i7-8700 (Coffee Lake, with the microcode that fixes Intel's JCC erratum)
moves a five-cycle call by a cycle or more with where the code lands: a
jump, call or ret that crosses a 32-byte boundary or ends at one keeps its
32-byte window out of the µop cache (compare's 16-byte functions, their ret
ending at a boundary from a start at 16 or 48, timed 17% to 18% slower than
GCC's 13-byte code there and even at 0 and 32), a function that spills into
a second window takes a cycle more to deliver (neg_after, 17 bytes, 16% to
22% from a start at 16 or 48, where clang's 14 bytes fit), and branchy C
code timed up to twice as slow at some addresses as at others (GCC's
bk0_i16, its second copy 74% to 102% slower than the first in three
layouts of four). bench now times every function in eight layouts (the
four offsets in a line, each with either link order), and a side's time is
its best layout's median: each contender at the placement that suits it.
Of the rules scripts/goose-goose-bench-rules.py compares on a run's
layouts (best, median, mean, the median of the layouts' ratios), best
keeps the noise smallest (the second copy of identical code within 1.3%
of the first in 95% of functions, 4.8% (clang) to 9.3% (GCC) at most)
where the others carry the C's own placement spread into the verdict (up
to 82% with the paired rule); and the code changes below take the asm's
own placement sensitivity away rather than averaging it in.

What the layouts showed changed the code: the µop-cache model counts the
JCC erratum and the ways of all windows and now steers blocks too; a ret
that would end at a multiple of 16 bytes from the function's start gets
`mov ecx, ecx` before it (Doppio's decoder reads it, a `nop` it does not);
the panic paths start at a multiple of 16 bytes (dead filler before them),
so that their calls share no window with the code that runs. 73 of the
1,220 functions of the tests met the erratum before, and 9 of the 1,225 do
now (each a check's fused `cmp` and `jae` across a boundary deeper in a
function of several checks).

The three functions still slower than GCC's code at the end of B2.2, each
5% to 8% in latency in every layout: rcx_masked is GCC's order now, by a
pass that pairs shifts by cl (three µops each) so that they fill the µop
cache's ways of six, and by orders 3 and 4 of the scheduler, which put the
shifts whose count is least changed first so that cl is masked, negated or
offset in place (neg_after is clang's code by them and by demanded bits:
a widening read only within its operand's bits is no instruction). parens
is GCC's order by a pass that moves each register copy up to just after
what it depends on (the copy of a, which a - b needs while a is read
later). sums_live has no order of ours that matches GCC's: GCC's own code
in its place evens it (1.01), ours with the b-only product first gains half
(1.04), with the longest chain first it loses more (1.18); its six products
of two registers each go to port 1 alone, and the C compilers' schedulers
order them for that port where ours does not. So the eligibility rule keeps
in C a function of four or more products of two registers (`--all` lifts
it); no other function of the tests has more than three (pressure_if's
three time faster than its C).

The noise and the gate, before (b2-calls, one layout) and after (the two
final runs of b2-memory, eight layouts, the best rule):

| | clang 17 before | clang 17 after | GCC 14.1 before | GCC 14.1 after |
|---|---|---|---|---|
| C2 against C, 95% of functions within | 2.23% | 1.23%, 1.11% | 2.45% | 1.27%, 1.13% |
| C2 against C, all within | 94.56% | 4.53%, 4.82% | 37.73% | 7.98%, 9.25% |
| functions whose C2 is over 5% slower | 4 | 0, 0 | 5 | 4, 4 |
| functions slower than their C (gate) | 1 | 1, 1 | 4 | 1, 1 |

Byte-identical functions kept their verdicts from run to run (1,179 of
them across the last three runs: some moved between "within" and
"faster", none across the gate's line). What is left of the noise is a
few branchy functions of GCC's (compare's bk2_*, regs' five_args, slices'
window) whose two copies differ by where they lie beyond the line (the µop
cache's sets, the branch predictor's tables), which no offset inside the
line controls.

**B2.3: memory.** src/memory.goose lowers memory as goose-goose's C lays
it out, and x86.goose selects it:

- **Arrays**: a reference to a fixed array arrives as a pointer; an element
  is `[base+index*size]`, an array inside a struct at its field's offset
  plus that.
- **Slices**: a pointer and a length (gg_slice), in two registers, or both
  on the stack where one register is left, which then takes the next
  argument (slices' fifth and sixth check both ways). Slicing (`lo..hi`,
  `lo..`, `..hi`, `^` from the end) checks as gg_sub does and makes a new
  pointer and length; a slice local is two variables; `len` is the length's
  variable (an array's, its constant).
- **Struct fields**: at the offsets `#pragma pack(1)` gives (Mixed's u32
  after a u8 at offset 1), read and written through references; a struct
  argument by value of 16 bytes or fewer with every field at its alignment
  arrives in one or two registers and each field becomes a variable (its
  bits shifted down and narrowed), and so does a struct local.
- **Loads and stores** of 8, 16, 32 and 64 bits and booleans: `movzx` or
  `movsx` of a byte or a word (to 64 bits where a conversion to 64 reads
  it), `mov` or `movsxd` of a dword, `mov` of a qword; stores from the
  value's register of the width, or of an immediate. Addresses take what
  the C compilers fold: a base p + q or p + c, an index q << k or q * 2^k
  (up to 8) and q + c, through a change of signedness (`[rdi+rsi*4]`,
  `[rdi+rsi-1]`). A load that one `add`, `sub`, `and`, `or`, `xor` or
  `imul` reads alone is its memory operand, where the operation's other
  operand dies there (or it is a `sub`) and no other load would issue
  first; a store of such an operation on a load of the same place is the
  operation on memory (`add dword [rdi+4], 1`), neither moving a load past
  a store. A load just after a store of the same place and width is the
  value stored.
- **Bounds checks**: an index converted to int64_t as its type converts
  and compared unsigned with the length (`cmp`, `jae .Lbounds`), as
  gg_index compares it, its zero extension in place where it is read
  only as an index; `.Lbounds` calls gg_asm_index_out_of_bounds, gg_fail
  with the C's message, from a 16-byte aligned stack (exit status 1, what
  was printed before it flushed); a slice's bounds as gg_sub checks them
  (`ja .Lslice`). A check the C compilers drop is dropped: a constant
  index under the length, an unsigned index of fewer bits than the length
  counts, an index masked below it, x > x, and c - x after a check of x
  that keeps c - x under the length; the check of x - c against x is
  that of c against x (`cmp rsi, 1; jb`).
- **Order**: a load's epoch keeps the optimizer from numbering it alike
  with a load of the same place across a store; every load, store, check
  and division keeps its place in its block's order, except that checks
  move ahead of the loads before them (not of a store or a division): a
  check comes before what it guards, and two panics come in the C's order
  (tests/b4/panic_order: a zero divisor before an index out of bounds). A
  run of stores goes after the values it stores, or each store after its
  value (whichever the dry runs find shorter); a struct result's stores
  through the hidden pointer, constants first.
- **Struct results**: in rax, or rax and rdx, their bytes in order (each
  field zero-extended and shifted to its offset), where 16 bytes or fewer
  have every field at its alignment; otherwise, as both C compilers return
  goose's packed structs (SysV's MEMORY class), written where the hidden
  pointer in rdi points, the arguments one register on, and that pointer
  returned in rax. Functions of no result return nothing.

Not taken yet (B2.4): calls with memory arguments or results, local
arrays, globals, struct arguments of the MEMORY class (on the stack), and
`for x in slice`.

B2.3 adds 26 forms (tests/b4 with `--all`, difftest's `-forms`), each
`allowed` in the list: loads (`movl m32,r32`, `movq m64,r64`, `movzbl
m8,r32`, `movzwl m16,r32`, `movsbl m8,r32`, `movsbq m8,r64`, `movswl
m16,r32`, `movslq m32,r64`), stores (`movb r8,m8`, `movw r16,m16`, `movl
r32,m32`, `movq r64,m64`, `movb imm,m8`, `movw imm,m16`, `movl imm,m32`,
`movq imm,m64`), loads folded into an operation (`addl m32,r32`, `addq
m64,r64`, `xorl m32,r32`, `xorq m64,r64`) and read-modify-writes (`addb
imm,m8`, `addw imm,m16`, `addl imm,m32`, `addl r32,m32`, `addq r64,m64`,
`subb r8,m8`); the checks are B2.1's `cmp` and `jcc`. X86WP steps every
one with the rules it steps their register forms with (wpS_mov,
wpS_movzx, wpS_movsx, wpS_add, wpS_sub, wpS_xor), whose memory side
conditions (RdM.mem, WrM.mem) go through its heap layer's separation
logic: a proof owns the bytes each access reads or writes. Graken's
`asm_text_nasm` reads every file of the 38 programs with `--all`
(scripts/nasm-read-check.sh), and Doppio's decoder (Graken 97fb504) reads
every line of tests/b4's 94 files the same as the reader, 2,482 lines at
nasm's default and at -O0, the panic paths' calls as relocations against
their helpers (scripts/nasm-bytes-check.sh). No gap: but `nop`, which the
decoder lacks, is why padding is `mov ecx, ecx`.

The gate on B2.3: of the 1,225 functions of the tests (tests/b4's 87 without
`--all`), one is slower than its C in each run with each compiler, and 14 to
16 (clang) and 63 to 64 (GCC) faster. Two functions stay slower, the same in
both runs, and neither by its instructions: structs' mixed_set against clang
(9% in throughput, at clang's best layout only: clang writes `inc byte
[rdi]` where ours is `add byte [rdi], 1`, a byte longer, and its 17 bytes
time faster from a start at 32; with `inc` our code times even, but Doppio's
decoder has no row for `inc m8`), and fold's mulp_u16 against GCC (9% in
latency, at GCC's best layouts only: GCC's 16 bytes, their ret ending at a
32-byte boundary from a start at 16 or 48, run from the legacy decoder
there, which for this function is faster than the µop cache; our 15 bytes
padded to 16 time the same as GCC's in both harnesses, and in 14 of the 24
functions GCC writes in 16 bytes the same placement is 17% slower, so the
ret padding stays; there is no one-byte filler the decoder reads). Whole
programs are slower with assembly as on B2.2 (chacha20 7.0x with clang and
7.1x with GCC, fnv 1.9x and 2.0x, mix 1.3x and 1.35x): the C compilers
inline these leaves into their loops, and a call to assembly stays a call
(B2.4). memloops' loops, which the eligibility rule keeps in C, time with
`--all` as the rule expects: the C compilers vectorize or unroll most
(count_zero, sum32 and max_i32 3x to 5x faster with clang; with GCC max_i32,
find_byte and count_zero 1.5x to 1.9x), copy_into is even, and dot16 is
faster in assembly (0.68x with both); chacha_state's double_round, in
assembly only with `--all` (stack slots), is 2.0x (GCC) to 2.3x (clang)
slower, where clang's 66 instructions use vector registers.

### B2.4: call trees

**Step 0: the gate green.** At the end of B2.3 one function per compiler
timed slower than its C, both by their bytes: structs' mixed_set against
clang (`add byte [rdi], 1` where clang writes `inc byte [rdi]`) and fold's
mulp_u16 against GCC (15 bytes, where GCC's 16 end the ret at a 32-byte
boundary from the starts where it is fastest). Graken's decoder reads
`inc` and `dec` of memory and the one-byte `nop` since 040f6d0 (branch
decoder-onebyte, now Graken's main; `66 90`, `F3 90` and `0F 1F` it
refuses): a read-modify-write of +1 or -1 is `inc` or `dec` of memory
(mixed_set even with clang's code), and the filler before a ret is `nop`,
one byte, where it was `mov ecx, ecx` (85 functions timed both ways, all
within 1.5%). A
ret padded to end at a multiple of 16 bytes (`pad_to_sixteen`): the ret of
a straight-line function of six or more instructions (no jcc, cmov or
setcc) that would end at its 15th byte gets one `nop` before it, so that
the function is 16 bytes as GCC writes it (mulp_u16 from 1.079 to 1.024
against GCC and from 0.995 to 0.940 against clang; twice_u16 too). Padding
every such function to 16 bytes made others slower (sum_u8 and sum_i16 13%
to 16% against GCC, mask_down, window and cond_or up to 6% against clang),
hence the narrow rule; a first version put two nops there, 17 bytes
(twice_u16 12% slower than clang's code), and one goes there now.

**What B2.4 takes.**

- **Calls with memory**, as goose-goose's C passes it and SysV places it: a
  reference, a pointer; a slice, its pointer and length in two eightbytes;
  a struct by value of the INTEGER class in one or two registers, its
  fields packed into its eightbytes as `#pragma pack(1)` lays them out, and
  of the MEMORY class (more than 16 bytes, or a field off its alignment)
  copied eightbyte by eightbyte to the outgoing stack arguments; a struct
  result in rax and rdx, unpacked into its fields, or (MEMORY) in an area
  of the caller's frame whose address goes in rdi as the hidden pointer.
  More eightbytes than registers go on the stack, as the C's do.
- **Inlining** (src/inline.goose): a call of a goose function the C
  compilers would inline into its caller (estimated, not asked of them: not
  recursive, or recursive where they make the recursion a loop, and called
  from one place in the program or of at most 320 nodes, counting what it
  inlines in turn) is lowered in place (not a recursive one), its
  parameters and locals variables of the caller, eight deep at most; a
  straight callee (no branch but selects, no loop, no call that ends a
  block) stays in its caller's block, so that the values around it need no
  variable. A constant argument is the constant in the body, an index into
  a local array by it a constant index.
- **The callers rule**: a function moves only if no caller that stays in C
  would inline it (assembly cannot be inlined into C), and a function whose
  callee its C would inline moves only if goose-goose inlined that callee:
  a function moves when its callees are inlined or are themselves in
  assembly. The C compilers make a recursion a loop where its calls are
  tail calls or under + * & | ^ (an accumulator), and then inline it: with
  the recursion a call, the gate timed the callers 1.07 to 2.2 times the
  C's code (tests/b5's sums, fills, via, flag_of, wide32, ten, parity,
  fibs), so such a callee counts as one the C inlines. `--leaves` lifts
  the callers rule (bench times each function so), `--all` every rule;
  `--why` prints why each function stays in C. A function that inlines a
  callee of an 8- or 16-bit parameter or result stays in C too: the C
  compilers fold the conversions at the call into the callee's arithmetic
  (of twelve, five timed slower than clang's or GCC's code: calls'
  nested_args, call_ten, call_six and narrow_results, inline's order; none
  faster than both). As shipped, nothing of the tests moves: each function
  is called from main, which stays in C (it prints), and main's C would
  inline it; the per-function gate times each as if its callers had
  moved.
- **Tail calls**: a function that returns a call of itself jumps back to
  the start of its body, its arguments the parameters' new values
  (scalars, references, slices, structs); one that returns a call of
  another that its C calls too (recursion) pops what it pushed and jumps,
  `jmp gg_<name>_<id>`, the callee returning to its caller. Not of a
  32-bit result (a C callee need not zero-extend it), nor with arguments on
  the stack.
- **Local arrays**: one variable for each element (at most 32) where every
  index is a constant after inlining and unrolling; otherwise an area of
  the frame, `[rsp+n]` past the outgoing stack arguments and the slots,
  filled from a literal, a fill or a copy (each element's load beside its
  store), its address `lea` where a callee or a slice takes it. A constant
  table so placed keeps its function in C: the C compilers read it from
  .rodata, where the frame is filled at each call (tests/b5/locals'
  lookup timed 1.54 times clang's code and 1.31 times GCC's).
- **Globals**: a global `let` or `const` whose value the checker knows is
  that constant (the C now also initializes it in gg_globals' definition,
  so that a function's C copy outside the program sees it). A global `var`
  or a `let` the checker does not compute keeps its function in C: their
  storage is the C's gg_globals, which no form Graken's reader takes
  reaches (`[rel L]` only for a table of the file).
- **Loops over memory**: `for x in s` and `for x, i in s` over a slice or a
  fixed array of scalars; a loop of at most 16 trips (its bounds constants)
  and 512 nodes counting what it inlines, with no break, continue, return
  or inner loop, unrolled whole, its binding a constant in each copy; a
  loop's range (lo to a constant, or to a slice's length) drops the checks
  it makes redundant; a loop that never names its binding counts its trips
  down to 0 (`add r, -1` or `dec`, and `jne`). A function with a loop so
  unrolled stays in C: the C compilers unroll it too, then fold it to a
  closed form, vectorize it or fold its loads into its operations (of the
  nine such functions of the tests, five timed slower than clang's code,
  kernels' const_trip 3.2 times, memloops' reverse8 1.8, loops' for_const
  1.26, copy_sum 1.16, dot4 1.12, and none faster).
- **Memory, optimized**: adjacent narrow loads of one place, shifted to
  their places and combined by `|` or `+`, are one wider load (16, 32 and
  64 bits); a store that a later store to the same place overwrites, with
  no load of it between, is dropped; a load after a store of the same
  place is the value stored, past stores to other bytes of the same base.
- **Crowded functions**: where more variables are live at once than 14
  registers hold, rbp is a 15th, pushed and popped; of the variables ranked
  alike, the one its blocks read latest takes a slot first, its load
  issued before it is needed; a register that still holds a slot's value
  is read again instead of the slot; a count in a slot is decremented in
  place (`dec qword [rsp+16]`, `jne`).
- **Flags**: `==` or `!=` 0 of a 32- or 64-bit sum or difference just
  computed reads the ZF of its add or sub, no `test`.
- **`--lines`**: nasm's `%line N+0 file.goose` before each run of
  instructions from Goose line N (each IR value carries its line through
  the optimizer), for goose-asm's `-g` line tables; off by default, and
  without it every file is byte for byte what it was (the paragraph on
  `-s asmdir` above).

**The eligibility rule, measured.** B2.4 let a loop of 64 values or more
that indexes no memory with what the loop changes into assembly (each
loop's own test is a branch, and the branch rule kept them out all the
same), and timed such loops with `--all` (the median of eight layouts,
best rule; throughput):

| function | instructions: asm, clang, GCC | against clang | against GCC |
|---|---|---|---|
| chacha20's chacha_block | 180, 180, 189 | 1.04 (4 runs, 1.037 to 1.048) | 0.97 to 0.98 |
| crowded's roomy (11 words in registers) | 82, 66, 73 | 1.07 | 1.12 |
| crowded's crowd (17 words) | 140, 119, 120 | 1.16 | 0.95 |
| crowded's blake_rounds (BLAKE2s) | 216, 229, 123 | 1.04 (latency 1.06) | 0.46 |

They lose to clang's code, so every loop left after unrolling stays in C
again (and a function with a loop it unrolled too, the loops' bullet
above says why). What they lose by is the allocator's: roomy's variables come in
from loads into other registers than theirs (13 moves before the loop),
and two of them are computed outside their registers each turn (two moves
and two lea where clang adds in place); crowd gets eight words in slots
where three must be; chacha_block has clang's two words and count in
slots, and the quarter rounds in another order. B3's.

**ChaCha20, the number that decides.** chacha_block in assembly is
B2.4's tree: its local copy of the state in sixteen variables, the eight
quarter rounds and their steps inlined, the ten double rounds a loop that
counts down (`dec qword [rsp+16]; jne .L1`), rbp a register, two words and
the count in slots, 180 instructions to clang's 180 and GCC's 189. Whole
programs, the median of 7 runs, C and assembly against C alone:

| chacha20 | clang: C alone | C and assembly | GCC: C alone | C and assembly |
|---|---|---|---|---|
| B2.3 (its steps and quarter round in assembly) | | 7.0x | | 7.1x |
| B2.4 `--all` (chacha_block and its steps; 4 runs) | 19.6 to 19.8 ms | 1.014x to 1.035x | 22.6 to 22.8 ms | 0.911x to 0.918x |
| B2.4 as shipped (nothing moves: chacha_block has a loop; 2 runs) | 19.7 ms | 0.998x to 1.002x | 22.6 to 22.8 ms | 0.996x to 1.002x |

With chacha_block in assembly chacha20 is 1.4% to 3.5% slower than clang's
C alone (within the whole-program gate's 3% in three runs of four) and 9%
faster than GCC's; the rule keeps the block in C, and the program is its
C. fnv and mix ship nothing either: their leaves are called from main's
loop, which the lowering does not take (it prints), and whose C inlines
them. With `--all` they move and stay calls: fnv 1.87x (clang) and 1.99x
(GCC), mix 1.28x and 1.36x.

**Forms.** B2.4 adds nine forms (every program with `--all`, difftest's
`-forms`), each `allowed` in the list: `incb m8`, `incw m16`, `incl m32`,
`decw m16` and `decq m64` (X86WP's wpS_inc and wpS_dec, over a register
or memory), `nop` (wpS_nop), `subq m64,r64` (wpS_sub), `testb r8,r8` and
`testw r16,r16` (wpS_test); `addb imm,m8` is gone (`incb`). And forms of
B2.3 at new places: rbp as a register (`push rbp`, `pop rbp`, arithmetic;
wpS_push, wpS_pop and the rest as for any register), the frame at
`[rsp+n]` (mov, lea, dec; the heap layer's RdM and WrM), and `jmp` to a
function outside the file, a tail call (wpS_jmpH, through the callee's
contract). Graken's `asm_text_nasm` reads every file of the 49 programs
with `--all` (1,520 files, scripts/nasm-read-check.sh, tail jumps among
the functions outside), and with `--leaves`, its default now (1,306);
the decoder (040f6d0) reads every line of tests/b5's and chacha20's 160
files with `--all` the same as the reader, 5,559 lines at nasm's default
and at -O0, the tail jumps through their R_X86_64_PC32 relocations as the
calls' (scripts/nasm-bytes-check.sh), and tests/b4's `incb` and `decw`.
Gaps: mutable globals wait for a form the reader takes; `idiv`, `cdq` and
`cqo` still have no step rule or semantics, so signed `/` and `%` stay
calls of the runtime.

**Tests.** tests/b5: inline and inline_panic (inlining, panics in the
C's order), memcalls (calls with memory, both struct classes), locals
(local arrays, in variables and in the frame, an index out of bounds),
foreach (`for x in`, unrolling, checks a range drops), tails, combine
(combined loads, dead stores, forwarding), globals, countdown (loops that
count down, empty and reversed ranges, break, continue, return, nesting, a
call, a bounds panic), flags (each case of the flags' reuse, and those that
must test), crowded (rbp, slots, the in-place count, the shapes that stay
in C). make difftest checks all 49 programs (with `--all`) on macOS under
Rosetta and with clang 17 and GCC 14.1 on Linux; bootstrap gives the same
C; make goosetests builds with `--all` now (goose's test programs call
their functions from main, whose C would inline them, so the callers rule
ships none of them): 15 programs through assembly, 30 functions.

**The gate on B2.4.** Two consecutive full runs with each compiler, on
efb299d (`scripts/goose-goose-bench-remote.sh 2`); the final commit keeps
21 more of those functions in C (the unrolled-loop and narrow-inline
rules, which the first runs gave the data for) and is otherwise byte for
byte what they timed (`--lines` is off by default). Of the 1,306 functions
the backend takes alone (`--leaves`; as shipped, none of the tests'
functions moves), in the two runs:

| | clang 17.0.6 -O2 | GCC 14.1 -O2 |
|---|---|---|
| functions slower than their C by more than 5% | 3, 3 | 2, 2 |
| faster by more than 5% | 14, 14 | 68, 69 |
| of the 1,234 of tests/b1 to tests/b4 and tests/bench, slower | 0, 0 | 1, 1 (spills' keep_params) |
| whole-program gate (chacha20, fnv, mix; 3%) | all within | all within |

Step 0's target, no function slower than either compiler's code in two
consecutive runs, holds for tests/b1, tests/b2, tests/b4 and tests/bench
with both compilers. The four functions still slower are B2.4's new
shapes, the same in both runs: memcalls' quad_of against clang (1.07 to
1.08 in throughput, 1.15 to 1.16 in latency: it packs a struct from its
argument's own bit fields, and clang sees that the first eightbyte is the
argument, `mov rax, rdi`), combine's be16 against both (1.10 to 1.12 in
latency: a big-endian 16-bit load, which both compilers write as `movzx`
of a word and `rol ax, 8`), inline_panic's index_first against clang
(1.08 to 1.10: the inlined division's dividend moved twice where clang
moves it once), and spills' keep_params against GCC (1.10 to 1.12: its
inlined leaf's two 64-bit constants loaded apart, where GCC derives one
from the other, and its products by 7 and 13 decomposed otherwise). They
are the optimizer's and the allocator's (B3), and none of them ships while
its callers stay in C. Before the two rules the runs counted 11 functions
slower than clang's code and 7 and 6 slower than GCC's; the 21 the rules
keep in C are the difference. A confirmation run on the final commit, once with each compiler, counted
the same four, and against clang one more at the gate's line: spills'
across_call, 1.061 in throughput (1.047 in both final runs; 0.88 in
latency), which B2.4's inlining of its leaf brought into assembly too.

### B2.5: registers for loops, main, whole programs

B2.5's aim was the condition B3 waits for: a whole program that runs at
least as fast with assembly as in C. It holds for the three benchmark
programs, with both compilers (the gate below): chacha20 ships ChaCha20's
block in assembly and runs as fast as clang's C alone (0.996 to 1.001 of
its time in the final gate's two runs and the confirmation's two) and 11%
faster than GCC's; fnv and mix ship `main`, their loops and their inlined
leaves in assembly and run as fast as their C with both compilers, within
0.5%.

**Registers that win loops.** Each change came from a loop that lost to
clang's code, and each was timed (the B2.5 report has the runs):

- The coloring keeps a variable off a register that a block still reads
  after computing the value the variable keeps (`def_at`, `read_at`, in
  flow_color), unless the value is a copy of that register's (or one
  widened, which is done in place where the later readers read the low
  bits alone). tests/b5/crowded's roomy loaded its eleven words into other
  registers than theirs, while s and n in rdi and rsi were still read, and
  moved them with thirteen moves before the loop; now each load lands in
  its variable's register, and the count is n's register, `mov esi, esi`.
- The source's order, order 5 of the scheduler, competes with the other
  144 variants of each block of a loop (B2.4 tried it only where none
  fitted, as it still does outside loops, where it gained nothing and made
  tests/b4/slices' window 5% slower than GCC's code in latency). In a loop
  of chains it computes each kept value in its variable's register; the
  depth-first orders computed a value before another its register still
  held was read, and moved it back each turn (roomy: two moves and two lea
  a turn). roomy's loop is clang's 30 instructions, and the whole function
  clang's 66 (82 before): 0.99 of clang's time (1.07 before).
- At the entry, a register argument whose variable lives in a slot is read
  from its register, not from the slot it was just stored to: ChaCha20's
  block loaded its sixteen words through the state pointer reloaded from
  its slot, a store forwarded to a load before any word could load (1.043
  to 1.008 of clang's time).
- In a crowded loop each block may keep a variable elsewhere than its own
  register or slot (`loc_in`, `loc_out`, `flow_residency`): a register no
  variable has goes to the slot variable the loop reads most; each other
  slot variable borrows, over the run of blocks from its first reader to
  its last, the register of a variable none of those blocks reads, which
  is stored and loaded around the run; and the loop's exit, where every
  register holds a word, stores one to free a register for the state's
  pointers. ChaCha20's block then stores and loads four times a turn, as
  clang's code does, where it did eight: the loop is clang's 102
  instructions, the function 175 to clang's 180 and GCC's 189, and it
  times 0.98 to 0.99 of clang's code and 0.93 of GCC's.
- Only variables live across a division are kept out of rax and rdx; a
  64-bit constant near one a register holds is `lea` of that register.

**The loop rule, per function.** B2.4 kept every loop in C. Since B2.5 a
loop moves where it has the shape the gate shows at least as fast as the
C compilers' code: counted over an integer range, none inside another,
reading and writing no memory, calling nothing, branching only to go
round, and carrying a value through a recurrence the C compilers can
neither close nor vectorize (some variable that is not its old value
combined by one operation with terms the loop does not carry, nor a
select between such: sums, counts and products of the counter stay in C);
with 24 instructions a turn or more, or 2^16 constant trips or more; and
where it touches stack slots, in at most a sixteenth of its instructions.
The first full gate showed why the size: of the 27 loops of 5 to 14
instructions a turn it let through, 19 timed slower than clang's code,
which unrolls a short loop, strength-reduces it and closes an affine
recurrence of constant trips (countdown's big_const, `h * 33 + 5` forty
times, is one product in clang's code and 20 times faster; regs' fib_pair
3.5 times, countdown's range_u32 8.6), while roomy's 32 instructions,
mix's main's 43, ChaCha20's block's 102 and fnv's main, 8 instructions but
2^26 trips, timed even or faster. Loops over memory, loops whose exit
depends on the data, nested loops and crowded loops that spill more stay
in C, as B2.1 to B2.4 timed them. Such a function is not kept in C by the
stack-slot rule or the unrolled-loop rule either (ChaCha20's block unrolls
its last sixteen additions).

**The other rules stay.** Timed again with `--all` on the final code, each
of B2.4's other rules keeps functions the C compilers' code beats: of the
12 that inline a callee of 8- or 16-bit types, 2 are slower than clang's
code and 4 than GCC's (calls' nested_args 1.19 and 1.09, narrow_results
1.20 against GCC); of the 9 with an unrolled loop, 5 are slower than
clang's (kernels' const_trip 3.2 times, which clang folds to 3
instructions; memloops' reverse8 1.8); the 3 with a constant local table
are slower than both (1.29 to 2.73 times: the frame filled at each call,
where the C reads .rodata); and the 8 callers of a recursion the C makes a
loop are 1.67 to 5.1 times clang's time and 1.69 to 2.85 times GCC's.

**main in assembly.** A statement the lowering does not take, which reads
integer and boolean locals and assigns none (a print), is an island: a
call of a C function of its own, `gg_island_<k>`, which runs the statement
as the function's C would, on the locals' values passed as arguments, in
a frame of its function's type, and clears the stacks the frame uses. So
`main` moves with the loops that call its leaves, the leaves inlined into
it, and its prints are calls of C; an island is defined in the C only
where a function that calls it ships. difftest's random calls and bench's
function timing leave out main and functions with islands, whose runs are
the program's.

**The five slower shapes.** memcalls' quad_of is `mov rax, rdi` and a lea,
as clang writes it (fields packed back from one value's own bits are that
value); combine's be16 is `movzx eax, word [rdi]` and `rol ax, 8` (two
bytes in big-endian order, one 16-bit load rotated by 8); inline_panic's
index_first moves its dividend once, `mov eax, edx` (a variable read only
before the first division may live in rdx): the three are even with
both compilers' code in the gate (0.99 to 1.01; index_first 0.34 of GCC's
time). spills' keep_params derives its second 64-bit constant from the
first, `lea r9, [r9+2]`: 0.91 of clang's time, and 1.07 to 1.09 of GCC's
(1.11 in latency; 1.14 and 1.12 before), which also folds the +2 into a
three-part lea and writes c * 7 as c * 8 - c. across_call is as B2.4 left
it (clang folds a + 1 and a * 45 into a * 46 + 1, which the optimizer
does not see through a value read twice), 1.05 of clang's time in
throughput and 0.88 in latency.

**Bugs found on the way**, none of them in a function the tests shipped
before: a constant loaded first for all its readers could sit in rdx,
which a later div zeroed (tests/b5/inline's main, once main moved); a
block's loads of variables in memory could come among the registers'
values at its start and take the register of one after them (B2.5's own
loads first showed it; the leaves are now the registers' values, then the
loads); and a variant of a block that did not fit asked for the function
to be lowered again with fewer registers even where another variant fit,
which with the source's order competing sent tests/b4/chacha_state's
double_round through every retry until the compiler's data stack ran out.

**Symbols and debug information.** A function's symbol is `gg_<name>_<id>`
in the C and in the assembly (`gg_chacha_block_1`), and the files are
named so. goose-asm 0.4.0 is the default assembler on Linux, built by make
from its tag, with `-g -F dwarf --cfi`, and the tests and the bench build
with `--lines`: the binaries carry line tables into the Goose source and
unwind information for the assembly. The B2.5 report has a gdb backtrace
through an assembly function.

**Forms.** B2.5 adds no instruction form: with `--all` the 49 programs use
the same 147 forms as on B2.4 (difftest's `-forms`), each `allowed` in the
list. Forms at new places: `rol ax, 8` (wpS_rol_imm, as B1's narrow
rotates), `lea` of a register and a 32-bit displacement (wpS_lea), loads
and stores of stack slots at block edges (wpS_mov, through the heap layer's
RdM and WrM), calls of islands (wpS_callHe, through the callee's contract, as
any call of C). Graken's `asm_text_nasm` (572d501) reads all 1,533 files
of the 49 programs with `--all --lines` (scripts/nasm-read-check.sh with
READ_LINES=1), and its decoder reads every line of them the same as the
reader (scripts/nasm-bytes-check.sh with GRAKEN, 430 calls through their
relocations).

**goose-goose's own bounds checks.** goose check --claims (goose
v2026.7-109) proved 2,629 of goose-goose's 3,075 index checks on B2.5's
own branch (with B2.4's front end), where it proved 2,453 of 2,901 on
B2.4; the backend keeps 427 of 1,917, five fewer than the 432 of 1,754 it
kept, with B2.5's code in it. The layout's
blocks are `BlockId`s and the function's marks `upto` types, as the front
end's tables are typed; flow_residency keeps its per-variable and
per-block counts in the variables' and blocks' records, and a chosen
variable is one past it, as a Maybe's `past`. `checkfree` is not declared
on any function: goose-goose's own parser does not take it, so the
bootstrap would fail. The B2.5 report has the totals and what is left.

**The gate on B2.5.** Two consecutive full runs with each compiler, on
2a6ffe2 (`scripts/goose-goose-bench-remote.sh 2 '-wholeruns 15'`, CPU 5,
goose-asm 0.4.0); the final code is byte for byte what they timed but for
slices' window, arrays' far_pair and inline's gets, which are B2.4's code
again (the source's order competes only in loops); a confirmation run on
the final code, twice with each compiler (the B2.5 report's CONFIRM), times
them even with both compilers' code (window 0.91 and 1.00 of GCC's time)
and the whole programs within again. Of the 1,308 functions the backend
takes alone (`--leaves`), in the two runs:

| | clang 17.0.6 -O2 | GCC 14.1 -O2 |
|---|---|---|
| functions slower than their C by more than 5% | 1, 0 | 2, 2 |
| faster by more than 5% | 16, 13 | 70, 71 |
| whole-program gate (chacha20, fnv, mix; 3%) | all within | all within |

The slower: spills' across_call against clang in the first run (1.054 in
throughput, 1.047 in the second, 0.88 in latency; B2.4's code, at the
gate's line as on B2.4), spills' keep_params against GCC in both (1.09 and
1.07 in throughput, 1.11 in latency, where B2.4's code was 1.14 and 1.12),
and slices' window against GCC in latency in both (1.052, 1.056), with the
source's order, which then competed outside loops too; B2.4's order, back
since, timed 0.99 there. Step 0's target, no function slower than either
compiler's code in two consecutive runs, holds for tests/b1, tests/b2,
tests/b5 (B2.4's three slower shapes there now even), tests/bench and,
with window's order back, tests/b4; tests/b3 keeps keep_params and
across_call.

Whole programs as shipped, the median of 15 runs each, in the two runs:

| program | in assembly | clang: C | C and assembly | GCC: C | C and assembly |
|---|---|---|---|---|---|
| chacha20 | chacha_block, its six leaves | 19.40, 19.66 ms | 1.0009x, 1.0007x | 22.72, 22.76 ms | 0.889x, 0.887x |
| fnv | main, its two leaves | 61.41, 61.42 ms | 1.0012x, 1.0002x | 61.57, 61.67 ms | 0.9998x, 0.9996x |
| mix | main, its three leaves | 60.74, 60.51 ms | 1.0009x, 0.9991x | 60.58, 60.81 ms | 1.0013x, 0.9970x |

ChaCha20's block alone is 0.99 of clang's time and 0.93 of GCC's (175
instructions to 180 and 189); crowded's roomy 0.99 of clang's and 1.03 of
GCC's (66 to 66 and 73), which interleaves its three chains where ours
and clang's follow the source's order.

### B2.6: spills inside a block, constants, short loops, a scheduler

B2.6 deepens the backend where B2.5's report found it short of the C
compilers: crowded loops that spilled too much, loops that loaded their
64-bit constants each turn, short loops that clang unrolls and folds, and
an instruction order GCC finds. Each change was timed on the Linux box
(the B2.6 report has the runs).

**A loop's 64-bit constants in registers.** A constant no immediate holds
that an outermost loop's optimized blocks load as an operand each turn
(`mov r, imm64` before an imul, an add or a mask), its own or in the body
of a callee it inlines, is hoisted before the loop into a variable of its
own: the function is lowered again with it written there (flow.goose's
FlowWide, at most six a loop, the most loaded first), and the blocks
that load it read the variable instead. Such a variable takes a register
after every other variable, so no other register changes, or none, and
then the constant stays where it was. fnv's main loops in 7 instructions
(8 before), mix's in 40 (45), their constants held in registers as
clang's loops hold them; both stay at parity (their loops wait on one
chain each), and range_u32's unrolled loop keeps its two composed
constants in registers too.

**Spills inside a block.** A block that needs more registers than are
free no longer only sends its function to be lowered again with fewer
registers for its variables. In spill mode, where every register holds a
value read later, the register whose values are read furthest ahead is
stored to a spill slot after the variables' slots and the frame's areas,
and loaded back just before its next reader (x86.goose's spill_victim:
Belady's rule); a block's result or a call's argument still in a slot
moves from it after the registers' moves, and a cycle of moves with no
free register goes through a slot. Where a block did not fit, the
function is lowered with 14, 13 and 12 registers for its variables and
these spills, and the cheapest (its instructions weighted by their loops'
depth, 8 a level) is kept where it costs less than the old ways. Two
changes do most for crowd: a variable's load from its slot that one
+ - & | ^ * reads alone is that instruction's memory operand, as clang
reads a spilled word (`add edi, [rsp+32]`), and a shift count the
optimizer folds to a constant no longer keeps rcx for cl (an inlined
rotr's 32 - n). tests/b5/crowded's crowd loops in 54 instructions, 11 of
them touching slots (65 and 21 before; clang 52 and 8), 1.06 of clang's
time (1.15) and 0.87 of GCC's; tests/b4/chacha_state's chacha_block and
tests/b5/foreach's main now fit, with `--all`. The loop rule keeps crowd
in C still (its slot traffic is over a sixteenth of the loop), and counts
in-block spills as slots, as the stack-slot rule does.

**Short loops unrolled, affine steps folded.** A counted loop whose body
is short and straight (no break, continue or return, no loop, no element
or field, no call but one inlined straight) is unrolled 8 or 4 times, as clang lays it out: the remainder of
the count by the factor first, a turn at a time, then the factor's turns
at a time, each a counted loop counting down; a known remainder is
copies; not where the trips are known to be at most the factor (where
clang unrolls the loop whole with an exit after each copy, which this
lowering does not), few and known (unrolled whole) or 2^16 and more and
known. The optimizer composes the copies: a product by a constant of a
product by a constant is one product, a chain's term z + c counted k
times is z counted k times and k * c where z, or the w of z = w * m, is
another term or a product by a constant, and a product by a constant of
a sum read only there that holds a product by a constant gathers into
the sum's terms. So countdown's range_u32 turns eight steps of
`h * K + 1` into one imul and one add (8.6 times clang's time before,
0.97 now), and kernels' const_trip, sixteen turns of `s * 31 + i`
unrolled whole, is an imul and an add (45 instructions before), as clang
writes both.

The loop rule takes an unrolled loop as one loop of its two: it moves
where its copies fold (the unrolled turns no more than twice the
remainder's instructions), its trips unknown and its binding 32 or 64
bits wide. Timed with the rule's size condition lifted (`--x=2048`), 16
of the 25 of B2.5's 27 short loops that ran are even with clang's code or
faster now, where 19 of 27 were slower; those the new condition takes
are range_u32 (0.97 of clang's time, 0.11 of GCC's), regs' fib_pair
(0.95, 0.30) and swap2 (0.99, 0.76). Those it leaves in C were slower
than clang's: those whose
copies do not fold (countdown's range_i64 1.07), of known trips
(big_const 2.6, five composed turns where clang folds all forty;
kernels' reverse_bits 1.25) or narrow (loops' for_u16 1.12); and loops'
for_i32 and regs' rcx_loop, which timed 1.58 and 1.14 unrolled, are not
unrolled any more, their trips known to be at most 8 (clang unrolls them
whole). And across_call folds `p + 9t` of p = a + 1 and t = 5a into
`46a + 1`, as clang does: 23 instructions where it took 25, 0.97 and 0.99
of clang's time in the gate's two runs (1.04 at the baseline).

**A list scheduler and a machine model.** Order 6 (optimize.goose's
list_schedule) places a block's values cycle by cycle, four a cycle,
each once its operands are done, the one with the longest path of
latencies to the block's end first, a branch's condition last; so
independent chains interleave. Its 48 variants compete in a loop's
blocks of no memory operation and no division, and win a tie with the
variant chosen so far (as long, as cache-friendly) where a model of the
i7-8700's core has them done sooner: four µops allocated a cycle, each to
its least loaded port as uiCA models Skylake (0, 1, 5 and 6 for integer
operations; 0 and 6 for shifts and rotates; 1 for imul), each port
starting its oldest ready µop, uiCA's latencies (x86.goose's
model_estimate). crowded's roomy interleaves its three chains as GCC
does, 32 instructions as before: 0.96 of clang's time and 1.00 of GCC's,
where it was 0.98 and 1.03.

**keep_params** stays 1.03 to 1.09 of GCC's time in throughput and 1.10
to 1.11 in latency, as on B2.5 (1.09 and 1.11): GCC folds its sum's constant into a lea of three
parts and adds c * 7 as c * 8 - c into the sum, two instructions fewer;
the backend avoids three-part leas and computes 7c beside the products it
waits on (B2.2's timing of mul's sum_i16).

**Forms.** B2.6 adds two forms, `imull m32,r32` and `imulq m64,r64` (a
slot's load in a product, tests/b5/crowded's flat and memcalls' by_wide
with `--all`), both `allowed`, stepped by X86WP's wpS_imul2 as the
register forms are; difftest's form check took `imul r, m` for
`imul r, imm` and refused it. Spill slots are loads and stores of
`[rsp+n]` (wpS_mov), and memory operands of add, sub, and, or and xor
from `[rsp+n]` are B2.3's forms at a new address. Graken's reader
(572d501) reads all 1,535 files of the 49 programs with `--all --lines`,
and its decoder every instruction line of them as the reader does, at
nasm's default and at -O0 (30,142 lines, 436 calls and tail jumps
through their relocations).

**goose-goose's own bounds checks.** goose check --claims (goose
v2026.7-109) keeps 444 of the whole compiler's 4,316 index checks on
B2.6 (on F3's front end, which keeps 446 of 4,124; 446 of 3,723 on B2.5
with F2's): the backend keeps 425 of 2,138 where it kept 427 of 1,946.
B2.6's code indexes its tables so that goose proves its checks (the list
scheduler's state one array of records, values named by their ValueId;
blocks, variables, spill slots and model entries guarded where the
analysis cannot see the bound), and two checks B2.5's code kept are
proven now. Its divisions, index conversions and resizes keep no more
than F3's (13, 44 and 33).

**The gate on B2.6.** Two consecutive full runs with each compiler on the
Linux box (`scripts/goose-goose-bench-remote.sh 2 '-wholeruns 15'`, CPU 5,
goose-asm 0.4.0), on B2.6's code before it was rebased onto F3's front
end and onto goose-asm's default. The rebased code writes the same
assembly: 0 of 1,534 functions differ with `--all`. Of the 1,311 functions
the backend takes alone (`--leaves`):

| | clang 17.0.6 -O2 | GCC 14.1 -O2 |
|---|---|---|
| functions slower than their C by more than 5% | 0, 0 (0 at the baseline, fe-on-b25, the same morning) | 1, 1 (1) |
| faster by more than 5% | 15, 15 (16) | 75, 75 (69) |
| whole-program gate (chacha20, fnv, mix; 3%) | all within | all within |

The one slower is keep_params against GCC (1.087/1.099 and 1.030/1.107,
1.090/1.111 at the baseline). Only seven functions' code differs from the
baseline's with `--leaves`: fnv's and mix's main (in the whole programs
below) and these five, against their C (throughput/latency; the
baseline's in parentheses):

| function | clang 17 | GCC 14.1 |
|---|---|---|
| crowded's roomy | 0.960/0.955, 0.958/0.969 (0.982/0.995) | 1.003/1.007, 1.006/1.004 (1.025/1.028) |
| spills' across_call | 0.965/0.825, 0.989/0.826 (1.035/0.880) | 0.912/0.842, 0.920/0.862 (0.916/0.885) |
| countdown's range_u32 (new) | 0.966/0.939, 0.964/0.934 | 0.112/0.125, 0.115/0.124 |
| regs' fib_pair (new) | 0.947/0.995, 0.954/1.013 | 0.303/0.339, 0.300/0.332 |
| regs' swap2 (new) | 0.984/0.987, 0.993/0.985 | 0.757/0.749, 0.754/0.756 |

Whole programs as shipped, the median of 15 runs each, in the two runs:

| program | in assembly | clang: C | C and assembly | GCC: C | C and assembly |
|---|---|---|---|---|---|
| chacha20 | chacha_block, its six leaves | 19.73, 19.72 ms | 0.9974x, 1.0000x | 23.76, 23.02 ms | 0.890x, 0.893x |
| fnv | main, its two leaves | 61.52, 62.02 ms | 1.0014x, 0.9958x | 65.47, 63.51 ms | 0.9861x, 1.0042x |
| mix | main, its three leaves | 60.69, 60.69 ms | 0.9943x, 0.9976x | 63.91, 62.62 ms | 0.9972x, 0.9915x |

## The front end

goose-goose reads a program as goose does: the root file and every module it
imports, resolved as goose resolves them (goose's docs/packages.md). A
package is declared by the root file, `import crypto from "../..";`, and its
modules imported by name, `import crypto.bignum.sha256;`; inside a package a
naked import resolves against the package's root first, then a declared
package, then the standard library, and a sourced import is a requirement
the root must have declared. A git source (`owner/repo@ref`) is the
directory goose fetches it into under GOOSE_HOME; goose-goose fetches
nothing. The standard library is goose's own Goose source, as goose compiles
it: `import std;` reads std.goose from GOOSE_STDLIB (the make targets set it
to the host goose's standard library). The program's own package is checked
whole, as goose checks it; the standard library's and the declared
packages' functions are checked where the program uses them. Checked
whole, every module of the standard library passes now, goose v2026.6's
and 55c1b442's, but json (optional and relative references; enums in
55c1b442's) and regex (enums); the libraries stay checked where used, as
decided with F5.

The lexer's number scanning and the parser's statement and declaration
dispatch, with the forms goose_in_goose did not parse (several assignment
targets, defer, const for, const if and const assert, a struct literal's
`..`, typed for binders, several match patterns, `i64 N` generic
parameters, extern blocks, namespace aliases, ...), and the cache directory
of git sources are ported from [hiss](https://github.com/Lemon4ksan/hiss)
6077184 (see NOTICE), re-expressed in goose-goose's own syntax tree and
tables. Types, generic arguments, precedence and the qualifiers' order and
rules stay goose-goose's own, since hiss keeps types as text and accepts
more than goose there. All of goose's standard library parses, and every
file of goose-crypto that goose accepts.

goose-goose accepts what goose accepts, or refuses it as its own limit: a
form it parses and does not compile yet is "not supported by goose-goose
yet: X" (defer, match, enums, optional references, long-distance
returns, ...), never a language error goose would not give; goose's
rejection tests in make goosetests are the check. Default parameter values,
a literal's `..`, function qualifiers (deprecated, inline, simd, pure, with
goose's rules for them), digit separators and a byte-order mark compile;
floats print as goose prints them (the shortest digits that read back, an
f32 by its own); default<T>() applies declared field defaults, which it
zeroed.

Since F2 (tests/f2) the front end also compiles:

- **Limited arrays** of a static capacity, `T[..k]` (spec 3.3, 5.3):
  fixed-size, the smallest length field that holds k, then k slots, inline
  (spec C.2); built from literals (which must fit), fills, strings, other
  arrays and slices (checked as the program runs); push, append, resize,
  clear and pop in place, anywhere; fields, elements, parameters, results.
- **Variable arrays**, `T[]`, `T[u8]` to `T[u64]` and `T[varint]`: a value
  is its header with its elements on a data stack (spec C.3), as a
  resizable array's, its length checked against its field's range. Arrays
  of variable-size elements and `T[..]` are not supported yet.
- **Several results** (spec 7.1), to the checker and the backends a struct
  of one field for each: `return a, b`, `return f()` forwarding them, `let
  a, b = f();`, `x, y[i] = f();`, the first result where a call is a value,
  goose's count errors; results that are not fixed-size beside others,
  which need a destination each, are not supported yet. The backend takes
  such functions as it takes struct results (tests/f2/results: 9 functions
  in assembly, matching their C on random calls).
- **embed_file** and **bytes_of** (spec 12); goose's numbers (spec 3.1,
  6.3): integers becoming floats implicitly, floats becoming integers by a
  cast as goose defines it, float literals and untyped float `let`s
  adapting to the type they are wanted at, constant integer expressions
  folded as goose folds them, named constants adapting; parameters and
  results generic over constness (spec 9.5); a user's `format(out, v)`
  rendering its type wherever print, str and format meet it (spec 3.7).
- **The C layer**: a prototype for each extern function called, and the
  runtime's own definitions of what std, os and math name as externs (bit
  operations, float bits, math, time, randomness, standard input, files).

Since F3 (tests/f3) the front end also compiles:

- **Several results, one not fixed-size** (`-> u8[>..], bool`; spec 7.1):
  each such result is built where it goes, as goose builds it at a
  destination of its own: the C passes a gg_reference for each, and the
  results' struct holds the fixed results and those references. A binding
  of several names gives each its name's storage, which the call builds in
  place; `return f()` passes the caller's destinations on; a value, a
  statement and a target of several have arrays of their own. The backend
  declines such functions and their callers.
- **Whole assignment of a local resizable array** (spec 4.4): emptied, then
  built in place from a fresh value, a copy, a fixed-size value or one of
  several results; goose's errors where the value uses the array (by name,
  a reference or a holder that may refer to it, a nested function it calls,
  a call into a cycle still being checked); a value that may exit partway
  is built apart, so the exit leaves the array empty. A global's, a
  reference's or a field's is not supported yet.
- **A constructed array appended** (spec 4.2), which nothing in the value
  may grow, shrink or assign meanwhile (goose's errors for a builtin that
  does), reads of the array allowed; built apart, then added.
- **const for** over `[constants]` and `types<...>` (spec 6.5), expanded
  where it is checked, with goose's errors for its source, a break or
  continue crossing it and its node limit; fields<T> and variants<E> are
  not supported yet.
- **Typed for binders**, `for i: u8 in 0..256` (spec 6.5), and an array's
  typed index binder; a `block` whose value no break leaves; a global of a
  type and no initializer, its type's default value (spec 11.1); named
  initializers out of declaration order where goose allows it (spec 4.2);
  a local declared again in its scope, its initializer reading the name it
  hides; `distinct` parameters (goose 55c1b442's), checked at every call,
  a store of a view during such a call not supported yet.
- **The runtime's OS functions** as goose's runtime has them (std's
  shortest float digits, stdin's lines, files, atomic writes, and the
  directories os declares and it lacked); tests/f3/runtime_os.

Language errors goose would not give are gone where these showed them: a
view's life ends at its last use, as goose's does (spec 5.1, 5.2), so a
shrink is refused only where control after it reads a view of the array
before the view's block ends, in goose's words where the view is of the
array itself, as not supported yet where this checker's roots or holders
cannot tell; a typed for binder, `in?`, and const for and const if in a
match or a struct literal parse ("expected identifier"); an if whose other
branch exits keeps its constant's adaptability; a literal shift compared
adapts; an enum's name used as a value is refused as enums are. An
assignment to a local declared without a value is refused as not supported
yet (definite assignment), where it said "read before initialization". A
popped reference now points where its array's elements did, and the check
that no nonfixed value is live across a call into a cycle finds the call
graph's cycles once (Tarjan's components: 13 s where it took minutes).

goose's rejection tests of the new constructs showed checks goose-goose
lacked whatever the array, which the refusal of limited arrays had hidden:
a shrink now sees a view of a part of an element; a view stored in a field
is held by the value the field is part of; what is stored from one
variable into another follows the first; a loop body is checked again
where its first pass changed what an outer variable views, and a nested
function where a variable it captures changed; a reference to a slice
variable refers to its slot; a loop's copy of an element and a field of a
const type are read-only; a slice variable keeps its first binding's
depth; a for loop's slice is live for its body; a nonfixed temporary may
not be live across a call into a recursive cycle; byte views count
against the array they view exactly; and a user's format is checked as
writable as what it is given, its shrinks at the call. A scope's symbols
are chained, so that a lookup walks its own scope's (checking ed25519's
test took 47 s, and takes 1.1).

Since F4 (tests/f4) the front end also compiles:

- **Function values** (spec 7.6): a block literal or a function's name,
  a call's last arguments, bound in order to the generic parameters its
  arguments leave unbound, as a type of their own that keys the instance;
  values passed on, named functions keeping their defaults, `it`, typed
  and untyped block parameters, a block's constant adapting where the
  call's value goes. Each specialization has an env symbol for each
  value, a hidden parameter holding the frame the value reaches its
  variables through, named as the parameter. A block's call is an
  instance, a function of its own whose names resolve where the block is
  written, whose function's frame is its parent; a return in a block
  leaves the named function it is written in, its value that function's
  result, each call in between returning at once (gg_unwind names the
  frame). The backend declines what uses them. std's HOFs (format_uint's
  each_rev, all, any, count) compile.
- **Definite assignment** (spec 4.4) as goose's flow has it: a local
  declared without a value is assigned on every path before it is read,
  a `let` once, through branches, && and ||, loops (their bodies checked
  again from their heads widened by a turn), blocks, breaks, continues,
  returns, nested functions and blocks called, calls that never return,
  recursive cycles. Filling one part by part is not supported yet.
- **Whole assignment** of a global's array, the one a reference refers
  to, a root struct's field and a captured local (spec 4.4), with goose's
  errors for a value that uses the array, through any function it calls
  where the array may be any of its type; a constructed array appended to
  a root struct's field.
- **const for over fields<T>** (spec 6.5), a field's name, accessor and
  read type; variants<E> needs enums, which goose-goose does not check
  yet. A global's `.len` and a limited array's `.cap` in a constant
  expression, where its declaration fixes it (spec 3.3); a string literal
  making a fixed byte array of its length.

goose's rejection tests of these showed checks goose-goose lacked
whatever the construct: a call into a recursive cycle whose result not
fixed in size lands in a temporary; a thread_fn called; a reference
parameter bound to a slot in read-only storage; a generic call's
arguments, which a loop's second pass did not check again; a field of a
const type assigned whole; .= on a const reference; a block-like
expression as an operand or followed by an operator (`10 + block { 5 }`,
which goose's parser refuses); an if of arrays of other lengths. A copy
of an element that is a view points where the elements do (spec 9.2), so
goose-crypto's vector tests that assign a buffer while reading lines no
longer stop at a shrink. A temporary array (print's, str's, a call's
value) is opened empty each time it is made: a loop of many turns grew
its stack until the function returned.

A call finds its specialization by a hash of its function and of what its
arguments give (a function nested in another walks its own); the global
scope's symbols are bucketed by name; Tarjan's components walk each
function's calls; and specializations whose C is the same (those of a
function for arguments of other provenance, whose calls are alike) share
one C function (share_specializations). goose-crypto's hash_vectors
compiles in 0.4 s, where checking it took 12 and writing its 157 MB of C
45 more, and its C is 1.7 MB; slhdsa_vectors, of 67,692
specializations, compiles in 2.6 s.

Since F5 (tests/f5) the front end also compiles:

- **goose's C at the extern boundary** (goose's docs/packages.md, spec
  7.10), so that C written for goose's C works with goose-goose's:
  - each package's sidecar (`<name>.build` beside its entry, the
    program's beside its root file) is read as goose reads it, its keys,
    their `_windows`, `_linux` and `_macos` suffixes and goose's errors;
  - the C names the types an extern fn's signature reaches as goose's C
    does: `gs_i16` to `gs_f64` and `GS_ALIGN1`, `GS_PURE`, `gs_rhdr`,
    `gs_rref` and `gs_pref` (goose.h's guard set), slices `sl_u8`,
    `sl_u32`, ..., references `r_u64`, ..., and the structs and arrays
    themselves, which goose-goose's own C then names so too
    (`cpkg_Pair_g4` with `lo_g` and `hi_g`, `a4_u32` with `e`, `l8_u8`),
    so that a header and the program read one C type; also those of an
    extern no call reaches, where they are plain;
  - the packages' `c_headers` are included where goose includes them,
    after the types and before the extern prototypes, the program's
    sidecar's first, a platform's own under its test (`#if
    defined(_WIN32)`, ...); each is written relative to the C file where
    goose-goose can tell (both paths relative, or the header under the C
    file's directory: goose resolves symbolic links, as macOS's /tmp, and
    goose-goose cannot), else as it was resolved;
  - the prototypes are goose's (const dropped, `GS_PURE`), and each
    argument is passed as goose passes it: a reference as goose's pointer
    type, a slice as goose's slice struct, a scalar, a struct or an array
    as it is. The runtime's own externs (std, os, math) keep
    goose-goose's C;
  - `-o out.c --native FILE` writes the native parts the program needs,
    as goose's NativePackagesUsed finds them: its own sidecar's
    `c_sources`, `c_include`, `c_defines`, `c_flags_cc`, `c_flags_msvc`
    and `c_libs`, and those of each package an extern it calls is
    declared in, a `package NAME ROOT` line before each package's, one
    key and entry a line, the platform suffixes kept. difftest,
    goosetests and cryptotests compile each source as goose does (its
    includes, defines and gcc/clang flags, `-fPIC` off Windows, this
    platform's suffixed lists) and link the objects and libraries.

  goose-crypto's 22 unit tests that compiled and did not link (their
  calls of cpu.h's `gslc_*`) now link and run as with goose. Not
  supported yet: a resizable array's reference (`T[>..]&`) crossing to C,
  which C grows on goose's runtime's data stacks (goose.h); a
  `cmake_target`; an extern block's library (`dylibs`).
- **Structs with a resizable tail** (spec 3.4: an ordinary struct owns
  at most one resizable, on its tail), goose-crypto's `BigInt { neg:
  bool, mag: u32[>..] }`, represented as goose's C represents them (spec
  C.2): a frame object, the fixed fields and then the tail's header
  `{ base, len }` (or the tail's own frame object), packed, held where a
  fixed value is, the tail's elements alone on a data stack, a reference
  to it fat as an array's. It is built in place, bound by reference
  unless copied, moved by return, passed by value with its stack, built
  where its caller wants it as a result (one of several among them),
  assigned whole (its tail too, through a reference or in a local),
  grown through a reference to it or to its tail; a copy copies the fixed
  fields and appends the tail's elements, so that it shares nothing with
  the source. A resizable field elsewhere is refused in goose's words; a
  variable-size field is not supported yet, nor comparing two such
  structs, which goose's C refuses too. The assembly backend refuses
  these types, so every function that uses one (their size class is not
  fixed). goose's rejection tests of this shape are refused as goose
  refuses them: what a whole assignment of a tail may not use, by type
  (spec 4.4); shrinks and stores through a merged reference reaching
  every variable holding such a struct; holders read out of a struct
  whose tail is a grow-shrink array (spec 5.2); a part of an own local
  returned (`return copy(f.marks)`); a format taking one by value; an
  index type naming an ordinary struct's field.
- **A resizable array passed by value** grows on the stack it was built
  on, which the callee is given with it, as goose passes it: the callee
  grew it on a stack of its own, where its elements were not (reading
  them back read zeros, and a pop could fail with "cannot commit data
  stack"; tests/f5/by_value).
- **What goose-crypto's bignum met past BigInt**: `.=` in generic code on
  a location that is not a reference assigns as `=` does (std's
  `copy_from`; not in a block written elsewhere); a value with no view in
  it, read from a grow-shrink array, stored in a container; a shrinking
  call as a condition (under `!`, the left operand of an operator, either
  side of && and ||) or as a push statement's argument; a recursive call
  given provenance from outside the recursion making a specialization of
  its own (bignum's `format_rec`); a `let` slice of integers whose slot
  its function never refers to settled for the shrink rule (bignum's
  `parse_rec`); a tail assigned from a value reading the struct's flat
  fields (`s.hash = f(s.salt)`); initializers out of declaration order
  where the later ones are literals free of effects (tls's `new_conn`); a
  name a qualified declaration's namespace lacks resolved in its file's
  (`fn bignum_detail::f` and bignum's `EcPoint`), as goose resolves it.

An extern of thousands of specializations (one for each provenance it is
given) is decided once: slhdsa_vectors writes its C in 4 s, as before.

The front end keeps the bounds checks goose proves at what they were:
`goose check --claims src/main.goose` keeps 448 of the whole compiler's
3,549 index checks with B2.4's backend, as many as before F2 (of 3,157),
and 446 of 3,723 with B2.5's, with F3's front end 446 of 4,124 (444 of
4,316 with B2.6's backend), and with F4's front end on B2.6's backend 444
of 4,879, and with F5's 444 of 5,076 (its new code takes ids through
the_token, the_edge, the_spec and the_field, whose index types need no
check, and guards the sidecar's scanner's reads); in the checker, types,
generics and render files none, in the parser F1's two.

## goose's test suite

`make goosetests` runs goose's own test programs (goose.git's `test/`, at
`GOOSE_TESTS`, default `../goose.git/test`) through stage 1. Each program
goose-goose accepts is built through its C and run, and its output and exit
status are compared with goose's in `test/expected`; where the backend takes
some of its functions, it is built again with their `.asm` files and compared
the same way, on x86-64 Linux and on an Intel Mac (Apple silicon takes the
C path alone, and the baseline's `asm` lines are not checked there). Each
of goose's rejection tests (`errors/`, `errors_tc/`) must fail `--check`.
tests/goosetests.go prints the outcomes by folder and why programs are
rejected, writes build/goosetests/results.tsv, and fails if anything in
tests/goosetests.baseline is lost; `-update` rewrites it.

At goose 7c8d016b, which tests/goosetests.baseline records since F4,
goose-goose accepts 136 of the 1,073 programs that run, matches goose's
output on 129 (45 of them also with assembly, 71 functions) and accepts
58 of the 2,773 rejection tests with F5's front end. F5 adds
codegen/global_tail_alias, storage/resizable_assign_holder_tail_empties
and optimizer/struct_ref_lengths (structs with a resizable tail),
codegen/large_struct_args (also through assembly, one function) and
codegen/stack_alias_params (by-value parameters on their own stacks),
lifetimes/growshrink_elems_stores, lifetimes/shrink_local_dot_only,
codegen/discarded_resizable_bounds, optimizer/basecase_argument_lifetime
and optimizer/bce_shrinking_condition; and accepts no rejection test
more, 19 of which the frame objects and the walls behind them first let
through. With F4's front end it accepted 126, matched 119 (44 also with
assembly, 70 functions) and accepted 58. At goose 55c1b442 (v2026.7-109) it
accepts 123 of the 1,035 programs, matches 116 (42 also with assembly,
67 functions) and accepts 58 of the 2,663 rejection tests with F4's front
end; with F3's it accepted 107, matched 101 (36 also with assembly, 58
functions) and accepted 62; with
F2's front end it accepted 91 and matched 85 (35 also with assembly, 57
functions, on B2.5's backend: 28 and 46 on B2.4's, 18 and 38 with B2.5's
backend on B2.4's front end); before F2 it accepted 60, matched 53 (17 with
assembly, 31 functions) and accepted 90 rejection tests. A program's output is compared, as goose's runner
compares it, without the newlines at its end. Before the front end's growth it accepted 54,
matched 46 and accepted 98: the growth added floats printed as goose prints
them, digit separators, the byte-order mark and deprecated, among others,
and refuses eight rejection tests more. Of the 46, nine also matched with
assembly (19 functions; four and nine before B2.1, which adds
codegen/narrow_shift_sign and optimizer/reassoc_discarded_value; B2.2
adds none, with `-ggflags --all` or without; B2.3 adds
syntax/namespaces_lib, typing/let_contents, a third function of
typing/nested_call_depth and optimizer/bce_slice_always_aborts, whose
assembly path prints the C path's panic, which differs from goose's
wording). The commonest reasons it rejects a
program (at 7c8d016b) are an import of goose's standard library (239:
goosetests gives stage 1 no GOOSE_STDLIB), relative and optional
references (110), enums (52), struct fields of variable size (34; 56
before F5 took those with a resizable tail),
root structs other than a global's literal (28), long-distance returns
(21), match (17), arrays of variable-size elements (18) and goose's
builtins it lacks (threads, queues, pools); no program is refused for
block arguments, and none with a language error of the kinds F3 and F4
removed. Since B2.4 make goosetests builds with
`--all`, as make difftest does: goose's test programs call their functions
from main, once each, and main's C would inline them, so B2.4's callers
rule ships none of them. With `--all` 15 programs match through assembly,
30 functions (with `--leaves`, the 9 programs and 19 functions above); 17
and 31 since the front end's growth. B2.5 adds codegen/narrow_shift_sign's
and optimizer/reassoc_discarded_value's third and fifth functions,
optimizer/dividend_order's divide, and optimizer/basecase_copied_shrink's
and tre_trailing_abort's `main`, which moves with its prints as islands;
with F2's front end too, also codegen/byte_run_equality,
optimizer/negate_minimum_expression, syntax/numeric_separators,
typing/extern_symbol_deprecated and a third function of
optimizer/bce_inlined_early_return: 35 programs, 57 functions, and nothing
either baseline held is lost.

## goose-crypto

`make cryptotests` runs every .goose file of goose-crypto (`GOOSE_CRYPTO`,
default `../goose-crypto.git`, which it only reads) through stage 1, layer by
layer, and fails if a file passes fewer layers than tests/cryptotests.baseline
says or if goose-goose accepts a file goose rejects. Each file is first
checked by goose (`goose check`), whose verdict is the yardstick; then
`--parse` (the file and every module it imports, std and the package's
included), `--check`, for a program its C compiled by the C compiler, and for
a unit test (a file of a library's test/, as goose-crypto's `make test` runs
them) a run against goose run's output and exit status.

At goose-crypto 03ddabd (v1.0.0), with goose v2026.6's standard library:

| layer | before F1 | F1 | F2 | F3 | F4 | F5 |
|---|---|---|---|---|---|---|
| files goose accepts | 177 of 231 | 177 of 231 | 177 of 231 | 177 of 231 | 177 of 231 | 177 of 231 |
| parse | 2 | 177 | 177 | 177 | 177 | 177 |
| check | 0 | 14 | 28 | 37 | 58 | 90 |
| C compiles | 0 of 156 programs | 0 of 156 | 12 of 156 | 19 of 156 | 42 of 156 | 74 of 156 |
| unit tests run as with goose | 0 of 84 | 0 of 84 | 3 of 84 | 4 of 84 | 4 of 84 | 44 of 84 |

(goose rejects 54 library modules below the package root checked alone, as
their imports of sibling modules find nothing; goose-goose rejects them too.)
At F1 the files that checked were crypto.goose, bignum/test/kmac_vectors.goose
and twelve self-contained bignum modules. F2 adds blake2, blowfish and cpu,
ten unit tests and an example; the unit tests kmac_vectors, sha3_sponge
and mlkem_arith run as with goose, through goose-goose's C and runtime
alone. The C of eight more compiles and does not link: they call
goose-crypto's cpu.c (`gslc_*`), C written to goose's C ABI, whose types
goose-goose's C does not share. F3 adds asn1/test/ber, which runs as with
goose, and ccm, chacha20, hash_edge, keywrap, mlkem and modes vectors,
whose C compiles (and links not, cpu.c again); hash_vectors and
kdf_vectors check, and their C, of some 30,000 specializations, takes
stage 1 or the C compiler more than the minute cryptotests allows each
step under load, as hash_edge's 51 MB of C can (its C layer and their
check are left out of the baseline). F4 adds 24 files whose C compiles:
those that stopped at block arguments (std's format_uint, `all` and its
kind: aes, gcm, x25519_rfc, x448_rfc and xcrypto vectors, 15 examples),
slhdsa_vectors, which a shrink stopped, and hash_vectors, kdf_vectors and
hash_edge, whose C is 1.7 MB where it was up to 157 MB
(share_specializations), within the minute; the unit tests among them
link not, cpu.c again.
F5 (the F5 column, on the Linux box with clang 17 and GCC 14.1 alike, a
minute for each step) links those unit tests: goose-goose's C includes
cpu.h as goose's does, written against goose's types, and links cpu.c and
roots.c from the package's sidecar; every unit test whose C compiles now
runs as with goose. And bignum's BigInt, a struct with a resizable tail,
compiles as goose's frame object, with the walls behind it (format_rec's
and parse_rec's scratch slices, std's copy_from, password_hash's whole
tail, tls's initializer order, ec.goose's namespaces): bignum's BigInt,
DSA, FFDH, ML-DSA, Ed25519 and Ed448 vectors, its X25519 and X448 field,
Montgomery and constant-time tests, three of tls's (openssl_interop,
record_api, rfc8448), ssh's sftp and x509's constraints_api run as with
goose too, as do rsa_api and rsa_vectors (some 48,000 specializations)
where a step may take more than the minute: on the box's four CPUs their
check takes longer (on an Apple M1, given 15 minutes a step, the F5
column reads 92, 76 and 46).
Every file that stops at the check stops at a construct goose-goose does
not support yet, by files: a generic struct's literal without type
arguments (61: bignum/ec.goose's `FCurve { p: z, ... }`, which ec_vectors,
the curves and everything over them import; inferring them makes
ec.goose's specializations by provenance grow past 110,000 and the
checker's tables past their data stacks, so they wait for specializations
shared while checking), arrays of variable-size elements (20: asn1.goose's
and x509's sequences, which the asn1, x509 and tls tests reach), a shrink
through a root the checker cannot tell (3: bignum, ssh and tls checked
alone, at bignum's mag_add) and a call that shrinks within a larger
expression (1, shamir_vectors).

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
   - **B2.4 call trees** (done, but no loop moves): goose-goose's own
     inlining of the callees the C would inline, so that moving a tree
     costs no call the C compiler would not make, and the callers rule;
     calls with memory arguments and results (both struct classes), tail
     calls, local arrays, global constants, `for x in` over slices and
     arrays, unrolling, combined loads, dead stores; ChaCha20's block and
     its quarter rounds wholly in assembly (with `--all`: 4% slower than
     clang's code, the whole program 1.4% to 3.5%; 2% and 9% faster than
     GCC's); a whole-program gate, C and assembly at least as fast as C
     alone (chacha20, fnv, mix). Tests: tests/b5. Open from it: loops
     (every loop stays in C: the allocator's moves and slots lose to
     clang's), mutable globals (a form Graken's reader takes), and the
     loops clang vectorizes (B4).
   - **B2.5 registers for loops** (done): loads and copies into their
     variables' registers, the source's order competing, per-block places
     of a crowded loop's variables as clang spills them; the loop rule per
     function; `main` in assembly, its prints islands of C; the five slower
     shapes (four of them); symbols from Goose names; goose-asm 0.4.0 with
     line tables and unwind information. chacha20, fnv and mix ship their
     hot code in assembly and run as fast as their C or faster, with clang
     and with GCC: the condition B3 waited for.
   - **B2.6 depth** (done): spills inside a block and a slot read as a
     memory operand; loops' 64-bit constants in registers; short counted
     loops unrolled and affine steps folded, those whose copies fold
     moving; a list scheduler with a model of the core for loop blocks;
     across_call folded as clang folds it. Open from it: crowd's choice of
     slot variables (clang keeps three words in slots, it keeps five),
     closed forms of known trips and loops of few trips unrolled whole,
     keep_params against GCC, and the scheduler outside loop blocks.
3. **B3:** goose-goose compiles its own tests, then itself, through the
   assembly backend. With `--all` B2.6 takes 1,535 functions of the
   tests, main in 14 programs among them; what stays in C is main in 35
   (global variables in 22, constructs the lowering does not take in 8,
   prints of strings or memory in 4, a local's type in one), 28 other
   functions of global variables (most of them the tests' next_random),
   three of a local's type it does not take, and a nested function;
   tests/b4/chacha_state's chacha_block (eight quarter rounds over memory
   in one block), which did not fit the registers, does since B2.6.
4. **B4:** a real register allocator and IR optimizations, and AArch64.

## License

Apache 2.0: see LICENSE and NOTICE.
