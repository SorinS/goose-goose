// difftest: the differential test of goose-goose's assembly backend.
//
// For each program it compares the exit status and the output of
//
//	(a) the host goose, `goose run program.goose`;
//	(b) goose-goose's C (`-o out.c`), built with the C compiler;
//	(c) goose-goose's C with `-s dir`, which leaves out the functions the
//	    backend takes and writes each as dir/gg_<name>_<id>.asm, NASM
//	    text, assembled by the assembler (-as, goose-asm by default, make's
//	    build/goose-asm) and linked.
//
// All three must match exactly. Then
//
//	(d) each function in assembly is called from C, as an extern function
//	    of 64-bit arguments and result, with random arguments as the
//	    backend's convention allows them, against its C version from (b)
//	    called as declared: a 32-bit argument's upper half random, as SysV
//	    allows; an 8- or 16-bit one extended to 32 bits as its type is, as
//	    both C compilers' callers pass it (the de facto rule clang's
//	    callees rely on, which the backend takes too), with bits 32 to 63
//	    random. rax must hold what the convention promises, no less: an 8-
//	    or 16-bit result's low 8 or 16 bits, whatever is above them (SysV
//	    promises no more, and C callers extend the result themselves); a
//	    32-bit result zero-extended (the proofs' contract); a 64-bit one
//	    whole. (c) cannot see this, since C callers pass 32-bit arguments
//	    with a clean upper half too and extend what they read.
//
// Before (c) is linked, every .asm file is
// checked against the form Graken's asm_text_nasm reads (goose-graken's
// Graken/Nasm/AsmText.lean, which follows Doppio's AsmRead): `section
// .text`, `global gg_<name>_<id>`, the label, then instructions and NASM
// local labels (`.L3:`, the function's `gg_<name>_<id>.L3`), the last
// instruction a `ret` or a `jmp`; jumps only to the file's own local
// labels; the registers the caller saves, and those it does not (rbx, r12
// to r15) only where the function pushes them first and pops them, in the
// reverse order, before each `ret`; no memory operand but lea's address.
// Each instruction's AT&T spelling, as Graken's ATT.attLine writes it in
// AsmRead's conventions (the mnemonic with its width's suffix, `movslq`,
// `movzbl`, `movabsq`, `retq`, the operands in AT&T's order), must be a
// form of the allowed-instruction list marked `allowed`, read as AsmRead's
// formKeys reads it, with immediates in the ranges AsmRead's checkInstr
// accepts. The list is Doppio's tools/asmread/allowed-instructions.tsv at
// commit 519cff12133ef034313107a7b46c8822be52f905, unchanged, in
// tests/doppio (Apache-2.0, as goose-goose is; SHA-256 cf9263a9...cceea).
// The check also refuses the spellings nasm assembles as another
// instruction than the text says (Graken's README lists them): `imul r,
// imm` (nasm writes `imul r, r, imm`), `mov r64, n` for 0 <= n < 2^32
// (`mov r32, n`), `movsxd rax, eax`, `movsx eax, ax` and `movsx ax, al`
// (cdqe, cwde, cbw) and `xchg` (its operands swapped), so that the bytes
// decode to the program the file says.
//
// B3: a function that reads or writes a global variable (goose-goose's
// `--all` alone takes one) declares `extern gg_globals`, the C's struct of
// the globals, and addresses it `[rel gg_globals]` or `[rel
// gg_globals+n]`, as clang addresses a global, which the check takes as an
// element's address; no call or jump names it. Graken's reader does not
// take that form yet.
//
// The `// asm:` lines of a program name the functions that must come out
// as assembly, and none other may, so that a function falling back to C
// fails the test rather than making it vacuous.
//
// (c) needs x86-64: on Linux x86-64 the files are assembled as ELF (`-f
// elf64`) and linked natively; on an Intel Mac as Mach-O (`-f macho64
// --gprefix _`, the leading underscore C symbols have there; goose-asm
// writes it since 0.5.0, as nasm does), linked with -arch x86_64. Apple
// silicon runs no x86-64 code, so there -asm auto is none (-asm macho would
// run it under Rosetta). Elsewhere only (a) and (b) run. -asflags replaces
// the format flags, for another assembler.
//
// Usage, from the repository's root (`make difftest`):
//
//	go run tests/difftest.go [-goose goose] [-gg build/stage1] [-cc cc] [-as build/goose-asm] [-asflags '-f elf64'] [-asm auto|elf|macho|none] [-calls 20000] [-forms] [-keep] tests/b1/*.goose
//
// Each program's files are in a temporary work directory, which is removed
// when all pass and kept, and named, when one fails or with -keep.
package main

import (
	"bufio"
	"bytes"
	"context"
	"flag"
	"fmt"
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
	hostGoose = flag.String("goose", envOr("GOOSE", "goose"), "the host goose")
	gg        = flag.String("gg", "build/stage1", "the goose-goose compiler")
	cc        = flag.String("cc", envOr("CC", "cc"), "the C compiler")
	assembler = flag.String("as", "build/goose-asm", "the assembler for the .asm files (goose-asm's binary, or nasm)")
	asFlags   = flag.String("asflags", "", "the assembler's format flags (default: -f elf64, or -f macho64 --gprefix _ for -asm macho)")
	asmMode   = flag.String("asm", "auto", "how (c) links its .asm files: elf, macho, none, or auto for this machine's (none on Apple silicon)")
	allowed   = flag.String("allowed", "tests/doppio/allowed-instructions.tsv", "Doppio's allowed-instruction list")
	showForms = flag.Bool("forms", false, "list the instruction forms the .asm files use")
	keep      = flag.Bool("keep", false, "keep the work directory")
	calls     = flag.Int("calls", 20000, "the random calls (d) makes of each function")
	timeout   = flag.Duration("timeout", 2*time.Minute, "the limit for each command")
	ggFlags   = flag.String("ggflags", "", "flags for goose-goose's -s build, before the program (--all: also what the eligibility rules keep in C)")
)

func envOr(name, fallback string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return fallback
}

// A command's exit status and output.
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

// ---- Native parts ----------------------------------------------------------

// The native parts stage 1 writes for `-o p.c --native FILE` (goose's
// docs/packages.md): for each package whose C the program needs, its
// sidecar's lists, one key and entry a line, the key's platform suffix
// kept. Another platform's entries are left out; each source compiles as
// goose compiles a package's C (its includes, defines and gcc/clang flags,
// position independent off Windows), and the objects and libraries go on
// the program's link.
type nativePart struct {
	sources, includes, defines, flags, libs []string
}

func nativeSuffix() string {
	switch runtime.GOOS {
	case "windows":
		return "_windows"
	case "darwin":
		return "_macos"
	}
	return "_linux"
}

func readNativePlan(path string) ([]*nativePart, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var parts []*nativePart
	var cur *nativePart
	for _, line := range strings.Split(string(data), "\n") {
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		key, value, ok := strings.Cut(line, " ")
		if !ok {
			return nil, fmt.Errorf("%s: cannot read %q", path, line)
		}
		if key == "package" {
			cur = &nativePart{}
			parts = append(parts, cur)
			continue
		}
		if cur == nil {
			return nil, fmt.Errorf("%s: %q before a package line", path, line)
		}
		base := key
		for _, s := range []string{"_windows", "_linux", "_macos"} {
			if strings.HasSuffix(key, s) {
				base = ""
				if s == nativeSuffix() {
					base = strings.TrimSuffix(key, s)
				}
				break
			}
		}
		switch base {
		case "c_sources":
			cur.sources = append(cur.sources, value)
		case "c_include":
			cur.includes = append(cur.includes, value)
		case "c_defines":
			cur.defines = append(cur.defines, value)
		case "c_flags_cc":
			cur.flags = append(cur.flags, value)
		case "c_libs":
			cur.libs = append(cur.libs, value)
		}
	}
	return parts, nil
}

// Compiles the native parts a plan names into dir, with extra flags (an
// architecture): the objects and the -l flags to link the program with, or
// why a compile failed.
func nativeObjects(plan, dir string, extra []string) ([]string, []string, string, error) {
	parts, err := readNativePlan(plan)
	if err != nil {
		return nil, nil, "", err
	}
	var objects, libs []string
	for k, p := range parts {
		flags := append([]string{"-O2", "-w", "-c"}, extra...)
		for _, i := range p.includes {
			flags = append(flags, "-I"+i)
		}
		for _, d := range p.defines {
			flags = append(flags, "-D"+d)
		}
		flags = append(flags, p.flags...)
		if runtime.GOOS != "windows" {
			flags = append(flags, "-fPIC")
		}
		for j, src := range p.sources {
			obj := filepath.Join(dir, fmt.Sprintf("native%d-%d-%s.o", k, j, strings.TrimSuffix(filepath.Base(src), filepath.Ext(src))))
			r, err := run(dir, *cc, append(append([]string{}, flags...), "-o", obj, src)...)
			if err != nil {
				return nil, nil, "", err
			}
			if r.code != 0 {
				return nil, nil, "cc " + filepath.Base(src) + ": " + tail(r.stderr, 20), nil
			}
			objects = append(objects, obj)
		}
		for _, l := range p.libs {
			libs = append(libs, "-l"+l)
		}
	}
	return objects, libs, "", nil
}

// A command that must succeed; its stderr is part of the error otherwise.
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

// The flags a C build needs here beyond the compiler's defaults.
func libraries() []string {
	if runtime.GOOS == "linux" {
		return []string{"-lm"}
	}
	return nil
}

// The first line two outputs differ on.
func firstDifference(a, b []byte) string {
	la := strings.Split(string(a), "\n")
	lb := strings.Split(string(b), "\n")
	for i := 0; i < len(la) || i < len(lb); i++ {
		var x, y string
		if i < len(la) {
			x = la[i]
		}
		if i < len(lb) {
			y = lb[i]
		}
		if x != y || i >= len(la) || i >= len(lb) {
			return fmt.Sprintf("line %d: %q vs %q", i+1, x, y)
		}
	}
	return "same lines"
}

// The functions a program's `// asm:` lines name, and whether it has any.
func expectedAssembly(path string) (map[string]bool, bool, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, false, err
	}
	defer f.Close()
	names := map[string]bool{}
	found := false
	s := bufio.NewScanner(f)
	for s.Scan() {
		line := strings.TrimSpace(s.Text())
		if strings.HasPrefix(line, "// asm:") {
			found = true
			for _, n := range strings.Fields(strings.TrimPrefix(line, "// asm:")) {
				names[n] = true
			}
		}
	}
	return names, found, s.Err()
}

