# goose-goose's build and bootstrap. `make` builds stage 1 with the host
# goose; `make bootstrap` builds stages 2 and 3 from goose-goose's own C
# output, checks that they emit identical C, and has stage 2 check its own
# sources. The generated compilers need a 64 MiB stack, as goose's own test
# runner gives them: a link flag on macOS, a raised soft limit elsewhere.
# `make difftest` runs tests/b1, tests/bench, tests/b2, tests/b3, tests/b4 and tests/b5 through the host goose,
# stage 1's C, and stage 1's C with its assembly (tests/difftest.go, with
# Go). `make goosetests` runs goose's own test suite (GOOSE_TESTS,
# goose.git's test/) through stage 1 against tests/goosetests.baseline
# (tests/goosetests.go). `make cryptotests` runs every file of goose-crypto
# (GOOSE_CRYPTO, its checkout) through stage 1, layer by layer, against
# tests/cryptotests.baseline (tests/cryptotests.go). `make frontend` runs
# the front end's tests, tests/f1 to tests/f5, through goose run and stage 1's C
# (GOOSE_HOME at tests/f3/home, whose pkg/ holds a git source's checkout).
# The tests' tools link the native parts stage 1 writes (-o p.c --native
# FILE: the packages' sidecars' c_sources, compiled with their c_include,
# c_defines and c_flags_cc, and their c_libs), as goose links them.
# `make bench` times each function in assembly against its C version, and
# fails if one is slower beyond the noise; it also times the whole programs
# both ways (tests/bench.go; BENCH_FLAGS, e.g. -cpu 3 or -report-only).
#
# The backend writes NASM text, which ASM assembles: goose-asm, the default
# everywhere (GOOSE_ASM, its binary, by default build/goose-asm, which make
# builds from goose-asm's GOOSE_ASM_VERSION, v1.0.0, cloned from
# GOOSE_ASM_GIT), with DWARF line tables (-g -F dwarf) and unwind
# information (--cfi): as ELF on Linux, and on an Intel Mac as Mach-O (-asm
# macho), where global symbols take a leading underscore and the C links it
# for x86-64. Apple silicon runs no x86-64 code: there difftest and
# goosetests take the C path alone (-asm none), bench times nothing and no
# assembler is built; its own assembly comes with the AArch64 backend.
# ASM=nasm (NASM, its binary) is an opt-in on either Mac (on Apple silicon
# it runs under Rosetta), writing the same objects without unwind
# information; nothing needs it. ASM_FLAGS overrides the flags.
# The tests' and the bench's builds pass goose-goose GG_LINES (default
# --lines: nasm's %line before each Goose line's instructions, the source
# named as make names it, relative to this directory), so that the line
# tables point at the Goose source.

