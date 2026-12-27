// difftest: the differential test of goose-goose's assembly backend.
//
// For each program it compares the exit status and the output of
//
//	(a) the host goose, `goose run program.goose`;
//	(b) goose-goose's C (`-o out.c`), built with the C compiler;
//	(c) goose-goose's C with `-s dir`, which leaves out the functions the
//	    backend takes and writes each as dir/gg_function_<id>.s, linked
//	    with those files.
//
// All three must match exactly. Before (c) is linked, every .s file is
// checked against the form Doppio's AsmRead reads (tools/asmread at Doppio
// 519cff12133ef034313107a7b46c8822be52f905): `.text` first, `.globl`,
// `.type N, @function`, the label, instructions, `retq` and `.size N, .-N`;
// only the registers the caller saves; no memory operand and no label
// operand; every instruction form a row of the allowed-instruction list
// marked `allowed`, read as AsmRead's formKeys reads it; and immediates
// in the ranges AsmRead's checkInstr accepts. The list is Doppio's
// tools/asmread/allowed-instructions.tsv at that commit, unchanged, in
// tests/doppio (Apache-2.0, as goose-goose is; SHA-256 cf9263a9...cceea).
//
// The `// asm:` lines of a program name the functions that must come out
// as assembly, and none other may, so that a function falling back to C
// fails the test rather than making it vacuous.
//
// (c) needs x86-64: on Linux x86-64 the files link as written (ELF); on
// macOS they are rewritten for Mach-O (a leading underscore, no `.type`,
// `.size` or comments) and built with -arch x86_64, which runs under Rosetta
// on Apple silicon. Elsewhere only (a) and (b) run.
//
// Usage, from the repository's root (`make difftest`):
//
//	go run tests/difftest.go [-goose goose] [-gg build/stage1] [-cc cc] [-asm auto|elf|macho|none] [-forms] [-keep] tests/b1/*.goose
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
	asmMode   = flag.String("asm", "auto", "how (c) links its .s files: elf, macho, none, or auto for this machine's")
	allowed   = flag.String("allowed", "tests/doppio/allowed-instructions.tsv", "Doppio's allowed-instruction list")
	showForms = flag.Bool("forms", false, "list the instruction forms the .s files use")
	keep      = flag.Bool("keep", false, "keep the work directory")
	timeout   = flag.Duration("timeout", 2*time.Minute, "the limit for each command")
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

// ---- The form AsmRead reads -------------------------------------------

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