// The exit status a program's `// exit:` line names, 0 without one.
func expectedExit(path string) (int, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return 0, err
	}
	for _, line := range strings.Split(string(data), "\n") {
		if rest, ok := strings.CutPrefix(strings.TrimSpace(line), "// exit:"); ok {
			return strconv.Atoi(strings.TrimSpace(rest))
		}
	}
	return 0, nil
}

// ---- The form asm_text_nasm reads ------------------------------------------

// The rows of the allowed list marked `allowed`, keyed as AsmRead's
// allowedForms keys them: "mnemonic\toperands".
func readAllowed(path string) (map[string]bool, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	forms := map[string]bool{}
	for _, line := range strings.Split(string(data), "\n") {
		cols := strings.Split(line, "\t")
		if len(cols) >= 3 && cols[2] == "allowed" {
			forms[cols[0]+"\t"+cols[1]] = true
		}
	}
	if len(forms) == 0 {
		return nil, fmt.Errorf("%s: no allowed form", path)
	}
	return forms, nil
}

// The general-purpose registers by width, as NASM names them, and the ones
// the caller saves, which alone may hold values here.
var registerBits = map[string]int{}
var callerSaved = map[string]bool{}

func init() {
	widths := []struct {
		bits  int
		names string
	}{
		{64, "rax rbx rcx rdx rsi rdi rsp rbp r8 r9 r10 r11 r12 r13 r14 r15"},
		{32, "eax ebx ecx edx esi edi esp ebp r8d r9d r10d r11d r12d r13d r14d r15d"},
		{16, "ax bx cx dx si di sp bp r8w r9w r10w r11w r12w r13w r14w r15w"},
		{8, "al bl cl dl sil dil spl bpl r8b r9b r10b r11b r12b r13b r14b r15b"},
	}
	for _, w := range widths {
		for i, n := range strings.Fields(w.names) {
			registerBits[n] = w.bits
			// rax, rcx, rdx, rsi, rdi and r8..r11 in each width.
			if i == 0 || i == 2 || i == 3 || i == 4 || i == 5 || (i >= 8 && i <= 11) {
				callerSaved[n] = true
			}
		}
	}
}

var integerPattern = regexp.MustCompile(`^-?(0|[1-9][0-9]*|0x[0-9a-f]+)$`)
var localLabelPattern = regexp.MustCompile(`^\.[A-Za-z_][A-Za-z0-9_]*$`)
var conditionCodes = map[string]bool{"o": true, "no": true, "b": true, "ae": true, "e": true, "ne": true, "be": true, "a": true, "s": true, "ns": true, "p": true, "np": true, "l": true, "ge": true, "le": true, "g": true}

// The registers the callee saves that a function may use where it pushes
// them, by 64-bit name, each with its names in every width.
var calleeSaved = map[string][]string{
	"rbx": {"rbx", "ebx", "bx", "bl"},
	"r12": {"r12", "r12d", "r12w", "r12b"},
	"r13": {"r13", "r13d", "r13w", "r13b"},
	"r14": {"r14", "r14d", "r14w", "r14b"},
	"r15": {"r15", "r15d", "r15w", "r15b"},
	// B2.4: where more variables are live than fourteen registers hold.
	"rbp": {"rbp", "ebp", "bp", "bpl"},
}
var calleeSavedOf = map[string]string{}

func init() {
	for wide, names := range calleeSaved {
		for _, n := range names {
			calleeSavedOf[n] = wide
		}
	}
}
var mnemonicPattern = regexp.MustCompile(`^[a-z][a-z0-9]*$`)

// What an assembly function may call (B2.2): another goose function, or
// one of the runtime's helpers the C defines with external linkage. The
// panic of a zero divisor does not return, and may end the file.
var externNamePattern = regexp.MustCompile(`^(gg_[A-Za-z0-9_]*_[0-9]+|gg_island_[0-9]+|gg_asm_div|gg_asm_mod|gg_asm_division_by_zero|gg_asm_index_out_of_bounds|gg_asm_slice_out_of_bounds|gg_asm_equal|gg_asm_append|gg_asm_push|gg_asm_resize|gg_asm_clear|gg_asm_pop|gg_asm_open|gg_asm_integer|gg_asm_unsigned|gg_asm_bool|gg_asm_close|gg_asm_stack|gg_asm_exit|gg_asm_abort|gg_asm_assert|gg_asm_write_stdout|gg_asm_float|gg_asm_float32|gg_asm_f64_text|gg_asm_i_to_f64|gg_asm_u_to_f64|gg_asm_f64_add|gg_asm_f64_sub|gg_asm_f64_mul|gg_asm_f64_div|gg_asm_f64_neg|gg_asm_i_to_f32|gg_asm_u_to_f32|gg_asm_f32_add|gg_asm_f32_sub|gg_asm_f32_mul|gg_asm_f32_div|gg_asm_f32_neg|gg_asm_f32_to_f64|gg_asm_f64_to_f32|gg_globals|gg_asm_lits)$`)

// B3: the data an assembly function may name, which it reads and writes and
// never calls: the C's gg_globals, as `[rel gg_globals]` or `[rel
// gg_globals+n]` (n below 2^31).
var dataExterns = map[string]bool{"gg_globals": true, "gg_asm_lits": true}
var globalsAddressPattern = regexp.MustCompile(`^\[rel (gg_globals|gg_asm_lits)(?:\+([1-9][0-9]{0,9}))?\]$`)

func globalsAddress(o string, externs map[string]bool) (bool, error) {
	m := globalsAddressPattern.FindStringSubmatch(o)
	if m == nil {
		return false, nil
	}
	if !externs[m[1]] {
		return true, fmt.Errorf("%s: %s, which no extern line declares", o, m[1])
	}
	if m[2] != "" {
		if n, err := strconv.ParseUint(m[2], 10, 64); err != nil || n >= 1<<31 {
			return true, fmt.Errorf("%s: the displacement is out of range", o)
		}
	}
	return true, nil
}

// The panic paths' calls, which do not return: of a zero divisor, and
// (B2.3) of an index and a slice's bounds.
var panicHelpers = map[string]bool{"gg_asm_division_by_zero": true, "gg_asm_index_out_of_bounds": true, "gg_asm_slice_out_of_bounds": true}

// A stack slot as goose-goose writes one: [rsp] or [rsp+n], n a multiple of
// 8 below 2^31, with a size (`dword`, `qword`) where no register gives it.
var stackSlotPattern = regexp.MustCompile(`^(?:(byte|word|dword|qword) )?\[rsp(?:\+([0-9]+))?\]$`)

// B2.3: an element or field, read or written: `[base+index*scale+disp]`
// with a size where no register gives it.
var aluMemory = map[string]bool{"add": true, "sub": true, "and": true, "or": true, "xor": true, "imul": true}

