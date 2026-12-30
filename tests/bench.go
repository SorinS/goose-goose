// bench: how fast goose-goose's assembly is against the C it replaces.
//
// The rule it checks: a function may move from the C file to assembly only
// if it is at least as fast as its C version. For each program (`make bench`
// takes tests/b1 and tests/bench):
//
//   - Per function. Each function the backend takes (`-s dir`, assembled by
//     the assembler as difftest assembles it) is timed against its C
//     version: goose-goose's C for the program (`-o out.c`), with the
//     function renamed, defined outside the file and `noinline`, built by the
//     same C compiler with the same flags (-O2) in a file of its own, so that
//     both are opaque calls. A second copy of the C, built from the same text
//     under other names (`d_`), is timed as a third contender: it is the
//     same machine code at another address, so its ratio to the first copy is
//     the noise of the measurement. One loop function per signature calls
//     each contender through a function pointer that it cannot see through,
//     over 512 sets of random arguments: in `thr` mode the calls are
//     independent (throughput); in `lat` mode the first argument of each call
//     depends on the previous result (latency, as in ChaCha20's chained
//     steps). Each run times every function, mode and contender once, in an
//     order that rotates; a function's time is the median of the runs, in ns
//     a call, loop included.
//   - Placement. A call and its loop take about five cycles, so one cycle is
//     20%, and where code lands can move a call by a cycle: relative to the
//     32-byte windows of the µop cache and the 64-byte lines, and at a
//     larger scale where the linker puts it (on b2-calls the second copy of
//     the C, the same bytes 64-byte aligned at another address, timed more
//     than 5% slower than the first in 3 to 11 functions a run, and code
//     whose bytes had not changed crossed the gate from one link to the
//     next). So each program is timed in several layouts (-layouts, 8 on
//     Linux): every timed function, the assembly and both copies of the C
//     alike, starts 0, 16, 32 or 48 bytes past a 64-byte boundary (every
//     place a 16-byte aligned function can land in a line), with the C
//     copies linked first (layouts 0 to 3) or the assembly first (4 to 7). The C copies are compiled to assembly
//     (-falign-functions=64 -falign-loops=32) and padded before each copy's
//     label; the assembly's timing copies are the same files with `section
//     .text align=64` and the padding before the label. A function's time
//     on each side is its best layout's median (-rule best): each side at
//     the placement that suits it, so that where the linker happens to put
//     either does not decide the verdict (README: the noise with each rule).
//     -rule median and -rule paired (the median of the layouts' ratios) are
//     the other rules the run reports. The whole programs are built as they
//     would be, -O2 alone.
//   - Instructions: the .asm file's instruction lines (labels left out),
//     and the C version's instructions from objdump of its object, up to
//     the next symbol, the padding after its last ret or jmp left out. For
//     straight-line code these are what a call executes; for a function
//     with branches or loops they are its size, not what a call executes.
//     (perf stat's counters need perf_event_paranoid <= 2, or root, where
//     they are not available.)
//   - The gate. A function fails if its assembly is slower than its C by
//     more than the noise threshold in either mode. Each failure is timed
//     again with -recheck times the runs, and only failures that stay count.
//     The run reports its own C-against-C ratios, and warns where they
//     exceed the threshold: then the machine is too noisy for the gate to
//     mean anything. bench exits 1 if a function fails, unless -report-only.
//     The threshold, 5%, comes from three runs with each compiler on the
//     Linux box the gate is meant for (an i7-8700, the runs pinned to one
//     CPU): the second C copy was within 2.5% of the first in 95% of the
//     timings and within 5% to 10% at most (before rechecks), and the
//     assembly's ratios fall into two groups, within 4% and beyond 8%, with
//     the same verdicts in every run.
//   - Whole programs: each program built from goose-goose's C alone and
//     from its C with the assembly as the backend ships it, run -wholeruns
//     times each, alternately, the median wall time of each. Here the C
//     compiler can inline a small function into its caller and assembly
//     cannot; the per-function numbers do not show that. Since B2.4 the
//     backend ships a function only where no caller in C would inline it
//     (the callers rule), and the functions timed one by one are built with
//     --leaves, every function the backend takes; the programs -wholegate
//     names (chacha20, fnv and mix) are gated: one that runs longer with the
//     assembly than from its C alone by more than -wholenoise (3%) fails.
//
// Usage, from the repository's root (`make bench`):
//
//	go run tests/bench.go [-gg build/stage1] [-cc cc] [-as build/goose-asm] [-asflags '-f elf64'] [-asm auto|elf|macho|none] [-runs 4] [-layouts 8] [-rule best] [-target 2ms] [-noise 0.05] [-recheck 3] [-wholeruns 7] [-cpu N] [-report-only] [-code-only] [-override a.asm,b.asm] [-work build/bench] [-tag name] programs...
//
// -asm says where the assembly runs: elf, as ELF on x86-64 Linux; macho, as
// Mach-O on macOS, which only nasm writes (`-as nasm`, make's ASM=nasm), under
// Rosetta on Apple silicon, where no timing counts; none, where nothing is
// timed. auto, the default, is elf on x86-64 Linux, and on macOS macho with
// nasm and none with goose-asm, which writes no Mach-O.
//
// On Linux, -cpu N pins every timed run to that CPU with taskset. The
// results go to the work directory: <tag>-functions.tsv, <tag>-programs.tsv,
// <tag>-layouts.tsv (each function's median in each layout, mode and
// contender) and <tag>-code.txt, each function's assembly beside its C
// version's disassembly. -code-only writes only the listing and <tag>-insns.tsv, each
// function's instructions in assembly and in C, and links and times
// nothing: the comparison of the code alone, in seconds, on any machine
// whose C compiler writes x86-64. On macOS, for example, `-asm elf -copt
// "--target=x86_64-linux-gnu -O2 -isystem $(xcrun --show-sdk-path)/usr/include"`
// has goose-asm write ELF and Apple's clang the code clang writes on Linux,
// and `-asm elf -cc x86_64-elf-gcc -copt "-O2 -isystem ..."` has a cross GCC
// write GCC's (with nasm, -asm macho builds the C with -arch, -macarch).
// -override times hand-written variants of functions in place of the
// backend's: each file's `; goose-goose: name(` line names the function it
// replaces.
package main

import (
	"bufio"
	"bytes"
	"context"
	"flag"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"time"
)

var (
	gg         = flag.String("gg", "build/stage1", "the goose-goose compiler")
	cc         = flag.String("cc", envOr("CC", "cc"), "the C compiler")
	copt       = flag.String("copt", "-O2", "the C compiler's optimization flags, for both versions")
	assembler  = flag.String("as", "build/goose-asm", "the assembler for the .asm files (goose-asm's binary, or nasm, which alone writes the Mach-O of -asm macho)")
	asFlags    = flag.String("asflags", "", "the assembler's format flags (default: -f elf64, or -f macho64 --gprefix _ for -asm macho)")
	asmMode    = flag.String("asm", "auto", "where the assembly runs: elf (x86-64 Linux), macho (macOS, with nasm), none (nothing is timed), or auto for this machine's")
	runs       = flag.Int("runs", 4, "the timed runs of each function, mode and contender in each layout (at least 4), in two passes over the layouts")
	layouts    = flag.Int("layouts", 0, "the layouts each function is timed in (1 to 8; default 8 on Linux, 1 elsewhere): layout k starts every timed function 16 * (k % 4) bytes past a 64-byte boundary, the C copies linked first for k < 4 and the assembly first from 4 on")
	ruleFlag   = flag.String("rule", "best", "how a function's layouts make its time on each side: best (each side's best layout median), median (the median of the layouts' medians) or paired (the median of the layouts' ratios)")
	target     = flag.Duration("target", 2*time.Millisecond, "how long one timing of the first C copy takes, at least")
	noise      = flag.Float64("noise", 0.05, "the gate's threshold: how much slower than its C a function may time, as a fraction")
	recheck    = flag.Int("recheck", 3, "the failures are timed again with this many times the runs")
	wholeRuns  = flag.Int("wholeruns", 7, "the runs of each whole program, each way")
	wholeGate  = flag.String("wholegate", "chacha20,fnv,mix", "the programs whose whole run the gate holds to their C-only run (B2.4), comma-separated names")
	wholeNoise = flag.Float64("wholenoise", 0.03, "the whole-program gate's threshold: how much longer than its C-only build a program may run, as a fraction")
	cpu        = flag.Int("cpu", -1, "the CPU to pin timed runs to (Linux, with taskset); -1 for none")
	reportOnly = flag.Bool("report-only", false, "report, and exit 0 whatever the gate says")
	workFlag   = flag.String("work", "build/bench", "the work directory")
	tag        = flag.String("tag", "", "the name of this run's result files (default: the C compiler's)")
	codeOnly   = flag.Bool("code-only", false, "write the code listing and each function's instructions, and time nothing")
	macArch    = flag.String("macarch", "x86_64", "on macOS, the -arch of the C; empty for a C compiler that writes x86-64 alone (a cross compiler, with -code-only)")
	overrides  = flag.String("override", "", "comma-separated .asm files, each timed in place of the backend's file for the function its `; goose-goose: name(` line names: a variant tried by hand")
	timeout    = flag.Duration("timeout", 10*time.Minute, "the limit for each command")
	ggFlags    = flag.String("ggflags", "", "flags for goose-goose's -s build, before the program (--all: also what the eligibility rules keep in C)")
)

