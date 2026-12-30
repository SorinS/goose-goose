// Keep command-line containers outside compilation, which receives only the
// operation and borrowed paths.
const COMMAND_PARSE = 0;
const COMMAND_CHECK = 1;
const COMMAND_TOKENS = 2;
const COMMAND_EMIT = 3;
const COMMAND_ASSEMBLE = 4;

fn run_commands() {
    var argument_storage: u8[>..] = [];
    let given = args(argument_storage);
    // `-o output.c --native FILE ...`: the native parts the program needs
    // (its packages' sidecars' C) written to FILE besides the C.
    var arguments: (const u8[:])[>..] = [];
    for a, i in given {
        if given.len >= 6 && given[1] == "-o" && (i == 3 || i == 4) && given[3] == "--native" { if i == 4 { now.native_plan = own_text(a); } continue; }
        arguments.push(a);
    }
    if arguments.len == 2 && arguments[1] == "--help" {
        print("usage: goose-goose [--tokens | --parse | --check | -o output.c [--native file] [-s asmdir [--all] [--leaves] [--why] [--lines] [--line-prefix=OLD=NEW]]] input.goose");
        return;
    }
    if arguments.len == 2 && arguments[1].len > 0 && arguments[1][0] != '-' {
        compile_command(COMMAND_PARSE, arguments[1], "", ""); return;
    }
    if arguments.len == 4 && arguments[1] == "-o" {
        compile_command(COMMAND_EMIT, arguments[3], arguments[2], ""); return;
    }
    // The C, and each function the assembly backend takes as a NASM file in
    // an existing directory, the C declaring it extern.
    if arguments.len == 6 && arguments[1] == "-o" && arguments[3] == "-s" {
        compile_command(COMMAND_ASSEMBLE, arguments[5], arguments[2], arguments[4]); return;
    }
    // Flags after the directory, before the input: --all, also the functions
    // the eligibility rules keep in C, since the C compilers' code for them
    // is faster (README): loops, and booleans of several comparisons; for the
    // tests and the gate's report. --leaves (B2.4): also a function whose
    // callers in C would inline it, which the whole program would pay for
    // (the per-function gate times it). --why: why each function the backend
    // does not take stays in C, on stderr. --lines: nasm's `%line N+0 file`
    // before each run of instructions from Goose line N (goose-asm's -g line
    // tables then point at the Goose source); off by default for now
    // (Graken's NASM reader takes %line since 572d501). --line-prefix=OLD=NEW:
    // a %line's file that starts with OLD starts with NEW instead (the path
    // as given otherwise, so that files kept elsewhere carry no local path).
    if arguments.len >= 7 && arguments[1] == "-o" && arguments[3] == "-s" {
        var ok = true;
        for k in 5..(arguments.len - 1) {
            if arguments[k] == "--all" { now.flow_all = true; }
            else if arguments[k] == "--leaves" { now.asm_leaves = true; }
            else if arguments[k] == "--why" { now.flow_trace = true; }
            else if arguments[k] == "--lines" { now.asm_lines = true; }
            else if arguments[k].len > 4 && arguments[k][..4] == "--x=" {
                var n = 0;
                for c in arguments[k][4..] { if c >= '0' && c <= '9' { n = n * 10 + (c - '0'); } else { ok = false; } }
                now.asm_x = n;
            }
            else if arguments[k].len > 14 && arguments[k][..14] == "--line-prefix=" {
                // OLD=NEW: the first = after OLD splits them.
                let map = arguments[k][14..];
                var eq = 0;
                while eq < map.len && map[eq] != '=' { eq++; }
                if eq == 0 || eq >= map.len { ok = false; } else { now.asm_line_old = save_text(map[..eq]); now.asm_line_new = save_text(map[(eq + 1)..]); }
            }
            else { ok = false; }
        }
        if ok { compile_command(COMMAND_ASSEMBLE, arguments[arguments.len - 1], arguments[2], arguments[4]); return; }
    }
    if arguments.len == 3 {
        var mode = -1;
        if arguments[1] == "--parse" { mode = COMMAND_PARSE; }
        if arguments[1] == "--check" { mode = COMMAND_CHECK; }
        if arguments[1] == "--tokens" { mode = COMMAND_TOKENS; }
        if mode >= 0 { compile_command(mode, arguments[2], "", ""); return; }
    }
    write_stderr("usage: goose-goose [--tokens | --parse | --check | -o output.c [--native file] [-s asmdir [--all] [--leaves] [--why] [--lines] [--line-prefix=OLD=NEW]]] input.goose\n");
    exit(2);
}