var heapPattern = regexp.MustCompile(`^(?:(byte|word|dword|qword) )?(\[[^\]]+\])$`)
var namePattern = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]*$`)

// A function's symbol (B2.5's function_symbol): gg_, its Goose name, _ and
// its specialization.
var functionSymbol = regexp.MustCompile(`^gg_[A-Za-z0-9_]*_[0-9]+$`)

// A number as goose-goose writes one, in decimal (or 0x hex), which nasm
// and AsmRead's parseInt read alike.
func parseImmediate(s string) (*bigInt, bool) {
	if !integerPattern.MatchString(s) {
		return nil, false
	}
	neg := strings.HasPrefix(s, "-")
	digits := strings.TrimPrefix(s, "-")
	base := 10
	if strings.HasPrefix(digits, "0x") {
		base, digits = 16, digits[2:]
	}
	v, err := strconv.ParseUint(digits, base, 64)
	if err != nil {
		return nil, false
	}
	return &bigInt{neg: neg, mag: v}, true
}

// An integer of 64-bit magnitude with a sign, enough for every range
// checkInstr tests (from -2^63 to 2^64 - 1).
type bigInt struct {
	neg bool
	mag uint64
}

// Whether -lo <= v < hi, for lo and hi given as magnitudes (hi may be 2^64,
// written as 0 with hiIs64 set).
func (v *bigInt) within(lo uint64, hi uint64, hiIs64 bool) bool {
	if v.neg {
		return v.mag <= lo
	}
	return hiIs64 || v.mag < hi
}

// What checkInstr requires of an immediate of an operation `bits` wide,
// given the instruction's AT&T mnemonic.
func immediateOK(mnemonic string, v *bigInt, bits int) bool {
	for _, p := range []string{"shl", "shr", "sar", "sal", "rol", "ror", "rcl", "rcr", "shld", "shrd"} {
		if strings.HasPrefix(mnemonic, p) {
			return !v.neg && v.mag < uint64(bits)
		}
	}
	switch {
	case bits < 64:
		return v.within(1<<(bits-1), 1<<bits, false)
	case mnemonic == "movabsq":
		return v.within(1<<63, 0, true)
	default:
		return v.within(1<<31, 1<<31, false)
	}
}

// The width Kraken gives an AT&T mnemonic: its suffix's.
func operationBits(mnemonic string) int {
	switch mnemonic[len(mnemonic)-1] {
	case 'q':
		return 64
	case 'l':
		return 32
	case 'w':
		return 16
	case 'b':
		return 8
	}
	return 0
}

// The AT&T suffix of a width.
func suffix(bits int) string {
	switch bits {
	case 64:
		return "q"
	case 32:
		return "l"
	case 16:
		return "w"
	}
	return "b"
}

// One operand of a NASM instruction: a register, with its width, or an
// immediate.
type operand struct {
	text  string
	reg   bool
	mem   bool
	slot  bool
	heap  bool // B2.3: an element or field, [base+index*scale+disp]
	label bool
	bits  int
	imm   *bigInt
}

// lea's address as goose-goose writes it, `[base+index*scale+disp]` with
// each part optional: 64-bit registers the caller saves, the base the
// first register written without a scale, a scale of 1, 2, 4 or 8, and a
// displacement in a signed 32-bit field. An index of scale 1 or 2 with no
// base is refused, since nasm writes `[r*2]` as `[r+r]` and `[r*1]` as
// `[r]` (Graken's README), so that the bytes would not be the text's.
func parseAddress(o string, saved map[string]bool) error {
	inner := strings.TrimSuffix(strings.TrimPrefix(o, "["), "]")
	if inner == "" || strings.ContainsAny(inner, " \t[]") {
		return fmt.Errorf("%s: not an address", o)
	}
	var terms []string
	start := 0
	for k := 1; k <= len(inner); k++ {
		if k == len(inner) || inner[k] == '+' || inner[k] == '-' {
			terms = append(terms, inner[start:k])
			start = k
		}
	}
	base, index, scale, disps := "", "", 0, 0
	for _, t := range terms {
		negative := strings.HasPrefix(t, "-")
		t = strings.TrimPrefix(strings.TrimPrefix(t, "+"), "-")
		reg, factor, scaled := strings.Cut(t, "*")
		if bits, ok := registerBits[reg]; ok {
			// rsp as the base (B2.4): an area of the function's frame (a
			// local array, a struct result's buffer).
			frame := reg == "rsp" && !scaled && base == ""
			if negative || bits != 64 || !(callerSaved[reg] || saved[reg] || frame) {
				return fmt.Errorf("%s: %s is not a 64-bit register the caller saves or the function pushes, added", o, reg)
			}
			n := 1
			if scaled {
				switch factor {
				case "1", "2", "4", "8":
					n = int(factor[0] - '0')
				default:
					return fmt.Errorf("%s: scale %s", o, factor)
				}
			}
			switch {
			case !scaled && base == "":
				base = reg
			case index == "":
				index, scale = reg, n
			default:
				return fmt.Errorf("%s: more than two registers", o)
			}
			continue
		}
		v, ok := parseImmediate(t)
		if !ok || scaled || v.neg || disps > 0 {
			return fmt.Errorf("%s: %s is not a register or one displacement", o, t)
		}
		if (negative && v.mag > 1<<31) || (!negative && v.mag >= 1<<31) {
			return fmt.Errorf("%s: the displacement is out of range", o)
		}
		disps++
	}
	if base == "" && index != "" && scale <= 2 {
		return fmt.Errorf("%s: nasm writes an index of scale %d without a base as a base", o, scale)
	}
	if base == "" && index == "" {
		return fmt.Errorf("%s: no register", o)
	}
	return nil
}

// The AT&T form of a NASM instruction of registers and immediates, as
// Graken's ATT.attLine spells it: its mnemonic, and each operand's possible
// kinds in AT&T's order (cl is cl or r8), or why it is refused.
func attForm(mnemonic string, ops []operand) (string, [][]string, error) {
	// What nasm would assemble as another instruction than the text says.
	switch {
	case mnemonic == "xchg":
		return "", nil, fmt.Errorf("nasm swaps xchg's register operands")
	case mnemonic == "imul" && len(ops) == 2 && ops[1].imm != nil:
		return "", nil, fmt.Errorf("nasm writes imul r, imm as imul r, r, imm: write the three operands")
	case mnemonic == "mov" && len(ops) == 2 && ops[0].reg && ops[0].bits == 64 && ops[1].imm != nil && !ops[1].imm.neg && ops[1].imm.mag < 1<<32:
		return "", nil, fmt.Errorf("nasm writes mov r64, n for 0 <= n < 2^32 as mov r32, n: write the 32-bit destination")
	case mnemonic == "movsxd" && len(ops) == 2 && ops[0].text == "rax" && ops[1].text == "eax",
		mnemonic == "movsx" && len(ops) == 2 && ops[0].text == "eax" && ops[1].text == "ax",
		mnemonic == "movsx" && len(ops) == 2 && ops[0].text == "ax" && ops[1].text == "al":
		return "", nil, fmt.Errorf("nasm writes it as cdqe, cwde or cbw")
	}
	kinds := func(o operand) []string {
		switch {
		case o.text == "cl":
			return []string{"cl", "r8"}
		case o.reg:
			return []string{"r" + strconv.Itoa(o.bits)}
		}
		return []string{"imm"}
	}
	if mnemonic == "jmp" || (strings.HasPrefix(mnemonic, "j") && conditionCodes[mnemonic[1:]]) {
		if len(ops) != 1 || !ops[0].label {
			return "", nil, fmt.Errorf("a jump takes one local label")
		}
		return mnemonic, [][]string{{"label"}}, nil
	}
	if strings.HasPrefix(mnemonic, "set") && conditionCodes[mnemonic[3:]] {
		if len(ops) != 1 || !ops[0].reg || ops[0].bits != 8 {
			return "", nil, fmt.Errorf("setcc takes an 8-bit register")
		}
		return mnemonic, [][]string{kinds(ops[0])}, nil
	}
	for _, o := range ops {
		if o.label {
			return "", nil, fmt.Errorf("only a jump takes a label")
		}
	}
	// A stack slot (B2.2): read or written by mov, of 32 or 64 bits, the
	// width a register gives or the size written; or a store of an
	// immediate of the size written.
	// B2.3: an element or field: loaded by mov into a 32- or 64-bit
	// register, or by movzx, movsx or movsxd of its bytes; stored from a
	// register of any width or as a sized immediate.
	// B2.4: inc or dec of a sized element or field (a read-modify-write of
	// 1 or -1, a byte shorter than add of an immediate).
	if (mnemonic == "inc" || mnemonic == "dec") && len(ops) == 1 && ops[0].heap {
		if ops[0].bits == 0 {
			return "", nil, fmt.Errorf("inc and dec of memory take a size")
		}
		return mnemonic + suffix(ops[0].bits), [][]string{{"m" + strconv.Itoa(ops[0].bits)}}, nil
	}
	if len(ops) == 2 && (ops[0].heap || ops[1].heap) {
		switch {
		case (mnemonic == "movzx" || mnemonic == "movsx") && ops[0].reg && ops[1].heap && (ops[0].bits == 32 || ops[0].bits == 64) && (ops[1].bits == 8 || ops[1].bits == 16):
			return "mov" + mnemonic[3:4] + suffix(ops[1].bits) + suffix(ops[0].bits), [][]string{{"m" + strconv.Itoa(ops[1].bits)}, kinds(ops[0])}, nil
		case mnemonic == "movsxd" && ops[0].reg && ops[0].bits == 64 && ops[1].heap && ops[1].bits == 32:
			return "movslq", [][]string{{"m32"}, kinds(ops[0])}, nil
		case mnemonic == "mov" && ops[0].reg && ops[1].heap && ops[1].bits == 0 && ops[0].bits >= 32:
			return "mov" + suffix(ops[0].bits), [][]string{{"m" + strconv.Itoa(ops[0].bits)}, kinds(ops[0])}, nil
		case mnemonic == "mov" && ops[0].heap && ops[0].bits == 0 && ops[1].reg:
			return "mov" + suffix(ops[1].bits), [][]string{kinds(ops[1]), {"m" + strconv.Itoa(ops[1].bits)}}, nil
		case mnemonic == "mov" && ops[0].heap && ops[0].bits > 0 && ops[1].imm != nil:
			return "mov" + suffix(ops[0].bits), [][]string{{"imm"}, {"m" + strconv.Itoa(ops[0].bits)}}, nil
		// An operation with a memory operand: a load folded into it (add,
		// sub, and, or, xor, imul of a 32- or 64-bit register), or a
		// read-modify-write of memory (add, sub, and, or, xor of a register
		// or a sized immediate).
		case aluMemory[mnemonic] && ops[0].reg && ops[1].heap && ops[1].bits == 0 && ops[0].bits >= 32:
			return mnemonic + suffix(ops[0].bits), [][]string{{"m" + strconv.Itoa(ops[0].bits)}, kinds(ops[0])}, nil
		case aluMemory[mnemonic] && mnemonic != "imul" && ops[0].heap && ops[0].bits == 0 && ops[1].reg:
			return mnemonic + suffix(ops[1].bits), [][]string{kinds(ops[1]), {"m" + strconv.Itoa(ops[1].bits)}}, nil
		case aluMemory[mnemonic] && mnemonic != "imul" && ops[0].heap && ops[0].bits > 0 && ops[1].imm != nil:
			return mnemonic + suffix(ops[0].bits), [][]string{{"imm"}, {"m" + strconv.Itoa(ops[0].bits)}}, nil
		}
		return "", nil, fmt.Errorf("an element or field is loaded by mov into a 32- or 64-bit register or by movzx, movsx or movsxd, or stored from a register or as a sized immediate, or is the memory operand of add, sub, and, or, xor or imul")
	}
	for _, o := range ops {
		if o.heap {
			return "", nil, fmt.Errorf("only mov, movzx, movsx, movsxd, add, sub, and, or, xor and imul read or write an element or field")
		}
	}
	// An argument on the stack of 8 or 16 bits: movzx or movsx of its bytes.
	if (mnemonic == "movzx" || mnemonic == "movsx" || mnemonic == "movsxd") && len(ops) == 2 && ops[1].slot {
		ok := ops[0].reg && ((mnemonic == "movsxd" && ops[0].bits == 64 && ops[1].bits == 32) ||
			(mnemonic == "movzx" && ops[0].bits == 32 && (ops[1].bits == 8 || ops[1].bits == 16)) ||
			(mnemonic == "movsx" && (ops[0].bits == 32 || ops[0].bits == 64) && (ops[1].bits == 8 || ops[1].bits == 16)))
		if !ok {
			return "", nil, fmt.Errorf("movzx, movsx and movsxd read a byte, a word or a dword of a stack slot into a wider register")
		}
		return "mov" + mnemonic[3:4] + suffix(ops[1].bits) + suffix(ops[0].bits), [][]string{{"m" + strconv.Itoa(ops[1].bits)}, kinds(ops[0])}, nil
	}
	if mnemonic == "mov" && len(ops) == 2 && (ops[0].slot || ops[1].slot) {
		switch {
		case ops[0].reg && ops[1].slot && ops[1].bits == 0 && ops[0].bits >= 32:
			return "mov" + suffix(ops[0].bits), [][]string{{"m" + strconv.Itoa(ops[0].bits)}, kinds(ops[0])}, nil
		case ops[0].slot && ops[0].bits == 0 && ops[1].reg && ops[1].bits >= 32:
			return "mov" + suffix(ops[1].bits), [][]string{kinds(ops[1]), {"m" + strconv.Itoa(ops[1].bits)}}, nil
		case ops[0].slot && (ops[0].bits == 32 || ops[0].bits == 64) && ops[1].imm != nil:
			return "mov" + suffix(ops[0].bits), [][]string{{"imm"}, {"m" + strconv.Itoa(ops[0].bits)}}, nil
		}
		return "", nil, fmt.Errorf("a stack slot moves to or from a 32- or 64-bit register, or takes a sized immediate")
	}
	for _, o := range ops {
		if o.slot {
			return "", nil, fmt.Errorf("only mov reads or writes a stack slot")
		}
	}
	switch mnemonic {
	case "ret":
		if len(ops) != 0 {
			return "", nil, fmt.Errorf("ret takes nothing")
		}
		return "retq", nil, nil
	case "nop":
		// B2.4: the one-byte filler (0x90).
		if len(ops) != 0 {
			return "", nil, fmt.Errorf("nop takes nothing here")
		}
		return "nop", nil, nil
	case "div":
		if len(ops) != 1 || !ops[0].reg || ops[0].bits < 32 {
			return "", nil, fmt.Errorf("div takes a 32- or 64-bit register here")
		}
		return "div" + suffix(ops[0].bits), [][]string{kinds(ops[0])}, nil
	case "push", "pop":
		if len(ops) != 1 || !ops[0].reg || ops[0].bits != 64 {
			return "", nil, fmt.Errorf("%s takes a 64-bit register here", mnemonic)
		}
		return mnemonic + "q", [][]string{kinds(ops[0])}, nil
	case "movsx", "movzx", "movsxd":
		if len(ops) != 2 || !ops[0].reg || !ops[1].reg || ops[1].bits >= ops[0].bits || (mnemonic == "movsxd") != (ops[1].bits == 32) {
			return "", nil, fmt.Errorf("bad operands")
		}
		return "mov" + mnemonic[3:4] + suffix(ops[1].bits) + suffix(ops[0].bits), [][]string{kinds(ops[1]), kinds(ops[0])}, nil
	case "lea":
		if len(ops) != 2 || !ops[0].reg || !ops[1].mem || ops[0].bits < 32 {
			return "", nil, fmt.Errorf("lea takes a 32- or 64-bit register and an address")
		}
		return "lea" + suffix(ops[0].bits), [][]string{{"m" + strconv.Itoa(ops[0].bits)}, kinds(ops[0])}, nil
	}
	for _, o := range ops {
		if o.mem {
			return "", nil, fmt.Errorf("only lea takes an address")
		}
	}
	if len(ops) == 0 || !ops[0].reg {
		return "", nil, fmt.Errorf("the destination is not a register")
	}
	bits := ops[0].bits
	shift := strings.HasPrefix(mnemonic, "sh") || strings.HasPrefix(mnemonic, "sa") || strings.HasPrefix(mnemonic, "ro")
	for k, o := range ops[1:] {
		if o.reg && o.bits != bits && !(shift && k == 0 && o.text == "cl") {
			return "", nil, fmt.Errorf("operand widths differ")
		}
	}
	att := mnemonic + suffix(bits)
	if mnemonic == "mov" && bits == 64 && len(ops) == 2 && !ops[1].reg && !ops[1].imm.within(1<<31, 1<<31, false) {
		att = "movabsq"
	}
	var out [][]string
	for k := len(ops) - 1; k >= 0; k-- {
		if att == "movabsq" && !ops[k].reg {
			out = append(out, []string{"imm64"})
		} else {
			out = append(out, kinds(ops[k]))
		}
	}
	return att, out, nil
}

// Checks one .asm file as goose-goose writes it: the layout, the registers,
// and each instruction's form. Returns the Goose function's name, from the
// header comment, and the forms used (as AT&T keys).
// `%line N+0 file` (goose-goose's --lines), the line a positive number,
// the file bare where it has no blank, quote, backquote or %, else quoted.
var lineDirectivePattern = regexp.MustCompile(`^%line [1-9][0-9]{0,9}\+0 ([^ '"` + "`" + `%]+|'[^']+'|"[^"]+")$`)

func checkAssembly(path string, allowedForms map[string]bool) (string, []string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return "", nil, err
	}
	symbol := strings.TrimSuffix(filepath.Base(path), ".asm")
	if !namePattern.MatchString(symbol) || !functionSymbol.MatchString(symbol) {
		return "", nil, fmt.Errorf("%s: not a file gg_<name>_<id>.asm", path)
	}
	var function string
	var forms []string
	// The lines in order, without comments and blank lines.
	var lines []string
	text := string(data)
	if !strings.HasSuffix(text, "\n") {
		return "", nil, fmt.Errorf("%s: no newline at the end", path)
	}
	for n, raw := range strings.Split(strings.TrimSuffix(text, "\n"), "\n") {
		for _, c := range raw {
			if c > 126 || (c < 32 && c != '\t') {
				return "", nil, fmt.Errorf("%s:%d: only printable ASCII and tabs", path, n+1)
			}
		}
		code := raw
		if i := strings.IndexByte(code, ';'); i >= 0 {
			comment := code[i+1:]
			code = code[:i]
			if strings.HasPrefix(comment, " goose-goose: ") && function == "" {
				rest := strings.TrimPrefix(comment, " goose-goose: ")
				if j := strings.IndexByte(rest, '('); j > 0 {
					function = rest[:j]
				}
			}
		}
		code = strings.Join(strings.Fields(code), " ")
		// goose-goose's --lines: `%line N+0 file.goose` before the
		// instructions from Goose line N, which no form check reads.
		if strings.HasPrefix(code, "%line") {
			if !lineDirectivePattern.MatchString(code) {
				return "", nil, fmt.Errorf("%s:%d: %q: not %%line N+0 file", path, n+1, code)
			}
			continue
		}
		if code != "" {
			lines = append(lines, code)
		}
	}
	if len(lines) < 4 {
		return "", nil, fmt.Errorf("%s: too short", path)
	}
	head := []string{"section .text", "global " + symbol}
	for i, want := range head {
		if lines[i] != want {
			return "", nil, fmt.Errorf("%s: line %d of the code is %q, not %q", path, i+1, lines[i], want)
		}
	}
	// The functions it calls: `extern` lines before its label (Graken's
	// reader takes them after `section .text`), each another goose function
	// or one of the runtime's helpers the C defines for the assembly.
	externs := map[string]bool{symbol: true}
	at := 2
	for at < len(lines) && strings.HasPrefix(lines[at], "extern ") {
		name := strings.TrimPrefix(lines[at], "extern ")
		if !externNamePattern.MatchString(name) || externs[name] {
			return "", nil, fmt.Errorf("%s: %q: an extern names another gg_<name>_<id> or a gg_asm_ helper, once", path, lines[at])
		}
		externs[name] = true
		at++
	}
	if at >= len(lines) || lines[at] != symbol+":" {
		return "", nil, fmt.Errorf("%s: no label %s: after the externs", path, symbol)
	}
	body := lines[at+1:]
	if len(body) == 0 {
		return "", nil, fmt.Errorf("%s: too short", path)
	}
	last := body[len(body)-1]
	if last != "ret" && !strings.HasPrefix(last, "jmp ") && !panicHelpers[strings.TrimPrefix(last, "call ")] {
		return "", nil, fmt.Errorf("%s: the last line is %q, not ret, jmp or the call of the panic path", path, last)
	}
	// The local labels, each defined once; the callee-saved registers the
	// function pushes first, which each ret must have popped just before,
	// in the reverse order.
	labels := map[string]bool{}
	for _, line := range body {
		if strings.HasSuffix(line, ":") {
			name := strings.TrimSuffix(line, ":")
			if !localLabelPattern.MatchString(name) {
				return "", nil, fmt.Errorf("%s: %q: after the function's label only NASM local labels (.name:)", path, line)
			}
			if labels[name] {
				return "", nil, fmt.Errorf("%s: %q: the label is defined twice", path, line)
			}
			labels[name] = true
		}
	}
	var pushed []string
	for _, line := range body {
		r, ok := strings.CutPrefix(line, "push ")
		if !ok || calleeSaved[r] == nil {
			break
		}
		pushed = append(pushed, r)
	}
	saved := map[string]bool{}
	for _, r := range pushed {
		saved[r] = true
	}
	// A tail call (B2.4), `jmp` to a name an extern line declares, leaves as
	// a ret does: after the pops.
	tail := func(line string) bool {
		rest, ok := strings.CutPrefix(line, "jmp ")
		return ok && externs[rest]
	}
	for k, line := range body {
		if line != "ret" && !tail(line) {
			continue
		}
		for j := range pushed {
			want := "pop " + pushed[len(pushed)-1-j]
			if k-len(pushed)+j < len(pushed) || body[k-len(pushed)+j] != want {
				return "", nil, fmt.Errorf("%s: a ret not just after %d pops of the pushed registers in the reverse order", path, len(pushed))
			}
		}
	}
	for _, line := range body {
		if strings.HasSuffix(line, ":") {
			continue
		}
		mnemonic, rest, _ := strings.Cut(line, " ")
		switch mnemonic {
		case "section", "global", "extern", "static", "bits", "default":
			return "", nil, fmt.Errorf("%s: %q: only instructions after the label", path, line)
		}
		if !mnemonicPattern.MatchString(mnemonic) {
			return "", nil, fmt.Errorf("%s: %q: bad mnemonic", path, line)
		}
		// B3: no call or jump of data.
		if (mnemonic == "jmp" || mnemonic == "call") && dataExterns[rest] {
			return "", nil, fmt.Errorf("%s: %q: %s is data, not a function", path, line, rest)
		}
			// A call: of a name the file declares extern, or of its own.
		if mnemonic == "jmp" && externs[rest] {
			if !allowedForms["jmp\tlabel"] {
				return "", nil, fmt.Errorf("%s: %q: the form (jmp label) is not allowed", path, line)
			}
			forms = append(forms, "jmp label")
			continue
		}
		if mnemonic == "call" {
			if !externs[rest] {
				return "", nil, fmt.Errorf("%s: %q: a call of a name no extern line declares", path, line)
			}
			if !allowedForms["callq\tlabel"] {
				return "", nil, fmt.Errorf("%s: %q: the form (callq label) is not allowed", path, line)
			}
			forms = append(forms, "callq label")
			continue
		}
		// The frame: `sub rsp, n` and `add rsp, n`, n a multiple of 8.
		if (mnemonic == "sub" || mnemonic == "add") && strings.HasPrefix(rest, "rsp, ") {
			v, ok := parseImmediate(strings.TrimPrefix(rest, "rsp, "))
			if !ok || v.neg || v.mag%8 != 0 || v.mag >= 1<<31 {
				return "", nil, fmt.Errorf("%s: %q: the frame changes by a multiple of 8", path, line)
			}
			if !allowedForms[mnemonic+"q\timm,r64"] {
				return "", nil, fmt.Errorf("%s: %q: the form (%sq imm,r64) is not allowed", path, line, mnemonic)
			}
			forms = append(forms, mnemonic+"q imm,r64")
			continue
		}
		var ops []operand
		if rest != "" {
			for _, o := range strings.Split(rest, ",") {
				o = strings.TrimSpace(o)
				// [rsp] and [rsp+n] read or written by mov are a stack slot;
				// elsewhere (lea, an operation on memory: B2.4's frame areas)
				// an address like an element's, from rsp.
				movs := mnemonic == "mov" || mnemonic == "movzx" || mnemonic == "movsx" || mnemonic == "movsxd"
				slotAt := func(m []string) bool {
					if m[1] == "byte" || m[1] == "word" {
						return false
					}
					if m[2] == "" {
						return true
					}
					n, err := strconv.ParseUint(m[2], 10, 64)
					return err == nil && n%8 == 0 && n < 1<<31
				}
				if m := stackSlotPattern.FindStringSubmatch(o); m != nil && movs && slotAt(m) {
					bits := map[string]int{"": 0, "byte": 8, "word": 16, "dword": 32, "qword": 64}[m[1]]
					ops = append(ops, operand{text: o, mem: true, slot: true, bits: bits})
					continue
				}
				if bits, ok := registerBits[o]; ok {
					if !callerSaved[o] && !saved[calleeSavedOf[o]] {
						return "", nil, fmt.Errorf("%s: %q: %s is not a register the caller saves, nor one the function pushes", path, line, o)
					}
					ops = append(ops, operand{text: o, reg: true, bits: bits})
					continue
				}
				if localLabelPattern.MatchString(o) {
					if !labels[o] {
						return "", nil, fmt.Errorf("%s: %q: no label %s in the file", path, line, o)
					}
					ops = append(ops, operand{text: o, label: true})
					continue
				}
				if strings.HasPrefix(o, "[") && strings.HasSuffix(o, "]") && mnemonic == "lea" {
					if ok, err := globalsAddress(o, externs); ok {
						if err != nil {
							return "", nil, fmt.Errorf("%s: %q: %v", path, line, err)
						}
					} else if err := parseAddress(o, saved); err != nil {
						return "", nil, fmt.Errorf("%s: %q: %v", path, line, err)
					}
					ops = append(ops, operand{text: o, mem: true})
					continue
				}
				if m := heapPattern.FindStringSubmatch(o); m != nil {
					if ok, err := globalsAddress(m[2], externs); ok {
						if err != nil {
							return "", nil, fmt.Errorf("%s: %q: %v", path, line, err)
						}
					} else if err := parseAddress(m[2], saved); err != nil {
						return "", nil, fmt.Errorf("%s: %q: %v", path, line, err)
					}
					bits := map[string]int{"": 0, "byte": 8, "word": 16, "dword": 32, "qword": 64}[m[1]]
					ops = append(ops, operand{text: o, mem: true, heap: true, bits: bits})
					continue
				}
				v, ok := parseImmediate(o)
				if !ok {
					return "", nil, fmt.Errorf("%s: %q: %s is a label operand, or no number", path, line, o)
				}
				ops = append(ops, operand{text: o, imm: v})
			}
		}
		att, kinds, err := attForm(mnemonic, ops)
		if err != nil {
			// [rsp+n] that no stack slot's form takes (a byte or word
			// register stored, B2.4): an element of a frame area.
			retried := false
			for k := range ops {
				if ops[k].slot {
					ops[k].slot, ops[k].heap, retried = false, true, true
				}
			}
			if retried {
				att, kinds, err = attForm(mnemonic, ops)
			}
		}
		if err != nil {
			return "", nil, fmt.Errorf("%s: %q: %v", path, line, err)
		}
		for _, o := range ops {
			if o.imm != nil && !immediateOK(att, o.imm, operationBits(att)) {
				return "", nil, fmt.Errorf("%s: %q: immediate %s out of range", path, line, o.text)
			}
		}
		keys := []string{""}
		for _, k := range kinds {
			var next []string
			for _, prefix := range keys {
				for _, choice := range k {
					if prefix == "" {
						next = append(next, choice)
					} else {
						next = append(next, prefix+","+choice)
					}
				}
			}
			keys = next
		}
		form := ""
		for _, k := range keys {
			if k == "" {
				k = "-"
			}
			if allowedForms[att+"\t"+k] {
				form = att + " " + k
				break
			}
		}
		if form == "" {
			return "", nil, fmt.Errorf("%s: %q: the form (%s) is not allowed", path, line, att)
		}
		forms = append(forms, form)
	}
	if function == "" {
		return "", nil, fmt.Errorf("%s: no '; goose-goose: name(...)' comment", path)
	}
	return function, forms, nil
}

// The assembler's format flags for a link mode.
func assemblerFlags(mode string) []string {
	if *asFlags != "" {
		return strings.Fields(*asFlags)
	}
	if mode == "macho" {
		return []string{"-f", "macho64", "--gprefix", "_"}
	}
	return []string{"-f", "elf64"}
}

// Assembles each .asm file into an object beside it.
func assemble(files []string, mode string) ([]string, error) {
	var objects []string
	for _, f := range files {
		o := strings.TrimSuffix(f, ".asm") + ".o"
		args := append(append([]string{}, assemblerFlags(mode)...), "-o", o, f)
		if err := build(*assembler, args...); err != nil {
			return nil, err
		}
		objects = append(objects, o)
	}
	return objects, nil
}

// The C compiler's arguments that link the assembler's objects with C for
// a link mode: x86-64 on macOS, and on Linux a stack that is not
// executable, which goose-asm's objects do not ask for, nor nasm's.
func linkFlags(mode string, args []string) []string {
	if mode == "macho" {
		return append([]string{"-arch", "x86_64"}, args...)
	}
	return append(args, "-Wl,-z,noexecstack")
}

// ---- One program ---------------------------------------------------------

type report struct {
	lines     int
	functions int
	forms     []string
}

// ---- (d): each function against its C version ----------------------------

// A function the backend took, as h.c declares it extern: its C result and
// parameter types, the last of which is the stack base nothing reads.
type signature struct {
	id          string
	sym         string // its symbol, gg_<name>_<id> (function_symbol)
	result      string
	params      []string
	goose       []string // the parameters' Goose types, from the .asm file's header
	gooseResult string   // and the result's
}

var externPattern = regexp.MustCompile(`(?m)^extern ([a-z0-9_]+) (gg_[A-Za-z0-9_]*_([0-9]+))\((.*)\);$`)

// The functions h.c declares extern.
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
			if len(words) == 0 {
				continue
			}
			// `struct gg_frame_N *parent`: the `*` belongs to the type, not the name.
			last := words[len(words)-1]
			typ := ""
			if len(words) > 1 {
				typ = strings.Join(words[:len(words)-1], " ")
			}
			for strings.HasPrefix(last, "*") {
				typ += "*"
				last = last[1:]
			}
			if typ == "" {
				typ = last
			}
			sig.params = append(sig.params, typ)
		}
		out = append(out, sig)
	}
	return out, nil
}

