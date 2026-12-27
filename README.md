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
make difftest           # tests/b1 through goose run, goose-goose's C, and its C with assembly
make clean
```

The host compiler is `GOOSE` (default `goose` on the PATH), the C compiler
`CC` (default `cc`), and `GO` runs tests/difftest.go. The compiler itself:

```bash
build/stage1 [--tokens | --parse | --check | -o output.c [-s asmdir]] input.goose
```

With `-s asmdir` (a directory that exists), each function the x86-64
backend takes (src/lower.goose, src/x86.goose) is written as
`asmdir/gg_function_<id>.s`, in the form Doppio's AsmRead reads, and the C
declares it `extern` instead of defining it. So far that is a function of
up to five integer parameters that returns an integer, and whose body is
`let` and `var` bindings and a return, of `+ - * & | ^ << >>`, unary `-`
and `~`, and casts; it must also fit in the registers the caller saves.
difftest links those files as ELF on Linux x86-64 and as Mach-O, run under
Rosetta, on macOS.

## Plan

1. Straight-line integer functions (`sum_sq`, ChaCha20's quarter round and
   block) through a new backend: a small IR, instruction selection for
   x86-64 SysV and AArch64, stack-slot registers, `.S` output assembled and
   linked by the system tools. Differential tests against the C backend, and
   the output proved over Kraken in Lean against hiss's translation of the
   source.
2. Control flow, calls, the full ABI, slices and structs.
3. goose-goose compiles its own tests, then itself, through the assembly
   backend.
4. A real register allocator and IR optimizations, measured against clang.

## License

Apache 2.0: see LICENSE and NOTICE.
