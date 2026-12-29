// Keep command-line containers outside compilation, which receives only the
// operation and borrowed paths.
const COMMAND_PARSE = 0;
const COMMAND_CHECK = 1;
const COMMAND_TOKENS = 2;
const COMMAND_EMIT = 3;
const COMMAND_ASSEMBLE = 4;

fn run_commands() {
    var argument_storage: u8[>..] = [];
    let arguments = args(argument_storage);
    if arguments.len == 2 && arguments[1] == "--help" {
        print("usage: goose-goose [--tokens | --parse | --check | -o output.c [-s asmdir [--all]]] input.goose");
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
    // --all: also the functions the eligibility rules keep in C, since the
    // C compilers' code for them is faster (README): loops, and booleans of
    // several comparisons; for the tests and the gate's report.
    if arguments.len == 7 && arguments[1] == "-o" && arguments[3] == "-s" && arguments[5] == "--all" {
        now.flow_all = true;
        compile_command(COMMAND_ASSEMBLE, arguments[6], arguments[2], arguments[4]); return;
    }
    if arguments.len == 3 {
        var mode = -1;
        if arguments[1] == "--parse" { mode = COMMAND_PARSE; }
        if arguments[1] == "--check" { mode = COMMAND_CHECK; }
        if arguments[1] == "--tokens" { mode = COMMAND_TOKENS; }
        if mode >= 0 { compile_command(mode, arguments[2], "", ""); return; }
    }
    write_stderr("usage: goose-goose [--tokens | --parse | --check | -o output.c [-s asmdir [--all]]] input.goose\n");
    exit(2);
}
