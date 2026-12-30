// goosetests: goose's own test suite through goose-goose.
//
// goose's test folder (goose.git/test) holds over a thousand programs, each
// with its blessed result in test/expected, and over two and a half thousand
// that the compiler must reject. goosetests runs them through goose-goose
// and counts how many it handles, against a baseline, so that a change that
// loses one fails and progress shows.
//
// The programs are the *.goose files directly in syntax/, typing/,
// lifetimes/, codegen/, runtime/, stdlib/, storage/, threads/, coroutines/,
// optimizer/ and spmd_fuzz_issues/ (subfolders hold the modules they
// import). Each is
//
//   - skipped where its first line marks it `parse-only` (no main),
//     `// xfail:` (goose itself gives a known wrong result) or
//     `// runtime-define: X=Y` (it needs a define of goose's runtime), and
//     where it has no expected output: syntax/lexer_tokens.goose, the token
//     fixture of `goose --tokens`, and spmd_fuzz_issues/, the fuzzer's
//     reductions, both of which goose's runner leaves out too. The other
//     markers ask goose's runner for more runs, and each program here runs
//     once: `par-test` (again with GOOSE_THREADS=1; goose-goose's runtime has
//     no thread pool), `runtime-debug` (with GS_DEBUG=1), `all-levels`
//     (also at -O1), `dump-runtime` (the parser's dump), `no-jit` (TinyCC).
//     `warning:` lists goose's warnings, which goose-goose does not give.
//   - checked with `stage1 --check`, run in an empty directory and without
//     GOOSE_STDLIB: goose-goose looks for the standard library there, else
//     in ./stdlib, so no program finds it, wherever the test folder is. A
//     program it rejects counts as `reject`, by the first line of the
//     message, without the file and position; a check that runs out of
//     time counts as a reject too, and is listed.
//   - built: `stage1 -o p.c`, then the C compiler (-O2, and -lm on Linux; on
//     the default stack, as goose's runner builds its programs), and run in
//     a directory of its own, since programs may write files, with a time
//     limit. Its stdout must equal expected/<name>.out byte for byte. Its
//     exit status must be nonzero where expected/<name>.aborts exists and
//     zero otherwise, and a run killed by a signal never counts as an abort:
//     goose-goose's runtime aborts with exit(1), and goose's runner relies
//     on the .stderr lines to tell an abort from a crash. These two decide
//     `match` or `differs`. Each nonblank line of expected/<name>.stderr
//     must appear in stderr; a run that matches but misses one is
//     `stderr-differs`, which still counts as matching, since goose-goose's
//     runtime words its errors its own way.
//   - with -asm, built again the way tests/difftest.go builds its (c):
//     `stage1 -o h.c -s dir`, the dir/*.asm files assembled by the
//     assembler (-as, goose-asm by default, make's build/goose-asm; ELF on
//     Linux x86-64, Mach-O on an Intel Mac, built for x86-64; Apple silicon
//     runs no x86-64 code, so there -asm auto is none) and linked, run, and
//     judged the same way. Where no function comes out as assembly, h.c is
//     p.c and nothing more runs. Where the C path matches and this one does
//     not, that is a backend bug, `asm-differs`, and fails the run whatever
//     the baseline says. The form of the .asm files is difftest's to check,
//     against Doppio's allowed list.
//
// Each *.goose file directly in errors/, errors_tc/ and errors_tc/recovery/
// (whose other subfolders hold imported modules) must be rejected by
// `stage1 --check`, unless its first line is an xfail marker (goose accepts
// it too). The messages are not compared. The ones goose-goose accepts are
// soundness gaps, and are listed.
//
// The baseline (tests/goosetests.baseline) names the commit of goose it was
// made against, the programs whose C path matches (`match`), those whose
// assembly path matches with at least one function in assembly, and how
// many (`asm`), and the rejection tests goose-goose accepts (`accepts`).
// The run fails (exit 1) if a program listed as matching no longer does or
// has fewer functions in assembly, or if a rejection test not listed is
// accepted; it prints what improved. -update rewrites the baseline. The
// assembly lines are checked, and rewritten, only where the assembly path
// runs.
//
// Usage, from the repository's root (`make goosetests`):
//
//	go run tests/goosetests.go [-tests ../goose.git/test] [-gg build/stage1] [-cc cc] [-as build/goose-asm] [-asflags '-f elf64'] [-j N] [-timeout 30s] [-asm auto|elf|macho|none] [-baseline tests/goosetests.baseline] [-update] [-work build/goosetests] [-keep] [-v]
//
// The work directory gets results.tsv, a line per program: its outcome and
// why, the assembly path's outcome (`none` where no function is in
// assembly) and its functions in assembly, and why. It keeps the files of
// each program that goose-goose accepts but does not get right (with -keep,
// of every program it built). The test folder is only read.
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
	"sync"
	"time"
)

var (
	testsFlag    = flag.String("tests", "../goose.git/test", "goose's test folder (goose.git/test)")
	gg           = flag.String("gg", "build/stage1", "the goose-goose compiler")
	cc           = flag.String("cc", envOr("CC", "cc"), "the C compiler")
	jobs         = flag.Int("j", runtime.NumCPU(), "how many programs run at once")
	timeout      = flag.Duration("timeout", 30*time.Second, "the limit for each command")
	asmMode      = flag.String("asm", "auto", "the assembly path: elf, macho, none, or auto for this machine's (none on Apple silicon)")
	assembler    = flag.String("as", "build/goose-asm", "the assembler for the .asm files (goose-asm's binary, or nasm)")
	asFlags      = flag.String("asflags", "", "the assembler's format flags (default: -f elf64, or -f macho64 --gprefix _ for -asm macho)")
	baselineFlag = flag.String("baseline", "tests/goosetests.baseline", "the baseline")
	update       = flag.Bool("update", false, "rewrite the baseline from this run")
	workFlag     = flag.String("work", "build/goosetests", "the work directory, for results.tsv and the files of programs that differ")
	keep         = flag.Bool("keep", false, "keep the files of every program built")
	verbose      = flag.Bool("v", false, "print every program's outcome and every reject reason")
	ggFlags      = flag.String("ggflags", "", "flags for goose-goose's -s build, before the program (--all: also what the eligibility rules keep in C)")
)