func envOr(name, fallback string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return fallback
}

// ---- Commands --------------------------------------------------------------

type result struct {
	code   int
	stdout []byte
	stderr []byte
}

func run(dir string, name string, args ...string) (result, error) {
	ctx, cancel := context.WithTimeout(context.Background(), *timeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, name, args...)
	cmd.Dir = dir
	var out, errOut bytes.Buffer
	cmd.Stdout, cmd.Stderr = &out, &errOut
	err := cmd.Run()
	r := result{stdout: out.Bytes(), stderr: errOut.Bytes()}
	if ctx.Err() == context.DeadlineExceeded {
		return r, fmt.Errorf("%s timed out after %v", name, *timeout)
	}
	if exit, ok := err.(*exec.ExitError); ok {
		r.code = exit.ExitCode()
		return r, nil
	}
	return r, err
}

func build(name string, args ...string) error {
	r, err := run("", name, args...)
	if err == nil && r.code != 0 {
		err = fmt.Errorf("exit status %d", r.code)
	}
	if err != nil {
		return fmt.Errorf("%s %s: %v\n%s", name, strings.Join(args, " "), err, tail(r.stderr, 20))
	}
	return nil
}

func tail(b []byte, lines int) string {
	all := strings.Split(strings.TrimRight(string(b), "\n"), "\n")
	if len(all) > lines {
		all = all[len(all)-lines:]
	}
	return strings.Join(all, "\n")
}

// A timed command: pinned to -cpu where taskset is there.
func pinned(exe string, args ...string) (string, []string) {
	if *cpu >= 0 && runtime.GOOS == "linux" {
		if ts, err := exec.LookPath("taskset"); err == nil {
			return ts, append([]string{"-c", strconv.Itoa(*cpu), exe}, args...)
		}
	}
	return exe, args
}

func libraries() []string {
	if runtime.GOOS == "linux" {
		return []string{"-lm"}
	}
	return nil
}

// Where the assembly runs, -asm as main resolves it: elf, on x86-64 Linux;
// macho, as x86-64 on macOS (under Rosetta on Apple silicon); or none.
var mode string

func macho() bool { return mode == "macho" }

func assemblerFlags() []string {
	if *asFlags != "" {
		return strings.Fields(*asFlags)
	}
	if macho() {
		return []string{"-f", "macho64", "--gprefix", "_"}
	}
	return []string{"-f", "elf64"}
}

// The C compiler's flags: the optimization, and x86-64 for -asm macho.
func cflags() []string {
	f := strings.Fields(*copt)
	if macho() && *macArch != "" {
		f = append([]string{"-arch", *macArch}, f...)
	}
	return append(f, "-w")
}

// The timing program's C flags: every function at a 64-byte boundary and
// every loop at a 32-byte one, from which each layout moves the timed
// functions by its offset.
func timingCflags() []string {
	return append(cflags(), "-falign-functions=64", "-falign-loops=32")
}

// The layouts: 8 on Linux unless -layouts says otherwise, 1 on macOS (where
// no timing counts, and the objects are Mach-O) and for -code-only.
func layoutCount() int {
	if *codeOnly || macho() {
		return 1
	}
	if *layouts <= 0 || *layouts > 8 {
		return 8
	}
	return *layouts
}

// Layout k's offset of every timed function past a 64-byte boundary, and
// whether it links the assembly before the C copies: the four offsets with
// the C first, then with the assembly first, so that every offset meets
// both orders.
func layoutOffset(k int) int { return 16 * (k % 4) }
func asmFirst(k int) bool    { return k >= 4 }

var copyLabel = regexp.MustCompile(`(?m)^_?[cd]_gg_[A-Za-z0-9_]*_[0-9]+:`)

// The C copies' assembly (the C compiler's -S output) with each copy's label
// moved `offset` bytes past the 64-byte boundary its .p2align 6 gives it, by
// filler bytes before the label that nothing runs.
func paddedC(text string, offset int) string {
	if offset == 0 {
		return text
	}
	return copyLabel.ReplaceAllStringFunc(text, func(label string) string {
		return fmt.Sprintf("\t.skip %d, 0x90\n%s", offset, label)
	})
}

// A .asm file's timing copy: its section aligned to 64 bytes as the C's
// functions are, and its label `offset` bytes past that boundary, after nops
// that nothing runs. The instructions are the file's own.
func timingAsm(text string, offset int) string {
	text = strings.Replace(text, "section .text\n", "section .text align=64\n", 1)
	if offset == 0 {
		return text
	}
	label := regexp.MustCompile(`(?m)^gg_[A-Za-z0-9_]*_[0-9]+:$`)
	loc := label.FindStringIndex(text)
	if loc == nil {
		return text
	}
	return text[:loc[0]] + fmt.Sprintf("times %d nop\n", offset) + text[loc[0]:]
}

func linkFlags(args []string) []string {
	if macho() {
		return args
	}
	return append(args, "-Wl,-z,noexecstack")
}

// ---- What the backend took -------------------------------------------------

// A function in assembly, as h.c declares it extern.
type signature struct {
	id          string
	sym         string // its symbol, gg_<name>_<id> (goose-goose's function_symbol)
	result      string
	params      []string // the last is the stack base, which nothing reads
	goose       []string // the parameters' Goose types, from the .asm file's header
	gooseResult string   // and the result's
	panics      bool     // its code can panic on an index or a slice's bounds (B2.4: an index into a local array, of an integer argument)
}

// Whether a function takes or returns memory (B2.3): a reference (&N), a
// slice ([:]S) or a struct ({N}) among its header's types.
func (s signature) memory() bool {
	if s.panics {
		return true
	}
	for _, g := range append(append([]string{}, s.goose...), s.gooseResult) {
		if strings.HasPrefix(g, "&") || strings.HasPrefix(g, "[:]") || strings.HasPrefix(g, "{") {
			return true
		}
	}
	return false
}

// The result's type an .asm file's header names: `-> u32, line ...`.
func gooseResult(asmFile string) string {
	data, err := os.ReadFile(asmFile)
	if err != nil {
		return ""
	}
	line := strings.SplitN(string(data), "\n", 2)[0]
	_, rest, ok := strings.Cut(line, ") -> ")
	if !ok {
		return ""
	}
	t, _, _ := strings.Cut(rest, ",")
	return strings.TrimSpace(t)
}

// The types section of goose-goose's C (B2.3): its typedefs and packed
// structs, between its runtime and its helpers.
func typeSection(cText string) string {
	start := strings.Index(cText, "static void gs_os_arg(")
	if start < 0 {
		return ""
	}
	start += strings.Index(cText[start:], "\n") + 1
	end := strings.Index(cText[start:], "static void gg_quote(")
	if end < 0 {
		return ""
	}
	return cText[start : start+end]
}

var externPattern = regexp.MustCompile(`(?m)^extern ([a-z0-9_]+) (gg_[A-Za-z0-9_]*_([0-9]+))\((.*)\);$`)

func externs(hFile string) ([]signature, error) {
	data, err := os.ReadFile(hFile)
	if err != nil {
		return nil, err
	}
	var out []signature
	for _, m := range externPattern.FindAllStringSubmatch(string(data), -1) {
		sig := signature{id: m[3], sym: m[2], result: m[1]}
		for _, p := range strings.Split(m[4], ", ") {
			words := strings.Fields(p)
			sig.params = append(sig.params, strings.Join(words[:len(words)-1], " "))
		}
		out = append(out, sig)
	}
	return out, nil
}

// goose-goose's C with a copy of each function in sigs under a prefix,
// defined outside the file and never inlined, and main renamed. The
// originals stay: a function the copy calls is the file's own, which the C
// compiler inlines into the copy where it would into its caller, so that a
// function in assembly that calls another is timed against its C with the
// callee inlined as the C compiler inlines it (B2.2).
func renamedC(cText, prefix string, sigs []signature) string {
	var copies strings.Builder
	for _, sig := range sigs {
		start := regexp.MustCompile(`(?m)^static [a-z0-9_]+ ` + sig.sym + `\(.*\) \{$`).FindStringIndex(cText)
		if start == nil {
			continue
		}
		end := strings.Index(cText[start[0]:], "\n}\n")
		if end < 0 {
			continue
		}
		body := cText[start[0] : start[0]+end+3]
		name := regexp.MustCompile(`^static ([a-z0-9_]+) ` + sig.sym + `\(`)
		copies.WriteString(name.ReplaceAllString(body, "__attribute__((noinline)) $1 "+prefix+sig.sym+"("))
	}
	return "#define main gg_program_main_" + strings.TrimSuffix(prefix, "_") + "\n" + cText + copies.String()
}

