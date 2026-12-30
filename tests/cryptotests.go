// cryptotests: goose-crypto through goose-goose, layer by layer.
//
// goose-crypto (GOOSE_CRYPTO, by default ../goose-crypto.git) is a real
// library of some 230 Goose files: arbitrary-precision arithmetic, hashes,
// ciphers, curves, X.509, TLS and SSH, with unit tests that import it as a
// package (`import crypto from "../..";`). cryptotests runs every one of
// its .goose files through goose-goose and records how far each gets, so
// that the front end's growth shows and a change that loses ground fails.
// The goose-crypto checkout is only read.
//
// Each file is first checked by the host goose (`goose check`, in the
// file's directory, as goose-crypto's Makefile and test runner do): what
// goose rejects is no yardstick, and goose-goose must reject it too. Its
// library modules below the root (bignum/aes.goose, x509/keys.goose, ...)
// are such files: checked on their own, they are a program's root, and
// their imports of the package's other modules find nothing. Then the
// layers, each run only where the one before passed:
//
//   - parse: `stage1 --parse`, which reads the file and every module it
//     imports, std and the package's modules included;
//   - check: `stage1 --check`;
//   - c: for a program (a file with `fn main`), `stage1 -o p.c` writes C
//     that the C compiler compiles (`-c`, -O2);
//   - run: for a unit test (a file directly in a library's test/, the ones
//     goose-crypto's `make test` runs), the C linked and run in the test's
//     directory, with the same stdout and exit status as `goose run`.
//
// goose-goose finds goose's standard library through GOOSE_STDLIB, which
// cryptotests sets to -stdlib: by default $GOOSE_STDLIB, else the directory
// the host goose reads std.goose from.
//
// The baseline (tests/cryptotests.baseline) names goose-crypto's commit and
// each file that gets past parse, with the last layer it passes, and the
// files goose rejects that goose-goose's --check accepts (`accepts`). The
// run fails if a file passes fewer layers than its baseline line says, or
// if goose-goose accepts a file goose rejects that the baseline does not
// list; it prints what improved, and -update rewrites the baseline.
//
// Usage, from the repository's root (`make cryptotests`):
//
//	go run tests/cryptotests.go [-crypto ../goose-crypto.git] [-gg build/stage1] [-goose goose] [-cc cc] [-stdlib dir] [-j N] [-timeout 60s] [-baseline tests/cryptotests.baseline] [-update] [-work build/cryptotests] [-v]
//
// The work directory gets results.tsv, a line per file: its kind, goose's
// verdict, the last layer it passes and why the next one fails, with the
// file and line of the error where goose-goose gives one.
package main

import (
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
	cryptoFlag   = flag.String("crypto", envOr("GOOSE_CRYPTO", "../goose-crypto.git"), "goose-crypto's checkout")
	gg           = flag.String("gg", "build/stage1", "the goose-goose compiler")
	hostGoose    = flag.String("goose", envOr("GOOSE", "goose"), "the host goose")
	cc           = flag.String("cc", envOr("CC", "cc"), "the C compiler")
	stdlibFlag   = flag.String("stdlib", os.Getenv("GOOSE_STDLIB"), "goose's standard library (default: the host goose's)")
	jobs         = flag.Int("j", runtime.NumCPU(), "how many files run at once")
	timeout      = flag.Duration("timeout", 60*time.Second, "the limit for each command")
	baselineFlag = flag.String("baseline", "tests/cryptotests.baseline", "the baseline")
	update       = flag.Bool("update", false, "rewrite the baseline from this run")
	workFlag     = flag.String("work", "build/cryptotests", "the work directory, for results.tsv")
	verbose      = flag.Bool("v", false, "print every file's outcome and every reason")
)

func envOr(name, fallback string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return fallback
}

// The layers, in order; a file's level is the last one it passes.
const (
	levelNone  = 0 // goose-goose's --parse fails
	levelParse = 1
	levelCheck = 2
	levelC     = 3
	levelRun   = 4
)

var levelNames = []string{"none", "parse", "check", "c", "run"}

func levelByName(name string) (int, bool) {
	for i, n := range levelNames {
		if n == name && i > levelNone {
			return i, true
		}
	}
	return 0, false
}

// What a file is: a unit test runs, a program compiles, a library checks.
const (
	kindTest    = "test"
	kindProgram = "program"
	kindLibrary = "library"
)