func envOr(name, fallback string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return fallback
}

// The folders of programs that run, and of programs that must be rejected.
var programFolders = []string{"syntax", "typing", "lifetimes", "codegen", "runtime", "stdlib", "storage", "threads", "coroutines", "optimizer", "spmd_fuzz_issues"}
var rejectionFolders = []string{"errors", "errors_tc", "errors_tc/recovery"}

// What can come of a program, in the table's order: each program has one.
const (
	skip          = "skip"
	reject        = "reject"
	emitFail      = "emit-fail"
	ccFail        = "cc-fail"
	timedOut      = "timeout"
	differs       = "differs"
	stderrDiffers = "stderr-differs"
	match         = "match"
)

var programKinds = []string{skip, reject, emitFail, ccFail, timedOut, differs, stderrDiffers, match}

// What can come of a rejection test besides a skip: rejected with a
// diagnostic, or by a crash or a hang, or accepted.
const (
	rejected = "rejected"
	crashed  = "crashed"
	accepted = "accepted"
)

var rejectionKinds = []string{skip, rejected, crashed, accepted}

// The assembly path's outcomes besides match, stderr-differs and differs.
const (
	asmNotRun = ""     // the C path did not get that far, or -asm none
	asmNone   = "none" // no function in assembly: h.c is p.c
)

func matches(kind string) bool { return kind == match || kind == stderrDiffers }

// One test file and what came of it.
type item struct {
	program   string // its path in the test folder, with slashes
	folder    string
	path      string // its absolute path
	rejection bool   // from errors/ or errors_tc/
	kind      string
	detail    string
	asm       string
	asmDetail string
	functions int // in assembly
	kept      bool
	err       error // goosetests itself could not run a command
}

// ---- Running commands ------------------------------------------------------

// A command's exit status and output.
type result struct {
	code     int
	signal   string // what ended it, where a signal did ("signal: segmentation fault")
	timedOut bool
	stdout   []byte
	stderr   []byte
}

// A buffer that keeps the first `limit` bytes written to it: a program that
// prints without end must not take the memory with it.
type capped struct {
	buf   bytes.Buffer
	limit int
}

func (c *capped) Write(p []byte) (int, error) {
	if room := c.limit - c.buf.Len(); room > 0 {
		if len(p) > room {
			c.buf.Write(p[:room])
		} else {
			c.buf.Write(p)
		}
	}
	return len(p), nil
}

const outputLimit = 4 << 20

func run(dir string, name string, args ...string) (result, error) {
	ctx, cancel := context.WithTimeout(context.Background(), *timeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, name, args...)
	cmd.Dir = dir
	cmd.Env = environment
	cmd.WaitDelay = 2 * time.Second
	out, errOut := &capped{limit: outputLimit}, &capped{limit: outputLimit}
	cmd.Stdout, cmd.Stderr = out, errOut
	err := cmd.Run()
	r := result{stdout: out.buf.Bytes(), stderr: errOut.buf.Bytes()}
	if ctx.Err() == context.DeadlineExceeded {
		r.timedOut = true
		return r, nil
	}
	if exit, ok := err.(*exec.ExitError); ok {
		r.code = exit.ExitCode()
		if r.code == -1 {
			r.signal = exit.ProcessState.String()
		}
		return r, nil
	}
	return r, err
}

// The environment of every command: this one without GOOSE_STDLIB, so
// that no program finds the standard library.
var environment = func() []string {
	var env []string
	for _, v := range os.Environ() {
		if !strings.HasPrefix(v, "GOOSE_STDLIB=") {
			env = append(env, v)
		}
	}
	return env
}()

// The command line that runs goose-goose. On Linux it gets the 64 MiB stack
// the Makefile gives it there, by the soft limit; macOS has it from the link.
func ggCommand(args ...string) (string, []string) {
	if runtime.GOOS == "linux" {
		return "sh", append([]string{"-c", `ulimit -S -s 65536 2>/dev/null; exec "$0" "$@"`, *gg}, args...)
	}
	return *gg, args
}

func runGG(dir string, args ...string) (result, error) {
	name, argv := ggCommand(args...)
	return run(dir, name, argv...)
}

// The flags a C build needs here beyond the compiler's defaults.
func libraries() []string {
	if runtime.GOOS == "linux" {
		return []string{"-lm"}
	}
	return nil
}

// The first nonblank line of some output, at most n bytes of it.
func firstLine(b []byte, n int) string {
	for _, line := range strings.Split(string(b), "\n") {
		if line = strings.TrimSpace(line); line != "" {
			return clip(line, n)
		}
	}
	return ""
}

func clip(s string, n int) string {
	if len(s) > n {
		return s[:n] + "..."
	}
	return s
}

var positionPattern = regexp.MustCompile(`^.*?:\d+:\d+: (?:error: )?(.*)$`)

// Why a command failed, in a line: the first line of its diagnostic without
// the file and position ("path:line:column: error: "), the signal that
// ended it, or its exit status. Whether that was a crash rather than a
// diagnostic is the second result.
func failure(r result) (string, bool) {
	if r.signal != "" {
		return "killed by " + r.signal, true
	}
	text := r.stderr
	if len(bytes.TrimSpace(text)) == 0 {
		text = r.stdout
	}
	// The position goes before the line is cut, which keeps the message the
	// same wherever the tests are.
	line := firstLine(text, len(text))
	if m := positionPattern.FindStringSubmatch(line); m != nil {
		return clip(m[1], 200), false
	}
	if line == "" {
		return fmt.Sprintf("exit status %d", r.code), true
	}
	return clip(strings.TrimPrefix(line, "error: "), 200), strings.HasPrefix(line, "goose runtime error:")
}

// The first error a C compiler reports, without the file and position.
func ccError(r result) string {
	if r.timedOut {
		return "timed out"
	}
	for _, line := range strings.Split(string(r.stderr), "\n") {
		if i := strings.Index(line, "error: "); i >= 0 {
			return clip(line[i+len("error: "):], 200)
		}
	}
	why, _ := failure(r)
	return why
}

// ---- What goose's expected files say ----------------------------------------

type expectation struct {
	stdout []byte
	aborts bool
	stderr []string // the nonblank lines of the .stderr file, trimmed
}