// The functions (d) calls on random arguments: not main (B2.5), whose run
// is the program's, nor a function that runs a statement in C (an island,
// a print), whose output the program's run compares, nor a nested function
// (B3), whose C takes the parent's frame.
func callable(sigs []signature, sDir string) []signature {
	var out []signature
	for _, sig := range sigs {
		data, err := os.ReadFile(filepath.Join(sDir, sig.sym+".asm"))
		if err != nil {
			out = append(out, sig)
			continue
		}
		text := string(data)
		if strings.HasPrefix(text, "; goose-goose: main(") || strings.Contains(text, "\nextern gg_island_") {
			continue
		}
		nested := false
		for _, p := range sig.params {
			if strings.Contains(p, "gg_frame_") {
				nested = true
			}
		}
		if nested {
			continue
		}
		out = append(out, sig)
	}
	return out
}

// The parameters' Goose types an .asm file's header names: `; goose-goose:
// name(u8, bool) -> u32, ...`.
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

// goose-goose's C for a program, with a copy of each function in sigs
// under a prefix, defined outside the file and never inlined, and main
// renamed, so that it links beside another main and the assembly
// functions. The originals stay as they are: a function the copy calls is
// the file's own, which the C compiler inlines into the copy as it would
// into its caller (B2.2: a function in assembly that calls another is
// timed and checked against its C with the callee inlined where the C
// compiler inlines it).
func renamedC(cFile, prefix string, sigs []signature) (string, error) {
	data, err := os.ReadFile(cFile)
	if err != nil {
		return "", err
	}
	return renamedText(string(data), prefix, sigs)
}