// One goose-crypto file and what came of it.
type item struct {
	file     string // relative to the checkout, with slashes
	folder   string // its library: asn1, bignum, ..., examples, or . for the root's
	path     string // absolute
	kind     string
	gooseOK  bool
	gooseWhy string
	level    int    // the last layer passed
	why      string // why the next layer fails, "" where it passes all it can
	where    string // the file and line of the error, where there is one
	err      error  // cryptotests itself could not run a command
}

// The highest level a file of its kind can reach.
func (it *item) top() int {
	switch it.kind {
	case kindTest:
		return levelRun
	case kindProgram:
		return levelC
	}
	return levelCheck
}

// ---- Running commands ------------------------------------------------------

type result struct {
	code     int
	signal   string
	timedOut bool
	stdout   []byte
	stderr   []byte
}

// A buffer that keeps the first `limit` bytes written to it.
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

func run(dir string, env []string, name string, args ...string) (result, error) {
	ctx, cancel := context.WithTimeout(context.Background(), *timeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, name, args...)
	cmd.Dir = dir
	if env != nil {
		cmd.Env = env
	}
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

// goose-goose's environment: this one, with GOOSE_STDLIB set to -stdlib.
var ggEnv []string

// goose-goose, with the 64 MiB stack the Makefile gives it on Linux.
func runGG(dir string, args ...string) (result, error) {
	if runtime.GOOS == "linux" {
		return run(dir, ggEnv, "sh", append([]string{"-c", `ulimit -S -s 65536 2>/dev/null; exec "$0" "$@"`, *gg}, args...)...)
	}
	return run(dir, ggEnv, *gg, args...)
}

func libraries() []string {
	if runtime.GOOS == "linux" {
		return []string{"-lm"}
	}
	return nil
}

func firstLine(b []byte) string {
	for _, line := range strings.Split(string(b), "\n") {
		if line = strings.TrimSpace(line); line != "" {
			return line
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

var positionPattern = regexp.MustCompile(`^(.*?):(\d+):\d+: (?:error: )?(.*)$`)

// Why goose-goose failed, in a line without the file and position, and the
// file and line, named relative to the checkout or the standard library.
func ggFailure(r result, dir string) (string, string) {
	if r.timedOut {
		return "timed out", ""
	}
	if r.signal != "" {
		return "killed by " + r.signal, ""
	}
	text := r.stderr
	if len(bytes.TrimSpace(text)) == 0 {
		text = r.stdout
	}
	line := firstLine(text)
	if m := positionPattern.FindStringSubmatch(line); m != nil {
		return clip(m[3], 200), shortPath(m[1], dir) + ":" + m[2]
	}
	if line == "" {
		return fmt.Sprintf("exit status %d", r.code), ""
	}
	return clip(strings.TrimPrefix(line, "error: "), 200), ""
}

var cryptoRoot, stdlibDir string

// A path as an error names it, relative to the directory goose-goose ran
// in: within goose-crypto, from its root; within the standard library,
// `stdlib/` and its name there.
func shortPath(p, dir string) string {
	if !filepath.IsAbs(p) {
		p = filepath.Join(dir, p)
	}
	p = filepath.Clean(p)
	if rel, err := filepath.Rel(cryptoRoot, p); err == nil && !strings.HasPrefix(rel, "..") {
		return filepath.ToSlash(rel)
	}
	if stdlibDir != "" {
		if rel, err := filepath.Rel(stdlibDir, p); err == nil && !strings.HasPrefix(rel, "..") {
			return "stdlib/" + filepath.ToSlash(rel)
		}
	}
	return filepath.ToSlash(p)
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
	if line := firstLine(r.stderr); line != "" {
		return clip(line, 200)
	}
	return fmt.Sprintf("exit status %d", r.code)
}

// The first line where two outputs differ.
func firstDifference(want, got []byte) string {
	lw := strings.Split(string(want), "\n")
	lg := strings.Split(string(got), "\n")
	for i := 0; i < len(lw) || i < len(lg); i++ {
		switch {
		case i >= len(lw):
			return fmt.Sprintf("line %d: %q printed past the end", i+1, clip(lg[i], 80))
		case i >= len(lg):
			return fmt.Sprintf("line %d: %q expected, the output ends", i+1, clip(lw[i], 80))
		case lw[i] != lg[i]:
			return fmt.Sprintf("line %d: %q expected, %q printed", i+1, clip(lw[i], 80), clip(lg[i], 80))
		}
	}
	return "same lines"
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
			r, err := run(dir, nil, *cc, append(append([]string{}, flags...), "-o", obj, src)...)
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

// ---- One file --------------------------------------------------------------

var mainPattern = regexp.MustCompile(`(?m)^fn main\(`)

func testFile(it *item, work string) {
	src, err := os.ReadFile(it.path)
	if err != nil {
		it.err = err
		return
	}
	it.kind = kindLibrary
	if mainPattern.Match(src) {
		it.kind = kindProgram
		if parts := strings.Split(it.file, "/"); len(parts) == 3 && parts[1] == "test" {
			it.kind = kindTest
		}
	}
	dir, base := filepath.Dir(it.path), filepath.Base(it.path)

	// goose's verdict.
	r, err := run(dir, nil, *hostGoose, "check", base)
	if err != nil {
		it.err = err
		return
	}
	it.gooseOK = !r.timedOut && r.code == 0
	if !it.gooseOK {
		it.gooseWhy = clip(firstLine(r.stderr), 200)
		if r.timedOut {
			it.gooseWhy = "goose check timed out"
		}
	}

	// parse and check.
	for _, layer := range []struct {
		flag  string
		level int
	}{{"--parse", levelParse}, {"--check", levelCheck}} {
		r, err := runGG(dir, layer.flag, base)
		if err != nil {
			it.err = err
			return
		}
		if r.timedOut || r.code != 0 {
			it.why, it.where = ggFailure(r, dir)
			return
		}
		it.level = layer.level
	}
	if !it.gooseOK || it.kind == kindLibrary {
		return
	}

	// The C.
	out := filepath.Join(work, "programs", strings.TrimSuffix(it.file, ".goose"))
	if err := os.MkdirAll(out, 0o755); err != nil {
		it.err = err
		return
	}
	// The file's absolute path, so that the packages' headers are written
	// relative to the C file, and the native parts' paths are absolute.
	cFile, oFile, exe, plan := filepath.Join(out, "p.c"), filepath.Join(out, "p.o"), filepath.Join(out, "p"), filepath.Join(out, "p.native")
	if r, err = runGG(dir, "-o", cFile, "--native", plan, it.path); err != nil {
		it.err = err
		return
	}
	if r.timedOut || r.code != 0 {
		it.why, it.where = ggFailure(r, dir)
		it.why = "stage1 -o: " + it.why
		return
	}
	if r, err = run(out, nil, *cc, "-O2", "-w", "-c", "-o", oFile, cFile); err != nil {
		it.err = err
		return
	}
	if r.timedOut || r.code != 0 {
		it.why = "cc: " + ccError(r)
		return
	}
	it.level = levelC
	if it.kind != kindTest {
		os.RemoveAll(out)
		return
	}

	// The run, against goose's: linked with the packages' native parts.
	objects, libs, why, err := nativeObjects(plan, out, nil)
	if err != nil {
		it.err = err
		return
	}
	if why != "" {
		it.why = "native parts: " + why
		return
	}
	link := append(append(append([]string{"-o", exe, oFile}, objects...), libs...), libraries()...)
	if r, err = run(out, nil, *cc, link...); err != nil {
		it.err = err
		return
	}
	if r.timedOut || r.code != 0 {
		it.why = "link: " + ccError(r)
		return
	}
	want, err := run(dir, nil, *hostGoose, "run", base)
	if err != nil {
		it.err = err
		return
	}
	got, err := run(dir, nil, exe)
	if err != nil {
		it.err = err
		return
	}
	switch {
	case want.timedOut:
		it.why = "goose run timed out"
	case got.timedOut:
		it.why = "the run timed out"
	case got.signal != "":
		it.why = "the run was killed by " + got.signal
	case got.code != want.code:
		it.why = fmt.Sprintf("exit status %d where goose run's is %d: %s", got.code, want.code, clip(firstLine(got.stderr), 120))
	case !bytes.Equal(got.stdout, want.stdout):
		it.why = "stdout differs from goose run's: " + firstDifference(want.stdout, got.stdout)
	default:
		it.level = levelRun
		os.RemoveAll(out)
	}
}

// ---- The standard library --------------------------------------------------

// The directory the host goose reads std.goose from: it says where it
// looked when a module cannot be found.
func gooseStdlib(work string) (string, error) {
	dir, err := os.MkdirTemp(work, "probe-")
	if err != nil {
		return "", err
	}
	defer os.RemoveAll(dir)
	probe := filepath.Join(dir, "probe.goose")
	if err := os.WriteFile(probe, []byte("import cryptotests_no_such_module;\nfn main() {}\n"), 0o644); err != nil {
		return "", err
	}
	r, err := run(dir, nil, *hostGoose, "check", probe)
	if err != nil {
		return "", err
	}
	for _, line := range strings.Split(string(r.stderr), "\n") {
		line = strings.TrimSpace(line)
		if strings.HasSuffix(line, "/cryptotests_no_such_module.goose") {
			candidate := filepath.Dir(line)
			if _, err := os.Stat(filepath.Join(candidate, "std.goose")); err == nil {
				return candidate, nil
			}
		}
	}
	return "", fmt.Errorf("%s does not say where its standard library is: set -stdlib or GOOSE_STDLIB", *hostGoose)
}

// ---- The baseline ----------------------------------------------------------

type baselineData struct {
	commit  string
	level   map[string]int
	accepts map[string]bool
}

func readBaseline(path string) (*baselineData, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	b := &baselineData{level: map[string]int{}, accepts: map[string]bool{}}
	for n, line := range strings.Split(string(data), "\n") {
		fields := strings.Fields(line)
		if len(fields) == 0 || strings.HasPrefix(fields[0], "#") {
			continue
		}
		if fields[0] == "commit" && len(fields) == 2 {
			b.commit = fields[1]
			continue
		}
		if fields[0] == "accepts" && len(fields) == 2 {
			b.accepts[fields[1]] = true
			continue
		}
		if level, ok := levelByName(fields[0]); ok && len(fields) == 2 {
			b.level[fields[1]] = level
			continue
		}
		return nil, fmt.Errorf("%s:%d: cannot read %q", path, n+1, line)
	}
	if b.commit == "" {
		return nil, fmt.Errorf("%s: no commit line", path)
	}
	return b, nil
}

func writeBaseline(path string, b *baselineData) error {
	var out bytes.Buffer
	out.WriteString(`# The baseline of make cryptotests (tests/cryptotests.go): goose-crypto
# through goose-goose, at goose-crypto's commit below. Each line names a
# file and the last layer it passes (parse, check, c, run); a file that
# passes fewer layers fails the run, as does a file goose rejects that
# goose-goose's --check accepts without an accepts line. Files that do not
# parse are not listed. go run tests/cryptotests.go -update rewrites it.
`)
	fmt.Fprintf(&out, "commit %s\n", b.commit)
	var names []string
	for n := range b.level {
		names = append(names, n)
	}
	sort.Strings(names)
	for level := levelRun; level > levelNone; level-- {
		count := 0
		for _, n := range names {
			if b.level[n] == level {
				count++
			}
		}
		fmt.Fprintf(&out, "\n# %d files whose last layer is %s\n", count, levelNames[level])
		for _, n := range names {
			if b.level[n] == level {
				fmt.Fprintf(&out, "%s %s\n", levelNames[level], n)
			}
		}
	}
	var accepts []string
	for n := range b.accepts {
		accepts = append(accepts, n)
	}
	sort.Strings(accepts)
	fmt.Fprintf(&out, "\n# %d files goose rejects that goose-goose's --check accepts\n", len(accepts))
	for _, n := range accepts {
		fmt.Fprintf(&out, "accepts %s\n", n)
	}
	return os.WriteFile(path, out.Bytes(), 0o644)
}

func newBaseline(items []*item, commit string) *baselineData {
	b := &baselineData{commit: commit, level: map[string]int{}, accepts: map[string]bool{}}
	for _, it := range items {
		if it.level > levelNone {
			b.level[it.file] = it.level
		}
		if !it.gooseOK && it.level >= levelCheck {
			b.accepts[it.file] = true
		}
	}
	return b
}

func compare(items []*item, base *baselineData) (lost, gained, notes []string) {
	byName := map[string]*item{}
	for _, it := range items {
		byName[it.file] = it
	}
	var names []string
	for n := range base.level {
		names = append(names, n)
	}
	sort.Strings(names)
	for _, n := range names {
		it := byName[n]
		want := base.level[n]
		switch {
		case it == nil:
			notes = append(notes, n+": in the baseline, not in goose-crypto")
		case it.level < want:
			lost = append(lost, fmt.Sprintf("%s: passes %s, where the baseline has %s: %s", n, levelNames[it.level], levelNames[want], it.why))
		}
	}
	for _, it := range items {
		if it.level > base.level[it.file] {
			gained = append(gained, fmt.Sprintf("%s: passes %s, up from %s", it.file, levelNames[it.level], levelNames[base.level[it.file]]))
		}
		if !it.gooseOK && it.level >= levelCheck && !base.accepts[it.file] {
			lost = append(lost, it.file+": goose rejects it, and goose-goose's --check accepts it")
		}
	}
	return lost, gained, notes
}

// The commit goose-crypto's checkout is at.
func cryptoCommit(root string) (string, error) {
	r, err := run(root, nil, "git", "rev-parse", "HEAD")
	if err != nil || r.code != 0 || r.timedOut {
		return "", fmt.Errorf("%s is not a git checkout", root)
	}
	return strings.TrimSpace(string(r.stdout)), nil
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

// A reason with its names left out, so that like reasons add up; a syntax
// error keeps its tokens, which say what construct it is.
func reasonGroup(reason string) string {
	if strings.HasPrefix(reason, "cannot find import ") {
		return "cannot find import ..."
	}
	if strings.HasPrefix(reason, "expected '") {
		return reason
	}
	g := quotedPattern.ReplaceAllString(reason, "'...'")
	g = parenPattern.ReplaceAllString(g, "(...)")
	return numberPattern.ReplaceAllString(g, "N")
}

// The reasons the next layer fails, at one level, by how many files they
// stop, with where they are.
func printReasons(items []*item, level int) {
	groups := map[string][]*item{}
	for _, it := range items {
		if it.gooseOK && it.level == level && it.why != "" {
			g := reasonGroup(it.why)
			groups[g] = append(groups[g], it)
		}
	}
	if len(groups) == 0 {
		return
	}
	var names []string
	total := 0
	for g, list := range groups {
		names = append(names, g)
		total += len(list)
	}
	sort.Slice(names, func(i, j int) bool {
		if len(groups[names[i]]) != len(groups[names[j]]) {
			return len(groups[names[i]]) > len(groups[names[j]])
		}
		return names[i] < names[j]
	})
	next := levelNames[level+1]
	fmt.Printf("\nwhy %s fails (%d files goose accepts, %d reasons; by files):\n", next, total, len(names))
	limit, places := 25, 3
	if *verbose {
		limit, places = len(names), 1<<30
	}
	for i, g := range names {
		if i == limit {
			fmt.Printf("  ... %d more reasons (-v lists them)\n", len(names)-limit)
			break
		}
		list := groups[g]
		where := map[string]int{}
		for _, it := range list {
			w := it.where
			if w == "" {
				w = it.file
			}
			where[w]++
		}
		var spots []string
		for w := range where {
			spots = append(spots, w)
		}
		sort.Slice(spots, func(a, b int) bool {
			if where[spots[a]] != where[spots[b]] {
				return where[spots[a]] > where[spots[b]]
			}
			return spots[a] < spots[b]
		})
		var shown []string
		for k, w := range spots {
			if k == places {
				shown = append(shown, fmt.Sprintf("%d more", len(spots)-places))
				break
			}
			if where[w] > 1 {
				w = fmt.Sprintf("%s (%d)", w, where[w])
			}
			shown = append(shown, w)
		}
		fmt.Printf("%6d  %s\n        at %s\n", len(list), clip(g, 150), strings.Join(shown, ", "))
	}
}

var folderOrder = []string{".", "asn1", "bignum", "x509", "tls", "ssh", "examples"}

func folderOf(file string) string {
	parts := strings.Split(file, "/")
	if len(parts) == 1 {
		return "."
	}
	return parts[0]
}

func report(items []*item) {
	header := []string{"folder", "files", "goose-ok", "parse", "check", "programs", "c", "tests", "run"}
	rows := [][]string{header}
	count := func(folder string) []string {
		var files, ok, parse, check, programs, c, tests, runs int
		for _, it := range items {
			if folder != "" && it.folder != folder {
				continue
			}
			files++
			if !it.gooseOK {
				continue
			}
			ok++
			if it.level >= levelParse {
				parse++
			}
			if it.level >= levelCheck {
				check++
			}
			if it.kind != kindLibrary {
				programs++
				if it.level >= levelC {
					c++
				}
			}
			if it.kind == kindTest {
				tests++
				if it.level >= levelRun {
					runs++
				}
			}
		}
		name := folder
		if folder == "" {
			name = "total"
		}
		return []string{name, strconv.Itoa(files), strconv.Itoa(ok), strconv.Itoa(parse), strconv.Itoa(check), strconv.Itoa(programs), strconv.Itoa(c), strconv.Itoa(tests), strconv.Itoa(runs)}
	}
	for _, f := range folderOrder {
		rows = append(rows, count(f))
	}
	rows = append(rows, count(""))
	fmt.Println()
	printTable(rows)
	fmt.Println("(goose-ok: goose check accepts the file; parse and check: of those, goose-goose's;")
	fmt.Println(" c: programs whose C compiles; run: unit tests whose run matches goose run's)")

	for level := levelNone; level < levelRun; level++ {
		printReasons(items, level)
	}

	var accepted []string
	for _, it := range items {
		if !it.gooseOK && it.level >= levelCheck {
			accepted = append(accepted, it.file)
		}
	}
	if len(accepted) > 0 {
		fmt.Printf("\nfiles goose rejects that goose-goose's --check accepts (%d):\n", len(accepted))
		for _, f := range accepted {
			fmt.Println("  " + f)
		}
	}
	if *verbose {
		fmt.Println("\nevery file:")
		for _, it := range items {
			verdict := "goose-ok"
			if !it.gooseOK {
				verdict = "goose-rejects"
			}
			fmt.Printf("  %-8s %-13s %-6s %s", it.kind, verdict, levelNames[it.level], it.file)
			if it.why != "" {
				fmt.Printf(": %s", it.why)
				if it.where != "" {
					fmt.Printf(" (%s)", it.where)
				}
			}
			fmt.Println()
		}
	}
}

func writeResults(path string, items []*item) error {
	var out bytes.Buffer
	out.WriteString("file\tkind\tgoose\tlevel\twhy\twhere\n")
	clean := func(s string) string { return strings.NewReplacer("\t", " ", "\n", " ", "\r", " ").Replace(s) }
	for _, it := range items {
		verdict := "ok"
		if !it.gooseOK {
			verdict = "rejects: " + clean(it.gooseWhy)
		}
		fmt.Fprintf(&out, "%s\t%s\t%s\t%s\t%s\t%s\n", it.file, it.kind, verdict, levelNames[it.level], clean(it.why), it.where)
	}
	return os.WriteFile(path, out.Bytes(), 0o644)
}

// ---- Main ------------------------------------------------------------------

func fatal(format string, args ...any) {
	fmt.Fprintf(os.Stderr, "cryptotests: "+format+"\n", args...)
	os.Exit(2)
}

func main() {
	flag.Parse()
	if flag.NArg() > 0 {
		fmt.Fprintln(os.Stderr, "usage: go run tests/cryptotests.go [flags]; -h lists them")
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
	cryptoRoot = abs(*cryptoFlag)
	*gg = abs(*gg)
	if strings.ContainsRune(*cc, filepath.Separator) {
		*cc = abs(*cc)
	}
	if strings.ContainsRune(*hostGoose, filepath.Separator) {
		*hostGoose = abs(*hostGoose)
	}
	work := abs(*workFlag)
	if _, err := os.Stat(filepath.Join(cryptoRoot, "crypto.goose")); err != nil {
		fatal("%s has no crypto.goose: -crypto (or GOOSE_CRYPTO) names goose-crypto's checkout", cryptoRoot)
	}
	if r, err := runGG("", "--help"); err != nil || r.code != 0 {
		fatal("%s does not run (make builds it): %v", *gg, err)
	}
	if err := os.MkdirAll(work, 0o755); err != nil {
		fatal("%v", err)
	}
	stdlibDir = *stdlibFlag
	if stdlibDir == "" {
		found, err := gooseStdlib(work)
		if err != nil {
			fatal("%v", err)
		}
		stdlibDir = found
	}
	stdlibDir = abs(stdlibDir)
	if _, err := os.Stat(filepath.Join(stdlibDir, "std.goose")); err != nil {
		fatal("%s has no std.goose", stdlibDir)
	}
	ggEnv = append(os.Environ(), "GOOSE_STDLIB="+stdlibDir)
	base, err := readBaseline(*baselineFlag)
	if err != nil && !(*update && os.IsNotExist(err)) {
		fatal("%v (-update writes one)", err)
	}
	commit, commitErr := cryptoCommit(cryptoRoot)
	programs := filepath.Join(work, "programs")
	if err := os.RemoveAll(programs); err != nil {
		fatal("%v", err)
	}

	var items []*item
	err = filepath.WalkDir(cryptoRoot, func(p string, d os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() && d.Name() == ".git" {
			return filepath.SkipDir
		}
		if !d.IsDir() && strings.HasSuffix(p, ".goose") {
			rel, _ := filepath.Rel(cryptoRoot, p)
			rel = filepath.ToSlash(rel)
			items = append(items, &item{file: rel, folder: folderOf(rel), path: p})
		}
		return nil
	})
	if err != nil {
		fatal("%v", err)
	}
	sort.Slice(items, func(i, j int) bool { return items[i].file < items[j].file })

	fmt.Printf("cryptotests: goose-crypto in %s", cryptoRoot)
	if commitErr == nil {
		fmt.Printf(" (%s)", commit)
	}
	fmt.Printf("\ngoose-goose %s, goose %s, cc %s, stdlib %s\n", *gg, *hostGoose, *cc, stdlibDir)
	if base != nil {
		switch {
		case commitErr != nil:
			fmt.Printf("warning: %v; the baseline is for goose-crypto %s\n", commitErr, base.commit)
		case commit != base.commit:
			fmt.Printf("warning: goose-crypto is at %s, the baseline at %s\n", commit, base.commit)
		}
	}
	fmt.Printf("%d files, %d at a time, each command within %v\n", len(items), *jobs, *timeout)

	start := time.Now()
	queue := make(chan *item)
	var wg sync.WaitGroup
	for i := 0; i < *jobs; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for it := range queue {
				testFile(it, work)
			}
		}()
	}
	for _, it := range items {
		queue <- it
	}
	close(queue)
	wg.Wait()

	var errs []string
	for _, it := range items {
		if it.err != nil {
			errs = append(errs, fmt.Sprintf("%s: %v", it.file, it.err))
		}
	}
	if len(errs) > 0 {
		fatal("could not run everything:\n  %s", strings.Join(errs, "\n  "))
	}

	report(items)
	resultsFile := filepath.Join(work, "results.tsv")
	if err := writeResults(resultsFile, items); err != nil {
		fatal("%v", err)
	}
	os.Remove(programs)

	var lost, gained, notes []string
	if base != nil {
		lost, gained, notes = compare(items, base)
		for _, title := range []struct {
			name  string
			lines []string
		}{{"lost against " + *baselineFlag, lost}, {"gained against " + *baselineFlag, gained}, {"notes on " + *baselineFlag, notes}} {
			if len(title.lines) > 0 {
				fmt.Printf("\n%s (%d):\n", title.name, len(title.lines))
				for _, l := range title.lines {
					fmt.Println("  " + l)
				}
			}
		}
	}

	var ok, parse, check, progs, c, tests, runs int
	for _, it := range items {
		if !it.gooseOK {
			continue
		}
		ok++
		if it.level >= levelParse {
			parse++
		}
		if it.level >= levelCheck {
			check++
		}
		if it.kind != kindLibrary {
			progs++
			if it.level >= levelC {
				c++
			}
		}
		if it.kind == kindTest {
			tests++
			if it.level >= levelRun {
				runs++
			}
		}
	}
	fmt.Printf("\nresults: %s\n", resultsFile)
	fmt.Printf("cryptotests: of %d files goose accepts %d; goose-goose parses %d and checks %d; the C of %d of %d programs compiles; %d of %d unit tests run as with goose (%v)\n",
		len(items), ok, parse, check, c, progs, runs, tests, time.Since(start).Round(time.Second))

	status := 0
	if *update {
		cm := commit
		if commitErr != nil {
			if base == nil {
				fatal("%v: the baseline needs goose-crypto's commit", commitErr)
			}
			cm = base.commit
		}
		if err := writeBaseline(*baselineFlag, newBaseline(items, cm)); err != nil {
			fatal("%v", err)
		}
		fmt.Printf("cryptotests: wrote %s\n", *baselineFlag)
	} else if len(lost) > 0 {
		fmt.Printf("cryptotests: FAIL: %d lost against %s\n", len(lost), *baselineFlag)
		status = 1
	} else if len(gained) > 0 {
		fmt.Println("cryptotests: -update records what was gained")
	}
	os.Exit(status)
}