func readExpectation(tests, stem string) (expectation, bool, error) {
	var e expectation
	base := filepath.Join(tests, "expected", stem)
	out, err := os.ReadFile(base + ".out")
	if os.IsNotExist(err) {
		return e, false, nil
	}
	if err != nil {
		return e, false, err
	}
	e.stdout = out
	if _, err := os.Stat(base + ".aborts"); err == nil {
		e.aborts = true
	}
	if data, err := os.ReadFile(base + ".stderr"); err == nil {
		for _, line := range strings.Split(string(data), "\n") {
			if line = strings.TrimSpace(line); line != "" {
				e.stderr = append(e.stderr, line)
			}
		}
	}
	return e, true, nil
}

// The first line where a program's output departs from the expected one.
func firstDifference(want, got []byte) string {
	if bytes.Equal(bytes.TrimRight(want, "\n"), bytes.TrimRight(got, "\n")) {
		return "only in the newlines at the end, which goose's runner ignores"
	}
	lw := strings.Split(string(want), "\n")
	lg := strings.Split(string(got), "\n")
	for i := 0; i < len(lw) || i < len(lg); i++ {
		switch {
		case i >= len(lw):
			return fmt.Sprintf("line %d: %s printed past the end", i+1, quote(lg[i]))
		case i >= len(lg):
			return fmt.Sprintf("line %d: %s expected, the output ends", i+1, quote(lw[i]))
		case lw[i] != lg[i]:
			return fmt.Sprintf("line %d: %s expected, %s printed", i+1, quote(lw[i]), quote(lg[i]))
		}
	}
	return "same lines"
}

func quote(s string) string { return strconv.Quote(clip(s, 80)) }

// A run judged against goose's expected files: match, stderr-differs or
// differs, and why.
func judge(r result, e expectation) (string, string) {
	var why []string
	// goose's runner ignores the newlines at the end of the output.
	if !bytes.Equal(bytes.TrimRight(r.stdout, "\n"), bytes.TrimRight(e.stdout, "\n")) {
		why = append(why, "stdout "+firstDifference(e.stdout, r.stdout))
	}
	switch {
	case r.signal != "":
		why = append(why, "killed by "+r.signal)
	case e.aborts && r.code == 0:
		why = append(why, "exit 0 where it should abort")
	case !e.aborts && r.code != 0:
		why = append(why, fmt.Sprintf("exit %d: %s", r.code, firstLine(r.stderr, 120)))
	}
	if len(why) > 0 {
		return differs, strings.Join(why, "; ")
	}
	for _, line := range e.stderr {
		if !bytes.Contains(r.stderr, []byte(line)) {
			return stderrDiffers, fmt.Sprintf("no %s in stderr, which has %s", quote(line), quote(firstLine(r.stderr, 120)))
		}
	}
	return match, ""
}

// The first line of a program that needs a define of goose's runtime, as
// goose's runner reads it.
var definePattern = regexp.MustCompile(`^// runtime-define: \w+=\w+$`)

// Why a program does not run here, from its first line and whether it has
// an expected output, or "".
func skipReason(it *item, first string, hasExpected bool) string {
	switch {
	case strings.Contains(first, "parse-only"):
		return "parse-only"
	case strings.HasPrefix(first, "// xfail:"):
		return "xfail"
	case definePattern.MatchString(first):
		return "runtime-define"
	case it.program == "syntax/lexer_tokens.goose":
		return "the token fixture of goose --tokens"
	case !hasExpected:
		return "no expected output"
	}
	return ""
}

func readFirstLine(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	line, err := bufio.NewReader(f).ReadString('\n')
	if err != nil && line == "" {
		return "", nil
	}
	return strings.TrimRight(line, "\r\n"), nil
}

// ---- One program -----------------------------------------------------------

type setup struct {
	tests    string // the test folder
	programs string // the work directory's programs/
	empty    string // an empty directory to check in
	mode     string // the assembly path: elf, macho or none
}

func testRejection(it *item, s *setup) {
	first, err := readFirstLine(it.path)
	if err != nil {
		it.err = err
		return
	}
	if strings.HasPrefix(first, "// xfail:") {
		it.kind, it.detail = skip, "xfail"
		return
	}
	r, err := runGG(s.empty, "--check", it.path)
	switch {
	case err != nil:
		it.err = err
	case r.timedOut:
		it.kind, it.detail = crashed, "--check timed out"
	case r.code == 0:
		it.kind = accepted
	default:
		why, crash := failure(r)
		it.kind, it.detail = rejected, why
		if crash {
			it.kind = crashed
		}
	}
}

func testProgram(it *item, s *setup) {
	first, err := readFirstLine(it.path)
	if err != nil {
		it.err = err
		return
	}
	stem := strings.TrimSuffix(filepath.Base(it.path), ".goose")
	e, hasExpected, err := readExpectation(s.tests, stem)
	if err != nil {
		it.err = err
		return
	}
	if why := skipReason(it, first, hasExpected); why != "" {
		it.kind, it.detail = skip, why
		return
	}
	// The check.
	r, err := runGG(s.empty, "--check", it.path)
	switch {
	case err != nil:
		it.err = err
		return
	case r.timedOut:
		it.kind, it.detail = reject, "--check timed out"
		return
	case r.code != 0:
		it.kind = reject
		it.detail, _ = failure(r)
		return
	}
	// The C path.
	dir := filepath.Join(s.programs, filepath.FromSlash(strings.TrimSuffix(it.program, ".goose")))
	if err := os.MkdirAll(dir, 0o755); err != nil {
		it.err = err
		return
	}
	cFile, cExe, plan := filepath.Join(dir, "p.c"), filepath.Join(dir, "p"), filepath.Join(dir, "p.native")
	if r, err = runGG(dir, "-o", cFile, "--native", plan, it.path); err != nil {
		it.err = err
		return
	}
	if r.timedOut {
		it.kind, it.detail = timedOut, "stage1 -o timed out"
		return
	}
	if r.code != 0 {
		it.kind = emitFail
		it.detail, _ = failure(r)
		return
	}
	// The packages' native parts (their sidecars' C), as goose links them.
	objects, libs, why, err := nativeObjects(plan, dir, nil)
	if err != nil {
		it.err = err
		return
	}
	if why != "" {
		it.kind, it.detail = ccFail, why
		return
	}
	if r, err = run(dir, *cc, append(append(append([]string{"-O2", "-w", "-o", cExe, cFile}, objects...), libs...), libraries()...)...); err != nil {
		it.err = err
		return
	}
	if r.timedOut {
		it.kind, it.detail = timedOut, "cc timed out"
		return
	}
	if r.code != 0 {
		it.kind, it.detail = ccFail, ccError(r)
		return
	}
	cRun, err := runIn(dir, "run-", cExe)
	if err != nil {
		it.err = err
		return
	}
	if cRun.timedOut {
		it.kind, it.detail = timedOut, fmt.Sprintf("the run timed out after %v", *timeout)
		return
	}
	it.kind, it.detail = judge(cRun, e)
	if s.mode != "none" {
		assemblyPath(it, s, dir, e, cRun)
	}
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
			if r.timedOut || r.code != 0 {
				return nil, nil, "cc " + filepath.Base(src) + ": " + ccError(r), nil
			}
			objects = append(objects, obj)
		}
		for _, l := range p.libs {
			libs = append(libs, "-l"+l)
		}
	}
	return objects, libs, "", nil
}