// The general-purpose registers by width, as AsmRead's Lines names them,
// and the ones the caller saves, which alone may hold values here.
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
var mnemonicPattern = regexp.MustCompile(`^[a-z][a-z0-9]*$`)
var namePattern = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]*$`)

// AsmRead's parseInt: decimal without a leading zero, or 0x hex.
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

// What checkInstr requires of an immediate of an operation `bits` wide.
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

// The width Kraken gives an instruction: its suffix's.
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

// Checks one .s file as goose-goose writes it: the layout, the registers,
// and each instruction's form. Returns the Goose function's name, from the
// header comment, and the forms used.
func checkAssembly(path string, allowedForms map[string]bool) (string, []string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return "", nil, err
	}
	symbol := strings.TrimSuffix(filepath.Base(path), ".s")
	if !namePattern.MatchString(symbol) || strings.Contains(symbol, "__") || !strings.HasPrefix(symbol, "gg_function_") {
		return "", nil, fmt.Errorf("%s: not a file gg_function_<id>.s", path)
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
		if i := strings.IndexByte(code, '#'); i >= 0 {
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
		if code != "" {
			lines = append(lines, code)
		}
	}
	if len(lines) < 6 {
		return "", nil, fmt.Errorf("%s: too short", path)
	}
	head := []string{".text", ".globl " + symbol, ".type " + symbol + ", @function", symbol + ":"}
	for i, want := range head {
		if lines[i] != want {
			return "", nil, fmt.Errorf("%s: line %d of the code is %q, not %q", path, i+1, lines[i], want)
		}
	}
	if last := lines[len(lines)-1]; last != ".size "+symbol+", .-"+symbol {
		return "", nil, fmt.Errorf("%s: the last line is %q, not .size", path, last)
	}
	body := lines[4 : len(lines)-1]
	if body[len(body)-1] != "retq" {
		return "", nil, fmt.Errorf("%s: the last instruction is %q, not retq", path, body[len(body)-1])
	}
	for _, line := range body {
		if strings.HasPrefix(line, ".") || strings.HasSuffix(line, ":") || strings.Contains(line, ";") {
			return "", nil, fmt.Errorf("%s: %q: only instructions between the label and .size", path, line)
		}
		mnemonic, rest, _ := strings.Cut(line, " ")
		if !mnemonicPattern.MatchString(mnemonic) {
			return "", nil, fmt.Errorf("%s: %q: bad mnemonic", path, line)
		}
		if mnemonic == "retq" && rest != "" {
			return "", nil, fmt.Errorf("%s: %q: retq takes nothing", path, line)
		}
		// AsmRead's kinds: a register by its width (%cl as cl or r8), an
		// immediate as imm (imm64 for movabsq). No memory, no labels.
		kinds := [][]string{}
		if rest != "" {
			for _, operand := range strings.Split(rest, ",") {
				operand = strings.TrimSpace(operand)
				switch {
				case strings.HasPrefix(operand, "%"):
					name := operand[1:]
					bits, ok := registerBits[name]
					if !ok {
						return "", nil, fmt.Errorf("%s: %q: unknown register %s", path, line, operand)
					}
					if !callerSaved[name] {
						return "", nil, fmt.Errorf("%s: %q: %s is not a register the caller saves", path, line, operand)
					}
					if name == "cl" {
						kinds = append(kinds, []string{"cl", "r8"})
					} else {
						kinds = append(kinds, []string{"r" + strconv.Itoa(bits)})
					}
				case strings.HasPrefix(operand, "$"):
					v, ok := parseImmediate(operand[1:])
					if !ok {
						return "", nil, fmt.Errorf("%s: %q: bad immediate %s", path, line, operand)
					}
					if !immediateOK(mnemonic, v, operationBits(mnemonic)) {
						return "", nil, fmt.Errorf("%s: %q: immediate %s out of range", path, line, operand)
					}
					if mnemonic == "movabsq" {
						kinds = append(kinds, []string{"imm64"})
					} else {
						kinds = append(kinds, []string{"imm"})
					}
				default:
					return "", nil, fmt.Errorf("%s: %q: %s is a memory or label operand", path, line, operand)
				}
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
			if allowedForms[mnemonic+"\t"+k] {
				form = mnemonic + " " + k
				break
			}
		}
		if form == "" {
			return "", nil, fmt.Errorf("%s: %q: the form is not allowed", path, line)
		}
		forms = append(forms, form)
	}
	if function == "" {
		return "", nil, fmt.Errorf("%s: no '# goose-goose: name(...)' comment", path)
	}
	return function, forms, nil
}

// The file for Mach-O: the symbol with a leading underscore, without the
// ELF-only `.type` and `.size`, and without comments, some of which the
// Darwin assembler would read as directives.
func machO(data []byte) []byte {
	var out bytes.Buffer
	for _, line := range strings.SplitAfter(string(data), "\n") {
		trimmed := strings.TrimSpace(line)
		switch {
		case trimmed == "" || strings.HasPrefix(trimmed, "#"):
		case strings.HasPrefix(trimmed, ".type") || strings.HasPrefix(trimmed, ".size"):
		case strings.HasPrefix(trimmed, ".globl"):
			out.WriteString("\t.globl\t_" + strings.TrimSpace(strings.TrimPrefix(trimmed, ".globl")) + "\n")
		case strings.HasSuffix(trimmed, ":"):
			out.WriteString("_" + trimmed + "\n")
		default:
			out.WriteString(line)
		}
	}
	return out.Bytes()
}

// ---- One program ---------------------------------------------------------

type report struct {
	lines     int
	functions int
	forms     []string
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
	if host.code != 0 {
		return rep, fmt.Errorf("goose run: exit status %d\n%s", host.code, tail(host.stderr, 20))
	}
	rep.lines = bytes.Count(host.stdout, []byte("\n"))
	// (b) goose-goose's C.
	cFile, cExe := filepath.Join(dir, "c.c"), filepath.Join(dir, "c")
	if err := build(*gg, "-o", cFile, program); err != nil {
		return rep, err
	}
	if err := build(*cc, append([]string{"-O2", "-w", "-o", cExe, cFile}, libraries()...)...); err != nil {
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
	if err := build(*gg, "-o", hFile, "-s", sDir, program); err != nil {
		return rep, err
	}
	files, err := filepath.Glob(filepath.Join(sDir, "*.s"))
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
	link := []string{"-O2", "-w", "-o", hExe, hFile}
	if mode == "macho" {
		mDir := filepath.Join(dir, "macho")
		if err := os.MkdirAll(mDir, 0o755); err != nil {
			return rep, err
		}
		for _, f := range files {
			data, err := os.ReadFile(f)
			if err != nil {
				return rep, err
			}
			m := filepath.Join(mDir, filepath.Base(f))
			if err := os.WriteFile(m, machO(data), 0o644); err != nil {
				return rep, err
			}
			link = append(link, m)
		}
		link = append([]string{"-arch", "x86_64"}, link...)
	} else {
		link = append(link, files...)
		link = append(link, "-Wl,-z,noexecstack")
	}
	if err := build(*cc, append(link, libraries()...)...); err != nil {
		return rep, err
	}
	hybrid, err := run("", hExe)
	if err != nil {
		return rep, err
	}
	if hybrid.code != host.code || !bytes.Equal(hybrid.stdout, host.stdout) {
		return rep, fmt.Errorf("goose-goose's C and assembly (exit %d) differ from goose run (exit %d): %s", hybrid.code, host.code, firstDifference(host.stdout, hybrid.stdout))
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
	mode := *asmMode
	if mode == "auto" {
		switch {
		case runtime.GOOS == "linux" && runtime.GOARCH == "amd64":
			mode = "elf"
		case runtime.GOOS == "darwin":
			mode = "macho"
		default:
			mode = "none"
			fmt.Printf("difftest: no x86-64 here (%s/%s): (c) does not run\n", runtime.GOOS, runtime.GOARCH)
		}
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
			fmt.Printf("ok   %s: %d lines, %d functions in assembly (%s); goose run = goose-goose's C = C and assembly\n", name, rep.lines, rep.functions, mode)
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