GOOSE ?= goose
CC    ?= cc
GO    ?= go
COPT  ?= -O2
GOOSE_TESTS ?= ../goose.git/test
GOOSE_CRYPTO ?= ../goose-crypto.git
# The standard library stage 1 reads for the tests: GOOSE_STDLIB, else the
# host goose's, which goose names among the places it looked for a module
# it cannot find.
GOOSE_STDLIB ?= $(shell dir=$$(mktemp -d 2>/dev/null) && printf 'import goose_goose_probe;\nfn main() {}\n' > "$$dir/p.goose" && "$(GOOSE)" check "$$dir/p.goose" 2>&1 | sed -n 's|^ *\(.*\)/goose_goose_probe\.goose$$|\1|p' | while read d; do if [ -f "$$d/std.goose" ]; then echo "$$d"; fi; done | tail -n 1; rm -rf "$$dir")
NASM  ?= nasm
GOOSE_ASM_VERSION ?= v1.0.0
GOOSE_ASM_GIT ?= https://github.com/SorinS/goose-asm.git
GOOSE_ASM ?= $(BUILD)/goose-asm
GG_LINES ?= --lines
BENCH_PROGRAMS ?= $(wildcard tests/b1/*.goose) $(wildcard tests/bench/*.goose) $(wildcard tests/b2/*.goose) $(wildcard tests/b3/*.goose) $(wildcard tests/b4/*.goose) $(wildcard tests/b5/*.goose)
BENCH_FLAGS ?=
BUILD := build
MAIN  := src/main.goose
SRCS  := $(wildcard src/*.goose)

ifeq ($(shell uname -s),Darwin)
STACK_LDFLAGS := -Wl,-stack_size,0x4000000
LDLIBS        :=
RUN           :=
else
STACK_LDFLAGS :=
LDLIBS        := -lm
RUN           := ulimit -S -s 65536 2>/dev/null;
endif

ASM ?= goose-asm
ifeq ($(ASM),goose-asm)
ASSEMBLER := $(GOOSE_ASM)
ASM_DEP   := $(filter $(BUILD)/goose-asm,$(GOOSE_ASM))
ifeq ($(shell uname -s),Darwin)
ASM_FLAGS ?= -f macho64 --gprefix _ -g -F dwarf --cfi
else
ASM_FLAGS ?= -f elf64 -g -F dwarf --cfi
endif
else ifeq ($(ASM),nasm)
ASSEMBLER := $(NASM)
ASM_DEP   :=
ifeq ($(shell uname -s),Darwin)
ASM_FLAGS ?= -f macho64 --gprefix _ -g -F dwarf
else
ASM_FLAGS ?= -f elf64 -g -F dwarf
endif
else
$(error ASM=$(ASM): use goose-asm or nasm)
endif
ASM_ARGS := -as "$(ASSEMBLER)" -asflags "$(ASM_FLAGS)"
# On macOS the objects are Mach-O, linked for x86-64; Apple silicon runs no
# x86-64 code, so there goose-asm's default is the C path alone, and nothing
# is assembled, or built to assemble.
ifeq ($(shell uname -s),Darwin)
ifeq ($(ASM)-$(shell uname -m),goose-asm-arm64)
ASM_DEP   :=
ASM_ARGS  := -asm none
else
ASM_ARGS  += -asm macho
endif
endif

.PHONY: all stage1 goose-asm bootstrap difftest frontend goosetests cryptotests bench clean

all: stage1

stage1: $(BUILD)/stage1

$(BUILD)/stage1: $(SRCS)
	@mkdir -p $(BUILD)
	$(GOOSE) build -O2 -o $@ $(MAIN)

# goose-asm, from its release tag (the default ASM).
goose-asm: $(BUILD)/goose-asm

$(BUILD)/goose-asm:
	@mkdir -p $(BUILD)
	rm -rf $(BUILD)/goose-asm-src
	git -c advice.detachedHead=false clone -q --depth 1 --branch $(GOOSE_ASM_VERSION) $(GOOSE_ASM_GIT) $(BUILD)/goose-asm-src
	$(GOOSE) build -O2 -o $@ $(BUILD)/goose-asm-src/tools/goose-asm.goose
	rm -rf $(BUILD)/goose-asm-src
	$@ -v

$(BUILD)/stage2.c: $(BUILD)/stage1 $(SRCS)
	$(RUN) $(BUILD)/stage1 -o $@ $(MAIN)

$(BUILD)/stage2: $(BUILD)/stage2.c
	$(CC) $(COPT) -o $@ $< $(STACK_LDFLAGS) $(LDLIBS)

$(BUILD)/stage3.c: $(BUILD)/stage2 $(SRCS)
	$(RUN) $(BUILD)/stage2 -o $@ $(MAIN)

bootstrap: $(BUILD)/stage2.c $(BUILD)/stage3.c
	@cmp -s $(BUILD)/stage2.c $(BUILD)/stage3.c && echo "stage 2 and stage 3 emit the same C ($$(wc -c < $(BUILD)/stage3.c | tr -d ' ') bytes)" || { echo "stage 2 and stage 3 C differ"; exit 1; }
	@out=$$($(RUN) $(BUILD)/stage2 --check $(MAIN)); echo "self-check: $$out"; echo "$$out" | grep -Eq '^checked [0-9]+ specializations, [0-9]+ types$$'

difftest: $(BUILD)/stage1 $(ASM_DEP)
	$(GO) run tests/difftest.go -goose "$(GOOSE)" -gg $(BUILD)/stage1 -cc "$(CC)" $(ASM_ARGS) -ggflags "--all $(GG_LINES)" tests/b1/*.goose tests/bench/*.goose tests/b2/*.goose tests/b3/*.goose tests/b4/*.goose tests/b5/*.goose

frontend: $(BUILD)/stage1
	GOOSE_STDLIB="$(GOOSE_STDLIB)" GOOSE_HOME="$(CURDIR)/tests/f3/home" $(GO) run tests/difftest.go -goose "$(GOOSE)" -gg $(BUILD)/stage1 -cc "$(CC)" -asm none tests/f1/*.goose tests/f2/*.goose tests/f3/*.goose tests/f4/*.goose tests/f5/*.goose

goosetests: $(BUILD)/stage1 $(ASM_DEP)
	$(GO) run tests/goosetests.go -tests "$(GOOSE_TESTS)" -gg $(BUILD)/stage1 -cc "$(CC)" $(ASM_ARGS) -ggflags "--all $(GG_LINES)"

cryptotests: $(BUILD)/stage1
	$(GO) run tests/cryptotests.go -crypto "$(GOOSE_CRYPTO)" -gg $(BUILD)/stage1 -goose "$(GOOSE)" -cc "$(CC)" -stdlib "$(GOOSE_STDLIB)"

bench: $(BUILD)/stage1 $(ASM_DEP)
	$(GO) run tests/bench.go -gg $(BUILD)/stage1 -cc "$(CC)" $(ASM_ARGS) -ggflags "$(GG_LINES)" $(BENCH_FLAGS) $(BENCH_PROGRAMS)

clean:
	rm -rf $(BUILD)