// The Goose name of each function, from its .asm file's header comment.
func gooseName(asmFile string) string {
	data, err := os.ReadFile(asmFile)
	if err != nil {
		return "?"
	}
	line := strings.SplitN(string(data), "\n", 2)[0]
	rest, ok := strings.CutPrefix(line, "; goose-goose: ")
	if !ok {
		return "?"
	}
	if j := strings.IndexByte(rest, '('); j > 0 {
		return rest[:j]
	}
	return "?"
}

// The parameters' Goose types an .asm file's header names: `; goose-goose:
// name(u8, bool) -> u32, ...`.
// Whether a function's .asm file calls a bounds or a slice panic (B2.4: an
// index into a local array may come from an integer argument, which the
// timing then picks as it picks those of memory, checked not to panic).
func asmPanics(asmFile string) bool {
	data, err := os.ReadFile(asmFile)
	if err != nil {
		return false
	}
	return strings.Contains(string(data), "gg_asm_index_out_of_bounds") || strings.Contains(string(data), "gg_asm_slice_out_of_bounds")
}

func gooseParams(asmFile string) []string {
	data, err := os.ReadFile(asmFile)
	if err != nil {
		return nil
	}
	line := strings.SplitN(string(data), "\n", 2)[0]
	open, close := strings.IndexByte(line, '('), strings.IndexByte(line, ')')
	if open < 0 || close < open {
		return nil
	}
	var out []string
	for _, t := range strings.Split(line[open+1:close], ",") {
		if t = strings.TrimSpace(t); t != "" {
			out = append(out, t)
		}
	}
	return out
}

// The instructions of an .asm file (all after the label but comments and
// local labels).
func asmInstructions(asmFile string) (int, string) {
	data, err := os.ReadFile(asmFile)
	if err != nil {
		return 0, ""
	}
	n, body, seenLabel := 0, []string{}, false
	for _, line := range strings.Split(string(data), "\n") {
		code := line
		if i := strings.IndexByte(code, ';'); i >= 0 {
			code = code[:i]
		}
		code = strings.TrimSpace(code)
		// goose-goose's --lines writes `%line N+0 file`: no instruction.
		if code == "" || strings.HasPrefix(code, "%line") {
			continue
		}
		if strings.HasSuffix(code, ":") {
			seenLabel = true
			continue
		}
		if seenLabel {
			n++
			body = append(body, "\t"+strings.Join(strings.Fields(code), " "))
		}
	}
	return n, strings.Join(body, "\n")
}

// Each C version's instructions, from objdump, in Intel syntax as the .asm
// files are: all of them up to the next symbol, but the padding (nops,
// int3) after the last ret or unconditional jmp.
func cInstructions(object string) (map[string]int, map[string]string, error) {
	r, err := run("", "objdump", "-d", "--no-show-raw-insn", "-M", "intel", object)
	if err != nil {
		return nil, nil, err
	}
	if r.code != 0 {
		return nil, nil, fmt.Errorf("objdump: %s", tail(r.stderr, 5))
	}
	counts, text := map[string]int{}, map[string]string{}
	symbol := regexp.MustCompile(`^[0-9a-f]+ <_?c_gg_[A-Za-z0-9_]*_([0-9]+)>:$`)
	insn := regexp.MustCompile(`^\s+[0-9a-f]+:\s+(.*)$`)
	current := ""
	var body []string
	flush := func() {
		if current == "" {
			return
		}
		// The padding after the last ret or jmp is not the function's.
		end := len(body)
		for end > 0 {
			ins := strings.TrimSpace(body[end-1])
			if strings.HasPrefix(ins, "ret") || strings.HasPrefix(ins, "jmp") {
				break
			}
			if !strings.HasPrefix(ins, "nop") && !strings.HasPrefix(ins, "int3") && !strings.HasPrefix(ins, "data16") && !strings.HasPrefix(ins, "xchg ax,ax") && !strings.HasPrefix(ins, "cs nop") {
				break
			}
			end--
		}
		body = body[:end]
		counts[current] = len(body)
		text[current] = strings.Join(body, "\n")
	}
	for _, line := range strings.Split(string(r.stdout), "\n") {
		if m := symbol.FindStringSubmatch(line); m != nil {
			flush()
			current, body = m[1], nil
			continue
		}
		if strings.HasSuffix(line, ">:") {
			flush()
			current = ""
			continue
		}
		if current == "" {
			continue
		}
		if m := insn.FindStringSubmatch(line); m != nil {
			body = append(body, "\t"+strings.Join(strings.Fields(m[1]), " "))
		}
	}
	flush()
	return counts, text, nil
}

// ---- The timing program ----------------------------------------------------

// The contenders, in the timing program's order.
var contenders = []string{"asm", "c", "c2"}
var modes = []string{"thr", "lat"}

// The C program that times every function: argv[1] the runs, argv[2] the
// target nanoseconds of one timing, argv[3] the number of the first run (the
// contenders' order rotates with it), argv[4] a comma-separated list of the
// function ids to time (all where absent). It prints `iters ID N` for each
// function, then `t RUN ID MODE CONTENDER NS` for each timing (the whole
// loop's nanoseconds, for N calls).
func timingProgram(sigs []signature, types string) string {
	var b strings.Builder
	b.WriteString(`#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <stddef.h>
#include <string.h>
#include <setjmp.h>
#include <time.h>
#define N 512
static uint64_t R[5][N];
static uint64_t state = 0x9E3779B97F4A7C15u;
static uint64_t next(void) { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state; }
static uint64_t now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000u + (uint64_t)t.tv_nsec; }
static volatile uint64_t sink;
static void warm(uint64_t ns) { uint64_t end = now() + ns, x = 1; while (now() < end) { for (int i = 0; i < 1000; i++) x = x * 6364136223846793005u + 1; } sink = x; }
`)
	memory := false
	for _, sig := range sigs {
		if sig.memory() {
			memory = true
		}
	}
	if memory {
		b.WriteString(`/* B2.3: functions of memory. The C's panics (its exit, renamed) return here while setup picks arguments that do not panic. */
typedef struct { void *data; int64_t len; } gg_slice;
typedef struct { unsigned char *base; int64_t len; } gg_header;
typedef struct { unsigned char *base; size_t top, committed; } gg_stack;
typedef struct { gg_header *header; gg_stack *stack; } gg_reference;
`)
		b.WriteString(types)
		b.WriteString(`
static jmp_buf bench_jump;
static int bench_guard;
_Noreturn void gg_bench_exit(int code) { if (bench_guard) longjmp(bench_jump, 1); exit(code); }
/* 0, but only once x is known: the chain of a latency loop through a pointer. */
static inline uint64_t zero_of(uint64_t x) { uint64_t z = x; __asm__ volatile("and $0, %0" : "+r"(z)); return z; }
`)
	}
	for _, sig := range sigs {
		if sig.memory() {
			b.WriteString(memoryTimer(sig))
			continue
		}
		n := len(sig.params) - 1
		id := sig.id
		fmt.Fprintf(&b, "typedef %s (*fp_%s)(%s);\n", sig.result, id, strings.Join(sig.params, ", "))
		sym := sig.sym
		fmt.Fprintf(&b, "extern %s %s(%s);\n", sig.result, sym, strings.Join(sig.params, ", "))
		fmt.Fprintf(&b, "extern %s c_%s(%s);\n", sig.result, sym, strings.Join(sig.params, ", "))
		fmt.Fprintf(&b, "extern %s d_%s(%s);\n", sig.result, sym, strings.Join(sig.params, ", "))
		fmt.Fprintf(&b, "static fp_%s volatile fps_%s[3] = {%s, c_%s, d_%s};\n", id, id, sym, sym, sym)
		var thrArgs, latArgs []string
		for k := 0; k < n; k++ {
			// A boolean argument is 0 or 1, as a Goose caller passes it.
			mask := ""
			if k < len(sig.goose) && sig.goose[k] == "bool" {
				mask = " & 1"
			}
			thrArgs = append(thrArgs, fmt.Sprintf("(%s)(R[%d][j]%s)", sig.params[k], k, mask))
			if k == 0 {
				latArgs = append(latArgs, fmt.Sprintf("(%s)((R[0][j] ^ x)%s)", sig.params[k], mask))
			} else {
				latArgs = append(latArgs, fmt.Sprintf("(%s)(R[%d][j]%s)", sig.params[k], k, mask))
			}
		}
		thrArgs = append(thrArgs, "0")
		latArgs = append(latArgs, "0")
		fmt.Fprintf(&b, "__attribute__((noinline)) static uint64_t thr_%s(fp_%s f, long n) { uint64_t x = 0; for (long i = 0; i < n; i++) { long j = i & (N - 1); x += (uint64_t)f(%s); } return x; }\n",
			id, id, strings.Join(thrArgs, ", "))
		fmt.Fprintf(&b, "__attribute__((noinline)) static uint64_t lat_%s(fp_%s f, long n) { uint64_t x = 0; for (long i = 0; i < n; i++) { long j = i & (N - 1); x = (uint64_t)f(%s); } return x; }\n",
			id, id, strings.Join(latArgs, ", "))
		fmt.Fprintf(&b, "static uint64_t time_%s(int mode, int who, long n) { fp_%s f = fps_%s[who]; uint64_t t0 = now(); sink += mode ? lat_%s(f, n) : thr_%s(f, n); return now() - t0; }\n",
			id, id, id, id, id)
	}
	b.WriteString("static void setup_all(void) {\n")
	for _, sig := range sigs {
		if sig.memory() {
			fmt.Fprintf(&b, "\tsetup_%s();\n", sig.id)
		}
	}
	b.WriteString("}\n")
	b.WriteString("typedef uint64_t (*timer)(int, int, long);\n")
	b.WriteString("static const struct { int id; timer t; } fns[] = {\n")
	for _, sig := range sigs {
		fmt.Fprintf(&b, "\t{%s, time_%s},\n", sig.id, sig.id)
	}
	b.WriteString(`};
#define FNS (int)(sizeof fns / sizeof fns[0])
int main(int argc, char **argv) {
	int runs = argc > 1 ? atoi(argv[1]) : 7;
	uint64_t target = argc > 2 ? strtoull(argv[2], 0, 10) : 2000000;
	int first = argc > 3 ? atoi(argv[3]) : 0;
	int chosen[FNS];
	for (int f = 0; f < FNS; f++) chosen[f] = argc <= 4;
	if (argc > 4) {
		char *list = strdup(argv[4]);
		for (char *p = strtok(list, ","); p; p = strtok(0, ","))
			for (int f = 0; f < FNS; f++) if (fns[f].id == atoi(p)) chosen[f] = 1;
	}
	/* No argument's low byte is 0, so that no width of it is a zero divisor (B2.2: a function that divides panics on one). */
	for (int k = 0; k < 5; k++) for (int j = 0; j < N; j++) { R[k][j] = next(); if (!(R[k][j] & 0xff)) R[k][j] |= 1; }
	setup_all();
	warm(300000000u);
	long iters[FNS];
	for (int f = 0; f < FNS; f++) {
		if (!chosen[f]) continue;
		long n = 1000;
		fns[f].t(0, 1, n);
		while (fns[f].t(0, 1, n) < target) n *= 2;
		iters[f] = n;
		printf("iters %d %ld\n", fns[f].id, n);
	}
	for (int r = first; r < first + runs; r++)
		for (int f = 0; f < FNS; f++) {
			if (!chosen[f]) continue;
			for (int mode = 0; mode < 2; mode++)
				for (int k = 0; k < 3; k++) {
					int who = (k + r + f) % 3;
					uint64_t t = fns[f].t(mode, who, iters[f]);
					printf("t %d %d %d %d %llu\n", r, fns[f].id, mode, who, (unsigned long long)t);
				}
		}
	return 0;
}
`)
	return b.String()
}