func renamedText(text, prefix string, sigs []signature) (string, error) {
	var copies strings.Builder
	for _, sig := range sigs {
		start := regexp.MustCompile(`(?m)^static [a-z0-9_]+ ` + sig.sym + `\(.*\) \{$`).FindStringIndex(text)
		if start == nil {
			return "", fmt.Errorf("no definition of %s in the C", sig.sym)
		}
		end := strings.Index(text[start[0]:], "\n}\n")
		if end < 0 {
			return "", fmt.Errorf("%s's definition has no end", sig.sym)
		}
		body := text[start[0] : start[0]+end+3]
		name := regexp.MustCompile(`^static ([a-z0-9_]+) ` + sig.sym + `\(`)
		copies.WriteString(name.ReplaceAllString(body, "__attribute__((noinline)) $1 "+prefix+sig.sym+"("))
	}
	return "#define main gg_program_main_" + strings.TrimSuffix(prefix, "_") + "\n" + text + copies.String(), nil
}

// The bits of rax the backend's convention promises for a result of a C
// type, and the C expression of them from its C version's value v: an 8-
// or 16-bit result's low bits, a 32-bit one zero-extended, a 64-bit one
// whole.
func resultMask(result string) string {
	switch result {
	case "int8_t", "uint8_t":
		return "0xffu"
	case "int16_t", "uint16_t":
		return "0xffffu"
	}
	return "0xffffffffffffffffu"
}

func modelResult(result, v string) string {
	switch result {
	case "int32_t", "uint32_t":
		return "(uint64_t)(uint32_t)" + v
	}
	return "((uint64_t)" + v + " & " + resultMask(result) + ")"
}