// Runs a program in a new directory in dir, named from prefix.
func runIn(dir, prefix, exe string) (result, error) {
	runDir, err := os.MkdirTemp(dir, prefix)
	if err != nil {
		return result{}, err
	}
	return run(runDir, exe)
}

func assemblyPath(it *item, s *setup, dir string, e expectation, cRun result) {
	fail := func(why string) { it.asm, it.asmDetail = differs, why }
	sDir := filepath.Join(dir, "s")
	if err := os.MkdirAll(sDir, 0o755); err != nil {
		it.err = err
		return
	}
	hFile, hExe, plan := filepath.Join(dir, "h.c"), filepath.Join(dir, "h"), filepath.Join(dir, "h.native")
	r, err := runGG(dir, append(append([]string{"-o", hFile, "--native", plan, "-s", sDir}, strings.Fields(*ggFlags)...), it.path)...)
	if err != nil {
		it.err = err
		return
	}
	if r.timedOut {
		fail("stage1 -o -s timed out")
		return
	}
	if r.code != 0 {
		why, _ := failure(r)
		fail("stage1 -o -s: " + why)
		return
	}
	files, err := filepath.Glob(filepath.Join(sDir, "*.asm"))
	if err != nil {
		it.err = err
		return
	}
	sort.Strings(files)
	it.functions = len(files)
	if len(files) == 0 {
		h, errH := os.ReadFile(hFile)
		p, errP := os.ReadFile(filepath.Join(dir, "p.c"))
		if errH == nil && errP == nil && bytes.Equal(h, p) {
			it.asm = asmNone
			return
		}
	}
	link := []string{"-O2", "-w", "-o", hExe, hFile}
	for _, f := range files {
		o := strings.TrimSuffix(f, ".asm") + ".o"
		args := append(append([]string{}, assemblerFlags(s.mode)...), "-o", o, f)
		if r, err = run(dir, *assembler, args...); err != nil {
			it.err = err
			return
		}
		if r.timedOut || r.code != 0 {
			fail("the assembler: " + ccError(r))
			return
		}
		link = append(link, o)
	}
	var arch []string
	if s.mode == "macho" {
		arch = []string{"-arch", "x86_64"}
	}
	objects, libs, why, err := nativeObjects(plan, filepath.Join(dir, "s"), arch)
	if err != nil {
		it.err = err
		return
	}
	if why != "" {
		fail("native parts: " + why)
		return
	}
	link = append(append(link, objects...), libs...)
	if s.mode == "macho" {
		link = append([]string{"-arch", "x86_64"}, link...)
	} else {
		link = append(link, "-Wl,-z,noexecstack")
	}
	if r, err = run(dir, *cc, append(link, libraries()...)...); err != nil {
		it.err = err
		return
	}
	if r.timedOut || r.code != 0 {
		fail("cc: " + ccError(r))
		return
	}
	hRun, err := runIn(dir, "hrun-", hExe)
	if err != nil {
		it.err = err
		return
	}
	if hRun.timedOut {
		fail(fmt.Sprintf("the run timed out after %v", *timeout))
		return
	}
	it.asm, it.asmDetail = judge(hRun, e)
	// Where the C path does not match either, whether the assembly changed
	// what the program does (a note, since the C may be what is wrong).
	if it.asm == differs && !matches(it.kind) &&
		(hRun.code != cRun.code || hRun.signal != cRun.signal || !bytes.Equal(hRun.stdout, cRun.stdout)) {
		it.asmDetail += "; and it differs from the C path's run"
	}
}

// The assembler's format flags for an assembly path, as tests/difftest.go
// gives them: ELF, or Mach-O with the leading underscore of C's symbols.
func assemblerFlags(mode string) []string {
	if *asFlags != "" {
		return strings.Fields(*asFlags)
	}
	if mode == "macho" {
		return []string{"-f", "macho64", "--gprefix", "_"}
	}
	return []string{"-f", "elf64"}
}

// The assembly path this machine runs, or "none" and why not.
func assemblyMode(mode, work string) (string, string) {
	appleSilicon := runtime.GOOS == "darwin" && runtime.GOARCH == "arm64"
	if mode == "none" && appleSilicon {
		return mode, "Apple silicon runs no x86-64 code"
	}
	if mode != "auto" {
		return mode, ""
	}
	if appleSilicon {
		return "none", "Apple silicon runs no x86-64 code"
	}
	if _, err := exec.LookPath(*assembler); err != nil {
		return "none", fmt.Sprintf("no assembler %s here", *assembler)
	}
	switch {
	case runtime.GOOS == "linux" && runtime.GOARCH == "amd64":
		return "elf", ""
	case runtime.GOOS == "darwin":
		// An Intel Mac, and a C compiler that builds for x86-64: a program
		// built that way must run.
		dir, err := os.MkdirTemp(work, "probe-")
		if err != nil {
			return "none", err.Error()
		}
		defer os.RemoveAll(dir)
		src, exe := filepath.Join(dir, "probe.c"), filepath.Join(dir, "probe")
		if err := os.WriteFile(src, []byte("int main(void) { return 0; }\n"), 0o644); err != nil {
			return "none", err.Error()
		}
		if r, err := run(dir, *cc, "-arch", "x86_64", "-o", exe, src); err != nil || r.code != 0 || r.timedOut {
			return "none", "the C compiler does not build for x86-64 here"
		}
		if r, err := run(dir, exe); err != nil || r.code != 0 || r.timedOut {
			return "none", "an x86-64 program does not run here"
		}
		return "macho", ""
	}
	return "none", fmt.Sprintf("no x86-64 here (%s/%s)", runtime.GOOS, runtime.GOARCH)
}