// The C flag that renames exit in a program's C where it has functions of
// memory, so that the timing program's setup sees their panics.
func exitFlag(memory bool) []string {
	if memory {
		return []string{"-Dexit=gg_bench_exit"}
	}
	return nil
}

// The timing of a function of memory (B2.3): its own 512 sets of arguments,
// each checked on its C to run without a panic (an index or a slice's bounds
// out of range), tried again where it panics; references and slices over
// buffers of random bytes, a slice 16 to 64 elements long, integers below
// 16 or 64 (so that most fall inside them), a struct of random bytes. The latency
// loop chains each call to the last result through the first reference's or
// slice's pointer (an `and` of the result with 0 added to it: a cycle, for
// every contender alike), or through the first integer where there is none.
func memoryTimer(sig signature) string {
	var b strings.Builder
	id := sig.id
	n := len(sig.params) - 1
	fmt.Fprintf(&b, "typedef %s (*fp_%s)(%s);\n", sig.result, id, strings.Join(sig.params, ", "))
	sym := sig.sym
	fmt.Fprintf(&b, "extern %s %s(%s);\n", sig.result, sym, strings.Join(sig.params, ", "))
	fmt.Fprintf(&b, "extern %s c_%s(%s);\n", sig.result, sym, strings.Join(sig.params, ", "))
	fmt.Fprintf(&b, "extern %s d_%s(%s);\n", sig.result, sym, strings.Join(sig.params, ", "))
	fmt.Fprintf(&b, "static fp_%s volatile fps_%s[3] = {%s, c_%s, d_%s};\n", id, id, sym, sym, sym)
	fmt.Fprintf(&b, "static uint64_t A_%s[%d][N]; static long L_%s[%d][N]; static unsigned char B_%s[%d][2048];\n", id, n+1, id, n+1, id, n+1)
	var args []string
	var draw []string
	chained := -1
	for k := 0; k < n; k++ {
		goose := ""
		if k < len(sig.goose) {
			goose = sig.goose[k]
		}
		switch {
		case strings.HasPrefix(goose, "&"):
			args = append(args, fmt.Sprintf("(%s)(void *)(B_%s[%d] + Z%d)", sig.params[k], id, k, k))
			if chained < 0 {
				chained = k
			}
		case strings.HasPrefix(goose, "[:]"):
			draw = append(draw, fmt.Sprintf("L_%s[%d][j] = 16 + (long)(next() %% 49);", id, k))
			args = append(args, fmt.Sprintf("(gg_slice){B_%s[%d] + Z%d, L_%s[%d][j]}", id, k, k, id, k))
			if chained < 0 {
				chained = k
			}
		case strings.HasPrefix(goose, "{"):
			args = append(args, fmt.Sprintf("({ %s s_; memcpy(&s_, &A_%s[%d][j], sizeof s_ < 8 ? sizeof s_ : 8); s_; })", sig.params[k], id, k))
			draw = append(draw, fmt.Sprintf("A_%s[%d][j] = next();", id, k))
		case goose == "bool":
			draw = append(draw, fmt.Sprintf("A_%s[%d][j] = next() & 1;", id, k))
			args = append(args, fmt.Sprintf("(%s)(A_%s[%d][j]%s)", sig.params[k], id, k, "ZS"+strconv.Itoa(k)))
		default:
			draw = append(draw, fmt.Sprintf("A_%s[%d][j] = next() & ((next() & 1) ? 15 : 63);", id, k))
			args = append(args, fmt.Sprintf("(%s)(A_%s[%d][j]%s)", sig.params[k], id, k, "ZS"+strconv.Itoa(k)))
		}
	}
	args = append(args, "0")
	// The arguments of set j, chained (lat) or not (thr): Zk is the
	// pointer's offset, ZSk the integer's chain.
	expand := func(lat bool) string {
		out := strings.Join(args, ", ")
		for k := 0; k < n; k++ {
			z, zs := "0", ""
			if lat && k == chained {
				z = "zero_of(x)"
			}
			if lat && chained < 0 && k == 0 {
				zs = " ^ x"
				// B2.4: where the integer may be an index (the code has a
				// bounds panic), 0 once x is known, so that the argument stays
				// the one setup checked.
				if sig.panics {
					zs = " ^ zero_of(x)"
				}
			}
			out = strings.ReplaceAll(out, fmt.Sprintf("Z%d)", k), z+")")
			out = strings.ReplaceAll(out, fmt.Sprintf("Z%d,", k), z+",")
			out = strings.ReplaceAll(out, "ZS"+strconv.Itoa(k)+")", zs+")")
		}
		return out
	}
	value := func(call string) string {
		switch {
		case sig.result == "void":
			return "(" + call + ", (uint64_t)0)"
		case strings.HasPrefix(sig.gooseResult, "{"):
			return fmt.Sprintf("({ %s r_ = %s; uint64_t v_ = 0; memcpy(&v_, &r_, sizeof r_ < 8 ? sizeof r_ : 8); v_; })", sig.result, call)
		}
		return "(uint64_t)" + call
	}
	fmt.Fprintf(&b, "static void setup_%s(void) {\n\tfor (int k = 0; k <= %d; k++) for (int i = 0; i < 2048; i++) B_%s[k][i] = (unsigned char)next();\n", id, n, id)
	fmt.Fprintf(&b, "\tfor (long j = 0; j < N; j++) {\n\t\tint ok = 0;\n\t\tfor (int tries = 0; tries < 4096 && !ok; tries++) {\n")
	for _, d := range draw {
		b.WriteString("\t\t\t" + d + "\n")
	}
	fmt.Fprintf(&b, "\t\t\tbench_guard = 1;\n\t\t\tif (!setjmp(bench_jump)) { uint64_t x = 0; sink += %s; ok = 1; }\n\t\t\tbench_guard = 0;\n\t\t}\n", value(fmt.Sprintf("c_%s(%s)", sig.sym, expand(false))))
	fmt.Fprintf(&b, "\t\tif (!ok) { fprintf(stderr, \"bench: %s: no arguments that do not panic\\n\"); exit(3); }\n\t}\n}\n", sig.sym)
	fmt.Fprintf(&b, "__attribute__((noinline)) static uint64_t thr_%s(fp_%s f, long n) { uint64_t x = 0; for (long i = 0; i < n; i++) { long j = i & (N - 1); x += %s; } return x; }\n", id, id, value("f("+expand(false)+")"))
	fmt.Fprintf(&b, "__attribute__((noinline)) static uint64_t lat_%s(fp_%s f, long n) { uint64_t x = 0; for (long i = 0; i < n; i++) { long j = i & (N - 1); x = %s; } return x; }\n", id, id, value("f("+expand(true)+")"))
	fmt.Fprintf(&b, "static uint64_t time_%s(int mode, int who, long n) { fp_%s f = fps_%s[who]; uint64_t t0 = now(); sink += mode ? lat_%s(f, n) : thr_%s(f, n); return now() - t0; }\n", id, id, id, id, id)
	return b.String()
}