// The C program of (d). B2.3: a reference argument (`&N` in the file's
// header) points to N bytes of random contents, the same in a buffer for the
// assembly and one for its C; a slice (`[:]S`) has a random length from 0
// to 127 elements of S bytes, edges among them (0, 1, the powers of two and
// one either side), over such buffers; a struct (`{N}`) is N random bytes,
// passed in its eightbytes (the bits past it random for the assembly). Each
// buffer lies between 32 bytes of canaries in each arena. After both calls
// the buffers must hold the same bytes (unless both panicked) and every
// canary must be whole. A struct result in rax and rdx, or written where the
// hidden pointer points (`{Nm}`), is compared by its N bytes.
func abiProgram(sigs []signature, types string, runs []globalRun) string {
	var b strings.Builder
	b.WriteString(`#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <stddef.h>
#include <string.h>
#include <setjmp.h>
typedef struct { void *data; int64_t len; } gg_slice;
typedef struct { unsigned char *base; int64_t len; } gg_header;
typedef struct { unsigned char *base; size_t top, committed; } gg_stack;
typedef struct { gg_header *header; gg_stack *stack; } gg_reference;
typedef struct { uint64_t lo, hi; } gg_pair;
`)
	b.WriteString(types)
	b.WriteString(`
/* A panic (gg_fail's exit, renamed so in the C and the program's C) returns here, where a check runs. */
static jmp_buf jump;
static int checking;
_Noreturn void gg_test_exit(int code) { if (checking) longjmp(jump, 1); exit(code); }
static uint64_t state = 0x9E3779B97F4A7C15u;
static uint64_t next(void) { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state; }
/* An argument: random, or one whose low 8, 16, 32 or 64 bits are at an edge of a range and whose other bits are random. */
static const uint64_t edges[] = {0, 1, 2, 7, 8, 15, 16, 31, 32, 63, 64, 0x7f, 0x80, 0xff, 0x7fff, 0x8000, 0xffff, 0x7fffffff, 0x80000000, 0xffffffff, 0x7fffffffffffffffu, 0x8000000000000000u, 0xffffffffffffffffu};
static uint64_t pick(void) {
	uint64_t r = next();
	if (r & 1) return next();
	int w = 8 << ((r >> 1) & 3);
	uint64_t mask = w == 64 ? ~(uint64_t)0 : (((uint64_t)1 << w) - 1);
	return (next() & ~mask) | (edges[(r >> 3) % (sizeof edges / sizeof edges[0])] & mask);
}
/* An 8- or 16-bit argument as a C caller passes it: extended to 32 bits as its type is; bits 32 to 63 stay random. */
#define HIGH(a) ((a) & ~(uint64_t)0xffffffffu)
static uint64_t ext_int8_t(uint64_t a) { return HIGH(a) | (uint32_t)(int32_t)(int8_t)a; }
static uint64_t ext_uint8_t(uint64_t a) { return HIGH(a) | (uint32_t)(uint8_t)a; }
static uint64_t ext_int16_t(uint64_t a) { return HIGH(a) | (uint32_t)(int32_t)(int16_t)a; }
static uint64_t ext_uint16_t(uint64_t a) { return HIGH(a) | (uint32_t)(uint16_t)a; }
/* A boolean argument: 0 or 1, extended to 32 bits as a C caller passes a uint8_t. */
static uint64_t ext_bool(uint64_t a) { return HIGH(a) | (a & 1); }
/* B2.3: memory. Each argument k's buffers, for the assembly and for its C, at 32 bytes into an arena of canaries. */
#define CANARY 0xa5
#define ROOM 2048
static unsigned char arena_asm[8][ROOM + 64], arena_c[8][ROOM + 64];
static void *fill(int k, long n) {
	memset(arena_asm[k], CANARY, ROOM + 64); memset(arena_c[k], CANARY, ROOM + 64);
	for (long i = 0; i < n; i++) { unsigned char v = (unsigned char)next(); arena_asm[k][32 + i] = v; arena_c[k][32 + i] = v; }
	return arena_c[k] + 32;
}
static int canaries(int k, long n) {
	for (long i = 0; i < 32; i++) if (arena_asm[k][i] != CANARY || arena_asm[k][32 + n + i] != CANARY || arena_c[k][i] != CANARY || arena_c[k][32 + n + i] != CANARY) return 0;
	return 1;
}
static const long lengths[] = {0, 1, 2, 3, 4, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127};
static long pick_length(void) { uint64_t r = next(); return (r & 1) ? (long)(next() % 128) : lengths[(r >> 1) % (sizeof lengths / sizeof lengths[0])]; }
`)
	if runs != nil {
		b.WriteString(globalsProgram(runs))
	}
	for _, sig := range sigs {
		b.WriteString(abiCheckFunction(sig, runs != nil))
	}
	b.WriteString("int main(int argc, char **argv) {\n\tlong calls = argc > 1 ? atol(argv[1]) : 1000;\n\tint bad = 0;\n")
	for _, sig := range sigs {
		fmt.Fprintf(&b, "\tbad += check_%s(calls) != 0;\n", sig.id)
	}
	fmt.Fprintf(&b, "\tprintf(\"%%d of %d functions differ\\n\", bad);\n\treturn bad != 0;\n}\n", len(sigs))
	return b.String()
}

// A header type's kind (B2.3): a reference to N bytes, a slice of S-byte
// elements, a struct of N bytes (in registers, or `m`: in memory); "" for
// an integer or a boolean.
func memoryKind(goose string) (kind string, n int, inMemory bool) {
	switch {
	case strings.HasPrefix(goose, "&"):
		n, _ = strconv.Atoi(goose[1:])
		return "ref", n, false
	case strings.HasPrefix(goose, "[:]"):
		n, _ = strconv.Atoi(goose[3:])
		return "slice", n, false
	case strings.HasPrefix(goose, "{") && strings.HasSuffix(goose, "}"):
		body := strings.TrimSuffix(goose[1:], "}")
		inMemory = strings.HasSuffix(body, "m")
		n, _ = strconv.Atoi(strings.TrimSuffix(body, "m"))
		return "struct", n, inMemory
	}
	return "", 0, false
}