// ---- The baseline ----------------------------------------------------------

type baselineData struct {
	commit   string
	match    map[string]bool
	asm      map[string]int // the functions in assembly
	accepts  map[string]bool
	asmLines bool // whether the file has any `asm` line
}

func readBaseline(path string) (*baselineData, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	b := &baselineData{match: map[string]bool{}, asm: map[string]int{}, accepts: map[string]bool{}}
	for n, line := range strings.Split(string(data), "\n") {
		fields := strings.Fields(line)
		if len(fields) == 0 || strings.HasPrefix(fields[0], "#") {
			continue
		}
		bad := func() error { return fmt.Errorf("%s:%d: cannot read %q", path, n+1, line) }
		switch {
		case fields[0] == "commit" && len(fields) == 2:
			b.commit = fields[1]
		case fields[0] == "match" && len(fields) == 2:
			b.match[fields[1]] = true
		case fields[0] == "asm" && len(fields) == 3:
			k, err := strconv.Atoi(fields[2])
			if err != nil || k < 1 {
				return nil, bad()
			}
			b.asm[fields[1]] = k
			b.asmLines = true
		case fields[0] == "accepts" && len(fields) == 2:
			b.accepts[fields[1]] = true
		default:
			return nil, bad()
		}
	}
	if b.commit == "" {
		return nil, fmt.Errorf("%s: no commit line", path)
	}
	return b, nil
}

func writeBaseline(path string, b *baselineData) error {
	var out bytes.Buffer
	out.WriteString(`# The baseline of make goosetests (tests/goosetests.go): goose's own test
# suite through goose-goose, at goose's commit below. A program on a match
# line whose C path no longer matches goose's expected output fails the run,
# as does one on an asm line whose C-and-assembly path no longer matches or
# has fewer functions in assembly, and a rejection test goose-goose accepts
# that has no accepts line. go run tests/goosetests.go -update rewrites it.
`)
	fmt.Fprintf(&out, "commit %s\n\n", b.commit)
	write := func(prefix string, set map[string]bool) {
		var names []string
		for n := range set {
			names = append(names, n)
		}
		sort.Strings(names)
		for _, n := range names {
			fmt.Fprintf(&out, "%s %s\n", prefix, n)
		}
	}
	fmt.Fprintf(&out, "# %d programs whose C path matches\n", len(b.match))
	write("match", b.match)
	fmt.Fprintf(&out, "\n# %d programs whose C-and-assembly path matches, and their functions in assembly\n", len(b.asm))
	var names []string
	for n := range b.asm {
		names = append(names, n)
	}
	sort.Strings(names)
	for _, n := range names {
		fmt.Fprintf(&out, "asm %s %d\n", n, b.asm[n])
	}
	fmt.Fprintf(&out, "\n# %d rejection tests goose-goose accepts\n", len(b.accepts))
	write("accepts", b.accepts)
	return os.WriteFile(path, out.Bytes(), 0o644)
}

// The commit the test folder is at, where it is the folder test/ of a git
// checkout; read-only.
func testsCommit(tests string) (string, error) {
	repo := filepath.Dir(tests)
	r, err := run("", "git", "-C", repo, "rev-parse", "--show-toplevel", "HEAD")
	if err != nil || r.code != 0 || r.timedOut {
		return "", fmt.Errorf("%s is not in a git checkout", tests)
	}
	lines := strings.Fields(string(r.stdout))
	if len(lines) != 2 {
		return "", fmt.Errorf("git rev-parse in %s: %q", repo, r.stdout)
	}
	top, err1 := filepath.EvalSymlinks(lines[0])
	here, err2 := filepath.EvalSymlinks(repo)
	if err1 != nil || err2 != nil || top != here {
		return "", fmt.Errorf("%s is not the test folder of a git checkout", tests)
	}
	return lines[1], nil
}

// ---- The report ------------------------------------------------------------

func printTable(rows [][]string) {
	widths := make([]int, len(rows[0]))
	for _, row := range rows {
		for i, cell := range row {
			if len(cell) > widths[i] {
				widths[i] = len(cell)
			}
		}
	}
	for _, row := range rows {
		var line strings.Builder
		for i, cell := range row {
			if i == 0 {
				fmt.Fprintf(&line, "%-*s", widths[i], cell)
			} else {
				fmt.Fprintf(&line, "  %*s", widths[i], cell)
			}
		}
		fmt.Println(strings.TrimRight(line.String(), " "))
	}
}

var quotedPattern = regexp.MustCompile(`'[^']*'`)
var parenPattern = regexp.MustCompile(`\([^()]*\)`)
var numberPattern = regexp.MustCompile(`\b[0-9]+\b`)
var importPattern = regexp.MustCompile(`^cannot find import \S+$`)

// A reject reason with its names left out, so that like reasons add up.
func reasonGroup(reason string) string {
	if importPattern.MatchString(reason) {
		return "cannot find import ..."
	}
	g := quotedPattern.ReplaceAllString(reason, "'...'")
	g = parenPattern.ReplaceAllString(g, "(...)")
	return numberPattern.ReplaceAllString(g, "N")
}

