import .platform;
import .command;
import .boundary;
import .context;
import .model;
import .lexer;
import .parser;
import .driver;
import .types;
import .generics;
import .checker;
import .runtime;
import .emitter;
import .render;
import .lower;
import .flow;
import .memory;
import .inline;
import .optimize;
import .x86;

fn compile_command(mode: i64, path: const u8[:], output: const u8[:], assembly: const u8[:]) {
    if mode == COMMAND_TOKENS {
        load_file(path);
        for t in ctx.tokens { print(t.line, ":", t.column, " ", t.kind, " ", t.text); }
        return;
    }
    load_program(path, "stdlib");
    register_declarations();

    if mode == COMMAND_EMIT || mode == COMMAND_ASSEMBLE {
        check_program();
        if mode == COMMAND_ASSEMBLE { assemble_program(assembly); }
        now.c_path = own_text(output);
        generate_c();
        if !write_file(output, ctx.c_final) { write_stderr("cannot write C output\n"); exit(1); }
        if now.native_plan.len > 0 { write_native_plan(); }
        return;
    }

    if mode == COMMAND_CHECK {
        check_program();
        print("checked ", ctx.specializations.len, " specializations, ", ctx.types.len, " types");
        return;
    }
    print("parsed ", ctx.sources.len, " files, ", ctx.tokens.len - ctx.sources.len, " tokens, ", ctx.nodes.len, " nodes, ", ctx.declarations.len, " declarations");
}

fn main() { run_commands(); }