// One function's check of (d).
func abiCheckFunction(sig signature, globals bool) string {
	var b strings.Builder
	n := len(sig.params) - 1
	resKind, resBytes, resMemory := memoryKind(sig.gooseResult)
	// The eightbytes of the arguments, as SysV places them: in the next six
	// registers while all of an argument's fit, else on the stack.
	type part struct{ expr string }
	var gprs [6]string
	var stack []string
	gpr := 0
	if resKind == "struct" && resMemory {
		gprs[0] = "(uint64_t)(uintptr_t)(arena_asm[7] + 32)"
		gpr = 1
	}
	place := func(parts []string) {
		if gpr+len(parts) <= 6 {
			for _, p := range parts {
				gprs[gpr] = p
				gpr++
			}
		} else {
			stack = append(stack, parts...)
		}
	}
	var setup, typed, format, show, after []string
	// B3: both programs' globals the same random integers and booleans
	// before the calls, and the same after them unless both panicked.
	if globals {
		setup = append(setup, "globals_fill();")
		after = append(after, "if (!got_panic && !want_panic && !globals_same()) memory_bad = 1;")
	}
	buffers := 0
	for k := 0; k <= n; k++ {
		if k == n {
			// The stack base: a valid one, which a callee in C may use.
			place([]string{"64"})
			typed = append(typed, "64")
			continue
		}
		goose := ""
		if k < len(sig.goose) {
			goose = sig.goose[k]
		}
		kind, bytes, inMemory := memoryKind(goose)
		switch kind {
		case "ref":
			setup = append(setup, fmt.Sprintf("void *m%d = fill(%d, %d);", k, buffers, bytes))
			place([]string{fmt.Sprintf("(uint64_t)(uintptr_t)(arena_asm[%d] + 32)", buffers)})
			typed = append(typed, fmt.Sprintf("(%s)m%d", sig.params[k], k))
			after = append(after, fmt.Sprintf("if (!canaries(%d, %d)) memory_bad = 1; if (!got_panic && memcmp(arena_asm[%d] + 32, arena_c[%d] + 32, %d)) memory_bad = 1;", buffers, bytes, buffers, buffers, bytes))
			format = append(format, "&%d")
			show = append(show, fmt.Sprintf(", %d", bytes))
			buffers++
		case "slice":
			setup = append(setup, fmt.Sprintf("long n%d = pick_length(); void *m%d = fill(%d, n%d * %d);", k, k, buffers, k, bytes))
			place([]string{fmt.Sprintf("(uint64_t)(uintptr_t)(arena_asm[%d] + 32)", buffers), fmt.Sprintf("(uint64_t)n%d", k)})
			typed = append(typed, fmt.Sprintf("(gg_slice){m%d, n%d}", k, k))
			after = append(after, fmt.Sprintf("if (!canaries(%d, n%d * %d)) memory_bad = 1; if (!got_panic && memcmp(arena_asm[%d] + 32, arena_c[%d] + 32, n%d * %d)) memory_bad = 1;", buffers, k, bytes, buffers, buffers, k, bytes))
			format = append(format, "[%ld]")
			show = append(show, fmt.Sprintf(", n%d", k))
			buffers++
		case "struct":
			// Its eightbytes: in registers (SysV's INTEGER class), or on
			// the stack whatever registers are left (the MEMORY class, B2.4).
			words := (bytes + 7) / 8
			setup = append(setup, fmt.Sprintf("uint64_t w%d[4] = {next(), next(), next(), next()}; %s s%d; memcpy(&s%d, w%d, %d);", k, sig.params[k], k, k, k, bytes))
			var parts []string
			for w := 0; w < words; w++ {
				parts = append(parts, fmt.Sprintf("w%d[%d]", k, w))
			}
			if inMemory {
				stack = append(stack, parts...)
			} else {
				place(parts)
			}
			typed = append(typed, fmt.Sprintf("s%d", k))
			format = append(format, "{%#llx}")
			show = append(show, fmt.Sprintf(", (unsigned long long)w%d[0]", k))
		default:
			var val string
			switch {
			case goose == "bool":
				val = "ext_bool(pick())"
			case sig.params[k] == "int8_t" || sig.params[k] == "uint8_t" || sig.params[k] == "int16_t" || sig.params[k] == "uint16_t":
				val = "ext_" + sig.params[k] + "(pick())"
			default:
				val = "pick()"
			}
			setup = append(setup, fmt.Sprintf("uint64_t a%d = %s;", k, val))
			// On the stack, where callers need not extend it: its bits
			// above its type random (a boolean still 0 or 1 below).
			if gpr >= 6 || (gpr+1 > 6) {
				setup = append(setup, fmt.Sprintf("a%d = pick();", k))
				if goose == "bool" {
					setup = append(setup, fmt.Sprintf("a%d = HIGH(a%d) | (a%d & 1);", k, k, k))
				}
			}
			place([]string{fmt.Sprintf("a%d", k)})
			typed = append(typed, fmt.Sprintf("(%s)a%d", sig.params[k], k))
			format = append(format, "%#llx")
			show = append(show, fmt.Sprintf(", (unsigned long long)a%d", k))
		}
	}
	// The raw prototype: the registers in order (a hole the dummy 0), then
	// the stack's eightbytes.
	used := gpr
	if len(stack) > 0 {
		used = 6
	}
	var raw, rawTypes []string
	for g := 0; g < used; g++ {
		e := gprs[g]
		if e == "" {
			e = "0"
		}
		raw = append(raw, e)
		rawTypes = append(rawTypes, "uint64_t")
	}
	for _, e := range stack {
		raw = append(raw, e)
		rawTypes = append(rawTypes, "uint64_t")
	}
	rawResult := "uint64_t"
	switch {
	case sig.result == "void":
		rawResult = "void"
	case resKind == "struct" && !resMemory && resBytes > 8:
		rawResult = "gg_pair"
	}
	fmt.Fprintf(&b, "extern %s %s(%s);\n", rawResult, sig.sym, strings.Join(rawTypes, ", "))
	fmt.Fprintf(&b, "extern %s c_%s(%s);\n", sig.result, sig.sym, strings.Join(sig.params, ", "))
	fmt.Fprintf(&b, "static int check_%s(long calls) {\n\tint bad = 0;\n\tfor (long k = 0; k < calls; k++) {\n", sig.id)
	for _, l := range setup {
		b.WriteString("\t\t" + l + "\n")
	}
	b.WriteString("\t\tvolatile uint64_t got = 0, want = 0; volatile int got_panic = 0, want_panic = 0, memory_bad = 0;\n")
	room := 16
	if resBytes > room {
		room = resBytes
	}
	fmt.Fprintf(&b, "\t\tunsigned char got_bytes[%d] = {0}, want_bytes[%d] = {0};\n", room, room)
	call := fmt.Sprintf("%s(%s)", sig.sym, strings.Join(raw, ", "))
	ccall := fmt.Sprintf("c_%s(%s)", sig.sym, strings.Join(typed, ", "))
	b.WriteString("\t\tchecking = 1;\n")
	switch {
	case sig.result == "void":
		fmt.Fprintf(&b, "\t\tif (!setjmp(jump)) %s; else got_panic = 1;\n", call)
		fmt.Fprintf(&b, "\t\tif (!setjmp(jump)) %s; else want_panic = 1;\n", ccall)
	case resKind == "struct" && resMemory:
		// The hidden pointer: arena 7, canaries round it; rax must return it.
		b.WriteString("\t\tmemset(arena_asm[7], CANARY, ROOM + 64); memset(arena_c[7], CANARY, ROOM + 64);\n")
		fmt.Fprintf(&b, "\t\tif (!setjmp(jump)) { got = %s; memcpy(got_bytes, arena_asm[7] + 32, %d); if (got != (uint64_t)(uintptr_t)(arena_asm[7] + 32)) memory_bad = 1; } else got_panic = 1;\n", call, resBytes)
		fmt.Fprintf(&b, "\t\tif (!setjmp(jump)) { %s r = %s; memcpy(want_bytes, &r, %d); } else want_panic = 1;\n", sig.result, ccall, resBytes)
		fmt.Fprintf(&b, "\t\tif (!canaries(7, %d)) memory_bad = 1;\n", resBytes)
	case resKind == "struct" && resBytes > 8:
		fmt.Fprintf(&b, "\t\tif (!setjmp(jump)) { gg_pair p = %s; memcpy(got_bytes, &p, %d); } else got_panic = 1;\n", call, resBytes)
		fmt.Fprintf(&b, "\t\tif (!setjmp(jump)) { %s r = %s; memcpy(want_bytes, &r, %d); } else want_panic = 1;\n", sig.result, ccall, resBytes)
	case resKind == "struct":
		fmt.Fprintf(&b, "\t\tif (!setjmp(jump)) { uint64_t p = %s; memcpy(got_bytes, &p, %d); } else got_panic = 1;\n", call, resBytes)
		fmt.Fprintf(&b, "\t\tif (!setjmp(jump)) { %s r = %s; memcpy(want_bytes, &r, %d); } else want_panic = 1;\n", sig.result, ccall, resBytes)
	default:
		fmt.Fprintf(&b, "\t\tif (!setjmp(jump)) got = %s & %s; else got_panic = 1;\n", call, resultMask(sig.result))
		fmt.Fprintf(&b, "\t\tif (!setjmp(jump)) want = %s; else want_panic = 1;\n", modelResult(sig.result, ccall))
	}
	b.WriteString("\t\tchecking = 0;\n")
	for _, l := range after {
		b.WriteString("\t\t" + l + "\n")
	}
	if resKind == "struct" {
		// A struct is its bytes: the same, or not.
		fmt.Fprintf(&b, "\t\tgot = want = 0;\n\t\tif (memcmp(got_bytes, want_bytes, %d)) { got = 1; want = 2; }\n", resBytes)
	}
	fmt.Fprintf(&b, "\t\tif ((got_panic != want_panic || (!got_panic && got != want) || memory_bad) && bad++ < 3) printf(\"%s(%s) gives %%#llx%%s in the bits of rax it promises, its C %%#llx%%s%%s\\n\"%s, (unsigned long long)got, got_panic ? \" (a panic)\" : \"\", (unsigned long long)want, want_panic ? \" (a panic)\" : \"\", memory_bad ? \"; the memory or the globals differ, or a canary is broken\" : \"\");\n",
		sig.sym, strings.Join(format, ", "), strings.Join(show, ""))
	b.WriteString("\t}\n\treturn bad;\n}\n")
	return b.String()
}

// The types section of goose-goose's C (B2.3): the typedefs and packed
// structs it emits between its runtime and its helpers, for (d)'s calls of
// functions that take or return them.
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

// B3: gg_globals' bytes as goose-goose's C describes them where a function
// in assembly reads or writes a global variable (emitter.goose's
// c_global_kinds): runs of a count and a kind, i an integer's bytes, b a
// boolean's, - anything else. Nil where the C has no such comment.
type globalRun struct {
	n    int
	kind byte
}

var globalKindsPattern = regexp.MustCompile(`(?m)^/\* gg_globals bytes:((?: [0-9]+[ib-])*) \*/$`)

func globalRuns(cText string) []globalRun {
	m := globalKindsPattern.FindStringSubmatch(cText)
	if m == nil {
		return nil
	}
	runs := []globalRun{}
	for _, f := range strings.Fields(m[1]) {
		n, err := strconv.Atoi(f[:len(f)-1])
		if err != nil {
			return nil
		}
		runs = append(runs, globalRun{n, f[len(f)-1]})
	}
	return runs
}

// (d)'s globals: before each call, the same random bits in both programs'
// gg_globals (the assembly's, h.c's, and its C's, c.c's) wherever its bytes
// are an integer's, 0 or 1 where they are a boolean's, the rest as it is;
// after both calls (unless both panicked) those bytes must be the same.
func globalsProgram(runs []globalRun) string {
	var b strings.Builder
	b.WriteString("extern void *gg_test_globals_h(void);\nextern void *gg_test_globals_c(void);\nextern unsigned long gg_test_globals_size(void);\n")
	b.WriteString("static const struct { unsigned long n; char kind; } global_runs[] = {")
	for k, r := range runs {
		if k > 0 {
			b.WriteString(", ")
		}
		fmt.Fprintf(&b, "{%d, '%c'}", r.n, r.kind)
	}
	if len(runs) == 0 {
		b.WriteString("{0, '-'}")
	}
	b.WriteString(`};
static void globals_fill(void) {
	unsigned char *h = gg_test_globals_h(), *c = gg_test_globals_c();
	unsigned long size = gg_test_globals_size(), at = 0;
	for (unsigned long r = 0; r < sizeof global_runs / sizeof global_runs[0]; r++)
		for (unsigned long k = 0; k < global_runs[r].n && at < size; k++, at++) {
			if (global_runs[r].kind == 'i') { unsigned char v = (unsigned char)next(); h[at] = v; c[at] = v; }
			else if (global_runs[r].kind == 'b') { unsigned char v = (unsigned char)(next() & 1); h[at] = v; c[at] = v; }
		}
}
static int globals_same(void) {
	unsigned char *h = gg_test_globals_h(), *c = gg_test_globals_c();
	unsigned long size = gg_test_globals_size(), at = 0;
	for (unsigned long r = 0; r < sizeof global_runs / sizeof global_runs[0]; r++)
		for (unsigned long k = 0; k < global_runs[r].n && at < size; k++, at++)
			if (global_runs[r].kind != '-' && h[at] != c[at]) return 0;
	return 1;
}
`)
	return b.String()
}