func printReasons(items []*item) {
	groups := map[string]map[string]int{}
	totals := map[string]int{}
	for _, it := range items {
		if it.kind != reject {
			continue
		}
		g := reasonGroup(it.detail)
		if groups[g] == nil {
			groups[g] = map[string]int{}
		}
		groups[g][it.detail]++
		totals[g]++
	}
	var names []string
	for g := range groups {
		names = append(names, g)
	}
	sort.Slice(names, func(i, j int) bool {
		if totals[names[i]] != totals[names[j]] {
			return totals[names[i]] > totals[names[j]]
		}
		return names[i] < names[j]
	})
	limit, forms := 20, 4
	if *verbose {
		limit, forms = len(names), 1<<30
	}
	fmt.Printf("\nwhy goose-goose rejects programs (%d reasons; the most common, by programs):\n", len(names))
	for i, g := range names {
		if i == limit {
			fmt.Printf("  ... %d more reasons (-v lists them)\n", len(names)-limit)
			break
		}
		fmt.Printf("%6d  %s\n", totals[g], g)
		if len(groups[g]) == 1 {
			continue
		}
		var variants []string
		for v := range groups[g] {
			variants = append(variants, v)
		}
		sort.Slice(variants, func(a, b int) bool {
			if groups[g][variants[a]] != groups[g][variants[b]] {
				return groups[g][variants[a]] > groups[g][variants[b]]
			}
			return variants[a] < variants[b]
		})
		for k, v := range variants {
			if k == forms {
				fmt.Printf("%14s  ... %d more\n", "", len(variants)-forms)
				break
			}
			fmt.Printf("%14d  %s\n", groups[g][v], v)
		}
	}
}

func report(items []*item, mode string) {
	// Programs by folder and outcome.
	header := append([]string{"folder", "total"}, programKinds...)
	if mode != "none" {
		header = append(header, "asm-differs", "asm-functions")
	}
	rows := [][]string{header}
	count := func(folder string) []string {
		counts := map[string]int{}
		total, asmDiffers, functions := 0, 0, 0
		for _, it := range items {
			if it.rejection || (folder != "" && it.folder != folder) {
				continue
			}
			total++
			counts[it.kind]++
			if matches(it.kind) && it.asm == differs {
				asmDiffers++
			}
			functions += it.functions
		}
		row := []string{folder, strconv.Itoa(total)}
		if folder == "" {
			row[0] = "total"
		}
		for _, k := range programKinds {
			row = append(row, strconv.Itoa(counts[k]))
		}
		if mode != "none" {
			row = append(row, strconv.Itoa(asmDiffers), strconv.Itoa(functions))
		}
		return row
	}
	for _, f := range programFolders {
		rows = append(rows, count(f))
	}
	rows = append(rows, count(""))
	fmt.Println()
	printTable(rows)

	// Rejection tests by folder.
	rows = [][]string{append([]string{"rejection tests", "total"}, rejectionKinds...)}
	countRejections := func(folder string) []string {
		counts := map[string]int{}
		total := 0
		for _, it := range items {
			if !it.rejection || (folder != "" && it.folder != folder) {
				continue
			}
			total++
			counts[it.kind]++
		}
		row := []string{folder, strconv.Itoa(total)}
		if folder == "" {
			row[0] = "total"
		}
		for _, k := range rejectionKinds {
			row = append(row, strconv.Itoa(counts[k]))
		}
		return row
	}
	for _, f := range rejectionFolders {
		rows = append(rows, countRejections(f))
	}
	rows = append(rows, countRejections(""))
	fmt.Println()
	printTable(rows)

	printReasons(items)

	var hung []string
	for _, it := range items {
		if it.detail == "--check timed out" {
			hung = append(hung, it.program)
		}
	}
	if len(hung) > 0 {
		fmt.Printf("\n--check ran out of time (%v) on: %s\n", *timeout, strings.Join(hung, ", "))
	}

	list := func(title string, keep func(*item) bool, line func(*item) string) {
		var lines []string
		for _, it := range items {
			if keep(it) {
				lines = append(lines, line(it))
			}
		}
		if len(lines) > 0 {
			fmt.Printf("\n%s (%d):\n", title, len(lines))
			for _, l := range lines {
				fmt.Println("  " + l)
			}
		}
	}
	list("programs goose-goose accepts but does not get right",
		func(it *item) bool {
			return !it.rejection && (it.kind == emitFail || it.kind == ccFail || it.kind == timedOut || it.kind == differs)
		},
		func(it *item) string { return fmt.Sprintf("%-9s %s: %s", it.kind, it.program, it.detail) })
	list("programs that match but miss a line of goose's expected stderr",
		func(it *item) bool { return it.kind == stderrDiffers },
		func(it *item) string { return fmt.Sprintf("%s: %s", it.program, it.detail) })
	if mode != "none" {
		list("the assembly path where the C path does not match", func(it *item) bool { return it.asm == differs && !matches(it.kind) },
			func(it *item) string {
				return fmt.Sprintf("%s (%s in assembly): %s", it.program, functionCount(it.functions), it.asmDetail)
			})
		list("ASSEMBLY PATH DIFFERS where the C path matches: a backend bug",
			func(it *item) bool { return it.asm == differs && matches(it.kind) },
			func(it *item) string {
				return fmt.Sprintf("%s (%s in assembly): %s", it.program, functionCount(it.functions), it.asmDetail)
			})
	}
	list("rejection tests that crash or hang goose-goose's --check",
		func(it *item) bool { return it.kind == crashed },
		func(it *item) string { return fmt.Sprintf("%s: %s", it.program, it.detail) })
	list("rejection tests goose-goose accepts",
		func(it *item) bool { return it.kind == accepted },
		func(it *item) string { return it.program })
	if *verbose {
		fmt.Println("\nevery program:")
		for _, it := range items {
			asm := ""
			if it.asm != asmNotRun {
				asm = fmt.Sprintf(" [assembly path %s, %s]", it.asm, functionCount(it.functions))
			}
			fmt.Printf("  %-14s %s%s", it.kind, it.program, asm)
			if it.detail != "" {
				fmt.Printf(": %s", it.detail)
			}
			fmt.Println()
		}
	}
}

func functionCount(n int) string {
	if n == 1 {
		return "1 function"
	}
	return fmt.Sprintf("%d functions", n)
}

func writeResults(path string, items []*item) error {
	var out bytes.Buffer
	out.WriteString("program\toutcome\tdetail\tassembly\tfunctions\tassembly detail\n")
	clean := func(s string) string { return strings.NewReplacer("\t", " ", "\n", " ", "\r", " ").Replace(s) }
	for _, it := range items {
		fmt.Fprintf(&out, "%s\t%s\t%s\t%s\t%d\t%s\n", it.program, it.kind, clean(it.detail), it.asm, it.functions, clean(it.asmDetail))
	}
	return os.WriteFile(path, out.Bytes(), 0o644)
}