// ---- One program -----------------------------------------------------------

// A function's timings: in each layout the medians, in ns a call, by mode
// and contender (lmed), and what the rule makes of them (median: each
// contender's time; for the paired rule, the time that makes ratio the
// median of the layouts' ratios).
type function struct {
	program    string
	name       string
	id         string
	params     int
	asmInsns   int
	cInsns     int
	lmed       [][2][3]float64
	median     [2][3]float64
	iters      int64
	rechecked  bool
	failed     bool
	failReason string
}

func (f *function) ratio(mode, who int) float64 { return f.median[mode][who] / f.median[mode][1] }

// A rule's time for each mode and contender, from the layouts' medians.
func ruled(lmed [][2][3]float64, rule string) [2][3]float64 {
	var out [2][3]float64
	for m := 0; m < 2; m++ {
		for w := 0; w < 3; w++ {
			var xs []float64
			for _, l := range lmed {
				xs = append(xs, l[m][w])
			}
			switch rule {
			case "median":
				out[m][w] = median(xs)
			case "paired":
				// The C's best, and the others at the median of their
				// layouts' ratios to it.
				var rs []float64
				best := math.Inf(1)
				for _, l := range lmed {
					rs = append(rs, l[m][w]/l[m][1])
					best = math.Min(best, l[m][1])
				}
				out[m][w] = median(rs) * best
			default:
				out[m][w] = math.Inf(1)
				for _, x := range xs {
					out[m][w] = math.Min(out[m][w], x)
				}
			}
		}
	}
	return out
}

type programBench struct {
	name       string
	dir        string
	timingExes []string
	functions  []*function
	byID      map[string]*function
	cOnlyExe  string
	hybridExe string
	cOnlyMs   float64
	hybridMs  float64
	outputsOK bool
	shipped   int // the functions in assembly as the backend ships them (B2.4: the callers rule), in the C-and-assembly build
	exit      int // the exit status the program's `// exit:` line names (a panic), 0 without one
}

func median(xs []float64) float64 {
	s := append([]float64{}, xs...)
	sort.Float64s(s)
	if len(s) == 0 {
		return math.NaN()
	}
	if len(s)%2 == 1 {
		return s[len(s)/2]
	}
	return (s[len(s)/2-1] + s[len(s)/2]) / 2
}

// Builds a program's timing program, its two whole builds, and the code
// listing, and fills in each function's instructions.
func prepare(program, work string, code *strings.Builder) (*programBench, error) {
	name := strings.TrimSuffix(filepath.Base(program), ".goose")
	dir := filepath.Join(work, name)
	if err := os.RemoveAll(dir); err != nil {
		return nil, err
	}
	sDir := filepath.Join(dir, "s")
	if err := os.MkdirAll(sDir, 0o755); err != nil {
		return nil, err
	}
	pb := &programBench{name: name, dir: dir, byID: map[string]*function{}}
	if data, err := os.ReadFile(program); err == nil {
		for _, line := range strings.Split(string(data), "\n") {
			if rest, ok := strings.CutPrefix(strings.TrimSpace(line), "// exit:"); ok {
				pb.exit, _ = strconv.Atoi(strings.TrimSpace(rest))
			}
		}
	}
	cFile, hFile := filepath.Join(dir, "c.c"), filepath.Join(dir, "h.c")
	if err := build(*gg, "-o", cFile, program); err != nil {
		return nil, err
	}
	// The functions timed one by one: every function the backend takes,
	// with --leaves (B2.4), also those the callers rule keeps in C (a caller
	// in C would inline them), whose code is the backend's all the same; the
	// whole program as the backend ships it, below.
	if err := build(*gg, append(append(append([]string{"-o", hFile, "-s", sDir}, strings.Fields(*ggFlags)...), "--leaves"), program)...); err != nil {
		return nil, err
	}
	files, err := filepath.Glob(filepath.Join(sDir, "*.asm"))
	if err != nil {
		return nil, err
	}
	sort.Strings(files)
	if err := applyOverrides(files); err != nil {
		return nil, err
	}
	var objects []string
	for _, f := range files {
		o := strings.TrimSuffix(f, ".asm") + ".o"
		if err := build(*assembler, append(append([]string{}, assemblerFlags()...), "-o", o, f)...); err != nil {
			return nil, err
		}
		objects = append(objects, o)
	}
	// Each layout's timing copies of the assembly (on macOS, the objects).
	L := layoutCount()
	timedObjects := make([][]string, L)
	for k := 0; k < L; k++ {
		if macho() || *codeOnly {
			timedObjects[k] = objects
			continue
		}
		tDir := filepath.Join(dir, fmt.Sprintf("t%d", k))
		if err := os.MkdirAll(tDir, 0o755); err != nil {
			return nil, err
		}
		for _, f := range files {
			text, err := os.ReadFile(f)
			if err != nil {
				return nil, err
			}
			t := filepath.Join(tDir, filepath.Base(f))
			if err := os.WriteFile(t, []byte(timingAsm(string(text), layoutOffset(k))), 0o644); err != nil {
				return nil, err
			}
			o := strings.TrimSuffix(t, ".asm") + ".o"
			if err := build(*assembler, append(append([]string{}, assemblerFlags()...), "-o", o, t)...); err != nil {
				return nil, err
			}
			timedObjects[k] = append(timedObjects[k], o)
		}
	}
	sigs, err := externs(hFile)
	if err != nil {
		return nil, err
	}
	for k := range sigs {
		sigs[k].goose = gooseParams(filepath.Join(sDir, sigs[k].sym+".asm"))
		sigs[k].gooseResult = gooseResult(filepath.Join(sDir, sigs[k].sym+".asm"))
		sigs[k].panics = asmPanics(filepath.Join(sDir, sigs[k].sym+".asm"))
	}
	// Not timed one by one (B2.5): main, whose time is the program's (the
	// whole-program gate's), and a function that runs a statement in C (an
	// island: a print).
	declared := len(sigs)
	var timed []signature
	for _, sig := range sigs {
		text, err := os.ReadFile(filepath.Join(sDir, sig.sym+".asm"))
		if err == nil && (strings.HasPrefix(string(text), "; goose-goose: main(") || strings.Contains(string(text), "\nextern gg_island_")) {
			continue
		}
		timed = append(timed, sig)
	}
	sigs = timed
	// A program with functions of memory has its C's panics return to the
	// timing program while it picks arguments that do not panic.
	memory := false
	for _, sig := range sigs {
		if sig.memory() {
			memory = true
		}
	}
	if declared != len(files) {
		return nil, fmt.Errorf("%s: h.c declares %d functions extern, and there are %d .asm files", name, declared, len(files))
	}
	cText, err := os.ReadFile(cFile)
	if err != nil {
		return nil, err
	}
	// The two copies of the C versions, each its own object; the first alone
	// for the listing. Each layout's objects are the C compiler's assembly
	// of the copies, padded to the layout's offset.
	prefixes := []string{"c_", "d_"}
	if *codeOnly {
		prefixes = prefixes[:1]
	}
	var cObjects []string
	cLayouts := make([][]string, L)
	for _, prefix := range prefixes {
		src := filepath.Join(dir, prefix+"funcs.c")
		obj := filepath.Join(dir, prefix+"funcs.o")
		if err := os.WriteFile(src, []byte(renamedC(string(cText), prefix, sigs)), 0o644); err != nil {
			return nil, err
		}
		if err := build(*cc, append(append(timingCflags(), exitFlag(memory)...), "-c", "-o", obj, src)...); err != nil {
			return nil, err
		}
		cObjects = append(cObjects, obj)
		if *codeOnly {
			continue
		}
		if L == 1 {
			cLayouts[0] = append(cLayouts[0], obj)
			continue
		}
		asmSrc := filepath.Join(dir, prefix+"funcs.s")
		if err := build(*cc, append(append(timingCflags(), exitFlag(memory)...), "-S", "-o", asmSrc, src)...); err != nil {
			return nil, err
		}
		asmText, err := os.ReadFile(asmSrc)
		if err != nil {
			return nil, err
		}
		for k := 0; k < L; k++ {
			s := filepath.Join(dir, fmt.Sprintf("%sfuncs-%d.s", prefix, k))
			o := strings.TrimSuffix(s, ".s") + ".o"
			if err := os.WriteFile(s, []byte(paddedC(string(asmText), layoutOffset(k))), 0o644); err != nil {
				return nil, err
			}
			if err := build(*cc, append(cflags(), "-c", "-o", o, s)...); err != nil {
				return nil, err
			}
			cLayouts[k] = append(cLayouts[k], o)
		}
	}
	if *codeOnly {
		return pb, listCode(pb, sigs, sDir, cObjects[0], code)
	}
	// The program's C with the assembly, main renamed: the functions the
	// assembly calls that stay in C, and the runtime's helpers.
	hText, err := os.ReadFile(hFile)
	if err != nil {
		return nil, err
	}
	hSrc, hObj := filepath.Join(dir, "hfuncs.c"), filepath.Join(dir, "hfuncs.o")
	if err := os.WriteFile(hSrc, append([]byte("#define main gg_program_main_h\n"), hText...), 0o644); err != nil {
		return nil, err
	}
	if err := build(*cc, append(append(timingCflags(), exitFlag(memory)...), "-c", "-o", hObj, hSrc)...); err != nil {
		return nil, err
	}
	timingC := filepath.Join(dir, "timing.c")
	if err := os.WriteFile(timingC, []byte(timingProgram(sigs, typeSection(string(cText)))), 0o644); err != nil {
		return nil, err
	}
	timingObj := filepath.Join(dir, "timing.o")
	if err := build(*cc, append(timingCflags(), "-c", "-o", timingObj, timingC)...); err != nil {
		return nil, err
	}
	// Each layout's timing program: the timing loops, the C copies and the
	// assembly in the layout's order; the program's own C, which nothing
	// times, last (B2.2: its size, linked before, moved the timed code).
	for k := 0; k < L; k++ {
		exe := filepath.Join(dir, fmt.Sprintf("timing-%d", k))
		var objs []string
		if asmFirst(k) {
			for j := len(timedObjects[k]) - 1; j >= 0; j-- {
				objs = append(objs, timedObjects[k][j])
			}
			for j := len(cLayouts[k]) - 1; j >= 0; j-- {
				objs = append(objs, cLayouts[k][j])
			}
			objs = append(objs, timingObj)
		} else {
			objs = append(append(append(objs, timingObj), cLayouts[k]...), timedObjects[k]...)
		}
		link := append(append(append(cflags(), "-o", exe), objs...), hObj)
		if err := build(*cc, append(linkFlags(link), libraries()...)...); err != nil {
			return nil, err
		}
		pb.timingExes = append(pb.timingExes, exe)
	}
	// The whole programs: the C alone, and the C with the assembly as the
	// backend ships it (without --leaves).
	pb.cOnlyExe, pb.hybridExe = filepath.Join(dir, "c-only"), filepath.Join(dir, "c-and-asm")
	if err := build(*cc, append(append(cflags(), "-o", pb.cOnlyExe, cFile), libraries()...)...); err != nil {
		return nil, err
	}
	wFile, wDir := filepath.Join(dir, "w.c"), filepath.Join(dir, "w")
	if err := os.MkdirAll(wDir, 0o755); err != nil {
		return nil, err
	}
	if err := build(*gg, append(append([]string{"-o", wFile, "-s", wDir}, strings.Fields(*ggFlags)...), program)...); err != nil {
		return nil, err
	}
	wFiles, err := filepath.Glob(filepath.Join(wDir, "*.asm"))
	if err != nil {
		return nil, err
	}
	sort.Strings(wFiles)
	if err := applyOverrides(wFiles); err != nil {
		return nil, err
	}
	var wObjects []string
	for _, f := range wFiles {
		o := strings.TrimSuffix(f, ".asm") + ".o"
		if err := build(*assembler, append(append([]string{}, assemblerFlags()...), "-o", o, f)...); err != nil {
			return nil, err
		}
		wObjects = append(wObjects, o)
	}
	pb.shipped = len(wFiles)
	whole := append(append(cflags(), "-o", pb.hybridExe, wFile), wObjects...)
	if err := build(*cc, append(linkFlags(whole), libraries()...)...); err != nil {
		return nil, err
	}
	return pb, listCode(pb, sigs, sDir, cObjects[0], code)
}