// (d) for a program whose C is cFile and whose assembly objects h.c
// declares.
func abiCheck(dir, cFile, hFile string, objects []string, mode string) error {
	// The program's C with the assembly (h.c), main renamed: the functions
	// the assembly calls that stay in C, and the runtime's helpers.
	hText, err := os.ReadFile(hFile)
	if err != nil {
		return err
	}
	// B3: a program whose assembly reads or writes global variables (h.c
	// describes gg_globals' bytes then): each C file gives the address of
	// its own gg_globals, which (d) fills alike before each call.
	runs := globalRuns(string(hText))
	hRenamed := filepath.Join(dir, "hfuncs.c")
	hUnit := append([]byte("#define main gg_program_main_h\n"), hText...)
	if runs != nil {
		hUnit = append(hUnit, []byte("\nvoid *gg_test_globals_h(void) { return (void *)&gg_globals; }\nunsigned long gg_test_globals_size(void) { return sizeof gg_globals; }\n")...)
	}
	if err := os.WriteFile(hRenamed, hUnit, 0o644); err != nil {
		return err
	}
	sigs, err := externs(hFile)
	if err != nil {
		return err
	}
	if len(sigs) != len(objects) {
		return fmt.Errorf("h.c declares %d functions extern, and there are %d objects", len(sigs), len(objects))
	}
	for k := range sigs {
		asmFile := filepath.Join(filepath.Dir(objects[0]), sigs[k].sym+".asm")
		sigs[k].goose = gooseParams(asmFile)
		sigs[k].gooseResult = gooseResult(asmFile)
	}
	sigs = callable(sigs, filepath.Dir(objects[0]))
	if len(sigs) == 0 {
		return nil
	}
	cText, err := os.ReadFile(cFile)
	if err != nil {
		return err
	}
	renamed, err := renamedC(cFile, "c_", sigs)
	if err != nil {
		return err
	}
	cFuncs, abiFile, abiExe := filepath.Join(dir, "cfuncs.c"), filepath.Join(dir, "abi.c"), filepath.Join(dir, "abi")
	if runs != nil {
		renamed += "\nvoid *gg_test_globals_c(void) { return (void *)&gg_globals; }\n"
	}
	if err := os.WriteFile(cFuncs, []byte(renamed), 0o644); err != nil {
		return err
	}
	if err := os.WriteFile(abiFile, []byte(abiProgram(sigs, typeSection(string(cText)), runs)), 0o644); err != nil {
		return err
	}
	// gg_fail's exit, in both C files, returns to the check that panicked.
	hObj, cObj := filepath.Join(dir, "hfuncs.o"), filepath.Join(dir, "cfuncs.o")
	for _, unit := range [][2]string{{hRenamed, hObj}, {cFuncs, cObj}} {
		if err := build(*cc, linkFlags(mode, []string{"-O2", "-w", "-Dexit=gg_test_exit", "-c", "-o", unit[1], unit[0]})...); err != nil {
			return err
		}
	}
	link := append([]string{"-O2", "-w", "-o", abiExe, abiFile, cObj, hObj}, objects...)
	if err := build(*cc, append(linkFlags(mode, link), libraries()...)...); err != nil {
		return err
	}
	r, err := run("", abiExe, strconv.Itoa(*calls))
	if err != nil {
		return err
	}
	if r.code != 0 {
		return fmt.Errorf("(d) functions in assembly differ from their C on random arguments:\n%s", tail(r.stdout, 20))
	}
	return nil
}

func testProgram(program, work, mode string, allowedForms map[string]bool) (report, error) {
	var rep report
	name := strings.TrimSuffix(filepath.Base(program), ".goose")
	dir := filepath.Join(work, name)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return rep, err
	}
	// (a) The host goose.
	host, err := run("", *hostGoose, "run", program)
	if err != nil {
		return rep, fmt.Errorf("goose run: %v", err)
	}
	// A program that ends in a panic says so (`// exit: 1`); goose's
	// message is its own, so only goose-goose's C and its C with assembly
	// are compared on stderr.
	want, err := expectedExit(program)
	if err != nil {
		return rep, err
	}
	if host.code != want {
		return rep, fmt.Errorf("goose run: exit status %d, not %d\n%s", host.code, want, tail(host.stderr, 20))
	}
	rep.lines = bytes.Count(host.stdout, []byte("\n"))
	// (b) goose-goose's C.
	// The program's absolute path, so that its packages' headers are
	// written relative to the C file; and their native parts, linked as
	// goose links them.
	cFile, cExe, plan := filepath.Join(dir, "c.c"), filepath.Join(dir, "c"), filepath.Join(dir, "c.native")
	absolute, err := filepath.Abs(program)
	if err != nil {
		return rep, err
	}
	if err := build(*gg, "-o", cFile, "--native", plan, absolute); err != nil {
		return rep, err
	}
	nobjects, nlibs, why, err := nativeObjects(plan, dir, nil)
	if err != nil {
		return rep, err
	}
	if why != "" {
		return rep, fmt.Errorf("native parts: %s", why)
	}
	if err := build(*cc, append(append(append([]string{"-O2", "-w", "-o", cExe, cFile}, nobjects...), nlibs...), libraries()...)...); err != nil {
		return rep, err
	}
	cOnly, err := run("", cExe)
	if err != nil {
		return rep, err
	}
	if cOnly.code != host.code || !bytes.Equal(cOnly.stdout, host.stdout) {
		return rep, fmt.Errorf("goose-goose's C (exit %d) differs from goose run (exit %d): %s", cOnly.code, host.code, firstDifference(host.stdout, cOnly.stdout))
	}
	if mode == "none" {
		return rep, nil
	}
	// (c) goose-goose's C and assembly.
	sDir := filepath.Join(dir, "s")
	if err := os.MkdirAll(sDir, 0o755); err != nil {
		return rep, err
	}
	hFile, hExe := filepath.Join(dir, "h.c"), filepath.Join(dir, "h")
	if err := build(*gg, append(append([]string{"-o", hFile, "-s", sDir}, strings.Fields(*ggFlags)...), program)...); err != nil {
		return rep, err
	}
	files, err := filepath.Glob(filepath.Join(sDir, "*.asm"))
	if err != nil {
		return rep, err
	}
	sort.Strings(files)
	found := map[string]bool{}
	for _, f := range files {
		function, forms, err := checkAssembly(f, allowedForms)
		if err != nil {
			return rep, err
		}
		found[function] = true
		rep.forms = append(rep.forms, forms...)
	}
	rep.functions = len(files)
	expected, declared, err := expectedAssembly(program)
	if err != nil {
		return rep, err
	}
	if !declared && len(files) == 0 {
		return rep, fmt.Errorf("no function came out as assembly")
	}
	if declared {
		var missing, extra []string
		for n := range expected {
			if !found[n] {
				missing = append(missing, n)
			}
		}
		for n := range found {
			if !expected[n] {
				extra = append(extra, n)
			}
		}
		sort.Strings(missing)
		sort.Strings(extra)
		if len(missing) > 0 || len(extra) > 0 {
			return rep, fmt.Errorf("assembly expected for %v but not written; written for %v but not expected", missing, extra)
		}
	}
	objects, err := assemble(files, mode)
	if err != nil {
		return rep, err
	}
	link := append([]string{"-O2", "-w", "-o", hExe, hFile}, objects...)
	if err := build(*cc, append(linkFlags(mode, link), libraries()...)...); err != nil {
		return rep, err
	}
	hybrid, err := run("", hExe)
	if err != nil {
		return rep, err
	}
	if hybrid.code != host.code || !bytes.Equal(hybrid.stdout, host.stdout) {
		return rep, fmt.Errorf("goose-goose's C and assembly (exit %d) differ from goose run (exit %d): %s", hybrid.code, host.code, firstDifference(host.stdout, hybrid.stdout))
	}
	if !bytes.Equal(hybrid.stderr, cOnly.stderr) {
		return rep, fmt.Errorf("goose-goose's C and assembly print another error than its C: %s", firstDifference(cOnly.stderr, hybrid.stderr))
	}
	// (d) Each function against its C.
	if err := abiCheck(dir, cFile, hFile, objects, mode); err != nil {
		return rep, err
	}
	return rep, nil
}

func main() {
	flag.Parse()
	programs := flag.Args()
	if len(programs) == 0 {
		fmt.Fprintln(os.Stderr, "usage: go run tests/difftest.go [flags] program.goose...")
		os.Exit(2)
	}
	appleSilicon := runtime.GOOS == "darwin" && runtime.GOARCH == "arm64"
	mode := *asmMode
	if mode == "auto" {
		switch {
		case runtime.GOOS == "linux" && runtime.GOARCH == "amd64":
			mode = "elf"
		case runtime.GOOS == "darwin" && runtime.GOARCH == "amd64":
			mode = "macho"
		default:
			mode = "none"
			if !appleSilicon {
				fmt.Printf("difftest: no x86-64 here (%s/%s): (c) does not run\n", runtime.GOOS, runtime.GOARCH)
			}
		}
	}
	if mode == "none" && appleSilicon {
		fmt.Println("difftest: Apple silicon runs no x86-64 code, so (c) does not run")
	}
	if mode != "elf" && mode != "macho" && mode != "none" {
		fmt.Fprintf(os.Stderr, "difftest: -asm %s: want auto, elf, macho or none\n", mode)
		os.Exit(2)
	}
	allowedForms, err := readAllowed(*allowed)
	if err != nil {
		fmt.Fprintln(os.Stderr, "difftest:", err)
		os.Exit(2)
	}
	for _, p := range []*string{gg} {
		if abs, err := filepath.Abs(*p); err == nil {
			*p = abs
		}
	}
	if strings.ContainsRune(*assembler, filepath.Separator) {
		if abs, err := filepath.Abs(*assembler); err == nil {
			*assembler = abs
		}
	}
	if mode != "none" {
		if _, err := exec.LookPath(*assembler); err != nil {
			fmt.Fprintf(os.Stderr, "difftest: the assembler: %v\n", err)
			os.Exit(2)
		}
	}
	work, err := os.MkdirTemp("", "difftest-")
	if err != nil {
		fmt.Fprintln(os.Stderr, "difftest:", err)
		os.Exit(2)
	}
	failed := 0
	allForms := map[string]int{}
	for _, program := range programs {
		name := strings.TrimSuffix(filepath.Base(program), ".goose")
		rep, err := testProgram(program, work, mode, allowedForms)
		if err != nil {
			failed++
			fmt.Printf("FAIL %s: %v\n", name, err)
			continue
		}
		for _, f := range rep.forms {
			allForms[f]++
		}
		if mode == "none" {
			fmt.Printf("ok   %s: %d lines; goose run = goose-goose's C\n", name, rep.lines)
		} else {
			fmt.Printf("ok   %s: %d lines, %d functions in assembly (%s); goose run = goose-goose's C = C and assembly; each = its C on %d random calls\n", name, rep.lines, rep.functions, mode, *calls)
		}
	}
	if *showForms && len(allForms) > 0 {
		var names []string
		for f := range allForms {
			names = append(names, f)
		}
		sort.Strings(names)
		fmt.Printf("instruction forms (%d), each `allowed` in %s:\n", len(names), *allowed)
		for _, f := range names {
			fmt.Printf("  %-22s %d\n", f, allForms[f])
		}
	}
	// The work directory stays where a program failed, or with -keep.
	if *keep || failed > 0 {
		fmt.Println("work directory:", work)
	} else {
		os.RemoveAll(work)
	}
	if failed > 0 {
		fmt.Printf("difftest: %d of %d programs failed\n", failed, len(programs))
		os.Exit(1)
	}
	fmt.Printf("difftest: %d programs passed\n", len(programs))
}