// The run against the baseline: what was lost, and what was gained.
func compare(items []*item, base *baselineData, asmRan bool) (lost, gained, notes []string) {
	byName := map[string]*item{}
	for _, it := range items {
		byName[it.program] = it
	}
	for _, name := range sortedKeys(base.match) {
		it := byName[name]
		switch {
		case it == nil:
			notes = append(notes, name+": in the baseline, not in the test folder")
		case it.kind == skip:
			notes = append(notes, name+": in the baseline, now skipped ("+it.detail+")")
		case !matches(it.kind):
			lost = append(lost, fmt.Sprintf("%s: no longer matches: %s: %s", name, it.kind, it.detail))
		}
	}
	if asmRan {
		var asmNames []string
		for n := range base.asm {
			asmNames = append(asmNames, n)
		}
		sort.Strings(asmNames)
		for _, name := range asmNames {
			it := byName[name]
			switch {
			case it == nil || it.kind == skip:
				// Said above, under match.
			case !matches(it.asm):
				why := it.asmDetail
				if it.asm == asmNotRun {
					why = "the C path did not get that far"
				} else if it.asm == asmNone {
					why = "no function in assembly now"
				}
				lost = append(lost, fmt.Sprintf("%s: the C-and-assembly path no longer matches: %s", name, why))
			case it.functions < base.asm[name]:
				lost = append(lost, fmt.Sprintf("%s: %s in assembly, where the baseline has %d", name, functionCount(it.functions), base.asm[name]))
			}
		}
	}
	for _, name := range sortedKeys(base.accepts) {
		if it := byName[name]; it == nil {
			notes = append(notes, name+": in the baseline, not in the test folder")
		} else if it.kind == skip {
			notes = append(notes, name+": in the baseline, now skipped ("+it.detail+")")
		}
	}
	for _, it := range items {
		switch {
		case it.rejection && it.kind == accepted && !base.accepts[it.program]:
			lost = append(lost, it.program+": a rejection test goose-goose now accepts")
		case it.rejection && (it.kind == rejected || it.kind == crashed) && base.accepts[it.program]:
			gained = append(gained, it.program+": a rejection test goose-goose no longer accepts ("+it.kind+")")
		case !it.rejection && matches(it.kind) && !base.match[it.program]:
			gained = append(gained, it.program+": now matches")
		}
		if asmRan && !it.rejection && matches(it.asm) && it.functions > 0 {
			if k, ok := base.asm[it.program]; !ok {
				gained = append(gained, fmt.Sprintf("%s: the C-and-assembly path matches, with %s in assembly", it.program, functionCount(it.functions)))
			} else if it.functions > k {
				gained = append(gained, fmt.Sprintf("%s: %s in assembly, up from %d", it.program, functionCount(it.functions), k))
			}
		}
	}
	return lost, gained, notes
}

func sortedKeys(set map[string]bool) []string {
	var names []string
	for n := range set {
		names = append(names, n)
	}
	sort.Strings(names)
	return names
}

// The baseline this run makes; the assembly lines stay as they were where
// the assembly path did not run.
func newBaseline(items []*item, old *baselineData, commit string, asmRan bool) *baselineData {
	b := &baselineData{commit: commit, match: map[string]bool{}, asm: map[string]int{}, accepts: map[string]bool{}}
	for _, it := range items {
		switch {
		case it.rejection && it.kind == accepted:
			b.accepts[it.program] = true
		case !it.rejection && matches(it.kind):
			b.match[it.program] = true
		}
		if asmRan && !it.rejection && matches(it.asm) && it.functions > 0 {
			b.asm[it.program] = it.functions
		}
	}
	if !asmRan && old != nil {
		b.asm = old.asm
	}
	return b
}

// ---- Main ------------------------------------------------------------------

func fatal(format string, args ...any) {
	fmt.Fprintf(os.Stderr, "goosetests: "+format+"\n", args...)
	os.Exit(2)
}

func goosePrograms(tests, folder string) ([]string, error) {
	files, err := filepath.Glob(filepath.Join(tests, filepath.FromSlash(folder), "*.goose"))
	if err == nil && len(files) == 0 {
		err = fmt.Errorf("no programs in %s", filepath.Join(tests, filepath.FromSlash(folder)))
	}
	sort.Strings(files)
	return files, err
}