// -override: each variant replaces the backend's file of the function its
// header names, with the variant's labels renamed to that file's symbol.
func applyOverrides(files []string) error {
	if *overrides == "" {
		return nil
	}
	label := regexp.MustCompile(`gg_[A-Za-z0-9_]*_[0-9]+`)
	for _, v := range strings.Split(*overrides, ",") {
		text, err := os.ReadFile(v)
		if err != nil {
			return err
		}
		name := gooseName(v)
		for _, f := range files {
			if gooseName(f) != name {
				continue
			}
			symbol := strings.TrimSuffix(filepath.Base(f), ".asm")
			if err := os.WriteFile(f, []byte(label.ReplaceAllString(string(text), symbol)), 0o644); err != nil {
				return err
			}
			fmt.Printf("  %s: %s timed from %s\n", filepath.Base(f), name, v)
		}
	}
	return nil
}

// Fills in each function's instructions, in assembly and in its C version's
// object, and appends both to the listing.
func listCode(pb *programBench, sigs []signature, sDir, cObject string, code *strings.Builder) error {
	cCounts, cText, err := cInstructions(cObject)
	if err != nil {
		return err
	}
	for _, sig := range sigs {
		asmFile := filepath.Join(sDir, sig.sym+".asm")
		f := &function{program: pb.name, name: gooseName(asmFile), id: sig.id, params: len(sig.params) - 1, cInsns: cCounts[sig.id]}
		var asmText string
		f.asmInsns, asmText = asmInstructions(asmFile)
		pb.functions = append(pb.functions, f)
		pb.byID[sig.id] = f
		fmt.Fprintf(code, "== %s %s (%s): assembly %d instructions, C %d\n-- assembly\n%s\n-- C (%s %s)\n%s\n\n",
			pb.name, f.name, sig.sym, f.asmInsns, f.cInsns, asmText, *cc, *copt, cText[sig.id])
	}
	return nil
}

// The instructions of every function, in assembly and in C: more, fewer and
// the same in how many functions, and the totals.
func instructionSummary(all []*function) string {
	more, fewer, same, asmTotal, cTotal := 0, 0, 0, 0, 0
	for _, f := range all {
		asmTotal += f.asmInsns
		cTotal += f.cInsns
		switch {
		case f.asmInsns > f.cInsns:
			more++
		case f.asmInsns < f.cInsns:
			fewer++
		default:
			same++
		}
	}
	return fmt.Sprintf("instructions a call: assembly more than C in %d functions, fewer in %d, the same in %d; %d in all against %d", more, fewer, same, asmTotal, cTotal)
}

// Times the functions (all, or those listed) with `runs` runs each in each
// layout, in two passes over the layouts (so that a slow drift of the
// machine meets every layout alike), and sets their layouts' medians and
// what the rule makes of them.
func timeFunctions(pb *programBench, runCount int, only []string) error {
	L := len(pb.timingExes)
	samples := make([]map[string]*[2][3][]float64, L)
	for k := range samples {
		samples[k] = map[string]*[2][3][]float64{}
	}
	iters := map[string]int64{}
	passes := [2]int{(runCount + 1) / 2, runCount / 2}
	first := 0
	for _, n := range passes {
		if n == 0 {
			continue
		}
		for k, timing := range pb.timingExes {
			args := []string{strconv.Itoa(n), strconv.FormatInt(target.Nanoseconds(), 10), strconv.Itoa(first)}
			if len(only) > 0 {
				args = append(args, strings.Join(only, ","))
			}
			exe, exeArgs := pinned(timing, args...)
			r, err := run(pb.dir, exe, exeArgs...)
			if err != nil {
				return err
			}
			if r.code != 0 {
				return fmt.Errorf("%s: exit status %d\n%s", timing, r.code, tail(r.stderr, 10))
			}
			local := map[string]int64{}
			s := bufio.NewScanner(bytes.NewReader(r.stdout))
			for s.Scan() {
				f := strings.Fields(s.Text())
				switch {
				case len(f) == 3 && f[0] == "iters":
					v, _ := strconv.ParseInt(f[2], 10, 64)
					local[f[1]] = v
					iters[f[1]] = v
				case len(f) == 6 && f[0] == "t":
					mode, _ := strconv.Atoi(f[3])
					who, _ := strconv.Atoi(f[4])
					ns, _ := strconv.ParseFloat(f[5], 64)
					if samples[k][f[2]] == nil {
						samples[k][f[2]] = &[2][3][]float64{}
					}
					samples[k][f[2]][mode][who] = append(samples[k][f[2]][mode][who], ns/float64(local[f[2]]))
				}
			}
		}
		first += n
	}
	for id := range samples[0] {
		fn := pb.byID[id]
		if fn == nil {
			continue
		}
		fn.iters = iters[id]
		fn.lmed = make([][2][3]float64, L)
		for k := 0; k < L; k++ {
			smp := samples[k][id]
			if smp == nil {
				return fmt.Errorf("%s: layout %d did not time function %s", pb.name, k, id)
			}
			for m := 0; m < 2; m++ {
				for w := 0; w < 3; w++ {
					fn.lmed[k][m][w] = median(smp[m][w])
				}
			}
		}
		fn.median = ruled(fn.lmed, *ruleFlag)
	}
	return nil
}

