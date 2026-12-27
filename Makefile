# goose-goose's build and bootstrap. `make` builds stage 1 with the host
# goose; `make bootstrap` builds stages 2 and 3 from goose-goose's own C
# output, checks that they emit identical C, and has stage 2 check its own
# sources. The generated compilers need a 64 MiB stack, as goose's own test
# runner gives them: a link flag on macOS, a raised soft limit elsewhere.

GOOSE ?= goose
CC    ?= cc
COPT  ?= -O2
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

.PHONY: all stage1 bootstrap clean

all: stage1

stage1: $(BUILD)/stage1

$(BUILD)/stage1: $(SRCS)
	@mkdir -p $(BUILD)
	$(GOOSE) build -O2 -o $@ $(MAIN)

$(BUILD)/stage2.c: $(BUILD)/stage1 $(SRCS)
	$(RUN) $(BUILD)/stage1 -o $@ $(MAIN)

$(BUILD)/stage2: $(BUILD)/stage2.c
	$(CC) $(COPT) -o $@ $< $(STACK_LDFLAGS) $(LDLIBS)

$(BUILD)/stage3.c: $(BUILD)/stage2 $(SRCS)
	$(RUN) $(BUILD)/stage2 -o $@ $(MAIN)

bootstrap: $(BUILD)/stage2.c $(BUILD)/stage3.c
	@cmp -s $(BUILD)/stage2.c $(BUILD)/stage3.c && echo "stage 2 and stage 3 emit the same C ($$(wc -c < $(BUILD)/stage3.c | tr -d ' ') bytes)" || { echo "stage 2 and stage 3 C differ"; exit 1; }
	@out=$$($(RUN) $(BUILD)/stage2 --check $(MAIN)); echo "self-check: $$out"; echo "$$out" | grep -Eq '^checked [0-9]+ specializations, [0-9]+ types$$'

clean:
	rm -rf $(BUILD)