func main() {
	flag.Parse()
	if flag.NArg() > 0 {
		fmt.Fprintln(os.Stderr, "usage: go run tests/goosetests.go [flags]; -h lists them")
		os.Exit(2)
	}
	if *jobs < 1 {
		*jobs = 1
	}
	abs := func(p string) string {
		a, err := filepath.Abs(p)
		if err != nil {
			fatal("%v", err)
		}
		return a
	}
	tests := abs(*testsFlag)
	*gg = abs(*gg)
	if strings.ContainsRune(*cc, filepath.Separator) {
		*cc = abs(*cc)
	}
	// The assembler runs in each program's directory too, where a relative
	// path (make's build/goose-asm, on Linux) would name nothing.
	if strings.ContainsRune(*assembler, filepath.Separator) {
		*assembler = abs(*assembler)
	}
	work := abs(*workFlag)
	if _, err := os.Stat(filepath.Join(tests, "expected")); err != nil {
		fatal("%s has no expected/: -tests names goose.git/test", tests)
	}
	if r, err := runGG("", "--help"); err != nil || r.code != 0 {
		fatal("%s does not run (make builds it): %v", *gg, err)
	}
	if *asmMode != "auto" && *asmMode != "elf" && *asmMode != "macho" && *asmMode != "none" {
		fatal("-asm %s: want auto, elf, macho or none", *asmMode)
	}
	base, err := readBaseline(*baselineFlag)
	if err != nil && !(*update && os.IsNotExist(err)) {
		fatal("%v (-update writes one)", err)
	}

	s := &setup{tests: tests, programs: filepath.Join(work, "programs"), empty: filepath.Join(work, "empty")}
	for _, d := range []string{s.programs, s.empty} {
		if err := os.RemoveAll(d); err != nil {
			fatal("%v", err)
		}
	}
	if err := os.MkdirAll(s.empty, 0o755); err != nil {
		fatal("%v", err)
	}
	mode, why := assemblyMode(*asmMode, work)
	s.mode = mode

	commit, commitErr := testsCommit(tests)
	fmt.Printf("goosetests: goose's tests in %s", tests)
	if commitErr == nil {
		fmt.Printf(" (%s)", commit)
	}
	fmt.Printf("\ngoose-goose %s, cc %s, assembly path: %s", *gg, *cc, mode)
	if why != "" {
		fmt.Printf(" (%s)", why)
	}
	fmt.Println()
	if base != nil {
		switch {
		case commitErr != nil:
			fmt.Printf("warning: %v; the baseline is for goose %s\n", commitErr, base.commit)
		case commit != base.commit:
			fmt.Printf("warning: the test folder is at goose %s, the baseline at %s\n", commit, base.commit)
		}
	}

	var items []*item
	add := func(folders []string, rejection bool) {
		for _, f := range folders {
			files, err := goosePrograms(tests, f)
			if err != nil {
				fatal("%v", err)
			}
			for _, path := range files {
				items = append(items, &item{program: f + "/" + filepath.Base(path), folder: f, path: path, rejection: rejection})
			}
		}
	}
	add(programFolders, false)
	add(rejectionFolders, true)
	programs := 0
	for _, it := range items {
		if !it.rejection {
			programs++
		}
	}
	fmt.Printf("%d programs and %d rejection tests, %d at a time, each command within %v\n", programs, len(items)-programs, *jobs, *timeout)

	start := time.Now()
	queue := make(chan *item)
	var wg sync.WaitGroup
	for i := 0; i < *jobs; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for it := range queue {
				if it.rejection {
					testRejection(it, s)
				} else {
					testProgram(it, s)
				}
				// Each program's files go once it is judged, unless it is
				// accepted and not right, or with -keep.
				dir := filepath.Join(s.programs, filepath.FromSlash(strings.TrimSuffix(it.program, ".goose")))
				wrong := it.kind == emitFail || it.kind == ccFail || it.kind == timedOut || it.kind == differs || it.asm == differs
				if _, err := os.Stat(dir); err == nil {
					if *keep || wrong || it.err != nil {
						it.kept = true
					} else {
						os.RemoveAll(dir)
					}
				}
			}
		}()
	}
	for _, it := range items {
		queue <- it
	}
	close(queue)
	wg.Wait()
	os.RemoveAll(s.empty)

	var errs []string
	for _, it := range items {
		if it.err != nil {
			errs = append(errs, fmt.Sprintf("%s: %v", it.program, it.err))
		}
	}
	if len(errs) > 0 {
		fatal("could not run everything:\n  %s", strings.Join(errs, "\n  "))
	}

	report(items, mode)

	resultsFile := filepath.Join(work, "results.tsv")
	if err := writeResults(resultsFile, items); err != nil {
		fatal("%v", err)
	}
	// What is left of programs/: the directories of the programs kept.
	kept := false
	for _, it := range items {
		dir := filepath.Join(s.programs, filepath.FromSlash(strings.TrimSuffix(it.program, ".goose")))
		if it.kept && os.Remove(dir) != nil {
			kept = true
		}
	}
	for _, f := range programFolders {
		os.Remove(filepath.Join(s.programs, f))
	}
	if !kept {
		os.RemoveAll(s.programs)
	}

	// The summary, and the baseline.
	runnable, matching, accepting, asmMatching, functions, asmDiffers := 0, 0, 0, 0, 0, 0
	rejections, accepts := 0, 0
	for _, it := range items {
		switch {
		case it.rejection && it.kind != skip:
			rejections++
			if it.kind == accepted {
				accepts++
			}
		case !it.rejection && it.kind != skip:
			runnable++
			if it.kind != reject {
				accepting++
			}
			if matches(it.kind) {
				matching++
			}
			if matches(it.asm) && it.functions > 0 {
				asmMatching++
			}
			if matches(it.kind) && it.asm == differs {
				asmDiffers++
			}
			functions += it.functions
		}
	}
	asmRan := mode != "none"
	var lost, gained, notes []string
	if base != nil {
		lost, gained, notes = compare(items, base, asmRan)
		where := *baselineFlag
		if !asmRan && base.asmLines {
			notes = append(notes, "the assembly path did not run here: the baseline's asm lines are not checked")
		}
		for _, title := range []struct {
			name  string
			lines []string
		}{{"lost against " + where, lost}, {"gained against " + where, gained}, {"notes on " + where, notes}} {
			if len(title.lines) > 0 {
				fmt.Printf("\n%s (%d):\n", title.name, len(title.lines))
				for _, l := range title.lines {
					fmt.Println("  " + l)
				}
			}
		}
	}

	fmt.Printf("\nresults: %s", resultsFile)
	if kept {
		fmt.Printf("; the files of the programs that differ: %s", s.programs)
	}
	fmt.Printf("\ngoosetests: of %d programs goose-goose accepts %d and matches goose's output on %d", runnable, accepting, matching)
	if asmRan {
		fmt.Printf(" (on %d of them also with assembly, %s in all)", asmMatching, functionCount(functions))
	}
	fmt.Printf("; it accepts %d of %d rejection tests (%v)\n", accepts, rejections, time.Since(start).Round(time.Second))

	status := 0
	if *update {
		c := commit
		if commitErr != nil {
			if base == nil {
				fatal("%v: the baseline needs the commit of the test folder", commitErr)
			}
			c = base.commit
			fmt.Printf("warning: the new baseline keeps the commit %s\n", c)
		}
		if err := writeBaseline(*baselineFlag, newBaseline(items, base, c, asmRan)); err != nil {
			fatal("%v", err)
		}
		fmt.Printf("goosetests: wrote %s\n", *baselineFlag)
	} else if len(lost) > 0 {
		fmt.Printf("goosetests: FAIL: %d lost against %s\n", len(lost), *baselineFlag)
		status = 1
	}
	if asmDiffers > 0 {
		fmt.Printf("goosetests: FAIL: the assembly path differs where the C path matches, in %d programs\n", asmDiffers)
		status = 1
	}
	if status == 0 && len(gained) > 0 && !*update {
		fmt.Println("goosetests: -update records what was gained")
	}
	os.Exit(status)
}