// Runs both whole builds alternately and keeps the median wall times; their
// outputs must be the same.
func timeWhole(pb *programBench) error {
	var cOnly, hybrid []float64
	var outC, outH []byte
	for k := 0; k < *wholeRuns; k++ {
		for _, which := range []int{k % 2, 1 - k%2} {
			exe := pb.cOnlyExe
			if which == 1 {
				exe = pb.hybridExe
			}
			name, args := pinned(exe)
			t0 := time.Now()
			r, err := run(pb.dir, name, args...)
			ms := float64(time.Since(t0).Microseconds()) / 1000
			if err != nil {
				return err
			}
			if r.code != pb.exit {
				return fmt.Errorf("%s: exit status %d, not %d", exe, r.code, pb.exit)
			}
			if which == 0 {
				cOnly, outC = append(cOnly, ms), r.stdout
			} else {
				hybrid, outH = append(hybrid, ms), r.stdout
			}
		}
	}
	pb.cOnlyMs, pb.hybridMs = median(cOnly), median(hybrid)
	pb.outputsOK = bytes.Equal(outC, outH)
	if !pb.outputsOK {
		return fmt.Errorf("%s: the C-only and the C-and-assembly builds print different output", pb.name)
	}
	return nil
}

// ---- Reporting -------------------------------------------------------------

func percent(r float64) string { return fmt.Sprintf("%+.1f%%", (r-1)*100) }

func quantile(xs []float64, q float64) float64 {
	s := append([]float64{}, xs...)
	sort.Float64s(s)
	if len(s) == 0 {
		return math.NaN()
	}
	k := int(math.Ceil(q*float64(len(s)))) - 1
	if k < 0 {
		k = 0
	}
	return s[k]
}

// -code-only's report: each function whose assembly has more instructions
// than its C, the summary, and the listing and a table in the work
// directory.
func listOnly(work string, all []*function, code string) {
	var tsv strings.Builder
	tsv.WriteString("program\tfunction\tid\tasm_insns\tc_insns\n")
	fmt.Printf("\nfunctions whose assembly has more instructions than their C (%s %s):\n", *cc, *copt)
	for _, f := range all {
		fmt.Fprintf(&tsv, "%s\t%s\t%s\t%d\t%d\n", f.program, f.name, f.id, f.asmInsns, f.cInsns)
		if f.asmInsns > f.cInsns {
			fmt.Printf("  %-10s %-14s %3d/%d\n", f.program, f.name, f.asmInsns, f.cInsns)
		}
	}
	fmt.Printf("%s\n", instructionSummary(all))
	for name, text := range map[string]string{"insns.tsv": tsv.String(), "code.txt": code} {
		if err := os.WriteFile(filepath.Join(work, *tag+"-"+name), []byte(text), 0o644); err != nil {
			fmt.Fprintln(os.Stderr, "bench:", err)
			os.Exit(2)
		}
	}
	fmt.Printf("results: %s/%s-{insns.tsv,code.txt}\n", work, *tag)
}

func main() {
	flag.Parse()
	programs := flag.Args()
	if len(programs) == 0 {
		fmt.Fprintln(os.Stderr, "usage: go run tests/bench.go [flags] program.goose...")
		os.Exit(2)
	}
	if *runs < 4 {
		fmt.Fprintln(os.Stderr, "bench: -runs must be at least 4")
		os.Exit(2)
	}
	if *ruleFlag != "best" && *ruleFlag != "median" && *ruleFlag != "paired" {
		fmt.Fprintln(os.Stderr, "bench: -rule is best, median or paired")
		os.Exit(2)
	}
	// On macOS only nasm writes the Mach-O the C links; goose-asm writes ELF.
	noMachO := runtime.GOOS == "darwin" && !strings.HasPrefix(strings.ToLower(filepath.Base(*assembler)), "nasm")
	x86Linux := runtime.GOOS == "linux" && runtime.GOARCH == "amd64"
	mode = *asmMode
	if mode == "auto" {
		switch {
		case x86Linux:
			mode = "elf"
		case noMachO:
			mode = "none"
		case runtime.GOOS == "darwin":
			mode = "macho"
		default:
			fmt.Fprintf(os.Stderr, "bench: the assembly runs on x86-64 Linux, or on macOS with nasm, not %s/%s\n", runtime.GOOS, runtime.GOARCH)
			os.Exit(2)
		}
	}
	switch {
	case mode != "elf" && mode != "macho" && mode != "none":
		fmt.Fprintln(os.Stderr, "bench: -asm is auto, elf, macho or none")
		os.Exit(2)
	case mode == "none" && noMachO:
		fmt.Println("bench: nothing to time: goose-asm writes no Mach-O; ASM=nasm (-as nasm) turns the assembly path on")
		return
	case mode == "none":
		fmt.Println("bench: nothing to time (-asm none)")
		return
	case !*codeOnly && !(mode == "elf" && x86Linux) && !(mode == "macho" && runtime.GOOS == "darwin"):
		fmt.Fprintf(os.Stderr, "bench: -asm %s: the assembly runs as ELF on x86-64 Linux, or as Mach-O on macOS, not on %s/%s\n", mode, runtime.GOOS, runtime.GOARCH)
		os.Exit(2)
	}
	if abs, err := filepath.Abs(*gg); err == nil {
		*gg = abs
	}
	if strings.ContainsRune(*assembler, filepath.Separator) {
		if abs, err := filepath.Abs(*assembler); err == nil {
			*assembler = abs
		}
	}
	if *tag == "" {
		*tag = filepath.Base(*cc)
	}
	work, err := filepath.Abs(*workFlag)
	if err == nil {
		err = os.MkdirAll(work, 0o755)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "bench:", err)
		os.Exit(2)
	}
	ccVersion := "?"
	if r, err := run("", *cc, "--version"); err == nil {
		ccVersion = strings.SplitN(string(r.stdout), "\n", 2)[0]
	}
	if *codeOnly {
		fmt.Printf("bench: %s (%s) %s; assembler %s %s; the code alone, nothing timed\n", *cc, ccVersion, *copt, *assembler, strings.Join(assemblerFlags(), " "))
	} else {
		fmt.Printf("bench: %s (%s) %s; assembler %s %s; %d layouts (functions 0, 16, 32, 48 bytes past a 64-byte boundary, each with the C or the assembly linked first); %d runs of %v a timing in each, median; rule %s; gate %.1f%%; %s/%s",
			*cc, ccVersion, *copt, *assembler, strings.Join(assemblerFlags(), " "), layoutCount(), *runs, *target, *ruleFlag, *noise*100, runtime.GOOS, runtime.GOARCH)
		if *cpu >= 0 {
			fmt.Printf(", pinned to CPU %d", *cpu)
		}
		if macho() {
			fmt.Printf(" (the assembly under Rosetta: no timing here counts)")
		}
		fmt.Println()
	}
	var code strings.Builder
	var all []*function
	var benches []*programBench
	for _, p := range programs {
		pb, err := prepare(p, work, &code)
		if err != nil {
			fmt.Fprintln(os.Stderr, "bench:", err)
			os.Exit(2)
		}
		if *codeOnly {
			all = append(all, pb.functions...)
			continue
		}
		if err := timeFunctions(pb, *runs, nil); err != nil {
			fmt.Fprintln(os.Stderr, "bench:", err)
			os.Exit(2)
		}
		if err := timeWhole(pb); err != nil {
			fmt.Fprintln(os.Stderr, "bench:", err)
			os.Exit(2)
		}
		benches = append(benches, pb)
		all = append(all, pb.functions...)
		fmt.Printf("  %-10s %3d functions timed; whole program %.1f ms in C, %.1f ms with assembly (%d functions shipped in assembly)\n", pb.name, len(pb.functions), pb.cOnlyMs, pb.hybridMs, pb.shipped)
	}
	if *codeOnly {
		listOnly(work, all, code.String())
		return
	}
	// The noise: the second C copy against the first, by the rule (what the
	// gate sees), and in each layout alone (what a gate of one layout saw).
	noiseOf := func(all []*function) (aa []float64, over int, raw []float64, rawOver int) {
		for _, f := range all {
			worst := 0.0
			for m := 0; m < 2; m++ {
				aa = append(aa, math.Abs(f.ratio(m, 2)-1))
				worst = math.Max(worst, f.ratio(m, 2)-1)
			}
			if worst > *noise {
				over++
			}
			for _, l := range f.lmed {
				w := 0.0
				for m := 0; m < 2; m++ {
					r := l[m][2] / l[m][1]
					raw = append(raw, math.Abs(r-1))
					w = math.Max(w, r-1)
				}
				if w > *noise {
					rawOver++
				}
			}
		}
		return
	}
	aa, aaOver, raw, rawOver := noiseOf(all)
	aaP95, aaMax := quantile(aa, 0.95), quantile(aa, 1)
	// The gate, with the failures timed again.
	check := func(f *function) {
		f.failed, f.failReason = false, ""
		for m := 0; m < 2; m++ {
			if f.ratio(m, 0) > 1+*noise {
				f.failed = true
				f.failReason += fmt.Sprintf(" %s %s", modes[m], percent(f.ratio(m, 0)))
			}
		}
	}
	for _, f := range all {
		check(f)
	}
	for _, pb := range benches {
		var again []string
		for _, f := range pb.functions {
			if f.failed {
				again = append(again, f.id)
			}
		}
		if len(again) == 0 || *recheck <= 1 {
			continue
		}
		if err := timeFunctions(pb, *runs**recheck, again); err != nil {
			fmt.Fprintln(os.Stderr, "bench:", err)
			os.Exit(2)
		}
		for _, id := range again {
			pb.byID[id].rechecked = true
			check(pb.byID[id])
		}
	}
	// The per-function table.
	var tsv strings.Builder
	tsv.WriteString("program\tfunction\tid\tparams\tasm_insns\tc_insns\tthr_asm_ns\tthr_c_ns\tthr_c2_ns\tlat_asm_ns\tlat_c_ns\tlat_c2_ns\tthr_ratio\tlat_ratio\tverdict\n")
	sort.SliceStable(all, func(i, j int) bool {
		ri := math.Max(all[i].ratio(0, 0), all[i].ratio(1, 0))
		rj := math.Max(all[j].ratio(0, 0), all[j].ratio(1, 0))
		return ri > rj
	})
	failed, faster, same := 0, 0, 0
	for _, f := range all {
		verdict := "ok"
		switch {
		case f.failed:
			verdict = "SLOWER"
			failed++
		case f.ratio(0, 0) < 1-*noise && f.ratio(1, 0) < 1-*noise:
			verdict = "faster"
			faster++
		default:
			same++
		}
		fmt.Fprintf(&tsv, "%s\t%s\t%s\t%d\t%d\t%d\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%.4f\t%.4f\t%s\n",
			f.program, f.name, f.id, f.params, f.asmInsns, f.cInsns,
			f.median[0][0], f.median[0][1], f.median[0][2], f.median[1][0], f.median[1][1], f.median[1][2],
			f.ratio(0, 0), f.ratio(1, 0), verdict)
	}
	fmt.Printf("\nper function (%d): assembly against its C, ns a call (loop included), the %s of %d layouts' medians of %d runs; C2 is the C again at other addresses\n", len(all), map[string]string{"best": "best", "median": "median", "paired": "paired ratio"}[*ruleFlag], layoutCount(), *runs)
	fmt.Printf("  %-10s %-14s %9s %9s %8s %8s %8s %8s %8s %8s  %s\n", "program", "function", "insns", "", "thr asm", "thr C", "thr", "lat asm", "lat C", "lat", "")
	fmt.Printf("  %-10s %-14s %9s %9s %8s %8s %8s %8s %8s %8s  %s\n", "", "", "asm/C", "C2/C thr", "ns", "ns", "asm/C", "ns", "ns", "asm/C", "verdict")
	for _, f := range all {
		verdict := ""
		if f.failed {
			verdict = "SLOWER" + f.failReason
		} else if f.rechecked {
			verdict = "ok on recheck"
		}
		fmt.Printf("  %-10s %-14s %4d/%-4d %9s %8.2f %8.2f %8s %8.2f %8.2f %8s  %s\n", f.program, f.name, f.asmInsns, f.cInsns, percent(f.ratio(0, 2)),
			f.median[0][0], f.median[0][1], percent(f.ratio(0, 0)), f.median[1][0], f.median[1][1], percent(f.ratio(1, 0)), verdict)
	}
	// The summary by instruction counts, and the whole programs.
	fmt.Printf("\n%s\n", instructionSummary(all))
	var ptsv strings.Builder
	ptsv.WriteString("program\tfunctions\tshipped\tc_only_ms\tc_and_asm_ms\tratio\tgated\tverdict\n")
	gated := map[string]bool{}
	for _, g := range strings.Split(*wholeGate, ",") {
		if g = strings.TrimSpace(g); g != "" {
			gated[g] = true
		}
	}
	wholeFailed := 0
	fmt.Printf("\nwhole programs: median wall time of %d runs each, alternating; the gate holds %s to their C-only run within %.1f%%\n", *wholeRuns, *wholeGate, *wholeNoise*100)
	fmt.Printf("  %-12s %9s %8s %10s %12s %8s  %s\n", "program", "functions", "shipped", "C only ms", "C + asm ms", "asm/C", "verdict")
	for _, pb := range benches {
		r := pb.hybridMs / pb.cOnlyMs
		verdict := "(not gated)"
		if gated[pb.name] {
			verdict = "ok"
			if r > 1+*wholeNoise {
				verdict = "SLOWER"
				wholeFailed++
			}
		}
		fmt.Printf("  %-12s %9d %8d %10.1f %12.1f %8s  %s\n", pb.name, len(pb.functions), pb.shipped, pb.cOnlyMs, pb.hybridMs, percent(r), verdict)
		fmt.Fprintf(&ptsv, "%s\t%d\t%d\t%.2f\t%.2f\t%.4f\t%v\t%s\n", pb.name, len(pb.functions), pb.shipped, pb.cOnlyMs, pb.hybridMs, r, gated[pb.name], verdict)
	}
	// Each function's medians in each layout, for the rules' comparison.
	var ltsv strings.Builder
	ltsv.WriteString("program\tfunction\tid\tlayout\toffset\tasm_first\tthr_asm_ns\tthr_c_ns\tthr_c2_ns\tlat_asm_ns\tlat_c_ns\tlat_c2_ns\n")
	for _, f := range all {
		for k, l := range f.lmed {
			fmt.Fprintf(&ltsv, "%s\t%s\t%s\t%d\t%d\t%v\t%.4f\t%.4f\t%.4f\t%.4f\t%.4f\t%.4f\n", f.program, f.name, f.id, k, layoutOffset(k), asmFirst(k), l[0][0], l[0][1], l[0][2], l[1][0], l[1][1], l[1][2])
		}
	}
	for name, text := range map[string]string{"functions.tsv": tsv.String(), "programs.tsv": ptsv.String(), "code.txt": code.String(), "layouts.tsv": ltsv.String()} {
		if err := os.WriteFile(filepath.Join(work, *tag+"-"+name), []byte(text), 0o644); err != nil {
			fmt.Fprintln(os.Stderr, "bench:", err)
			os.Exit(2)
		}
	}
	fmt.Printf("\nnoise, C2 against C by the rule (%s), over %d timings: 95%% within %.2f%%, all within %.2f%%; %d of %d functions' C2 slower than their C beyond %.1f%%; the gate's threshold is %.1f%%\n", *ruleFlag, len(aa), aaP95*100, aaMax*100, aaOver, len(all), *noise*100, *noise*100)
	fmt.Printf("noise in each layout alone, over %d timings: 95%% within %.2f%%, all within %.2f%%; %d of %d function-layouts beyond %.1f%%\n", len(raw), quantile(raw, 0.95)*100, quantile(raw, 1)*100, rawOver, len(all)*layoutCount(), *noise*100)
	noisy := aaP95 > *noise
	if noisy {
		fmt.Printf("bench: WARNING: the noise exceeds the threshold on this machine; the gate means little here\n")
	}
	fmt.Printf("results: %s/%s-{functions.tsv,programs.tsv,layouts.tsv,code.txt}\n", work, *tag)
	fmt.Printf("gate: %d of %d functions slower than their C beyond %.1f%% (after rechecks), %d faster, %d within\n", failed, len(all), *noise*100, faster, same)
	fmt.Printf("whole-program gate: %d of the gated programs slower than their C-only build beyond %.1f%%\n", wholeFailed, *wholeNoise*100)
	failed += wholeFailed
	if failed > 0 && !*reportOnly {
		fmt.Println("bench: FAIL")
		os.Exit(1)
	}
	if failed > 0 {
		fmt.Println("bench: the gate fails (report only)")
	} else {
		fmt.Println("bench: pass")
	}
}
