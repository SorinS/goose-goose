// x86-64 System V code for lowered functions, written as NASM text in the
// form Graken's asm_text_nasm reads: `section .text`, `global`, the label,
// the instructions and `ret`, destination first, only forms Doppio's
// allowed-instruction list marks `allowed`, no stack frame and no memory.
// Nothing is spelled the way nasm (and goose-asm) would assemble as another
// instruction than the text says: `imul` with an immediate takes three
// operands, `mov r64, n` is only written for an n that 32 bits cannot hold
// zero-extended, and `movsxd rax, eax` and `movsx eax, ax`, which nasm
// writes as cdqe and cwde, are not written at all. Arguments arrive in rdi,
// rsi, rdx, rcx and r8, the result leaves in rax, and only the registers
// the caller saves hold values. A function that needs more registers stays
// in C.
//
// What a register holds for a value: a 64-bit value fills it, and a value
// of fewer bits is its low bits, computed in 32 bits, whatever is above
// them. SysV promises nothing above an argument's bits; the backend takes
// what both C compilers' callers do and clang's callees rely on, that an
// 8- or 16-bit argument arrives extended to 32 bits as its type is (zero-
// or sign-), and assumes nothing above bit 31 of any argument narrower
// than 64 bits. A value's bits above its width
// are made what the value needs only where something reads them: an 8- or
// 16-bit value shifted right is zero- or sign-extended first (to 32 bits,
// where the shift is done), a value converted to a wider type is extended
// as its type is (to 32 bits, or to 64 for a 64-bit type), and a 32-bit
// result leaves rax zero-extended, the proofs' contract. + - * << unary -
// & | ^ ~ read only their operands' low bits, and none of them extends. An
// 8- or 16-bit result promises its low 8 or 16 bits alone, as SysV's
// return does, and the C compilers' callers extend it themselves. What each
// register's bits are known to be (RegisterBits, set by each instruction
// that writes it) saves an extension where the bits are already so.
const RAX = 0;
const RCX = 1;
const RDX = 2;
const RSI = 6;
const RDI = 7;
const R8 = 8;
const R9 = 9;
const R10 = 10;
const R11 = 11;
const RBX = 3;
const R12 = 12;
const R13 = 13;
const R14 = 14;
const R15 = 15;
const RSP = 4;
// B2.4: rbp, which a function pushes and takes as a sixth register the callee
// saves only where more of its variables are live at once than the other
// fourteen registers hold (flow_color's `crowded`: ChaCha20's block, its
// sixteen words, as clang and GCC take it); elsewhere it stays the frame
// pointer.
const RBP = 5;

// What is known of a register's bits: those from zero_from up are zero,
// those from zero32_from to 31 are zero (of those above, nothing), those
// from sign32_from - 1 to 31 all alike, those from sign64_from - 1 to 63
// all alike. 64, 32, 32 and 64 say nothing.
struct RegisterBits { zero_from: i64 = 64, zero32_from: i64 = 32, sign32_from: i64 = 32, sign64_from: i64 = 64 }

fn x86_register(r: i64, bits: i64) -> const u8[:] {
    if r >= 8 { return save_text(str("r", r, if bits == 32 { "d" } else if bits == 16 { "w" } else if bits == 8 { "b" } else { "" })); }
    let names = ["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"];
    let word = names[r];
    if bits == 64 { return save_text(str("r", word)); }
    if bits == 32 { return save_text(str("e", word)); }
    if bits == 16 { return save_text(str(word)); }
    if r < 4 { return save_text(str(word[..1], "l")); }
    return save_text(str(word, "l"));
}
// The register of argument `index`: rdi, rsi, rdx, rcx, r8 and r9; -1 for
// one on the stack.
fn argument_register(index: i64) -> i64 {
    if index == 0 { return RDI; }
    if index == 1 { return RSI; }
    if index == 2 { return RDX; }
    if index == 3 { return RCX; }
    if index == 4 { return R8; }
    if index == 5 { return R9; }
    return -1;
}
// An instruction, appended to asm_text, or in a dry run counted.
fn x86(mnemonic: const u8[:], operands: const u8[:]) {
    // What writes the flags forgets the comparison they held (flow mode's
    // reuse of a comparison by a second cmov, setcc or jcc).
    if !(mnemonic == "mov" || mnemonic == "movzx" || mnemonic == "movsx" || mnemonic == "movsxd" || mnemonic == "lea" || mnemonic == "push" || mnemonic == "pop" || (mnemonic.len > 4 && mnemonic[..4] == "cmov") || (mnemonic.len > 3 && mnemonic[..3] == "set") || mnemonic[0] == 'j') { now.flags_from = -1; now.flags_logic = -1; now.flags_key = ""; now.flags_arith = -1; }
    // A register the instruction writes no longer holds a slot's value, nor
    // a constant it was known to hold.
    if ctx.slot_held.len == 16 {
        if mnemonic == "call" || mnemonic == "div" || mnemonic == "mul" || mnemonic == "idiv" || mnemonic == "cqo" || mnemonic == "cdq" {
            for r in [RAX, RCX, RDX, RSI, RDI, R8, R9, R10, R11] { ctx.slot_held[r] = -1; if ctx.reg_known.len == 16 { ctx.reg_known[r] = false; } }
        } else if !(mnemonic == "cmp" || mnemonic == "test" || mnemonic == "push" || mnemonic[0] == 'j' || mnemonic == "ret" || mnemonic == "nop") {
            var k = 0;
            while k < operands.len && operands[k] != ',' { k++; }
            let w = register_number(operands[..k]);
            slot_forget(w);
            if w >= 0 && w < 16 && ctx.reg_known.len == 16 { ctx.reg_known[w] = false; }
        }
    }
    // B2.5: in the measuring run, the instructions of the loops' blocks and
    // those of them that read or write a stack slot (flow_loops_why).
    // B2.6: and the code's cost, each instruction weighted by its loops'
    // depth (8 a level, as flow_color weighs a variable's uses).
    let cb = now.cur_block;
    if now.flow_counting && cb >= 0 && cb < ctx.ir_blocks.len {
        let d = ctx.ir_blocks[cb].depth;
        now.flow_cost += if d <= 0 { 1 } else if d == 1 { 8 } else if d == 2 { 64 } else { 512 };
        ctx.ir_blocks[cb].insns += 1;
        if d > 0 {
            now.loop_insns++;
            var k = 0;
            while k + 3 < operands.len { if operands[k] == '[' && operands[k + 1] == 'r' && operands[k + 2] == 's' && operands[k + 3] == 'p' { now.loop_slot_insns++; break; } k++; }
        }
    }
    if mnemonic.len > 3 && mnemonic[..3] == "set" { now.flow_setcc++; }
    if now.model_on { model_insn(mnemonic, operands); }
    // A counted loop's own test (its guard before it, its test at the
    // bottom) is the loop's, which flow_loops_why judges (B2.5).
    if mnemonic[0] == 'j' && mnemonic != "jmp" { if now.asm_loop_test { now.flow_loop_tests++; } else { now.flow_branches++; } }
    if mnemonic.len > 4 && mnemonic[..4] == "cmov" { now.flow_cmovs++; }
    // A product of two registers (B2.3's eligibility rule counts them).
    if mnemonic == "imul" && imul_registers(operands) { now.asm_products++; }
    // A straight-line function's instructions wait in a buffer for the
    // pairing pass (paired_shifts) before they are counted and written.
    if now.asm_buffering {
        ctx.asm_buffer_m.push(save_text(mnemonic)); ctx.asm_buffer_o.push(save_text(operands)); ctx.asm_buffer_p.push(now.asm_pos);
        if now.asm_dry { now.asm_count++; }
        return;
    }
    if mnemonic == "ret" { ret_padding(); }
    // The counts read the text during the call; dry runs of every strategy
    // would otherwise keep a copy of each instruction in text_storage.
    uop_cache_count(mnemonic, operands);
    if now.asm_dry { now.asm_count++; return; }
    line_mark(now.asm_pos);
    if operands.len == 0 { format(ctx.asm_text, "\t", mnemonic, "\n"); return; }
    format(ctx.asm_text, "\t", mnemonic, "\t", operands, "\n");
}
// ---- B2.6: a machine model for ordering a block --------------------------------

// The i7-8700's (Skylake's) core, simplified as uiCA models it: four µops a
// cycle allocated in order, each given a port at allocation, of those it
// may run on the one with the fewest µops waiting (ports 0, 1, 5 and 6 for
// integer operations, 0 and 6 for shifts, rotates, cmov and setcc, 1 for
// imul and lea of three parts, 1 and 5 for lea of two, 2 and 3 for loads,
// 4 for stores, 6 for jumps); each port starting, each cycle, the oldest of
// its µops whose sources are ready; a register copy eliminated at rename;
// latencies of 1, 3 for imul and lea of three parts, 5 for a load, 2 for a
// shift by cl, 26 for div. The estimate is the cycle the block's last µop
// is done, from its start with every register ready (model_estimate). It
// only orders code: of a loop block's variants as long and as
// cache-friendly, order 6's wins where the model has it done sooner
// (flow_choose); real timing decides what ships.
struct ModelInsn { latency: i64, ports: i64, deps: i64[4] = [-1, -1, -1, -1], port: i64 = -1, start: i64 = -1, done: i64 = 0 }
const MODEL_PORTS = 8;
fn model_reset() {
    while ctx.model_ready.len < 16 { ctx.model_ready.push(-1); }
    for r in 16 { ctx.model_ready[r] = -1; }
    ctx.model_insns.resize(0);
    now.model_flags = -1;
}
// The registers an operand reads: a register's, or a memory operand's base
// and index; as a mask.
fn model_reads(t: const u8[:]) -> i64 {
    let r = register_number(t);
    if r >= 0 { return 1 << r; }
    var mask = 0;
    var inside = false; var start = 0;
    for p in 0..t.len {
        let c = t[p];
        if c == '[' { inside = true; start = p + 1; continue; }
        if !inside { continue; }
        if c == '+' || c == '-' || c == '*' || c == ']' {
            if start >= 0 && start < p { let q = register_number(t[start..p]); if q >= 0 && q != RSP { mask |= 1 << q; } }
            start = p + 1;
            if c == ']' { inside = false; }
        }
    }
    return mask;
}
// An instruction of the block being measured, noted: what it reads (the
// instructions that wrote those registers, or the flags), its latency and
// ports, and the registers it writes.
fn model_insn(mnemonic: const u8[:], operands: const u8[:]) {
    if ctx.model_ready.len < 16 || mnemonic.len == 0 { return; }
    // The operands, split at their commas (and the blanks after them).
    let len = operands.len;
    var k = len; var j = len; var m = len; var n = len;
    var commas = 0;
    for p in 0..len {
        let c = operands[p];
        if c == ',' {
            if commas == 0 { k = p; j = p + 1; m = len; } else if commas == 1 { m = p; n = p + 1; }
            commas++;
        } else if c == ' ' {
            if commas == 1 && j == p { j = p + 1; }
            if commas == 2 && n == p { n = p + 1; }
        }
    }
    if k > len { k = len; }
    if j > m || m > len { j = len; m = len; }
    if n > len { n = len; }
    let first = operands[..k];
    let second = operands[j..m];
    let third = operands[n..];
    let size_word = first.len > 6 && (first[..6] == "dword " || first[..6] == "qword ");
    let dst_mem = is_memory(first) || size_word;
    let dst = if dst_mem { -1 } else { register_number(first) };
    let copy = mnemonic == "mov" || mnemonic == "movzx" || mnemonic == "movsx" || mnemonic == "movsxd" || mnemonic == "lea" || (mnemonic.len > 3 && mnemonic[..3] == "set");
    var reads = model_reads(second) | model_reads(third);
    if dst_mem { reads |= model_reads(first); }
    else if !copy && dst >= 0 && mnemonic != "pop" { reads |= 1 << dst; }
    let load = is_memory(second) || (second.len > 6 && (second[..6] == "dword " || second[..6] == "qword "));
    let shift = mnemonic == "shl" || mnemonic == "shr" || mnemonic == "sar" || mnemonic == "rol" || mnemonic == "ror";
    let by_cl = shift && second == "cl";
    if by_cl { reads |= 1 << RCX; }
    let jump = mnemonic[0] == 'j' && mnemonic != "jmp";
    let reads_flags = jump || (mnemonic.len > 4 && mnemonic[..4] == "cmov") || (mnemonic.len > 3 && mnemonic[..3] == "set");
    var latency = 1;
    var ports = (1 << 0) | (1 << 1) | (1 << 5) | (1 << 6);
    if mnemonic == "imul" { latency = 3; ports = 1 << 1; }
    else if mnemonic == "div" || mnemonic == "idiv" { latency = 26; ports = 1 << 0; reads |= (1 << RAX) | (1 << RDX); }
    else if shift { ports = (1 << 0) | (1 << 6); if by_cl { latency = 2; } }
    else if mnemonic == "lea" {
        var plus = 0; var star = false;
        for c in second { if c == '+' || c == '-' { plus++; } if c == '*' { star = true; } }
        if plus >= 2 { latency = 3; ports = 1 << 1; } else { ports = (1 << 1) | (1 << 5); }
    }
    else if reads_flags { ports = if jump { 1 << 6 } else { (1 << 0) | (1 << 6) }; }
    else if mnemonic == "call" || mnemonic == "ret" || mnemonic == "jmp" { ports = 1 << 6; }
    if load && !copy { latency += 5; }
    else if load { latency = 5; ports = (1 << 2) | (1 << 3); }
    if dst_mem && mnemonic == "mov" { ports = 1 << 4; }
    var x = ModelInsn { latency: latency, ports: ports };
    var d = 0;
    for r in 16 { if reads & (1 << r) != 0 && ctx.model_ready[r] >= 0 && d < 4 { x.deps[d] = ctx.model_ready[r]; d++; } }
    if reads_flags && now.model_flags >= 0 && d < 4 { x.deps[d] = now.model_flags; d++; }
    let index = ctx.model_insns.len;
    // A register copy is done at rename: its reader waits on the source.
    let source = register_number(second);
    if mnemonic == "mov" && dst >= 0 && dst < ctx.model_ready.len && source >= 0 && source < ctx.model_ready.len {
        ctx.model_ready[dst] = ctx.model_ready[source];
        return;
    }
    ctx.model_insns.push(x);
    if dst >= 0 && dst < ctx.model_ready.len && !(mnemonic == "cmp" || mnemonic == "test") { ctx.model_ready[dst] = index; }
    if !(copy || mnemonic == "push" || mnemonic == "pop" || mnemonic[0] == 'j') { now.model_flags = index; }
}
// The cycle the noted instructions are all done at, as the model runs them.
fn model_estimate() -> i64 {
    let count = ctx.model_insns.len;
    if count == 0 { return 0; }
    var pending: i64[8] = [0; 8];
    var allocated = 0; var finished = 0; var cycle = 0; var end = 0;
    while finished < count && cycle < 4096 {
        // Each port starts its oldest µop whose sources are done.
        for p in MODEL_PORTS {
            for q in 0..ctx.model_insns.len {
                if q >= allocated { break; }
                let x = ctx.model_insns[q];
                if x.port != p || x.start >= 0 { continue; }
                var ready = true;
                for dep in x.deps { if dep >= 0 && dep < ctx.model_insns.len && (ctx.model_insns[dep].start < 0 || ctx.model_insns[dep].done > cycle) { ready = false; } }
                if !ready { continue; }
                ctx.model_insns[q].start = cycle;
                ctx.model_insns[q].done = cycle + x.latency;
                if cycle + x.latency > end { end = cycle + x.latency; }
                pending[p] -= 1;
                finished++;
                break;
            }
        }
        // Then four more allocated, each to its least loaded port.
        var issued = 0;
        while issued < 4 && allocated < count {
            let x = ctx.model_insns[allocated];
            var best = 0; var found = false;
            for p in MODEL_PORTS { if x.ports & (1 << p) != 0 && best >= 0 && best < pending.len && (!found || pending[p] < pending[best]) { best = p; found = true; } }
            ctx.model_insns[allocated].port = best;
            if best >= 0 && best < pending.len { pending[best] += 1; }
            allocated++; issued++;
        }
        cycle++;
    }
    return end;
}
// `--lines`: nasm's `%line N+0 file` before an instruction from Goose line N
// of file where the last one written was from another (a value's `pos`; 0,
// none, keeps the last). goose-asm's -g line tables point at the Goose
// source by it. Fillers and labels take none. Off, nothing is written. The
// file is the path the source was read by, with `--line-prefix=OLD=NEW`'s
// OLD at its start made NEW; written bare where it has no blank, quote,
// backquote or %, else in single or double quotes, as Graken's reader takes
// it (a name with both quotes, a line past 2^31 or a name ending in a
// backslash, which nasm would join to the next line, gets no %line).
fn line_mark(pos: i64) {
    if !now.asm_lines || now.asm_dry || pos == 0 || pos == now.asm_pos_written { return; }
    let line = pos & 4294967295;
    var name = ctx.sources[pos >> 32].path;
    let old = now.asm_line_old;
    if old.len > 0 && name.len >= old.len && name[..old.len] == old { name = save_text(str(now.asm_line_new, name[old.len..])); }
    var bare = true; var single = false; var double = false;
    for c in name {
        if c == ' ' || c == '\t' || c == '\'' || c == '"' || c == '`' || c == '%' { bare = false; }
        if c == '\'' { single = true; }
        if c == '"' { double = true; }
        if c < 32 || c == 127 { return; }
    }
    if name.len == 0 || line <= 0 || line >= 2147483648 || name[name.len - 1] == '\\' || (single && double) { return; }
    if bare { format(ctx.asm_text, "%line ", line, "+0 ", name, "\n"); }
    else if !single { format(ctx.asm_text, "%line ", line, "+0 '", name, "'\n"); }
    else { format(ctx.asm_text, "%line ", line, "+0 \"", name, "\"\n"); }
    now.asm_pos_written = pos;
}
// The position of a value about to be selected, where it has one.
fn at_value(i: i64) { let p = ctx.ir_values[i].pos; if p != 0 { now.asm_pos = p; } }
// Before a ret that would end at a multiple of 16 bytes from the
// function's start, where from a start at 0 or at 16 of a 32-byte window it
// ends at a window's boundary (Intel's JCC erratum keeps that window out of
// the µop cache): a `nop` (Graken's decoder-onebyte reads 0x90; before it
// `mov ecx, ecx`, two bytes, which timed the same in all 46 functions it
// pads). Not counted among the instructions a variant is chosen by.
// compare's br_eq_i16, 16 bytes, timed 17% slower than GCC's code from a
// start at 16 or 48.
// Dead filler up to the next multiple of 16 bytes: nops, which nothing runs.
fn panic_padding() {
    var fill = (16 - now.uop_offset % 16) % 16;
    while fill > 0 { uop_cache_count("nop", ""); format(ctx.asm_text, "\tnop\n"); fill -= 1; }
}
fn ret_padding() {
    if now.asm_epilogue || (now.uop_offset + 1) % 16 != 0 { return; }
    uop_cache_count("nop", "");
    if !now.asm_dry { format(ctx.asm_text, "\tnop\n"); }
}
// The one place a ret is padded to end at 16 bytes instead, read off the
// gate: a straight-line function of six instructions or more before its
// ret, 15 bytes in all, whose ret then ends at a 32-byte boundary from a
// start at 16 or 48, where the legacy decoder runs it (fold's mulp_u16:
// GCC's 16 bytes timed 7.8% faster in latency there than our 15 at any
// start, and our 15 padded to 16 as fast as GCC's; padding every 15-byte
// function, on 39 of them, made mul's sum_u8 and sum_i16, of five
// instructions, 13% to 16% slower than GCC's code, and three with a cmov or
// a branch slower than clang's). Only in the file written, after the dry
// runs chose the code.
fn pad_to_sixteen(count: i64) -> bool {
    if now.asm_dry || now.flow_mode || count < 6 || now.uop_offset != 14 { return false; }
    for m in ctx.asm_buffer_m { if m[0] == 'j' || (m.len > 4 && m[..4] == "cmov") || (m.len > 3 && m[..3] == "set") { return false; } }
    return true;
}
// Whether imul's operands are two registers (no immediate).
fn imul_registers(operands: const u8[:]) -> bool {
    var commas = 0;
    for c in operands { if c == ',' { commas++; } }
    if commas != 1 { return false; }
    var k = 0;
    while operands[k] != ',' { k++; }
    return register_number(operands[k + 2..]) >= 0;
}
// The registers an instruction of a straight-line function reads and
// writes, as masks of register numbers, for paired_shifts; false where it is
// not one of the forms it knows (then nothing moves).
fn insn_registers(mnemonic: const u8[:], operands: const u8[:]) -> bool {
    now.insn_reads = 0; now.insn_writes = 0;
    var a = operands; var b = operands[..0]; var c = operands[..0];
    var k = 0;
    while k < a.len && a[k] != ',' { k++; }
    if k < a.len {
        b = a[k + 2..]; a = a[..k];
        k = 0;
        while k < b.len && b[k] != ',' { k++; }
        if k < b.len { c = b[k + 2..]; b = b[..k]; }
    }
    if is_memory(a) || is_memory(b) || is_memory(c) {
        // lea's address only.
        if mnemonic != "lea" { return false; }
    }
    let ra = register_number(a);
    if mnemonic == "ret" { return false; }
    if ra < 0 { return false; }
    let wa = 1 << ra;
    for t in [b, c] {
        if t.len == 0 { continue; }
        let r = register_number(t);
        if r >= 0 { now.insn_reads |= 1 << r; }
        else if is_memory(t) {
            var j = 0;
            var start = 1;
            while j < t.len {
                if t[j] == '[' || t[j] == '+' || t[j] == '-' || t[j] == '*' || t[j] == ']' {
                    if j > start { let q = register_number(t[start..j]); if q >= 0 { now.insn_reads |= 1 << q; } }
                    start = j + 1;
                }
                j++;
            }
        } else if !is_number(t) { return false; }
    }
    now.insn_writes = wa;
    // What reads its destination too: all but mov, movzx, movsx, movsxd,
    // lea and imul of three operands.
    if !(mnemonic == "mov" || mnemonic == "movzx" || mnemonic == "movsx" || mnemonic == "movsxd" || mnemonic == "lea" || (mnemonic == "imul" && c.len > 0)) { now.insn_reads |= wa; }
    // A write of part of a register reads the rest.
    if register_width(a) < 32 { now.insn_reads |= wa; }
    return true;
}
// Instruction k's µops in the cache's ways, as uop_cache_count counts them.
fn buffered_uops(k: i64) -> i64 {
    let m = ctx.asm_buffer_m[k]; let o = ctx.asm_buffer_o[k];
    return instruction_uops(m, o, instruction_bytes(m, o));
}
// Moves each instruction of three µops (a shift by cl) up to just after the
// one before it, where nothing between them reads or writes what it does,
// so that the two fill a way of six µops of the µop cache (counts'
// rcx_masked: its two 32-bit shifts by cl apart need four ways in a window,
// together three, as GCC orders them). The flags of a straight-line
// function are read by nothing.
fn paired_shifts() {
    let n = ctx.asm_buffer_m.len;
    for k in 0..n { if !insn_registers(ctx.asm_buffer_m[k], ctx.asm_buffer_o[k]) && ctx.asm_buffer_m[k] != "ret" { return; } }
    var i = 0;
    while i < n {
        if buffered_uops(i) != 3 { i++; continue; }
        // The next instruction of three µops after i.
        var j = i + 1;
        while j < n && buffered_uops(j) != 3 { j++; }
        if j >= n || j == i + 1 || ctx.asm_buffer_m[j] == "ret" { i++; continue; }
        insn_registers(ctx.asm_buffer_m[j], ctx.asm_buffer_o[j]);
        let jr = now.insn_reads; let jw = now.insn_writes;
        var free = true;
        for q in (i + 1)..j {
            insn_registers(ctx.asm_buffer_m[q], ctx.asm_buffer_o[q]);
            if (now.insn_writes & (jr | jw)) != 0 || (now.insn_reads & jw) != 0 { free = false; }
        }
        if free {
            let m = ctx.asm_buffer_m[j]; let o = ctx.asm_buffer_o[j]; let p = ctx.asm_buffer_p[j];
            var q = j;
            while q > i + 1 { ctx.asm_buffer_m[q] = ctx.asm_buffer_m[q - 1]; ctx.asm_buffer_o[q] = ctx.asm_buffer_o[q - 1]; ctx.asm_buffer_p[q] = ctx.asm_buffer_p[q - 1]; q--; }
            ctx.asm_buffer_m[i + 1] = m; ctx.asm_buffer_o[i + 1] = o; ctx.asm_buffer_p[i + 1] = p;
            i = i + 2;
        } else { i++; }
    }
}
// Moves each copy of a register into another (mov of 32 or 64 bits, which
// the renamer eliminates) up to just after the last instruction before it
// that writes its source or reads or writes its destination, as GCC orders
// them (shapes' parens: the copy of a, which a - b needs while a is read
// later, after a + b's lea, timed 7% slower in latency than GCC's code with
// the copy first, and even with it first). The flags of a straight-line
// function are read by nothing.
fn early_copies() {
    let n = ctx.asm_buffer_m.len;
    for k in 0..n { if !insn_registers(ctx.asm_buffer_m[k], ctx.asm_buffer_o[k]) && ctx.asm_buffer_m[k] != "ret" { return; } }
    var i = 1;
    while i < n {
        let m = ctx.asm_buffer_m[i]; let o = ctx.asm_buffer_o[i];
        var copy = false;
        if m == "mov" {
            insn_registers(m, o);
            copy = now.insn_reads != 0 && (now.insn_reads & (now.insn_reads - 1)) == 0;
        }
        if !copy { i++; continue; }
        let cr = now.insn_reads; let cw = now.insn_writes;
        var to = i;
        while to > 0 {
            insn_registers(ctx.asm_buffer_m[to - 1], ctx.asm_buffer_o[to - 1]);
            if (now.insn_writes & (cr | cw)) != 0 || (now.insn_reads & cw) != 0 { break; }
            to--;
        }
        if to < i {
            let p = ctx.asm_buffer_p[i];
            var q = i;
            while q > to { ctx.asm_buffer_m[q] = ctx.asm_buffer_m[q - 1]; ctx.asm_buffer_o[q] = ctx.asm_buffer_o[q - 1]; ctx.asm_buffer_p[q] = ctx.asm_buffer_p[q - 1]; q--; }
            ctx.asm_buffer_m[to] = m; ctx.asm_buffer_o[to] = o; ctx.asm_buffer_p[to] = p;
        }
        i++;
    }
}
// The buffered instructions, paired, counted into the µop cache, and
// written (but in a dry run).
fn flush_buffer() {
    now.asm_buffering = false;
    early_copies();
    paired_shifts();
    for k in 0..ctx.asm_buffer_m.len {
        let m = ctx.asm_buffer_m[k]; let o = ctx.asm_buffer_o[k];
        // One nop either way: padded to 16 bytes, or kept off them.
        if m == "ret" && pad_to_sixteen(k) { uop_cache_count("nop", ""); format(ctx.asm_text, "\tnop\n"); }
        else if m == "ret" { ret_padding(); }
        uop_cache_count(m, o);
        if !now.asm_dry {
            line_mark(ctx.asm_buffer_p[k]);
            if o.len == 0 { format(ctx.asm_text, "\t", m, "\n"); }
            else { format(ctx.asm_text, "\t", m, "\t", o, "\n"); }
        }
    }
    ctx.asm_buffer_m.resize(0); ctx.asm_buffer_o.resize(0); ctx.asm_buffer_p.resize(0);
}

// ---- The µop cache ----------------------------------------------------------
//
// Intel's cores from Sandy Bridge to Coffee Lake (the i7-8700 the gate runs
// on) keep decoded instructions in a µop cache of ways of 6 µops, each way
// holding instructions that start in one 32-byte window of code, an
// instruction's µops in one way, a call, jmp or ret the last of its way;
// a window takes at most three ways, and code that needs more is decoded
// again by the legacy decoders on every pass. counts' types and rcx_masked
// needed four ways in their first window, and timed 11% to 15% slower than
// GCC's code; the same instructions with one `and` encoded 3 bytes longer,
// or the function 16 bytes further on, timed 11% and 5% faster than it.
// Each instruction is measured as nasm assembles it (jumps short) and its
// µops counted as Skylake's: 3 for a shift by cl, 2 for a rotate by cl or
// by 1, for cmova, cmovbe, seta and setbe, for mul, for call and for a mov
// of a 64-bit immediate (two slots), 4 taken in the cache for div, and a
// jcc after cmp, test, add, sub or and none (fused); 1 for the others. The
// count runs from the function's start at offset 0 of a window and at 16:
// an object's .text is 16-byte aligned, and either can be where it lands.

// The register an operand names, 0 to 15, or -1.
fn register_number(t: const u8[:]) -> i64 {
    if t.len < 2 { return -1; }
    if t[0] == 'r' && digit(t[1]) {
        var n = 0; var k = 1;
        while k < t.len && digit(t[k]) { n = n * 10 + (t[k] - '0'); k++; }
        if k == t.len || (k + 1 == t.len && (t[k] == 'd' || t[k] == 'w' || t[k] == 'b')) { return n; }
        return -1;
    }
    let names = ["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"];
    let low = ["al", "cl", "dl", "bl", "spl", "bpl", "sil", "dil"];
    for r in 8 {
        if t == names[r] || t == low[r] { return r; }
        if t.len == 3 && (t[0] == 'r' || t[0] == 'e') && t[1..] == names[r] { return r; }
    }
    return -1;
}
// The width in bits of a register register_number found.
fn register_width(t: const u8[:]) -> i64 {
    let c = t[t.len - 1];
    if t[0] == 'r' && digit(t[1]) { return if c == 'd' { 32 } else if c == 'w' { 16 } else if c == 'b' { 8 } else { 64 }; }
    if t.len == 3 && t[0] == 'r' { return 64; }
    if t.len == 3 && t[0] == 'e' { return 32; }
    if c == 'l' { return 8; }
    return 16;
}
// Whether naming it takes a REX prefix: r8 to r15, and spl, bpl, sil, dil.
fn register_rex(t: const u8[:]) -> bool {
    let r = register_number(t);
    return r >= 8 || (r >= 4 && register_width(t) == 8);
}
fn is_number(t: const u8[:]) -> bool { return t.len > 0 && (digit(t[0]) || (t.len > 1 && t[0] == '-' && digit(t[1]))); }
fn number_value(t: const u8[:]) -> u64 {
    var v = 0 as u64;
    var k = if t[0] == '-' { 1 } else { 0 };
    while k < t.len && digit(t[k]) { v = v * 10 + (t[k] - '0'); k++; }
    return if t[0] == '-' { ~v + 1 } else { v };
}
// Whether an immediate fits a sign-extended byte at the operation's width.
fn byte_immediate(v: u64, width: i64) -> bool {
    let s = wrapped(v, width, true) as! i64;
    return s >= -128 && s <= 127;
}
fn is_memory(t: const u8[:]) -> bool { return t.len > 0 && t[t.len - 1] == ']'; }
// A memory operand's size word, in bits; 0 for none.
fn memory_size(t: const u8[:]) -> i64 {
    if t.len > 5 && t[..5] == "byte " { return 8; }
    if t.len > 5 && t[..5] == "word " { return 16; }
    if t.len > 6 && t[..6] == "dword " { return 32; }
    if t.len > 6 && t[..6] == "qword " { return 64; }
    return 0;
}
// A memory operand's bytes after the opcode: ModRM, a SIB byte where there
// is an index or the base is rsp (4) or r12, and the displacement, of
// none, 1 or 4 bytes (4 where there is no base, and 1 for rbp (5) or r13
// with none);
// and in now.uop_memory_rex whether its registers take a REX prefix.
fn memory_bytes(t: const u8[:]) -> i64 {
    var k = 0;
    while t[k] != '[' { k++; }
    k++;
    var base = -1; var index = -1; var disp = 0; var negative = false;
    while k < t.len && t[k] != ']' {
        if t[k] == '+' || t[k] == '-' { negative = t[k] == '-'; k++; continue; }
        var e = k;
        while e < t.len && t[e] != '+' && t[e] != '-' && t[e] != ']' { e++; }
        let term = t[k..e];
        var star = 0;
        while star < term.len && term[star] != '*' { star++; }
        if star < term.len { index = register_number(term[..star]); }
        else if digit(term[0]) { disp += if negative { 0 - (number_value(term) as! i64) } else { number_value(term) as! i64 }; }
        else if base < 0 { base = register_number(term); }
        else { index = register_number(term); }
        k = e;
    }
    now.uop_memory_rex = base >= 8 || index >= 8;
    var n = 1;
    if index >= 0 || base == 4 || base == R12 { n++; }
    if base < 0 { return n + 4; }
    if disp == 0 && base != 5 && base != R13 { return n; }
    return n + (if disp >= -128 && disp <= 127 { 1 } else { 4 });
}
// An instruction's length as nasm assembles it, of the forms the backend
// writes; a jump short.
fn instruction_bytes(mnemonic: const u8[:], operands: const u8[:]) -> i64 {
    if mnemonic == "ret" || mnemonic == "nop" { return 1; }
    if mnemonic == "call" { return 5; }
    // A tail call's jump to another function (B2.4): rel32.
    if mnemonic == "jmp" && operands.len > 0 && operands[0] != '.' { return 5; }
    if mnemonic[0] == 'j' { return 2; }
    var a = operands; var b = operands[..0]; var c = operands[..0];
    var k = 0;
    while k < a.len && a[k] != ',' { k++; }
    if k < a.len {
        b = a[k + 2..]; a = a[..k];
        k = 0;
        while k < b.len && b[k] != ',' { k++; }
        if k < b.len { c = b[k + 2..]; b = b[..k]; }
    }
    if mnemonic == "push" || mnemonic == "pop" { return if register_number(a) >= 8 { 2 } else { 1 }; }
    var width = 0;
    if register_number(a) >= 0 { width = register_width(a); }
    else if register_number(b) >= 0 { width = register_width(b); }
    else if is_memory(a) { width = memory_size(a); }
    now.uop_memory_rex = false;
    var tail = 1;
    if is_memory(a) { tail = memory_bytes(a); }
    else if is_memory(b) { tail = memory_bytes(b); }
    let regs_rex = register_rex(a) || register_rex(b) || now.uop_memory_rex;
    let wide = width == 64;
    let rex = if regs_rex || wide { 1 } else { 0 };
    let p66 = if width == 16 && mnemonic != "movzx" && mnemonic != "movsx" { 1 } else { 0 };
    if mnemonic == "movzx" || mnemonic == "movsx" { return (if regs_rex || register_width(a) == 64 { 1 } else { 0 }) + 2 + tail; }
    if mnemonic == "movsxd" { return 1 + 1 + tail; }
    if mnemonic == "lea" { return rex + 1 + tail; }
    if mnemonic == "mov" {
        if is_number(b) && !is_memory(a) {
            if width == 64 {
                let s = number_value(b) as! i64;
                if s >= -2147483648 && s <= 2147483647 { return 1 + 1 + 1 + 4; }
                return 1 + 1 + 8;
            }
            if width == 8 { return (if regs_rex { 1 } else { 0 }) + 2; }
            return (if regs_rex { 1 } else { 0 }) + 1 + 4;
        }
        if is_number(b) {
            let size = memory_size(a);
            return (if size == 16 { 1 } else { 0 }) + (if size == 64 || regs_rex { 1 } else { 0 }) + 1 + tail + (if size == 8 { 1 } else if size == 16 { 2 } else { 4 });
        }
        return p66 + rex + 1 + tail;
    }
    let alu = mnemonic == "add" || mnemonic == "or" || mnemonic == "adc" || mnemonic == "sbb" || mnemonic == "and" || mnemonic == "sub" || mnemonic == "xor" || mnemonic == "cmp";
    if alu || mnemonic == "test" {
        if !is_number(b) { return p66 + rex + 1 + tail; }
        let accumulator = register_number(a) == RAX && !is_memory(a);
        let word = if width == 16 { 2 } else { 4 };
        if width == 8 { return if accumulator { 2 } else { rex + 1 + tail + 1 }; }
        if mnemonic == "test" { return if accumulator { p66 + rex + 1 + word } else { p66 + rex + 1 + tail + word }; }
        if byte_immediate(number_value(b), width) { return p66 + rex + 1 + tail + 1; }
        return if accumulator { p66 + rex + 1 + word } else { p66 + rex + 1 + tail + word };
    }
    if mnemonic == "imul" {
        if c.len > 0 { return rex + 1 + tail + (if byte_immediate(number_value(c), width) { 1 } else { 4 }); }
        return rex + 2 + tail;
    }
    if mnemonic == "shl" || mnemonic == "shr" || mnemonic == "sar" || mnemonic == "rol" || mnemonic == "ror" {
        return p66 + rex + 1 + tail + (if b == "cl" || b == "1" { 0 } else { 1 });
    }
    if (mnemonic.len > 3 && mnemonic[..3] == "set") { return (if regs_rex { 1 } else { 0 }) + 2 + tail; }
    if (mnemonic.len > 4 && mnemonic[..4] == "cmov") { return rex + 2 + tail; }
    return p66 + rex + 1 + tail;
}
// Its µops as the cache holds them, as above.
fn instruction_uops(mnemonic: const u8[:], operands: const u8[:], bytes: i64) -> i64 {
    let by_cl = operands.len > 4 && operands[operands.len - 4..] == ", cl";
    let by_one = operands.len > 3 && operands[operands.len - 3..] == ", 1";
    if (mnemonic == "shl" || mnemonic == "shr" || mnemonic == "sar") && by_cl { return 3; }
    if (mnemonic == "rol" || mnemonic == "ror") && (by_cl || by_one) { return 2; }
    if mnemonic == "cmova" || mnemonic == "cmovbe" || mnemonic == "cmovnbe" || mnemonic == "cmovna" || mnemonic == "seta" || mnemonic == "setbe" || mnemonic == "setnbe" || mnemonic == "setna" { return 2; }
    if mnemonic == "div" || mnemonic == "idiv" { return 4; }
    if mnemonic == "mul" || mnemonic == "call" { return 2; }
    if mnemonic == "mov" && bytes == 10 { return 2; }
    if mnemonic[0] == 'j' && mnemonic != "jmp" && now.uop_fuses { return 0; }
    return 1;
}
fn uop_cache_reset() {
    now.uop_offset = 0; now.uop_fuses = false; now.uop_ways = 0;
    now.uop_window0 = -1; now.uop_used0 = 0; now.uop_room0 = 0;
    now.uop_window16 = -1; now.uop_used16 = 0; now.uop_room16 = 0;
    now.uop_total = 0; now.uop_jcc = 0; now.uop_last = 0;
}
// Counts an instruction into the ways of its window, from each start; the
// most any window needs is now.uop_ways, and now.uop_total the ways of all
// windows from both starts, about the cycles the cache takes to deliver
// the code. And Intel's JCC erratum (Skylake to Coffee Lake, with the
// microcode that fixes it): a jump, call or ret, or a cmp, test, add, sub
// or and fused with the jcc after it, that crosses a 32-byte boundary or
// ends at one keeps its window out of the cache; now.uop_jcc counts them,
// from each start. (tests/b1's sums_live, 80 bytes, its ret ending at a
// boundary from a start at 16 or 48, timed 20% slower than GCC's code in
// throughput there and 1-2% faster at 0 and 32; neg_after, 17 bytes, its
// ret alone in a second window from a start at 16 or 48, 16% to 22%.) x86
// saves the text first, so that what measures it is one specialization,
// not one for each of x86's.
fn uop_cache_count(mnemonic: const u8[:], operands: const u8[:]) {
    let bytes = instruction_bytes(mnemonic, operands);
    let u = instruction_uops(mnemonic, operands, bytes);
    let ends = mnemonic == "jmp" || mnemonic == "ret" || mnemonic == "call";
    let jump = ends || mnemonic[0] == 'j';
    // A fused pair starts at its cmp, test, add, sub or and.
    let from = if mnemonic[0] == 'j' && mnemonic != "jmp" && now.uop_fuses { now.uop_last } else { now.uop_offset };
    for s in 2 {
        if now.uop_cold { break; }
        let window = (now.uop_offset + 16 * s) / 32;
        var current = if s == 0 { now.uop_window0 } else { now.uop_window16 };
        var used = if s == 0 { now.uop_used0 } else { now.uop_used16 };
        var room = if s == 0 { now.uop_room0 } else { now.uop_room16 };
        if window != current { current = window; used = 0; room = 0; }
        if u > 0 {
            if u > room { used++; now.uop_total++; room = 6; }
            room -= u;
            if ends { room = 0; }
        }
        if used > now.uop_ways { now.uop_ways = used; }
        if s == 0 { now.uop_window0 = current; now.uop_used0 = used; now.uop_room0 = room; }
        else { now.uop_window16 = current; now.uop_used16 = used; now.uop_room16 = room; }
    }
    // The erratum, from each start; for the cold panic paths too, whose call
    // across a boundary keeps the window of the code before it out.
    if jump {
        for s in 2 {
            let start = from + 16 * s; let end = now.uop_offset + 16 * s + bytes;
            if start / 32 != (end - 1) / 32 || end % 32 == 0 { now.uop_jcc++; }
        }
    }
    now.uop_last = now.uop_offset;
    now.uop_offset += bytes;
    now.uop_fuses = mnemonic == "cmp" || mnemonic == "test" || mnemonic == "add" || mnemonic == "sub" || mnemonic == "and";
}
// Whether the code counted since the reset fits the µop cache from both
// starts: at most three ways a window, and no jump the erratum keeps out.
fn uop_cache_fits() -> bool { return now.uop_ways <= 3 && now.uop_jcc == 0; }
fn type_name(bits: i64, signed: bool) -> const u8[:] { return save_text(str(if signed { "i" } else { "u" }, bits)); }
// A parameter's or result's type in a file's header line.
fn header_type(ty: TypeId) -> const u8[:] {
    let t = ctx.types[ty];
    if t.kind == T_BOOL { return "bool"; }
    if t.kind == T_INTEGER { return type_name(ir_bits(ty), ir_signed(ty)); }
    if t.kind == T_REFERENCE { return save_text(str("&", ctx.types[the_type(t.element)].bytes)); }
    if t.kind == T_SLICE { return save_text(str("[:]", ctx.types[the_type(t.element)].bytes)); }
    if t.kind == T_STRUCT { return save_text(str("{", t.bytes, if mem_in_registers(ty) { "" } else { "m" }, "}")); }
    return "?";
}

// ---- What registers' bits are known to be --------------------------------

fn significant(value: u64) -> i64 {
    var n = 0; var v = value;
    while v != 0 { v = v >> 1; n++; }
    return n;
}
// The facts of a register holding `value` as an operation `width` bits
// wide sees it: its low 32 bits zero-extended for a 32-bit one.
fn value_bits(value: u64, width: i64) -> RegisterBits {
    let v = if width == 64 { value } else { value & 4294967295 };
    let low = v & 4294967295;
    var s32 = significant(low) + 1;
    if low & 2147483648 != 0 { s32 = significant(~low & 4294967295) + 1; }
    var s64 = significant(v) + 1;
    if v & 9223372036854775808 != 0 { s64 = significant(~v) + 1; }
    if s32 > 32 { s32 = 32; }
    if s64 > 64 { s64 = 64; }
    return RegisterBits { zero_from: significant(v), sign32_from: s32, sign64_from: s64 };
}
// Register r's facts set; bits known zero from some bit up are alike from
// there too, and those known zero through bit 63 are through bit 31.
fn set_bits(r: i64, b: RegisterBits) {
    var c = b;
    if c.zero_from < c.zero32_from { c.zero32_from = c.zero_from; }
    if c.zero32_from < 32 && c.zero32_from + 1 < c.sign32_from { c.sign32_from = c.zero32_from + 1; }
    if c.zero_from < 64 && c.zero_from + 1 < c.sign64_from { c.sign64_from = c.zero_from + 1; }
    ctx.asm_bits[r] = c;
}
// r written by an operation `width` bits wide whose bits nothing tells:
// a 32-bit one writes zeros above bit 31.
fn wrote(r: i64, width: i64) { set_bits(r, RegisterBits { zero_from: width }); }
// d written by a copy of the low `width` bits of s.
fn copied(d: i64, s: i64, width: i64) {
    let b = ctx.asm_bits[s];
    if width == 64 { set_bits(d, b); return; }
    set_bits(d, RegisterBits { zero_from: if b.zero_from < 32 { b.zero_from } else { 32 }, zero32_from: b.zero32_from, sign32_from: b.sign32_from });
}
// Whether register r holds a value of `bits` bits zero- or sign-extended
// through bit `through` - 1 (32 or 64).
fn zero_above(r: i64, bits: i64, through: i64) -> bool {
    let b = ctx.asm_bits[r];
    return b.zero_from <= bits || (through <= 32 && b.zero32_from <= bits);
}
fn sign_above(r: i64, bits: i64, through: i64) -> bool {
    let b = ctx.asm_bits[r];
    return b.sign64_from <= bits || (through <= 32 && b.sign32_from <= bits);
}

// ---- Registers -----------------------------------------------------------

// Whether register r is free at instruction i: no value defined before i
// and read at i or later is in it, and no constant loaded for i.
fn register_free(r: i64, i: i64) -> bool {
    if now.asm_scratch & (1 << r) != 0 { return false; }
    if r == now.asm_hoist_register && i < now.asm_hoist_until.past { return false; }
    if r == now.asm_pair_register && i <= now.asm_pair_value { return false; }
    var j = now.asm_first;
    while j < i {
        let x = ctx.ir_values[j];
        if x.home == r && x.last_use >= i { return false; }
        j++;
    }
    return true;
}
// Whether nothing reads register r after instruction i, so that i may
// write it: a constant loaded for i alone, or values read last at i.
fn register_dies(r: i64, i: i64) -> bool {
    if r == now.asm_hoist_register && i + 1 < now.asm_hoist_until.past { return false; }
    if r == now.asm_pair_register && i < now.asm_pair_value { return false; }
    var j = now.asm_first;
    while j < i {
        let x = ctx.ir_values[j];
        if x.home == r && x.last_use > i { return false; }
        j++;
    }
    return true;
}
// Whether value v's register may be extended in place at instruction i:
// no other value read at i or later holds more of it than v's bits.
fn extensible(v: ValueId, i: i64) -> bool {
    let x = ctx.ir_values[v];
    var j = now.asm_first;
    while j < i {
        let y = ctx.ir_values[j];
        if j != v && y.home == x.home && y.last_use >= i && y.bits > x.bits { return false; }
        j++;
    }
    return true;
}
// A free register at instruction i: the one its value would best be
// computed in where that is free, and otherwise rax last, so that rax is
// there for the result, and rcx only where no shift needs cl. None fails
// the function, which then stays in C.
fn free_register(i: i64) -> i64 {
    let hint = ctx.ir_values[i].hint;
    if hint >= 0 && !(hint == RCX && now.asm_cl) && register_free(hint, i) { now.flow_used |= 1 << hint; return hint; }
    for r in [RDX, RSI, RDI, R8, R9, R10, R11, RCX, RAX] {
        if r == RCX && now.asm_cl { continue; }
        if register_free(r, i) { now.flow_used |= 1 << r; return r; }
    }
    // A function with control flow may push and use those the callee saves.
    if now.flow_mode {
        for r in [RBX, R12, R13, R14, R15, RBP] { if (r != RBP || now.flow_rbp) && register_free(r, i) { now.flow_used |= 1 << r; return r; } }
        // B2.6: or spill the register whose values are read furthest ahead.
        if now.asm_spill && !now.asm_no_evict {
            let r = spill_victim(i);
            if r >= 0 { spill_register(r, i); now.flow_used |= 1 << r; return r; }
        }
        now.flow_pressure = true;
    }
    now.asm_failed = true;
    return RAX;
}

// ---- B2.6: spills inside a block ----------------------------------------------

// Where every register holds a value read later, a block (in spill mode,
// now.asm_spill) stores the register whose values are read furthest ahead
// to a spill slot of the frame, and loads it back into a free register
// just before the next instruction that reads it (Belady's rule: of the
// values in registers, the one needed last goes). The slots follow the
// variables' slots and the frame's areas; a register is stored and loaded
// whole, so what was known of its bits holds again. Before this, a block
// that did not fit had the function lowered again with fewer registers
// for its variables, more of them in slots: tests/b5/crowded's crowd kept
// eight of its seventeen words in slots, where clang keeps three.

// Whether instruction k reads value j, itself or through an operand fused
// into it (the operands assemble_block's last uses count there).
fn reads_value(k: i64, j: i64) -> bool {
    if k < 0 || k >= ctx.ir_values.len { return false; }
    let x = ctx.ir_values[k];
    for operand in [x.a, x.b, x.c] {
        if operand.past == 0 { continue; }
        let o = the_value(operand);
        if o == j { return true; }
        let y = ctx.ir_values[o];
        if !y.fused { continue; }
        if y.a.past > 0 && the_value(y.a) == j { return true; }
        if (is_compare(y.op) || y.op == IR_MLOAD || y.op == IR_ADD || y.op == IR_SUB || y.op == IR_AND || y.op == IR_OR || y.op == IR_XOR) && y.b.past > 0 && the_value(y.b) == j { return true; }
        if is_compare(y.op) && y.a.past > 0 && ctx.ir_values[the_value(y.a)].fused && ctx.ir_values[the_value(y.a)].op == IR_AND {
            let z = ctx.ir_values[the_value(y.a)];
            if (z.a.past > 0 && the_value(z.a) == j) || (z.b.past > 0 && the_value(z.b) == j) { return true; }
        }
    }
    return false;
}
// The next instruction after i that reads value j: a block's result or a
// call's argument read at the block's end; past the end where none does.
fn next_use(j: i64, i: i64) -> i64 {
    let last = now.asm_last;
    var k = i + 1;
    if k < 0 { k = 0; }
    while k <= last && k < ctx.ir_values.len {
        let x = ctx.ir_values[k];
        if x.read && !x.fused && x.op != IR_EFFECT && reads_value(k, j) {
            return if (x.op == IR_KEEP && exit_reg(x.index) >= 0) || (x.op == IR_ARG && x.index < 6) { last } else { k };
        }
        k++;
    }
    return last + 1;
}
// The register to spill at instruction i: of those that hold values read
// later, none of which i reads, the one whose next read comes last; -1
// for none.
fn spill_victim(i: i64) -> i64 {
    var best = -1; var far = -1;
    for r in [RAX, RCX, RDX, RSI, RDI, R8, R9, R10, R11, RBX, R12, R13, R14, R15, RBP] {
        if (r == RCX && now.asm_cl) || (r == RBP && !now.flow_rbp) || now.asm_scratch & (1 << r) != 0 { continue; }
        if r == now.asm_hoist_register && i < now.asm_hoist_until.past { continue; }
        if r == now.asm_pair_register && i <= now.asm_pair_value { continue; }
        var soonest = -1; var held = false; var blocked = false;
        var j = now.asm_first;
        if j < 0 { j = 0; }
        while j < i && j < ctx.ir_values.len {
            let y = ctx.ir_values[j];
            if y.home == r && y.last_use >= i {
                held = true;
                if reads_value(i, j) { blocked = true; }
                let u = next_use(j, i);
                if soonest < 0 || u < soonest { soonest = u; }
            }
            j++;
        }
        if !held || blocked { continue; }
        if soonest > far { far = soonest; best = r; }
    }
    return best;
}
// Spill slot s's address: after the variables' slots and the frame's areas.
fn spill_address(s: i64) -> const u8[:] {
    let off = 8 * now.flow_out + 8 * now.flow_slots + now.flow_area + 8 * s;
    if off == 0 { return "[rsp]"; }
    return save_text(str("[rsp+", off, "]"));
}
// A free spill slot of the block, taken, holding register r: stored, and
// what is known of r's bits kept.
fn spill_slot(r: i64) -> i64 {
    var s = -1;
    for k in 0..ctx.spill_taken.len { if !ctx.spill_taken[k] && s < 0 { s = k; } }
    while ctx.spill_bits.len < ctx.spill_taken.len { ctx.spill_bits.push(RegisterBits {}); }
    if s < 0 { s = ctx.spill_taken.len; ctx.spill_taken.push(false); ctx.spill_bits.push(RegisterBits {}); }
    if s >= 0 && s < ctx.spill_taken.len { ctx.spill_taken[s] = true; }
    if s >= 0 && s < ctx.spill_bits.len && r >= 0 && r < ctx.asm_bits.len { ctx.spill_bits[s] = ctx.asm_bits[r]; }
    if s + 1 > now.flow_spills { now.flow_spills = s + 1; }
    x86("mov", str(spill_address(s), ", ", x86_register(r, 64)));
    return s;
}
// The low `width` bits of spill slot s into register d.
fn spill_load(d: i64, s: i64, width: i64) {
    x86("mov", str(x86_register(d, width), ", ", spill_address(s)));
    let b = if s >= 0 && s < ctx.spill_bits.len { ctx.spill_bits[s] } else { RegisterBits {} };
    if width == 64 { set_bits(d, b); }
    else { set_bits(d, RegisterBits { zero_from: if b.zero_from < 32 { b.zero_from } else { 32 }, zero32_from: b.zero32_from, sign32_from: b.sign32_from }); }
}
// Register r stored to a free spill slot at instruction i: the values in it
// read at i or later are in the slot now.
fn spill_register(r: i64, i: i64) {
    let s = spill_slot(r);
    var j = now.asm_first;
    if j < 0 { j = 0; }
    while j < i && j < ctx.ir_values.len {
        if ctx.ir_values[j].home == r && ctx.ir_values[j].last_use >= i { ctx.ir_values[j].home = -1; ctx.ir_values[j].spill = s; }
        j++;
    }
}
// Value o, spilled, loaded back for instruction i: into register `want`
// where that is free, else into a free one (which may spill another); the
// values that shared its slot share the register.
fn reload_value(o: ValueId, i: i64, want: i64) {
    let s = ctx.ir_values[o].spill;
    if s < 0 { return; }
    var r = want;
    if r < 0 || (r == RCX && now.asm_cl) || !register_free(r, i) || now.asm_scratch & (1 << r) != 0 { r = free_register(i); }
    else { now.flow_used |= 1 << r; }
    spill_load(r, s, 64);
    var j = now.asm_first;
    if j < 0 { j = 0; }
    while j < i && j < ctx.ir_values.len {
        if ctx.ir_values[j].spill == s { ctx.ir_values[j].home = r; ctx.ir_values[j].spill = -1; }
        j++;
    }
    if s < ctx.spill_taken.len { ctx.spill_taken[s] = false; }
}
// Instruction i's operands, and those of an operand fused into it, loaded
// back where they are spilled.
fn reload_operands(i: i64) {
    if i < 0 || i >= ctx.ir_values.len { return; }
    let x = ctx.ir_values[i];
    for operand in [x.a, x.b, x.c] {
        if operand.past == 0 { continue; }
        let o = the_value(operand);
        if ctx.ir_values[o].spill >= 0 { reload_value(o, i, -1); }
        let y = ctx.ir_values[o];
        if !y.fused { continue; }
        if y.a.past > 0 && ctx.ir_values[the_value(y.a)].spill >= 0 { reload_value(the_value(y.a), i, -1); }
        if (is_compare(y.op) || y.op == IR_MLOAD || y.op == IR_ADD || y.op == IR_SUB || y.op == IR_AND || y.op == IR_OR || y.op == IR_XOR) && y.b.past > 0 && ctx.ir_values[the_value(y.b)].spill >= 0 { reload_value(the_value(y.b), i, -1); }
        if is_compare(y.op) && y.a.past > 0 && ctx.ir_values[the_value(y.a)].fused && ctx.ir_values[the_value(y.a)].op == IR_AND {
            let z = ctx.ir_values[the_value(y.a)];
            if z.a.past > 0 && ctx.ir_values[the_value(z.a)].spill >= 0 { reload_value(the_value(z.a), i, -1); }
            if z.b.past > 0 && ctx.ir_values[the_value(z.b)].spill >= 0 { reload_value(the_value(z.b), i, -1); }
        }
    }
}
// Before a block's end: the spilled values its terminator reads, loaded
// back (a return's into rax and rdx where they are free); a block's result
// or a register argument still in a slot moves from it, after the
// registers' moves (block_moves, emit_moves), and a spill now stores a
// value only those read. A call's stack arguments stay in their slots:
// store_value loads each as it is stored, so a MEMORY-class struct of many
// eightbytes does not need a register for every word at once.
fn reload_for_exit(first: i64, last: i64) {
    now.asm_scratch = 0;
    if first < 0 || last >= ctx.ir_values.len { return; }
    let t = ctx.ir_values[last];
    if t.op == IR_RETURN && t.a.past > 0 { reload_value(the_value(t.a), last, RAX); }
    if t.op == IR_RETURN && t.b.past > 0 { reload_value(the_value(t.b), last, RDX); }
    reload_operands(last);
}
// Where instruction i, which reads its operands before it writes, computes
// a value from operand a's register ra: the register its value would best
// be computed in, where nothing reads that after i, else ra where nothing
// reads that after i, else a free register.
fn destination(a: ValueId, ra: i64, i: i64) -> i64 {
    let hint = ctx.ir_values[i].hint;
    if hint >= 0 && !(hint == RCX && now.asm_cl) && (hint == ra || register_free(hint, i) || (register_dies(hint, i) && now.asm_scratch & (1 << hint) == 0)) && (hint != ra || dies(a, i)) { return hint; }
    if dies(a, i) { return ra; }
    return free_register(i);
}
// The register each value would best be computed in, where there is one:
// rax for the result, and for each value computed in place, the same for
// the operand it is computed from where that operand is read last there,
// either operand where the operation commutes, one that an instruction
// computes before one that arrives as an argument, and of two the first
// (now.asm_hint_rule 0), the one computed later (1) or the second (2).
fn hints(first: i64, last: i64, parameters: i64) {
    var i = first;
    while i <= last { ctx.ir_values[i].hint = -1; i++; }
    ctx.ir_values[the_value(ctx.ir_values[last].a)].hint = RAX;
    i = last - 1;
    while i >= first + parameters {
        let x = ctx.ir_values[i];
        if x.read && x.hint >= 0 && x.op != IR_CONST && x.a.past > 0 {
            let a = the_value(x.a);
            var pick = -1;
            let fixed_a = ctx.ir_values[a].op == IR_PARAM || ctx.ir_values[a].op == IR_CONST;
            if ctx.ir_values[a].last_use == i && !fixed_a && !ctx.ir_values[a].fused { pick = a; }
            let commutes = x.op == IR_ADD || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR;
            if commutes && x.b.past > 0 && (pick < 0 || now.asm_hint_rule > 0) {
                let b = the_value(x.b);
                if ctx.ir_values[b].last_use == i && ctx.ir_values[b].op != IR_PARAM && ctx.ir_values[b].op != IR_CONST && !ctx.ir_values[b].fused && (pick < 0 || now.asm_hint_rule == 2 || b > a) { pick = b; }
            }
            if pick >= 0 && ctx.ir_values[pick].hint < 0 { ctx.ir_values[pick].hint = x.hint; }
        }
        i--;
    }
}
// Loads a constant with the shortest form that holds it: a 32-bit
// destination for one of 32 bits, which zeroes the upper half (nasm writes
// `mov r64, n` for such an n as that), and otherwise `mov r64, n`, which
// nasm writes with a sign-extended 32-bit field where n fits one and with
// the 64-bit field (movabsq) where it does not.
fn load_constant(value: u64, r: i64) {
    // A function with control flow zeroes with xor where no flags are live.
    if value == 0 && now.flow_mode && !now.flags_live { x86("xor", str(x86_register(r, 32), ", ", x86_register(r, 32))); set_bits(r, value_bits(0, 32)); known_constant(r, 0); return; }
    if value <= 4294967295 { x86("mov", str(x86_register(r, 32), ", ", value)); set_bits(r, value_bits(value, 32)); known_constant(r, value); return; }
    // B2.5: a 64-bit constant no 32-bit immediate holds, within 2^31 of one a
    // register is known to hold in a block: lea of that register, 7 bytes for
    // movabs's 10, which takes two of the µop cache's slots (spills'
    // keep_params: its inlined leaf's x * K, read with a * 3 and b * 5, gives
    // K + 3 and K + 5, which GCC derives one from the other).
    if now.flow_mode && ctx.reg_known.len == 16 && !immediate_fits(value, 64) {
        for q in [RAX, RCX, RDX, RBX, RBP, RSI, RDI, R8, R9, R10, R11, R12, R13, R14, R15] {
            if !ctx.reg_known[q] || (q == RBP && !now.flow_rbp) { continue; }
            let delta = value - ctx.reg_value[q];
            if delta != 0 && immediate_fits(delta, 64) {
                lea(r, 64, q, -1, 1, delta as! i64);
                set_bits(r, value_bits(value, 64));
                known_constant(r, value);
                return;
            }
        }
    }
    x86("mov", str(x86_register(r, 64), ", ", value as! i64)); set_bits(r, value_bits(value, 64));
    known_constant(r, value);
}
// Register r holds constant c (zero-extended), in a block of flow mode.
fn known_constant(r: i64, c: u64) {
    if !now.flow_mode { return; }
    while ctx.reg_known.len < 16 { ctx.reg_known.push(false); ctx.reg_value.push(0); }
    ctx.reg_known[r] = true; ctx.reg_value[r] = c;
}
// The register an operand is in at instruction i: its own, or for a
// constant one it is loaded into for i alone, of the bits an operation
// `width` bits wide reads.
fn operand_register(v: ValueId, i: i64, width: i64) -> i64 {
    let x = ctx.ir_values[v];
    if x.op == IR_CONST && x.home < 0 {
        let r = free_register(i);
        load_constant(if width <= 32 { x.constant & 4294967295 } else { x.constant }, r);
        now.asm_scratch |= 1 << r;
        return r;
    }
    return x.home;
}
// Whether nothing reads the operand's register after instruction i.
fn dies(v: ValueId, i: i64) -> bool {
    if ctx.ir_values[v].op == IR_CONST && ctx.ir_values[v].home < 0 { return true; }
    return register_dies(ctx.ir_values[v].home, i);
}
// Where instruction i, an operation `width` bits wide, computes from
// operand a in place: a's register if nothing reads it later, or a copy of
// it in a free register, of the bits the operation reads.
fn in_place(a: ValueId, ra: i64, i: i64, width: i64) -> i64 {
    if dies(a, i) { return ra; }
    let d = free_register(i);
    x86("mov", str(x86_register(d, width), ", ", x86_register(ra, width)));
    copied(d, ra, width);
    return d;
}
// Whether value v is read only as a load's or a store's index and a bounds
// check's index (B2.3): its zero extension in place costs nothing then (the
// slices' at_i8, at_i16 and bounds' load_at, each mov r8d, edx into another
// register, timed 6% to 7% slower in latency than GCC's mov edx, edx in
// GCC's harness, and even with clang's mov eax, edx in clang's), so the dry
// runs do not count it against the variant.
fn index_only(v: i64) -> bool {
    var any = false;
    var j = v + 1;
    while j <= now.asm_last {
        let y = ctx.ir_values[j];
        if y.read {
            let ra = y.a.past > 0 && the_value(y.a) == v as ValueId;
            let rb = y.b.past > 0 && the_value(y.b) == v as ValueId;
            let rc = y.c.past > 0 && the_value(y.c) == v as ValueId;
            if ra || rb || rc {
                let ok = ((y.op == IR_MLOAD || y.op == IR_MSTORE) && rb && !ra && !rc) || (y.op == IR_CHECK && ra && !rb);
                if !ok { return false; }
                any = true;
            }
        }
        j++;
    }
    return any;
}
// The low `bits` of register s, zero- or sign-extended to `to` bits (32 or
// 64; a zero extension to 32 is one to 64), into register d at instruction
// i, or into another free register where s and d are both rax and nasm
// would write the extension as cwde or cdqe. Returns the register.
fn extend(i: i64, s: i64, d: i64, bits: i64, signed: bool, to: i64) -> i64 {
    let from = x86_register(s, bits);
    if !signed {
        if bits == 32 { x86("mov", str(x86_register(d, 32), ", ", from)); copied(d, s, 32); if d == s && !index_only(i) { now.asm_inplace++; } return d; }
        // An 8- or 16-bit value whose register is zero through bit 31 (an
        // argument, as callers extend it) is extended to 64 bits by a 32-bit
        // mov, which the renamer eliminates where movzx of 16 bits costs a
        // cycle (conv_two, 20% in latency against clang's mov on the i7-8700).
        else if zero_above(s, bits, 32) { x86("mov", str(x86_register(d, 32), ", ", x86_register(s, 32))); set_bits(d, RegisterBits { zero_from: bits }); }
        else { x86("movzx", str(x86_register(d, 32), ", ", from)); set_bits(d, RegisterBits { zero_from: bits }); }
        if d == s && (bits == 8 || bits == 32 || zero_above(s, bits, 32)) && !index_only(i) { now.asm_inplace++; }
        return d;
    }
    let width = if bits == 32 { 64 } else { to };
    var e = d;
    if s == RAX && d == RAX && (bits == 32 || (bits == 16 && width == 32)) { now.asm_scratch |= 1 << RAX; e = free_register(i); }
    x86(if bits == 32 { "movsxd" } else { "movsx" }, str(x86_register(e, width), ", ", from));
    if width == 64 { set_bits(e, RegisterBits { zero_from: 64, sign32_from: if bits < 32 { bits } else { 32 }, sign64_from: bits }); }
    else { set_bits(e, RegisterBits { zero_from: 32, sign32_from: bits }); }
    return e;
}
// Where an extension of register ra's low `bits` at instruction i would be
// written in place, a free register the caller saves to write it into
// instead, where the extension is one the renamer eliminates between two
// registers and not within one: a zero extension by movzx of 8 bits or by
// mov of 32 (Intel's move elimination; once_u8's two movzx in place timed
// 11% slower in throughput than GCC's code and 6% in latency than clang's,
// and even or faster with each into another register). -1 where it is not
// one, where no such register is free, or in the variants that extend in
// place (now.asm_eliminable false): the dry runs keep, of the variants with
// the fewest instructions, the one with the fewest extensions in place.
fn eliminable_target(ra: i64, i: i64, bits: i64, signed: bool) -> i64 {
    if signed || !(bits == 8 || bits == 32 || zero_above(ra, bits, 32)) { return -1; }
    if !now.asm_eliminable { return -1; }
    let hint = ctx.ir_values[i].hint;
    if hint >= 0 && hint != ra && !(hint == RCX && now.asm_cl) && register_free(hint, i) { now.flow_used |= 1 << hint; return hint; }
    for r in [RDX, RSI, RDI, R8, R9, R10, R11, RCX, RAX] {
        if r == ra || (r == RCX && now.asm_cl) { continue; }
        if register_free(r, i) { now.flow_used |= 1 << r; return r; }
    }
    return -1;
}
// The immediate a 32- or 64-bit operation takes for a constant of its type,
// as AsmRead checks it: a 32-bit one any constant of 32 bits or fewer, a
// 64-bit one a signed 32-bit number.
fn immediate_fits(value: u64, width: i64) -> bool {
    let signed = value as! i64;
    return width == 32 || (signed >= -2147483648 && signed <= 2147483647);
}
fn immediate(x: IrValue, width: i64) -> const u8[:] {
    if width == 64 || x.signed { return save_text(str(x.constant as! i64)); }
    return save_text(str(x.constant));
}
// The immediate of a sum or a product: for an 8- or 16-bit value, its
// constant sign-extended from its width, the shortest form with the same
// low bits.
fn arithmetic_immediate(x: IrValue, width: i64) -> const u8[:] {
    if x.bits < 32 { return save_text(str(wrapped(x.constant, x.bits, true) as! i64)); }
    return immediate(x, width);
}

// lea's address: a base register (or none, -1), an index register scaled
// (or none), and a displacement, of 64-bit registers. An index without a
// base is scaled by 4 or 8, never 2 or 1, which nasm writes as a base.
fn address(base: i64, index: i64, scale: i64, disp: i64) -> const u8[:] {
    // B3: gg_globals, RIP-relative, which takes no index.
    if base == GLOBALS_BASE {
        if index >= 0 || disp < 0 { now.asm_failed = true; }
        if disp > 0 { return save_text(str("[rel gg_globals+", disp, "]")); }
        return "[rel gg_globals]";
    }
    // B3: gg_asm_lits, RIP-relative, a string literal's bytes.
    if base == LITS_BASE {
        if index >= 0 || disp < 0 { now.asm_failed = true; }
        if disp > 0 { return save_text(str("[rel gg_asm_lits+", disp, "]")); }
        return "[rel gg_asm_lits]";
    }
    var text = save_text("[");
    if base >= 0 { text = save_text(str(text, x86_register(base, 64))); }
    if index >= 0 {
        if base >= 0 { text = save_text(str(text, "+")); }
        text = save_text(str(text, x86_register(index, 64)));
        if scale > 1 { text = save_text(str(text, "*", scale)); }
    }
    if disp > 0 { text = save_text(str(text, "+", disp)); }
    if disp < 0 { text = save_text(str(text, "-", 0 - disp)); }
    return save_text(str(text, "]"));
}
fn lea(d: i64, width: i64, base: i64, index: i64, scale: i64, disp: i64) {
    x86("lea", str(x86_register(d, width), ", ", address(base, index, scale, disp)));
    wrote(d, width);
}
// The displacement lea takes for a constant added in an operation `width`
// bits wide: any 32-bit one, as signed, for a 32-bit operation, and a
// signed 32-bit number for a 64-bit one; or none, false.
fn displacement_fits(value: u64, width: i64) -> bool { return immediate_fits(value, width); }
fn displacement(value: u64, bits: i64, width: i64) -> i64 {
    if width == 64 { return value as! i64; }
    if bits < 32 { return wrapped(value, bits, true) as! i64; }
    let low = value & 4294967295;
    if low >= 2147483648 { return (low as! i64) - 4294967296; }
    return low as! i64;
}
// The register its value would best be computed in, where an instruction
// that reads its operands before it writes may write it at i; -1 where
// there is none, or where it is one of the operands' registers ra and rb.
fn hint_writable(i: i64, ra: i64, rb: i64) -> i64 {
    let hint = ctx.ir_values[i].hint;
    if hint < 0 || hint == ra || hint == rb || (hint == RCX && now.asm_cl) || !register_dies(hint, i) { return -1; }
    return hint;
}

// ---- Instructions ----------------------------------------------------------

// The width an operation is done in: 64 bits for a 64-bit value, and 32
// for any other, whatever is above its bits.
fn x86_width(x: IrValue) -> i64 { return if x.bits == 64 { 64 } else { 32 }; }
fn x86_mnemonic(op: i64) -> const u8[:] {
    if op == IR_ADD { return "add"; }
    if op == IR_SUB { return "sub"; }
    if op == IR_MUL { return "imul"; }
    if op == IR_AND { return "and"; }
    if op == IR_OR { return "or"; }
    return "xor";
}
// What & | ^ leave known of the bits of operands known as p and q: bits
// zero in either operand of &, or in both of | and ^, are zero, and bits
// alike in both are alike.
fn logic_bits(op: i64, p: RegisterBits, q: RegisterBits, width: i64) -> RegisterBits {
    var zero = if op == IR_AND { if p.zero_from < q.zero_from { p.zero_from } else { q.zero_from } } else { if p.zero_from > q.zero_from { p.zero_from } else { q.zero_from } };
    if zero > width { zero = width; }
    let z32 = if op == IR_AND { if p.zero32_from < q.zero32_from { p.zero32_from } else { q.zero32_from } } else { if p.zero32_from > q.zero32_from { p.zero32_from } else { q.zero32_from } };
    let s32 = if p.sign32_from > q.sign32_from { p.sign32_from } else { q.sign32_from };
    let s64 = if p.sign64_from > q.sign64_from { p.sign64_from } else { q.sign64_from };
    return RegisterBits { zero_from: zero, zero32_from: z32, sign32_from: s32, sign64_from: if width == 64 { s64 } else { 64 } };
}
// The result of instruction i is in register d.
fn define(i: i64, d: i64) { ctx.ir_values[i].home = d; now.flow_used |= 1 << d; }

// + - * & | ^: `op d, b` with d a's register or a copy of a, b an
// immediate where it fits. d never takes b's register while b is read. A
// product by an immediate is `imul d, a, n`: nasm writes `imul d, n` as that.
fn select_binary(i: i64) {
    let x = ctx.ir_values[i];
    var a = the_value(x.a); var b = the_value(x.b);
    let commutes = x.op != IR_SUB;
    if commutes && ctx.ir_values[a].op == IR_CONST && ctx.ir_values[b].op != IR_CONST { let t = a; a = b; b = t; }
    let width = x86_width(x);
    let mnemonic = x86_mnemonic(x.op);
    let logic = x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR;
    // A load fused here: the instruction's memory operand (B2.3).
    let fused_a = (ctx.ir_values[a].op == IR_MLOAD || ctx.ir_values[a].op == IR_LOAD) && ctx.ir_values[a].fused;
    if fused_a && commutes { let t = a; a = b; b = t; }
    if (ctx.ir_values[b].op == IR_MLOAD || ctx.ir_values[b].op == IR_LOAD) && ctx.ir_values[b].fused {
        let ra = operand_register(a, i, width);
        now.asm_scratch |= 1 << ra;
        // B2.6: a variable's slot (fuse_memory), or the place.
        let addr = if ctx.ir_values[b].op == IR_LOAD { variable_address(ctx.ir_values[b].index) } else { place_address_at(b, i) };
        let d = in_place(a, ra, i, width);
        x86(mnemonic, str(x86_register(d, width), ", ", addr));
        wrote(d, width);
        if logic { note_logic(i, width); }
        define(i, d); return;
    }
    if x.op == IR_ADD && select_add(i, a, b, width) { return; }
    let right = ctx.ir_values[b];
    // A mask of the low 8, 16 or 32 bits into another register is movzx,
    // or mov of 32 bits: a copy and a mask in one.
    if x.op == IR_AND && right.op == IR_CONST && ctx.ir_values[a].op != IR_CONST {
        let low = right.constant & width_mask(width);
        let ra = ctx.ir_values[a].home;
        if (low == 255 || low == 65535 || (width == 64 && low == 4294967295)) && (!dies(a, i) || hint_writable(i, ra, -1) >= 0) {
            let d = if hint_writable(i, ra, -1) >= 0 { hint_writable(i, ra, -1) } else { free_register(i) };
            if low == 4294967295 { x86("mov", str(x86_register(d, 32), ", ", x86_register(ra, 32))); }
            else { x86("movzx", str(x86_register(d, 32), ", ", x86_register(ra, if low == 255 { 8 } else { 16 }))); }
            set_bits(d, RegisterBits { zero_from: significant(low) });
            define(i, d); return;
        }
    }
    if right.op == IR_CONST && immediate_fits(right.constant, width) {
        let ra = operand_register(a, i, width);
        if x.op == IR_MUL {
            let d = destination(a, ra, i);
            // A product by 3, 5 or 9 is one lea, of a cycle.
            let m = right.constant & width_mask(x.bits);
            if m == 3 || m == 5 || m == 9 { lea(d, width, ra, ra, (m - 1) as! i64, 0); define(i, d); return; }
            x86(mnemonic, str(x86_register(d, width), ", ", x86_register(ra, width), ", ", arithmetic_immediate(right, width)));
            wrote(d, width); define(i, d); return;
        }
        // ^ of the sign bit of an 8-, 16- or 32-bit value is + of it, which
        // lea writes into another register.
        if x.op == IR_XOR && x.bits <= 32 && right.constant & width_mask(x.bits) == ((1 as u64) << (x.bits - 1)) && (!dies(a, i) || hint_writable(i, ra, -1) >= 0) {
            let d = if hint_writable(i, ra, -1) >= 0 { hint_writable(i, ra, -1) } else { free_register(i) };
            lea(d, width, ra, -1, 1, displacement(right.constant, x.bits, width));
            define(i, d); return;
        }
        let d = in_place(a, ra, i, width);
        let before = ctx.asm_bits[d];
        x86(mnemonic, str(x86_register(d, width), ", ", if logic { immediate(right, width) } else { arithmetic_immediate(right, width) }));
        if logic { set_bits(d, logic_bits(x.op, before, value_bits(right.constant, width), width)); note_logic(i, width); } else { wrote(d, width); note_arith(i, width); }
        define(i, d); return;
    }
    let ra = operand_register(a, i, width); let rb = operand_register(b, i, width);
    let p = ctx.asm_bits[ra]; let q = ctx.asm_bits[rb];
    var d = 0;
    let hint = ctx.ir_values[i].hint;
    if commutes && dies(b, i) && (!dies(a, i) || (rb == hint && ra != hint)) {
        d = rb;
        x86(mnemonic, str(x86_register(rb, width), ", ", x86_register(ra, width)));
    } else {
        d = in_place(a, ra, i, width);
        x86(mnemonic, str(x86_register(d, width), ", ", x86_register(rb, width)));
    }
    if logic { set_bits(d, logic_bits(x.op, p, q, width)); note_logic(i, width); } else { wrote(d, width); if x.op != IR_MUL { note_arith(i, width); } }
    define(i, d);
}
// A sum, where lea computes it better than add: into another register
// than its operands', where the register it would best be computed in is
// another or neither operand's register is free after it, and with a
// shifted operand fused into the address. Returns false where add in place
// does as well.
fn select_add(i: i64, a: ValueId, b: ValueId, width: i64) -> bool {
    let x = ctx.ir_values[a]; let y = ctx.ir_values[b];
    // A + B << k, B << k read here alone: [a + b * 2^k], or [b * 2^k + c]
    // for k of 2 or 3.
    if x.fused || y.fused {
        let shifted = if y.fused { b } else { a };
        let other = if y.fused { a } else { b };
        let s = ctx.ir_values[shifted];
        let t = ctx.ir_values[the_value(s.a)];
        let scale = (1 as i64) << (ctx.ir_values[the_value(s.b)].constant & 63);
        let o = ctx.ir_values[other];
        if o.op == IR_CONST {
            let d = if hint_writable(i, t.home, -1) >= 0 { hint_writable(i, t.home, -1) } else if register_dies(t.home, i) { t.home } else { free_register(i) };
            lea(d, width, -1, t.home, scale, displacement(o.constant, o.bits, width));
            define(i, d); return true;
        }
        let d = if hint_writable(i, o.home, t.home) >= 0 { hint_writable(i, o.home, t.home) } else if register_dies(o.home, i) { o.home } else if register_dies(t.home, i) { t.home } else { free_register(i) };
        lea(d, width, o.home, t.home, scale, 0);
        define(i, d); return true;
    }
    if x.op == IR_CONST { return false; }
    let hint = hint_writable(i, x.home, if y.op == IR_CONST { -1 } else { y.home });
    if y.op == IR_CONST {
        if !displacement_fits(y.constant, width) { return false; }
        if hint < 0 && dies(a, i) { return false; }
        let d = if hint >= 0 { hint } else { free_register(i) };
        lea(d, width, x.home, -1, 1, displacement(y.constant, y.bits, width));
        define(i, d); return true;
    }
    if hint < 0 && (dies(a, i) || dies(b, i)) { return false; }
    let d = if hint >= 0 { hint } else { free_register(i) };
    lea(d, width, x.home, y.home, 1, 0);
    define(i, d); return true;
}
// - and ~ in place.
fn select_unary(i: i64) {
    let x = ctx.ir_values[i];
    let a = the_value(x.a);
    let width = x86_width(x);
    let d = in_place(a, operand_register(a, i, width), i, width);
    let before = ctx.asm_bits[d];
    if x.op == IR_NEG { x86("neg", x86_register(d, width)); wrote(d, width); }
    else { x86("not", x86_register(d, width)); set_bits(d, RegisterBits { zero_from: width, sign32_from: before.sign32_from, sign64_from: if width == 64 { before.sign64_from } else { 64 } }); }
    define(i, d);
}
// rcx about to be written for a count at instruction i: a value in it that
// is read after i, or shifted at i (a), moves to a free register first.
// The fourth argument stays in rcx where it arrives until then.
fn vacate_rcx(a: ValueId, i: i64) {
    var d = -1;
    var j = now.asm_first;
    while j < i {
        let y = ctx.ir_values[j];
        if y.home == RCX && (y.last_use > i || (j == a && y.last_use >= i)) {
            if d < 0 {
                d = free_register(i);
                x86("mov", str(x86_register(d, 64), ", rcx"));
                copied(d, RCX, 64);
            }
            ctx.ir_values[j].home = d;
        }
        j++;
    }
}
// A variable count into cl for instruction i, masked with `mask` (the
// width less one, for an 8- or 16-bit shift), unless cl holds it so: a
// count read before, the fourth argument where it arrived; a count -n or
// n + c, computed here alone, is cl negated or added to where cl holds n
// (and masked again), since x86 and the mask take it modulo the width, and
// otherwise n moved and negated, or lea ecx, [n+c].
fn count_in_cl(b: ValueId, mask: i64, a: ValueId, i: i64) {
    let x = ctx.ir_values[b];
    if now.asm_cl_value == b && (now.asm_cl_mask == mask || (mask != 0 && (now.asm_cl_mask == 0 || now.asm_cl_mask > mask))) {
        if now.asm_cl_mask != mask { vacate_rcx(a, i); x86("and", str("ecx, ", mask)); now.asm_cl_mask = mask; }
        return;
    }
    vacate_rcx(a, i);
    if x.fused {
        let n = the_value(x.a);
        let holds = now.asm_cl_value == n && (now.asm_cl_mask == 0 || (mask != 0 && now.asm_cl_mask >= mask));
        if x.op == IR_NEG {
            if !holds { x86("mov", str("ecx, ", x86_register(ctx.ir_values[n].home, 32))); }
            x86("neg", "ecx");
        } else {
            let c = displacement(ctx.ir_values[the_value(x.b)].constant, 32, 32);
            if holds { x86("add", str("ecx, ", c)); }
            else { x86("lea", str("ecx, ", address(ctx.ir_values[n].home, -1, 1, c))); }
        }
    } else { x86("mov", str("ecx, ", x86_register(operand_register(b, i, 32), 32))); }
    if mask != 0 { x86("and", str("ecx, ", mask)); }
    now.asm_cl_value = b; now.asm_cl_mask = mask;
}
// Whether operand a, read later and by another reader that may extend it,
// is extended once in its own register at instruction i, rather than into
// the register of each reader, with now.asm_extend_once: then a's later
// readers find it extended. Counts this reader off a's.
fn extend_once(a: ValueId, i: i64) -> bool {
    let x = ctx.ir_values[a];
    ctx.ir_values[a].extensions--;
    return now.asm_extend_once && x.op != IR_CONST && x.extensions > 1 && !dies(a, i) && extensible(a, i);
}
// << and >>, the count taken modulo the width. A constant count is masked
// here. Any other goes to cl, which x86 masks to 5 bits for 8-, 16- and
// 32-bit shifts and to 6 for 64-bit ones, so an 8- or 16-bit count is
// masked first. An 8- or 16-bit value is shifted in 32 bits, and shifted
// right it is zero- or sign-extended first, as its type is, unless its
// register already holds it so: in place where nothing reads it later and
// no wider value shares its register, and otherwise into the register the
// shift is done in.
fn select_shift(i: i64) {
    let x = ctx.ir_values[i];
    let a = the_value(x.a); let b = the_value(x.b);
    let count = ctx.ir_values[b];
    let name = if x.op == IR_SHL { "shl" } else if x.signed { "sar" } else { "shr" };
    var width = x86_width(x);
    if count.op != IR_CONST { count_in_cl(b, if x.bits < 32 { x.bits - 1 } else { 0 }, a, i); }
    var ra = operand_register(a, i, width);
    // << 1, 2 or 3 into another register than a's: [a + a], [a * 4], [a * 8].
    if x.op == IR_SHL && count.op == IR_CONST {
        let n = (count.constant & ((x.bits - 1) as u64)) as! i64;
        let hint = hint_writable(i, ra, -1);
        if n >= 1 && n <= 3 && (hint >= 0 || !dies(a, i)) {
            let d = if hint >= 0 { hint } else { free_register(i) };
            if n == 1 { lea(d, width, ra, ra, 1, 0); } else { lea(d, width, -1, ra, (1 as i64) << n, 0); }
            define(i, d); return;
        }
    }
    var d = 0;
    // A signed 8- or 16-bit value shifted right for a conversion to 64 bits
    // is extended to 64 and shifted in 64, which keeps it so.
    let wide = x.op == IR_SHR && x.signed && x.bits < 32 && x.wide;
    if wide { width = 64; }
    var extended = if x.signed { sign_above(ra, x.bits, if wide { 64 } else { 32 }) } else { zero_above(ra, x.bits, 32) };
    if x.op == IR_SHR && x.bits < 32 && !extended && extend_once(a, i) {
        let other = eliminable_target(ra, i, x.bits, x.signed);
        let e = extend(i, ra, if other >= 0 { other } else { ra }, x.bits, x.signed, if x.signed && (wide || ctx.ir_values[a].wide) { 64 } else { 32 });
        ctx.ir_values[a].home = e; ra = e; extended = true;
    }
    if x.op == IR_SHR && x.bits < 32 && !extended {
        var target = if dies(a, i) && (ctx.ir_values[a].op == IR_CONST || extensible(a, i)) { ra } else { free_register(i) };
        if target == ra && ctx.ir_values[i].hint >= 0 && ctx.ir_values[i].hint != ra && register_free(ctx.ir_values[i].hint, i) { target = ctx.ir_values[i].hint; }
        if target == ra && ctx.ir_values[a].op != IR_CONST { let other = eliminable_target(ra, i, x.bits, x.signed); if other >= 0 { target = other; } }
        d = extend(i, ra, target, x.bits, x.signed, width);
    } else { d = in_place(a, ra, i, width); }
    let before = ctx.asm_bits[d];
    if count.op == IR_CONST {
        let n = (count.constant & ((x.bits - 1) as u64)) as! i64;
        x86(name, str(x86_register(d, width), ", ", n));
        if x.op == IR_SHL { wrote(d, width); }
        else if !x.signed {
            var top = if before.zero_from < width { before.zero_from } else { width };
            if width == 32 && before.zero32_from < top { top = before.zero32_from; }
            set_bits(d, RegisterBits { zero_from: if top > n { top - n } else { 0 } });
        } else if width == 32 { set_bits(d, RegisterBits { zero_from: 32, sign32_from: if before.sign32_from > n + 1 { before.sign32_from - n } else { 1 } }); }
        else { set_bits(d, RegisterBits { sign64_from: if before.sign64_from > n + 1 { before.sign64_from - n } else { 1 } }); }
    } else {
        x86(name, str(x86_register(d, width), ", cl"));
        if x.op == IR_SHL { wrote(d, width); }
        else if !x.signed {
            var top = if before.zero_from < width { before.zero_from } else { width };
            if width == 32 && before.zero32_from < top { top = before.zero32_from; }
            set_bits(d, RegisterBits { zero_from: top });
        }
        else if width == 32 { set_bits(d, RegisterBits { zero_from: 32, sign32_from: before.sign32_from }); }
        else { set_bits(d, RegisterBits { sign32_from: before.sign32_from, sign64_from: before.sign64_from }); }
    }
    define(i, d);
}
// A rotate, in place: by a constant, or by cl, which x86 masks to 5 bits
// for 8-, 16- and 32-bit rotates and to 6 for 64-bit ones, a rotate by
// that modulo the width, as the IR's count is taken. An 8- or 16-bit value
// is rotated in its 8- or 16-bit register, the one write of part of a
// register: bits 8 or 16 up stay as they were.
fn select_rotate(i: i64) {
    let x = ctx.ir_values[i];
    let a = the_value(x.a); let b = the_value(x.b);
    let count = ctx.ir_values[b];
    let name = if x.op == IR_ROTL { "rol" } else { "ror" };
    let width = x86_width(x);
    if count.op != IR_CONST { count_in_cl(b, 0, a, i); }
    let d = in_place(a, operand_register(a, i, width), i, width);
    let before = ctx.asm_bits[d];
    if count.op == IR_CONST { x86(name, str(x86_register(d, x.bits), ", ", (count.constant & ((x.bits - 1) as u64)) as! i64)); }
    else { x86(name, str(x86_register(d, x.bits), ", cl")); }
    if x.bits >= 32 { wrote(d, width); }
    else { set_bits(d, RegisterBits { zero_from: if before.zero_from > x.bits { before.zero_from } else { x.bits }, zero32_from: if before.zero32_from > x.bits { before.zero32_from } else { x.bits }, sign32_from: if before.sign32_from > x.bits { before.sign32_from } else { 32 }, sign64_from: if before.sign64_from > x.bits { before.sign64_from } else { 64 } }); }
    define(i, d);
}
// The low bits of each operand of value i that i reads (`demand`), given
// that i's own readers read its low i.demand bits: + - * & | ^, - and ~, a
// select's arms and a conversion read of their operands the low bits their
// result is read in, << by a constant n that many less, up to the operand's
// width; a return its result's bits (32 of a 32-bit one, which it leaves
// zero-extended); anything else (>>, rotates, comparisons, division, a
// block's results, a call's arguments) all of its operands' bits. A
// widening read only within its operand's bits needs no extension
// (select_convert): neg_after's u32 widened to i64 and shifted left, of
// which only the low 32 bits are read, as clang leaves it.
fn demand_operands(i: i64) {
    let x = ctx.ir_values[i];
    var d = x.demand;
    var through = x.op == IR_ADD || x.op == IR_SUB || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR || x.op == IR_NEG || x.op == IR_NOT || x.op == IR_CONVERT || x.op == IR_SELECT || x.op == IR_SHL;
    if x.op == IR_RETURN { d = if x.bits == 64 { 64 } else if x.bits == 32 { 32 } else { x.bits }; through = true; }
    for k in 3 {
        let operand = if k == 0 { x.a } else if k == 1 { x.b } else { x.c };
        if operand.past == 0 { continue; }
        let o = the_value(operand);
        let bits = ctx.ir_values[o].bits;
        var want = bits;
        let passes = through && !(x.op == IR_SELECT && k == 2) && !(x.op == IR_SHL && k == 1);
        if passes { want = if d < bits { d } else { bits }; }
        if x.op == IR_SHL && k == 0 {
            let c = ctx.ir_values[the_value(x.b)];
            if c.op == IR_CONST { let n = (c.constant & ((x.bits - 1) as u64)) as! i64; want = if want > n { want - n } else { 0 }; }
        }
        if want > ctx.ir_values[o].demand { ctx.ir_values[o].demand = want; }
    }
}
// A conversion: a's own register where the conversion narrows, keeps the
// width, or widens a value its register already holds extended as the C
// extends it (zeros above an unsigned value, copies of the sign above a
// signed one, through bit 31 or 63); otherwise the extension, in place
// where nothing reads a's register later and no wider value shares it.
fn select_convert(i: i64) {
    let x = ctx.ir_values[i];
    let a = the_value(x.a);
    let source = ctx.ir_values[a];
    var ra = source.home;
    let to = if x.bits == 64 { 64 } else { 32 };
    // A widening read only within the operand's bits: its register as it is.
    if x.bits > source.bits && x.demand <= source.bits { define(i, ra); return; }
    if x.bits <= source.bits || (!source.signed && zero_above(ra, source.bits, to)) || (source.signed && sign_above(ra, source.bits, to)) {
        if x.bits > source.bits { ctx.ir_values[a].extensions--; }
        define(i, ra); return;
    }
    if extend_once(a, i) {
        let other = eliminable_target(ra, i, source.bits, source.signed);
        ra = extend(i, ra, if other >= 0 { other } else { ra }, source.bits, source.signed, if source.signed && source.wide { 64 } else { to });
        ctx.ir_values[a].home = ra;
        if (!source.signed && zero_above(ra, source.bits, to)) || (source.signed && sign_above(ra, source.bits, to)) { define(i, ra); return; }
    }
    // Another conversion of a, read at i or later, whose register holds a
    // extended so.
    var j = now.asm_first;
    while j < i {
        let y = ctx.ir_values[j];
        if y.op == IR_CONVERT && y.a.past == x.a.past && y.home >= 0 && y.last_use >= i && ((!source.signed && zero_above(y.home, source.bits, to)) || (source.signed && sign_above(y.home, source.bits, to))) { define(i, y.home); return; }
        j++;
    }
    // B2.5: in place too where the value is wanted in a's own register (a
    // variable kept there, which a copies: a loop's count, n widened) and
    // a's later readers read its low bits alone, which the extension keeps.
    var target = if (dies(a, i) || x.hint == ra) && extensible(a, i) { ra } else { free_register(i) };
    if target == ra && x.hint >= 0 && x.hint != ra && register_free(x.hint, i) { target = x.hint; }
    if target == ra { let other = eliminable_target(ra, i, source.bits, source.signed); if other >= 0 { target = other; } }
    define(i, extend(i, ra, target, source.bits, source.signed, to));
}

// Appends the code of a lowered function, values first..last, to asm_text:
// false where it needs more registers than the caller saves.
fn assemble_function(id: SpecId, first: i64, last: i64) -> bool {
    now.asm_first = first; now.asm_scratch = 0; now.asm_failed = false; now.asm_cl = false;
    now.asm_cl_value = -1; now.asm_cl_mask = 0;
    uop_cache_reset();
    ctx.asm_buffer_m.resize(0); ctx.asm_buffer_o.resize(0);
    while ctx.asm_bits.len < 16 { ctx.asm_bits.push(RegisterBits {}); }
    for r in 16 { ctx.asm_bits[r] = RegisterBits {}; }
    // Back from the return: which values are read, the last instruction
    // that reads each, and whether a shift needs cl.
    var i = first;
    var parameters = 0;
    while i <= last {
        let x = ctx.ir_values[i];
        ctx.ir_values[i].home = -1; ctx.ir_values[i].last_use = -1; ctx.ir_values[i].read = false;
        ctx.ir_values[i].readers = 0; ctx.ir_values[i].fused = false; ctx.ir_values[i].wide = false; ctx.ir_values[i].extensions = 0; ctx.ir_values[i].demand = 0;
        if x.op == IR_PARAM { parameters++; }
        i++;
    }
    ctx.ir_values[last].read = true;
    i = last;
    while i >= first {
        let x = ctx.ir_values[i];
        if x.read {
            if (x.op == IR_SHL || x.op == IR_SHR || x.op == IR_ROTL || x.op == IR_ROTR) && ctx.ir_values[the_value(x.b)].op != IR_CONST { now.asm_cl = true; }
            for operand in [x.a, x.b] {
                if operand.past == 0 { continue; }
                ctx.ir_values[the_value(operand)].read = true;
                ctx.ir_values[the_value(operand)].readers++;
            }
            let widens = x.op == IR_CONVERT && x.bits > ctx.ir_values[the_value(x.a)].bits && x.demand > ctx.ir_values[the_value(x.a)].bits;
            if x.op == IR_CONVERT && x.bits == 64 && (widens || x.bits <= ctx.ir_values[the_value(x.a)].bits) { ctx.ir_values[the_value(x.a)].wide = true; }
            if widens || (x.op == IR_SHR && x.bits < 32) { ctx.ir_values[the_value(x.a)].extensions++; }
            demand_operands(i);
        }
        i--;
    }
    // A sum's operand shifted left by 1, 2 or 3 and read there alone is
    // computed by the sum's lea, as its index: one per sum, the other
    // operand a register or a constant lea's displacement holds.
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.read && x.op == IR_ADD {
            for k in 2 {
                let s = the_value(if k == 0 { x.b } else { x.a });
                let o = ctx.ir_values[the_value(if k == 0 { x.a } else { x.b })];
                let y = ctx.ir_values[s];
                if y.op != IR_SHL || y.readers != 1 || ctx.ir_values[the_value(y.b)].op != IR_CONST || x86_width(y) != x86_width(x) || o.fused { continue; }
                let n = ctx.ir_values[the_value(y.b)].constant & ((y.bits - 1) as u64);
                if n < 1 || n > 3 || ctx.ir_values[the_value(y.a)].op == IR_CONST { continue; }
                // [b + b + c] would be a lea of three parts, slow on Intel.
                if o.op == IR_CONST && (n == 1 || !displacement_fits(o.constant, x86_width(x))) { continue; }
                ctx.ir_values[s].fused = true;
                break;
            }
        }
        i++;
    }
    // A count -n or n + c that only its shift or rotate reads is computed in
    // cl there, by neg or add, or by lea.
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.read && (x.op == IR_SHL || x.op == IR_SHR || x.op == IR_ROTL || x.op == IR_ROTR) {
            let c = ctx.ir_values[the_value(x.b)];
            let offset = c.op == IR_ADD && ctx.ir_values[the_value(c.b)].op == IR_CONST;
            if (c.op == IR_NEG || offset) && c.readers == 1 && ctx.ir_values[the_value(c.a)].op != IR_CONST { ctx.ir_values[the_value(x.b)].fused = true; }
        }
        i++;
    }
    // The last instruction that reads each value: a fused value's operand is
    // read where the value is.
    i = last;
    while i >= first {
        let x = ctx.ir_values[i];
        if x.read && !x.fused {
            for operand in [x.a, x.b] {
                if operand.past == 0 { continue; }
                let o = the_value(operand);
                if ctx.ir_values[o].fused {
                    let t = the_value(ctx.ir_values[o].a);
                    if ctx.ir_values[t].last_use < 0 { ctx.ir_values[t].last_use = i; }
                }
                if ctx.ir_values[o].last_use < 0 { ctx.ir_values[o].last_use = i; }
            }
        }
        i--;
    }
    if !now.asm_dry {
        let spec = ctx.specializations[id];
        let name = function_symbol(id);
        let token = ctx.tokens[ctx.symbols[spec.symbol].token];
        format(ctx.asm_text, "; goose-goose: ", token.text, "(");
        for p in parameters {
            let x = ctx.ir_values[first + p];
            if p > 0 { format(ctx.asm_text, ", "); }
            format(ctx.asm_text, type_name(x.bits, x.signed));
        }
        format(ctx.asm_text, ") -> ", type_name(ctx.ir_values[last].bits, ctx.ir_values[last].signed), ", line ", token.line, ", specialization ", id, "\n");
        format(ctx.asm_text, "section .text\nglobal ", name, "\n", name, ":\n");
    }
    now.asm_pos_written = -1; now.asm_pos = src_pos(ctx.symbols[ctx.specializations[id].symbol].token);
    hints(first, last, parameters);
    now.asm_buffering = true;
    // Each argument where it arrives: an 8- or 16-bit one extended to 32
    // bits as its type is, as C callers pass it, and nothing known above bit
    // 31 of any narrower than 64 bits. The fourth, in rcx where a shift needs
    // cl, is a count cl already holds; it stays there, and moves to a free
    // register only where cl is about to change and something reads it
    // later as a value (vacate_rcx). Moved at once, the copy was dead where
    // the fourth is only a count (arrives and rcx_negated, 7.6% and 12.5%
    // slower than clang's code with it), and took the register the result
    // could be computed in.
    i = first;
    while i < first + parameters {
        let x = ctx.ir_values[i];
        ctx.ir_values[i].home = argument_register(x.index);
        if x.bits < 32 {
            if x.signed { set_bits(ctx.ir_values[i].home, RegisterBits { sign32_from: x.bits }); }
            else { set_bits(ctx.ir_values[i].home, RegisterBits { zero32_from: x.bits }); }
        }
        i++;
    }
    i = first;
    while i < first + parameters {
        let x = ctx.ir_values[i];
        if x.home == RCX && now.asm_cl { now.asm_cl_value = i; }
        i++;
    }
    // The first constant that no immediate holds (a 64-bit one, for a
    // product or a mask) is loaded first, with now.asm_hoist: the machine
    // ran fmix64 and splitmix 12% slower with it loaded where it is read
    // (GCC's loop, an i7-8700), and as fast loaded first, as GCC does.
    now.asm_hoist_register = -1; now.asm_hoist_until = MaybeValue {};
    if now.asm_hoist {
        i = first + parameters;
        while i < last && now.asm_hoist_register < 0 {
            let x = ctx.ir_values[i];
            let binary = x.op == IR_ADD || x.op == IR_SUB || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR;
            if x.read && !x.fused && binary && x.bits == 64 {
                for operand in [x.a, x.b] {
                    let c = the_value(operand);
                    if ctx.ir_values[c].op == IR_CONST && !immediate_fits(ctx.ir_values[c].constant, 64) && now.asm_hoist_register < 0 {
                        let r = free_register(first + parameters);
                        load_constant(ctx.ir_values[c].constant, r);
                        ctx.ir_values[c].home = r;
                        now.asm_hoist_register = r; now.asm_hoist_until = some_value(c);
                    }
                }
            }
            i++;
        }
    }
    // Nothing is computed that nothing reads: none of these operations traps.
    i = first + parameters;
    while i < last {
        let x = ctx.ir_values[i];
        now.asm_scratch = 0;
        if !x.read || x.fused || x.op == IR_CONST { i++; continue; }
        at_value(i);
        if x.op == IR_ADD || x.op == IR_SUB || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR { select_binary(i); }
        else if x.op == IR_NEG || x.op == IR_NOT { select_unary(i); }
        else if x.op == IR_SHL || x.op == IR_SHR { select_shift(i); }
        else if x.op == IR_ROTL || x.op == IR_ROTR { select_rotate(i); }
        else if x.op == IR_CONVERT { select_convert(i); }
        i++;
    }
    // The result in rax: of an 8- or 16-bit one its low bits, whatever is
    // above them; a 32-bit one zero-extended, which a 32-bit mov does where
    // the register is not known to be; a 64-bit one whole.
    now.asm_scratch = 0;
    at_value(last);
    let r = ctx.ir_values[the_value(ctx.ir_values[last].a)];
    if r.op == IR_CONST { load_constant(if r.bits <= 32 { r.constant & 4294967295 } else { r.constant }, RAX); }
    else if r.bits == 64 { if r.home != RAX { x86("mov", str("rax, ", x86_register(r.home, 64))); } }
    else if r.home != RAX || (r.bits == 32 && !zero_above(r.home, 32, 64)) { x86("mov", str("eax, ", x86_register(r.home, 32))); }
    x86("ret", "");
    flush_buffer();
    return !now.asm_failed;
}
// A dry run's variant, from its number s: of the first `base` (72 for a
// function, 144 for a block), the operands' order s % 3, the hint rule (s /
// 3) % 3, extensions once or per reader (s / 9) % 2, the first big constant
// loaded first where s % 36 < 18, a block's results in reverse where s % 72
// >= 36, eliminable extensions into another register where s >= base / 2;
// then base / 3 of order 3 and base / 3 of order 4, the others from t =
// (s - base) % (base / 3) * 3 alike.
fn strategy_order(s: i64, base: i64) -> i64 { return if s >= LIST_ORDER { 6 } else if s >= SOURCE_ORDER { 5 } else if s < base { s % 3 } else if s < base + base / 3 { 3 } else { 4 }; }
fn strategy_t(s: i64, base: i64) -> i64 { return if s >= LIST_ORDER { (s - LIST_ORDER) * 3 } else if s >= SOURCE_ORDER { (s - SOURCE_ORDER) * 3 } else if s < base { s } else { ((s - base) % (base / 3)) * 3 }; }
// B2.4: the variants of order 5 (scheduled_block: the source's order) are
// numbered from here, tried for a block no other order fits.
const SOURCE_ORDER = 100000;
// B2.6: and order 6's (optimize.goose's list_schedule), in a loop's blocks
// of no memory operation, where the machine model breaks a tie with the
// variant chosen so far (model_insn).
const LIST_ORDER = 200000;
const SHARE_LOADS = 1000000;
// B2.6: whether block b's optimized values hold no memory operation and no
// division (list_schedule orders such a block).
fn block_list_order(b: i64) -> bool {
    if b < 0 || b >= ctx.ir_blocks.len { return false; }
    var i = ctx.ir_blocks[b].sfirst;
    if i < 0 { return false; }
    while i <= ctx.ir_blocks[b].slast && i < ctx.ir_values.len {
        let op = ctx.ir_values[i].op;
        if op == IR_MLOAD || op == IR_MSTORE || op == IR_CHECK || op == IR_UDIV || op == IR_UMOD { return false; }
        i++;
    }
    return true;
}
// Whether block b reads a variable in a stack slot of its own.
fn block_slot_loads(b: i64) -> bool {
    var i = ctx.ir_blocks[b].sfirst;
    while i <= ctx.ir_blocks[b].slast {
        let x = ctx.ir_values[i];
        if x.op == IR_LOAD && ctx.ir_vars[now.flow_vars + x.index].slot >= 0 { return true; }
        i++;
    }
    return false;
}
fn strategy_flags(s: i64, base: i64) {
    let t = strategy_t(s, base);
    now.asm_hint_rule = (t / 3) % 3; now.asm_extend_once = (t / 9) % 2 == 1; now.asm_hoist = t % 36 < 18;
    now.asm_eliminable = t >= base / 2;
}
fn strategy_reverse(s: i64, base: i64) -> bool { return s < SOURCE_ORDER && strategy_t(s, base) % 72 >= 36; }

// Lowers and assembles each function the backend takes, into one file
// gg_<name>_<id>.asm each in the directory (function_symbol), and marks it to be declared
// extern in the C, without a body.
// Drops the IR of the function just assembled, so compiling a large program
// with --all does not keep every function's values.
fn ir_reset() {
    now.flow_blocks = 0; now.flow_vars = 0; now.flow_order = 0;
    now.sched_on = false; now.sched_at = 0; now.opt_first = 0;
    ctx.ir_values.resize(0); ctx.ir_blocks.resize(0); ctx.ir_vars.resize(0);
    ctx.ir_names.resize(0); ctx.ir_terms.resize(0);
    ctx.flow_order.resize(0); ctx.flow_names.resize(0); ctx.flow_assigned.resize(0);
    ctx.flow_fields.resize(0); ctx.flow_controls.resize(0);
    ctx.flow_call_args.resize(0); ctx.flow_struct_values.resize(0); ctx.mem_ops.resize(0);
}
fn assemble_program(directory: const u8[:]) {
    let separator = if directory.len > 0 && directory[directory.len - 1] == '/' { "" } else { "/" };
    spec_prepare();
    for spec, i in ctx.specializations {
        ir_reset();
        let id = i as SpecId;
        let first = ctx.ir_values.len;
        let returned = lower_function(id);
        now.ir_pos = 0;
        if returned.past == 0 {
            // B2.1: a function with control flow, or booleans, or anything
            // else flow.goose takes.
            now.flow_why = "";
            let taken = flow_assemble(id, save_text(str(directory, separator, function_symbol(id), ".asm")));
            if !taken && now.flow_trace { write_stderr(str("why: ", ctx.tokens[ctx.symbols[spec.symbol].token].text, " (specialization ", id, "): ", if now.flow_why.len > 0 { now.flow_why } else { "?" }, "\n")); }
            continue;
        }
        // The orders of operands, the operand that takes its value's
        // register, whether a value several readers extend is extended once,
        // and whether the first big constant is loaded first, each tried in a
        // dry run that counts the instructions: the fewest wins, the first of
        // those alike (the constant loaded first, unless that does not fit).
        // Each on the function simplified twice: chains combined as before,
        // and with a leaf combined first with a term that does not read it
        // (soonest_apart), kept only where it is shorter. Before all that,
        // code that fits the µop cache wins over code that does not, at
        // either offset of its start (uop_cache_count).
        var best = -1; var fewest = 0; var least_inplace = 0; var best_cached = false; var least_ways = 0;
        var simplified = 0 as ValueId; var simple_first = 0;
        for apart in 2 {
            now.opt_apart = apart == 1;
            let s = optimize_function(first, the_value(returned));
            let sf = now.opt_first;
            // Orders 3 and 4 (counts in cl least changed first) where they
            // can differ from order 0: 48 more variants, after the 72.
            let extra = if cl_orders(sf, s) { 48 } else { 0 };
            for strategy in 72 + extra {
                let ret = scheduled(sf, s, strategy_order(strategy, 72));
                strategy_flags(strategy, 72);
                now.asm_dry = true; now.asm_count = 0; now.asm_inplace = 0;
                let fits = assemble_function(id, now.opt_first, ret);
                now.asm_dry = false;
                let cached = uop_cache_fits();
                // Of code as long, the code the cache delivers in fewer ways
                // (neg_after: 16 bytes, one window from either start, where
                // 17 put its ret in a second window from a start at 16).
                let shorter = now.asm_count < fewest || (now.asm_count == fewest && (now.uop_total < least_ways || (now.uop_total == least_ways && now.asm_inplace < least_inplace)));
                if fits && (best < 0 || (cached && !best_cached) || (cached == best_cached && shorter)) { best = strategy; fewest = now.asm_count; least_inplace = now.asm_inplace; simplified = s; simple_first = sf; best_cached = cached; least_ways = now.uop_total; }
            }
        }
        now.opt_apart = false;
        if best < 0 {
            // More values live at once than the registers hold: flow.goose
            // takes it, each binding's value a variable, which a stack slot
            // holds where no register is free (B2.2).
            now.flow_split = true;
            flow_assemble(id, save_text(str(directory, separator, function_symbol(id), ".asm")));
            now.flow_split = false;
            continue;
        }
        let ret = scheduled(simple_first, simplified, strategy_order(best, 72));
        strategy_flags(best, 72);
        let start = ctx.asm_text.len;
        now.asm_products = 0;
        let fits = assemble_function(id, now.opt_first, ret);
        now.asm_eliminable = false;
        if !fits { continue; }
        // The eligibility rule's part for products: four or more products of
        // two registers stay in C. Each is an imul of port 1 alone on the
        // i7-8700, and the C compilers' schedulers order such products for
        // that port where this backend's does not: shapes' sums_live, six of
        // them, timed 6% to 8% slower in latency than GCC's code in every
        // layout, its instructions as few as GCC's, and GCC's own
        // instructions in its place even with it. (No other function of the
        // tests has more than three; pressure_if's three time 3% to 53%
        // faster than its C.) --all lifts it.
        if now.asm_products >= 4 && !now.flow_all { continue; }
        ctx.flow_callees.resize(0); ctx.flow_islands.resize(0);
        asm_candidate(id, save_text(str(directory, separator, function_symbol(id), ".asm")), start, 0);
    }
    asm_ship();
}
// B2.4: each function the backend takes is a candidate first, its text in
// ctx.asm_text from `start`, the callees it calls (ctx.flow_callees) and the
// runtime's helpers kept with it.
struct AsmCandidate { spec: SpecId, path: const u8[:], start: i64, end: i64, callees: i64, callees_end: i64, helpers: i64, shipped: bool = true, islands: i64 = 0, islands_end: i64 = 0 }
fn asm_candidate(id: SpecId, path: const u8[:], start: i64, helpers: i64) {
    let c0 = ctx.asm_callees.len;
    for c in ctx.flow_callees { ctx.asm_callees.push(c); }
    let i0 = ctx.asm_islands.len;
    for k in ctx.flow_islands { ctx.asm_islands.push(k); }
    ctx.asm_candidates.push(AsmCandidate { spec: id, path: path, start: start, end: ctx.asm_text.len, callees: c0, callees_end: ctx.asm_callees.len, helpers: helpers, islands: i0, islands_end: ctx.asm_islands.len });
}
// The candidates that ship: a function whose caller stays in C, where the C
// would inline it (inline.goose's c_inlines), stays in C too, since the
// assembly would cost that caller a call the C does not make (the whole
// programs: fnv's steps, called from main's loop, ran 1.9 times as long
// from assembly); and so, in turn, may its own callees. --leaves (the
// per-function gate) and --all keep every candidate. Each file is written,
// its function declared extern in the C, and what it calls in C defined with
// external linkage.
fn asm_ship() {
    let n = ctx.asm_candidates.len;
    if !now.flow_all && !now.asm_leaves {
        var changed = true;
        while changed {
            changed = false;
            for k in 0..n {
                if !ctx.asm_candidates[k].shipped { continue; }
                let g = ctx.asm_candidates[k].spec;
                if !c_inlines(g) { continue; }
                // A caller in C: a function that is no shipped candidate (a
                // global's initializer and main's caller are C).
                var c_caller = false;
                for f, i in ctx.specializations {
                    ctx.reach_calls.resize(0);
                    calls_of(f.body);
                    var calls = false;
                    for c in ctx.reach_calls { if c == g { calls = true; } }
                    if calls && !asm_shipped(i as SpecId) { c_caller = true; }
                }
                ctx.reach_calls.resize(0);
                for gn in ctx.global_order { calls_of(some_node(gn)); }
                for c in ctx.reach_calls { if c == g { c_caller = true; } }
                if c_caller { ctx.asm_candidates[k].shipped = false; changed = true; if now.flow_trace { write_stderr(str("why: ", ctx.tokens[ctx.symbols[ctx.specializations[g].symbol].token].text, " (specialization ", g, "): a caller in C would inline it\n")); } }
            }
        }
    }
    for k in 0..n {
        let a = ctx.asm_candidates[k];
        if !a.shipped { continue; }
        if !write_file(a.path, ctx.asm_text[a.start..a.end]) { write_stderr("cannot write assembly output\n"); exit(1); }
        ctx.specializations[a.spec].assembly = true;
        for j in a.callees..a.callees_end { ctx.specializations[ctx.asm_callees[j]].called_from_assembly = true; }
        for j in a.islands..a.islands_end { ctx.islands[ctx.asm_islands[j]].used = true; }
        now.asm_helpers |= a.helpers;
    }
}
fn asm_shipped(id: SpecId) -> bool {
    for a in ctx.asm_candidates { if a.spec == id && a.shipped { return true; } }
    return false;
}

// ---- Blocks: functions with control flow (flow.goose) -----------------------
//
// A block is assembled as a straight-line function is, with these
// differences: its leaves are its variables' values at its start, each in
// its variable's register; its results are its variables' values at its
// end, which leave in their registers (moved there where an instruction did
// not compute them there) and stay live to its end; and its terminator is
// a return, a jump or a branch. Only `mov` stands between a comparison and
// the jcc, setcc or cmov that reads its flags. setcc writes part of a
// register, after the register is zeroed before the comparison, as clang
// does.

fn variable_register(index: i64) -> i64 { return ctx.ir_vars[now.flow_vars + index].register; }
fn block_label(b: i64) -> const u8[:] { return save_text(str(".L", b - now.flow_blocks)); }
// The condition code that holds where comparison op does, for operands of
// a signedness.
fn condition_code(op: i64, signed: bool) -> const u8[:] {
    if op == IR_EQ { return "e"; }
    if op == IR_NE { return "ne"; }
    if signed { return if op == IR_LT { "l" } else if op == IR_LE { "le" } else if op == IR_GT { "g" } else { "ge" }; }
    return if op == IR_LT { "b" } else if op == IR_LE { "be" } else if op == IR_GT { "a" } else { "ae" };
}
fn inverse_code(cc: const u8[:]) -> const u8[:] {
    for pair in [["e", "ne"], ["l", "ge"], ["le", "g"], ["b", "ae"], ["be", "a"]] {
        if cc == pair[0] { return pair[1]; }
        if cc == pair[1] { return pair[0]; }
    }
    return "ne";
}
// Whether register r holds a value of `bits` bits extended to 32 bits as
// its type is.
fn extended32(r: i64, bits: i64, signed: bool) -> bool {
    if signed { return sign_above(r, bits, 32); }
    return zero_above(r, bits, 32);
}
// The register a value is in at instruction i: its own, or for a constant
// one it is loaded into, of the bits an operation `width` bits wide reads.
fn value_register(v: ValueId, i: i64, width: i64) -> i64 { return operand_register(v, i, width); }

// Emits at instruction i the comparison `op` of a and b, operands of one
// type, and returns the condition code that then holds where op does: cmp,
// or test of a register with itself against 0 (which leaves the flags cmp
// against 0 leaves), at the type's width, or at 32 bits for an 8- or
// 16-bit type where both registers hold their values extended as the type
// is (as an argument arrives). A 16-bit constant that a byte does not hold
// is compared from a register, since a 16-bit immediate stalls Intel's
// decoders.
// What a logic instruction leaves in the flags: and, or and xor of value v
// set them as test of v with itself would (SF and ZF of the result, OF and
// CF clear), at its width.
fn note_logic(v: i64, width: i64) { now.flags_logic = v; now.flags_width = width; }
// B2.4: what add and sub leave in the flags: ZF of the result, which a
// comparison of it with 0 for == or != reads (OF and CF are the operation's,
// not a test's).
fn note_arith(v: i64, width: i64) { now.flags_arith = v; now.flags_arith_width = width; }
// The comparison instruction, unless the flags already hold it: the same
// values compared the same way at the same width (`key`), or a test of a
// value with itself just after a logic instruction computed it at that
// width (`tested`, the value, or -1). Then nothing is written, and the
// caller's condition reads the flags.
fn compare_instruction(mnemonic: const u8[:], operands: const u8[:], key: const u8[:], tested: i64, width: i64) {
    if now.flags_key.len > 0 && now.flags_key == key { return; }
    if tested >= 0 && now.flags_logic == tested && now.flags_width == width { now.flags_key = key; return; }
    x86(mnemonic, operands);
    now.flags_key = key;
}
fn emit_compare(op: i64, a: ValueId, b: ValueId, i: i64) -> const u8[:] {
    var o = op; var p = a; var q = b;
    // (z & k) == 0 or != 0, the & fused here: test, at the type's width, or
    // at 32 bits for a constant of 8 or 16 bits (whose bits above are 0),
    // a byte's test for a byte.
    let t = ctx.ir_values[p];
    if t.op == IR_AND && t.fused {
        // & commutes: the mask may be a, the value b (a load fused into &
        // is b after select_binary's swap, and stays b here).
        var za = the_value(t.a); var zb = the_value(t.b);
        if ctx.ir_values[za].op == IR_CONST || ctx.ir_values[za].fused { let swap = za; za = zb; zb = swap; }
        let k = ctx.ir_values[zb];
        let rz = value_register(za, i, if t.bits == 64 { 64 } else { 32 });
        now.asm_scratch |= 1 << rz;
        if k.op == IR_CONST {
            let c = k.constant & width_mask(t.bits);
            let w = if t.bits == 64 { 64 } else if t.bits == 8 { 8 } else { 32 };
            compare_instruction("test", str(x86_register(rz, w), ", ", if w == 64 { str(c as! i64) } else if w == 8 { str(wrapped(c, 8, true) as! i64) } else { str(c) }), save_text(str("test ", za, " k", c, " ", w)), -1, w);
        } else {
            let rk = value_register(zb, i, if t.bits == 64 { 64 } else { 32 });
            let w = if t.bits == 64 { 64 } else { t.bits };
            compare_instruction("test", str(x86_register(rz, w), ", ", x86_register(rk, w)), save_text(str("test ", za, " ", zb, " ", w)), -1, w);
        }
        return if o == IR_EQ { "e" } else { "ne" };
    }
    if ctx.ir_values[p].op == IR_CONST && ctx.ir_values[q].op != IR_CONST { o = swapped_compare(o); p = b; q = a; }
    // A variable in a slot added to in place (fuse_slot_rmw): the flags the
    // addition left, or its slot compared with 0.
    if ctx.ir_values[p].rmw {
        let w = if ctx.ir_values[p].bits == 64 { 64 } else { 32 };
        if now.flags_arith != p { x86("cmp", str(if w == 64 { "qword " } else { "dword " }, variable_address(ctx.ir_values[p].index), ", 0")); }
        return if o == IR_EQ { "e" } else { "ne" };
    }
    let x = ctx.ir_values[p]; let y = ctx.ir_values[q];
    var width = if x.bits == 64 { 64 } else { 32 };
    if x.bits < 32 {
        let px = x.op != IR_CONST && extended32(x.home, x.bits, x.signed);
        let qx = y.op == IR_CONST || extended32(y.home, y.bits, y.signed);
        if !(px && qx) { width = x.bits; }
    }
    // The constant as the operation sees it.
    var c = y.constant;
    if width == 32 { c = wrapped(y.constant, x.bits, x.signed) & 4294967295; }
    if width < 32 { c = wrapped(y.constant, width, false); }
    // Unsigned > and <= read CF and ZF, which cmova and seta take two
    // micro-ops for on Intel's cores: >= and < of c + 1, or of the
    // registers swapped, as clang writes them.
    if !x.signed && (o == IR_GT || o == IR_LE) {
        if y.op == IR_CONST && y.home < 0 {
            let top = if width == 64 { 18446744073709551615 } else { width_mask(if width < 32 { width } else { x.bits }) };
            if c != top && c + 1 != 0 { c = c + 1; o = if o == IR_GT { IR_GE } else { IR_LT }; }
        } else if x.op != IR_CONST { o = swapped_compare(o); let t = p; p = q; q = t; }
    }
    let qy2 = ctx.ir_values[q];
    let cc = condition_code(o, x.signed);
    let rp = value_register(p, i, if width < 32 { 32 } else { width });
    now.asm_scratch |= 1 << rp;
    if qy2.op == IR_CONST && qy2.home < 0 {
        let key = save_text(str("cmp ", p, " k", c, " ", width));
        // (B2.4) == or != 0 of a sum or difference of 32 or 64 bits just
        // computed: the ZF its add or sub left, no test (of 8 or 16 bits,
        // computed in 32, the flags are not the type's).
        if c == 0 && (o == IR_EQ || o == IR_NE) && now.flags_arith == p && now.flags_arith_width == width && x.bits == width { now.flags_key = key; return cc; }
        if c == 0 { compare_instruction("test", str(x86_register(rp, width), ", ", x86_register(rp, width)), key, p, width); return cc; }
        if width == 64 && immediate_fits(c, 64) { compare_instruction("cmp", str(x86_register(rp, 64), ", ", c as! i64), key, -1, width); return cc; }
        if width == 32 { compare_instruction("cmp", str(x86_register(rp, 32), ", ", c), key, -1, width); return cc; }
        if width == 8 { compare_instruction("cmp", str(x86_register(rp, 8), ", ", wrapped(c, 8, x.signed) as! i64), key, -1, width); return cc; }
        let s16 = wrapped(c, 16, true) as! i64;
        if width == 16 && s16 >= -128 && s16 <= 127 { compare_instruction("cmp", str(x86_register(rp, 16), ", ", s16), key, -1, width); return cc; }
        if now.flags_key.len > 0 && now.flags_key == key { return cc; }
        let r = free_register(i);
        load_constant(if width == 64 { c } else { c & 4294967295 }, r);
        compare_instruction("cmp", str(x86_register(rp, width), ", ", x86_register(r, width)), key, -1, width);
        return cc;
    }
    let rq = value_register(q, i, if width < 32 { 32 } else { width });
    compare_instruction("cmp", str(x86_register(rp, width), ", ", x86_register(rq, width)), save_text(str("cmp ", p, " ", q, " ", width)), -1, width);
    return cc;
}
// Emits at instruction i the test of boolean c, a comparison (compared here)
// or a value 0 or 1, and returns the condition code that holds where c does.
fn emit_condition(c: ValueId, i: i64) -> const u8[:] {
    let x = ctx.ir_values[c];
    if is_compare(x.op) && x.fused {
        // The flags still hold this comparison: read them again.
        if now.flags_from == c { return now.flags_code; }
        let cc = emit_compare(x.op, the_value(x.a), the_value(x.b), i);
        now.flags_from = c; now.flags_code = cc;
        return cc;
    }
    let r = value_register(c, i, 32);
    if zero_above(r, 8, 32) { x86("test", str(x86_register(r, 32), ", ", x86_register(r, 32))); }
    else { x86("test", str(x86_register(r, 8), ", ", x86_register(r, 8))); }
    return "ne";
}
// A comparison as a value: d zeroed, the comparison, setcc of d's low byte
// (d none of the comparison's registers: it is zeroed first).
fn select_compare(i: i64) {
    let x = ctx.ir_values[i];
    let a = ctx.ir_values[the_value(x.a)]; let b = ctx.ir_values[the_value(x.b)];
    var d = -1;
    let hint = x.hint;
    if hint >= 0 && hint != a.home && hint != b.home && !(hint == RCX && now.asm_cl) && register_free(hint, i) { d = hint; now.flow_used |= 1 << d; }
    if d < 0 { d = free_register(i); }
    x86("xor", str(x86_register(d, 32), ", ", x86_register(d, 32)));
    now.asm_scratch |= 1 << d;
    let cc = emit_compare(x.op, the_value(x.a), the_value(x.b), i);
    x86(save_text(str("set", cc)), x86_register(d, 8));
    set_bits(d, RegisterBits { zero_from: 1 });
    define(i, d);
}
// c ? a : b: b in d, the condition, cmov of a into d; a and b swapped and
// the condition inverted where a may be overwritten and b may not.
fn select_select(i: i64) {
    let x = ctx.ir_values[i];
    var a = the_value(x.a); var b = the_value(x.b);
    var invert = false;
    let width = x86_width(x);
    if ctx.ir_values[b].op != IR_CONST && !dies(b, i) && ctx.ir_values[a].op != IR_CONST && dies(a, i) { let t = a; a = b; b = t; invert = true; }
    if ctx.ir_values[a].op == IR_CONST && ctx.ir_values[b].op != IR_CONST { let t = a; a = b; b = t; invert = !invert; }
    // d: b's register where nothing reads it after, else the value's best
    // free register, with b moved or loaded into it.
    var d = -1;
    let y = ctx.ir_values[b];
    if y.op != IR_CONST && dies(b, i) { d = y.home; }
    if d < 0 {
        d = free_register(i);
        if y.op == IR_CONST { load_constant(if width == 64 { y.constant } else { y.constant & 4294967295 }, d); }
        else { x86("mov", str(x86_register(d, width), ", ", x86_register(y.home, width))); }
    }
    now.asm_scratch |= 1 << d;
    let ra = value_register(a, i, width);
    now.asm_scratch |= 1 << ra;
    var cc = emit_condition(the_value(x.c), i);
    if invert { cc = inverse_code(cc); }
    x86(save_text(str("cmov", cc)), str(x86_register(d, width), ", ", x86_register(ra, width)));
    wrote(d, width);
    define(i, d);
}

// ---- B2.2: memory, division, calls --------------------------------------
//
// The frame: the callee-saved registers pushed, then `sub rsp, F` for the
// stack slots of variables that live in memory and the stack arguments of
// the calls, F such that rsp is 16-byte aligned at every call; the slots at
// [rsp + 8 * out + 8 * s], the outgoing arguments at [rsp + 8 * (k - 6)],
// an argument of this function past the sixth in the caller's frame, above
// the return address and the pushes.

fn pushed_count() -> i64 {
    var n = 0;
    for r in [RBX, R12, R13, R14, R15, RBP] { if now.flow_pushed & (1 << r) != 0 { n++; } }
    return n;
}
// Whether the function has an epilogue: registers to pop or a frame.
fn has_epilogue() -> bool { return now.flow_pushed != 0 || now.flow_frame != 0; }
// Where variable `index` lives in memory, as NASM writes the address.
fn variable_address(index: i64) -> const u8[:] {
    let x = ctx.ir_vars[now.flow_vars + index];
    var off = 0;
    if x.slot >= 0 { off = 8 * now.flow_out + 8 * x.slot; }
    else { off = now.flow_frame + 8 * pushed_count() + 8 + 8 * x.stack_param; }
    if off == 0 { return "[rsp]"; }
    return save_text(str("[rsp+", off, "]"));
}
fn outgoing_address(k: i64) -> const u8[:] {
    let off = 8 * (k - 6);
    if off == 0 { return "[rsp]"; }
    return save_text(str("[rsp+", off, "]"));
}
// A variable that lives in memory, read: `mov` of its slot into the
// register its value would best be computed in, or a free one; 32 bits for
// a value of 32 or fewer (which zeroes the register's upper half), else 64.
// B2.4: a register that still holds a slot's value since it was loaded or
// stored, nothing written to it since, and no value of the block in it
// now, is that value again: no load (ChaCha20's block: its state pointer,
// in a slot, loaded once for its sixteen words, where each load of a word
// loaded the pointer again).
fn select_load(i: i64) {
    let x = ctx.ir_values[i];
    let v = now.flow_vars + x.index;
    if x.op == IR_LOAD && ctx.ir_vars[v].slot >= 0 {
        for r in 16 {
            if ctx.slot_held[r] == v && register_free(r, i) && !(r == RCX && now.asm_cl) { now.flow_used |= 1 << r; define(i, r); return; }
        }
    }
    var d = -1;
    let hint = x.hint;
    if hint >= 0 && !(hint == RCX && now.asm_cl) && register_free(hint, i) { d = hint; now.flow_used |= 1 << d; }
    if d < 0 { d = free_register(i); }
    load_variable(d, v);
    if ctx.ir_vars[v].slot >= 0 { ctx.slot_held[d] = v; }
    define(i, d);
}
// What writes register r ends what slot_held says of it.
fn slot_forget(r: i64) { if r >= 0 && r < 16 { ctx.slot_held[r] = -1; } }
// Variable v's memory into register d: an argument on the stack of 8 or 16
// bits read with movzx or movsx of its bytes, which leaves it extended to
// 32 bits as its type is (one instruction, as clang reads one: seven, eight,
// nine and ten timed 6% to 16% slower loaded and extended apart); anything
// else with 32 bits (which zeroes the register's upper half) or 64.
fn load_variable(d: i64, v: i64) {
    let x = ctx.ir_vars[v];
    let address = variable_address(v - now.flow_vars);
    // A signed one sign-extended to 64 bits (movsx of a byte or a word,
    // movsxd of a dword), so that a conversion to 64 bits costs nothing, as
    // clang reads one (calls' nine read it extended to 32 bits and again to
    // 64, 9% slower than clang's code).
    if x.stack_param >= 0 && x.bits < 64 && x.signed && !x.boolean {
        if x.bits == 32 { x86("movsxd", str(x86_register(d, 64), ", dword ", address)); }
        else { x86("movsx", str(x86_register(d, 64), ", ", if x.bits == 8 { "byte " } else { "word " }, address)); }
        set_bits(d, RegisterBits { sign32_from: x.bits, sign64_from: x.bits });
        return;
    }
    if x.stack_param >= 0 && x.bits < 32 {
        x86("movzx", str(x86_register(d, 32), ", ", if x.bits == 8 { "byte " } else { "word " }, address));
        set_bits(d, RegisterBits { zero_from: x.bits });
        return;
    }
    let width = if x.bits == 64 { 64 } else { 32 };
    x86("mov", str(x86_register(d, width), ", ", address));
    if width == 32 { set_bits(d, RegisterBits { zero_from: 32 }); } else { set_bits(d, RegisterBits {}); }
}
// Before instruction i writes rax and rdx (div): each value in them read
// later, and the divisor `b` wherever it is in them, moves to a free
// register. The dividend `a` may stay in rax where it is read last at i.
fn vacate_div(a: ValueId, b: ValueId, i: i64) {
    now.asm_scratch |= (1 << RAX) | (1 << RDX);
    var j = now.asm_first;
    while j < i {
        let y = ctx.ir_values[j];
        let held = y.home == RAX || y.home == RDX;
        let later = y.last_use > i || (j == b && y.last_use >= i) || (j == a && y.home == RDX && y.last_use >= i && b == a);
        if held && later && y.op != IR_CONST {
            let d = free_register(i);
            x86("mov", str(x86_register(d, 64), ", ", x86_register(y.home, 64)));
            copied(d, y.home, 64);
            ctx.ir_values[j].home = d;
        }
        j++;
    }
    // A constant loaded first for all its readers (asm_hoist) holds its
    // register from the block's start to its last reader, wherever its value
    // is in the block's order: moved too (B2.5: tests/b5/inline's main, mix's
    // 64-bit constant in rdx, which the div of an inlined division zeroed
    // before the product read it).
    let until = now.asm_hoist_until.past;
    let h = now.asm_hoist_register;
    if (h == RAX || h == RDX) && until > 0 && until - 1 >= now.asm_first && ctx.ir_values[until - 1].home == h && (until - 1 > i || ctx.ir_values[until - 1].last_use > i) {
        let d = free_register(i);
        x86("mov", str(x86_register(d, 64), ", ", x86_register(h, 64)));
        copied(d, h, 64);
        ctx.ir_values[until - 1].home = d;
        now.asm_hoist_register = d;
    }
}
// A conditional jump to the panic path: no branch the eligibility rule
// counts, as the processor predicts it never taken.
fn panic_jump(cc: const u8[:]) { panic_jump_to(cc, HELPER_DIVISION_BY_ZERO); }
fn panic_jump_to(cc: const u8[:], helper: i64) {
    x86(save_text(str("j", cc)), panic_label(helper));
    now.flow_branches--;
    now.flow_panics++;
    now.flow_panic_kinds |= 1 << helper;
}
// Whether value v, of `bits` bits, is never 0: a constant other than 0, or
// a value | a constant with a bit within the width (b | 1), as the C
// compilers know, who leave out the division's test then.
fn nonzero(v: ValueId, bits: i64) -> bool {
    let y = ctx.ir_values[v];
    if y.op == IR_CONST { return y.constant & width_mask(bits) != 0; }
    if y.op == IR_OR {
        for o in [y.a, y.b] { let z = ctx.ir_values[the_value(o)]; if z.op == IR_CONST && z.constant & width_mask(bits) != 0 { return true; } }
    }
    return false;
}
// Unsigned a / b or a % b, as gg_udiv and gg_umod compute it: a zero b
// panics (gg_asm_division_by_zero, the runtime's message and status), and
// otherwise `div` of 32 bits (an 8-, 16- or 32-bit type, the operands
// zero-extended to 32 bits, as clang divides a 32-bit one; GCC divides
// them in 64) or of 64, the dividend in rax and 0 in rdx: the quotient in
// rax, the remainder in rdx. The forms are X86WP's wpS_divl_hi0 and
// wpS_divq_hi0.
fn select_udiv(i: i64) {
    let x = ctx.ir_values[i];
    let a = the_value(x.a); let b = the_value(x.b);
    let width = if x.bits == 64 { 64 } else { 32 };
    // A division whose value nothing reads is its test alone, as the C
    // compilers leave of gg_udiv's call (divide's unused timed 67% slower
    // with the div).
    if x.last_use < 0 {
        let y0 = ctx.ir_values[b];
        if nonzero(b, x.bits) { return; }
        var rt = y0.home;
        var w = width;
        if x.bits < 32 && !zero_above(rt, x.bits, 32) { w = if x.bits == 8 { 8 } else { 16 }; }
        if w == 16 {
            // A 16-bit test against 0 of the divisor's low bits.
            let d = free_register(i);
            extend(i, rt, d, 16, false, 32);
            rt = d; w = 32;
        }
        x86("test", str(x86_register(rt, w), ", ", x86_register(rt, w)));
        panic_jump("e");
        now.flow_helpers |= 1 << HELPER_DIVISION_BY_ZERO;
        return;
    }
    vacate_div(a, b, i);
    // The divisor in a register other than rax and rdx, zero-extended to 32
    // bits for a narrow type; tested against 0 unless it is a constant.
    let y = ctx.ir_values[b];
    var rb = -1;
    if y.op == IR_CONST {
        rb = free_register(i);
        load_constant(if width == 64 { y.constant } else { y.constant & 4294967295 }, rb);
        now.asm_scratch |= 1 << rb;
    } else {
        rb = y.home;
        if x.bits < 32 && !zero_above(rb, x.bits, 32) {
            var d = if dies(b, i) && extensible(b, i) { rb } else { free_register(i) };
            if d == rb { let other = eliminable_target(rb, i, x.bits, false); if other >= 0 { d = other; } }
            extend(i, rb, d, x.bits, false, 32);
            rb = d;
        }
        now.asm_scratch |= 1 << rb;
    }
    if !nonzero(b, x.bits) && now.asm_tested != b {
        x86("test", str(x86_register(rb, width), ", ", x86_register(rb, width)));
        panic_jump("e");
        now.flow_helpers |= 1 << HELPER_DIVISION_BY_ZERO;
        // Not tested again by the next division by it in the block, as the C
        // compilers know (divide's assign_div timed 6% slower testing twice).
        now.asm_tested = b;
    }
    // The dividend in rax.
    let z = ctx.ir_values[a];
    if z.op == IR_CONST { load_constant(if width == 64 { z.constant } else { z.constant & 4294967295 }, RAX); }
    else if x.bits < 32 && !zero_above(z.home, x.bits, 32) { extend(i, z.home, RAX, x.bits, false, 32); }
    else if z.home != RAX { x86("mov", str(x86_register(RAX, width), ", ", x86_register(z.home, width))); }
    x86("xor", "edx, edx");
    x86("div", x86_register(rb, width));
    now.flow_used |= (1 << RAX) | (1 << RDX);
    let known = if x.bits < 32 { x.bits } else { width };
    if width == 32 { set_bits(RAX, RegisterBits { zero_from: known }); set_bits(RDX, RegisterBits { zero_from: known }); }
    else { set_bits(RAX, RegisterBits {}); set_bits(RDX, RegisterBits {}); }
    define(i, if x.op == IR_UDIV { RAX } else { RDX });
    // The other half of the same division, later in the block with no
    // division between: the same div left it in rdx (or rax), which stays
    // its own until then (divide's both timed 74% slower with two divs).
    var j = i + 1;
    while j < now.asm_last {
        let y = ctx.ir_values[j];
        if y.op == IR_UDIV || y.op == IR_UMOD {
            if y.op != x.op && y.a.past == x.a.past && y.b.past == x.b.past && y.bits == x.bits && y.read && !y.fused {
                now.asm_pair_value = j; now.asm_pair_register = if y.op == IR_UDIV { RAX } else { RDX };
            }
            break;
        }
        j++;
    }
}

// ---- B2.3: loads, stores, bounds checks (memory.goose) ----------------------

// Whether no store lies strictly between values j and k of the block.
fn no_store_between(j: i64, k: i64) -> bool {
    var q = j + 1;
    while q < k { if ctx.ir_values[q].op == IR_MSTORE { return false; } q++; }
    return true;
}
// B2.4: whether no store strictly between values j and k may write a byte
// of load j (one to other bytes of the same base does not).
fn no_aliasing_store_between(j: i64, k: i64) -> bool {
    let l = ctx.ir_values[j];
    var q = j + 1;
    while q < k {
        let z = ctx.ir_values[q];
        if z.op == IR_MSTORE && z.read && !disjoint_places(z, l) { return false; }
        q++;
    }
    return true;
}
fn same_place(x: IrValue, y: IrValue) -> bool { return x.a.past == y.a.past && x.b.past == y.b.past && x.constant == y.constant && x.index == y.index; }
fn fuse_memory(first: i64, last: i64) {
    var i = first;
    while i < last {
        let x = ctx.ir_values[i];
        let logic = x.op == IR_ADD || x.op == IR_SUB || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR;
        // A store of op(load of its place, y).
        if x.read && x.op == IR_MSTORE && x.c.past > 0 && x.bits >= 8 {
            let v = the_value(x.c); let y = ctx.ir_values[v];
            let rmw = y.op == IR_ADD || y.op == IR_SUB || y.op == IR_AND || y.op == IR_OR || y.op == IR_XOR;
            if rmw && y.readers == 1 && !y.fused && y.bits == x.bits && y.b.past > 0 {
                for k in 2 {
                    if k == 1 && y.op == IR_SUB { continue; }
                    let l = the_value(if k == 0 { y.a } else { y.b });
                    let z = ctx.ir_values[l];
                    if z.op == IR_MLOAD && z.readers == 1 && !z.fused && z.bits == x.bits && same_place(z, x) && no_aliasing_store_between(l, i) && !ctx.ir_values[v].fused {
                        // The other operand is read as a register at the
                        // store. A fused shift has none: its sum is a lea.
                        let other = ctx.ir_values[the_value(if k == 0 { y.b } else { y.a })];
                        if other.fused { continue; }
                        ctx.ir_values[l].fused = true; ctx.ir_values[v].fused = true;
                    }
                }
            }
        }
        i++;
    }
    // Then a load that op alone reads, where no store took it.
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        let logic = x.op == IR_ADD || x.op == IR_SUB || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR;
        if x.read && !x.fused && logic || (x.read && !x.fused && x.op == IR_MUL) {
            // B2.6: or a variable's load from its slot (IR_LOAD), as clang
            // reads a spilled word (crowd's add ecx, [rbp-44]); an element's
            // load first, which would otherwise take a register (ChaCha20's
            // block: its last additions, x[i] + state[i]).
            var done = false;
            for k in 4 {
                if done || ((k == 0 || k == 2) && x.op == IR_SUB) { continue; }
                let operand = if k == 0 || k == 2 { x.a } else { x.b };
                if operand.past == 0 { continue; }
                let l = the_value(operand);
                let z = ctx.ir_values[l];
                let vz = now.flow_vars + z.index;
                let slot_load = k >= 2 && z.op == IR_LOAD && vz >= 0 && vz < ctx.ir_vars.len && (ctx.ir_vars[vz].slot >= 0 || ctx.ir_vars[vz].stack_param >= 0) && no_keep_between(z.index, l, i);
                if ((k < 2 && z.op == IR_MLOAD) || slot_load) && z.readers == 1 && !z.fused && !z.boolean && (z.bits == 32 || z.bits == 64) && x86_width(x) == z.bits && no_store_between(l, i) && !load_between(l, i) {
                    // The other operand in a register (not a constant), and,
                    // where the operation commutes, read no later in the
                    // block: else the load is the result's register and the
                    // operation reads the other (chacha_state's quarter: mov
                    // r9d, [rdi+rsi*4]; add r9d, eax, as clang writes it,
                    // not a copy of eax and an add of memory).
                    let o = the_value(if k == 0 || k == 2 { x.b } else { x.a });
                    let other = ctx.ir_values[o];
                    if other.op != IR_CONST && !other.fused && (x.op == IR_SUB || !read_after(o, i, last)) { ctx.ir_values[l].fused = true; done = true; }
                }
            }
        }
        i++;
    }
}
// B2.6: whether no store of variable k (its block result, stored where it
// is computed) lies between its load l and instruction i.
fn no_keep_between(k: i64, l: ValueId, i: i64) -> bool {
    var j = (l as i64) + 1;
    while j < i {
        let y = ctx.ir_values[j];
        if y.op == IR_KEEP && y.index == k { return false; }
        j++;
    }
    return true;
}
// Whether a load the selection emits lies between load l and instruction i:
// a load fused into i would be issued after it (arrays' inner_get: words[i]
// fused into the second add, after the loads of n and tag, timed 10% slower
// in latency than clang's code, which loads words[i] among the first two).
fn load_between(l: ValueId, i: i64) -> bool {
    var j = (l as i64) + 1;
    while j < i {
        let y = ctx.ir_values[j];
        if y.read && y.op == IR_MLOAD && !y.fused { return true; }
        j++;
    }
    return false;
}
// Whether value v is read after instruction i, up to last.
fn read_after(v: ValueId, i: i64, last: i64) -> bool {
    var j = i + 1;
    while j <= last {
        let y = ctx.ir_values[j];
        if y.read && ((y.a.past > 0 && the_value(y.a) == v) || (y.b.past > 0 && the_value(y.b) == v) || (y.c.past > 0 && the_value(y.c) == v)) { return true; }
        j++;
    }
    return false;
}
// B2.4: where a frame area lies from rsp: past the outgoing arguments and
// the stack slots.
fn frame_offset(c: u64) -> i64 { return 8 * now.flow_out + 8 * now.flow_slots + (c as! i64); }
// The base register of load or store x and the displacement it adds: a frame
// area's address read only as such a base is rsp and its offset.
fn place_base(x: IrValue) -> i64 {
    let b = ctx.ir_values[the_value(x.a)];
    if b.op == IR_FRAME && b.fused { return RSP; }
    if b.op == IR_GLOBAL && b.fused { return GLOBALS_BASE; }
    if b.op == IR_LIT && b.fused { return LITS_BASE; }
    return b.home;
}
fn place_disp(x: IrValue) -> i64 {
    let b = ctx.ir_values[the_value(x.a)];
    if b.op == IR_FRAME && b.fused { return (x.constant as! i64) + frame_offset(b.constant); }
    if b.op == IR_GLOBAL && b.fused { return (x.constant as! i64) + (b.constant as! i64); }
    if b.op == IR_LIT && b.fused { return (x.constant as! i64) + (b.constant as! i64); }
    return x.constant as! i64;
}
// The address of load or store j at instruction i, its registers kept busy.
fn place_address_at(j: ValueId, i: i64) -> const u8[:] {
    let x = ctx.ir_values[j];
    let rb = place_base(x);
    if rb >= 0 && rb != RSP { now.asm_scratch |= 1 << rb; }
    var ri = -1;
    if x.b.past > 0 { ri = operand_register(the_value(x.b), i, 64); now.asm_scratch |= 1 << ri; }
    return address(rb, ri, x.index, place_disp(x));
}
// The register a load computes its value in at instruction i: the one its
// value would best be computed in where that is free or read last here, else
// the base's or the index's where read last here (a load reads its address
// before it writes), else a free one.
fn load_destination(i: i64, rb: i64, ri: i64) -> i64 {
    let x = ctx.ir_values[i];
    let hint = x.hint;
    if hint >= 0 && !(hint == RCX && now.asm_cl) && (register_free(hint, i) || ((hint == rb || hint == ri) && register_dies(hint, i)) || (register_dies(hint, i) && now.asm_scratch & (1 << hint) == 0)) { now.flow_used |= 1 << hint; return hint; }
    if rb >= 0 && rb != RSP && register_dies(rb, i) && !(rb == RCX && now.asm_cl) { return rb; }
    if ri >= 0 && register_dies(ri, i) && !(ri == RCX && now.asm_cl) { return ri; }
    return free_register(i);
}
// A place's address at instruction i: the base's register, the index's (a
// constant index was folded into the displacement), the scale and the
// displacement.
fn place_address(i: i64) -> const u8[:] {
    let x = ctx.ir_values[i];
    let rb = place_base(x);
    if rb >= 0 && rb != RSP { now.asm_scratch |= 1 << rb; }
    var ri = -1;
    if x.b.past > 0 { ri = operand_register(the_value(x.b), i, 64); now.asm_scratch |= 1 << ri; }
    return address(rb, ri, x.index, place_disp(x));
}
fn place_index_register(i: i64) -> i64 {
    let x = ctx.ir_values[i];
    if x.b.past == 0 { return -1; }
    return ctx.ir_values[the_value(x.b)].home;
}
// A load: movzx or movsx of a byte or a word (sign-extended to 64 bits where
// a conversion to 64 reads it), mov of a dword (or movsxd, likewise) or of a
// qword, as clang reads each width; what the register then holds is known.
fn select_mload(i: i64) {
    let x = ctx.ir_values[i];
    let addr = place_address(i);
    let d = load_destination(i, place_base(x), place_index_register(i));
    if x.bits == 8 || x.bits == 16 {
        let size = if x.bits == 8 { "byte " } else { "word " };
        if x.signed && !x.boolean {
            if x.wide { x86("movsx", str(x86_register(d, 64), ", ", size, addr)); set_bits(d, RegisterBits { sign32_from: x.bits, sign64_from: x.bits }); }
            else { x86("movsx", str(x86_register(d, 32), ", ", size, addr)); set_bits(d, RegisterBits { zero_from: 32, sign32_from: x.bits }); }
        } else { x86("movzx", str(x86_register(d, 32), ", ", size, addr)); set_bits(d, RegisterBits { zero_from: x.bits }); }
    } else if x.bits == 32 {
        if x.signed && x.wide { x86("movsxd", str(x86_register(d, 64), ", dword ", addr)); set_bits(d, RegisterBits { sign32_from: 32, sign64_from: 32 }); }
        else { x86("mov", str(x86_register(d, 32), ", ", addr)); set_bits(d, RegisterBits { zero_from: 32 }); }
    } else { x86("mov", str(x86_register(d, 64), ", ", addr)); set_bits(d, RegisterBits {}); }
    define(i, d);
}
// A store of the value's low bits, or of a constant an immediate of the
// width holds (a qword's sign-extended from 32 bits; any other through a
// free register).
fn select_mstore(i: i64) {
    let x = ctx.ir_values[i];
    let v = ctx.ir_values[the_value(x.c)];
    let addr = place_address(i);
    let size = if x.bits == 8 { "byte " } else if x.bits == 16 { "word " } else if x.bits == 32 { "dword " } else { "qword " };
    // A read-modify-write (fuse_memory): op of the place and the other
    // operand, an immediate where one of the width holds it.
    if v.fused && (v.op == IR_ADD || v.op == IR_SUB || v.op == IR_AND || v.op == IR_OR || v.op == IR_XOR) {
        let l = ctx.ir_values[the_value(v.a)];
        let other = if l.op == IR_MLOAD && l.fused { the_value(v.b) } else { the_value(v.a) };
        let y = ctx.ir_values[other];
        let logic = v.op == IR_AND || v.op == IR_OR || v.op == IR_XOR;
        if y.op == IR_CONST && y.home < 0 && (x.bits < 64 || immediate_fits(y.constant, 64)) {
            // A sum with 1 or -1 (a difference with -1 or 1) is inc or dec,
            // a byte shorter than add of an immediate, as clang writes it
            // (structs' mixed_set: clang's inc byte [rdi], 17 bytes, timed
            // 8% to 9% faster than our add byte [rdi], 1 from a start at 32;
            // even with inc).
            let one = wrapped(y.constant, x.bits, true) as! i64;
            if !logic && (one == 1 || one == -1) {
                let up = (v.op == IR_ADD) == (one == 1);
                x86(if up { "inc" } else { "dec" }, str(size, addr));
                return;
            }
            let c = if logic { y.constant & width_mask(x.bits) } else { wrapped(y.constant, x.bits, true) & width_mask(x.bits) };
            x86(x86_mnemonic(v.op), str(size, addr, ", ", if x.bits == 64 { str(y.constant as! i64) } else if logic { str(c) } else { str(wrapped(y.constant, x.bits, true) as! i64) }));
            return;
        }
        let r = operand_register(other, i, if x.bits == 64 { 64 } else { 32 });
        x86(x86_mnemonic(v.op), str(addr, ", ", x86_register(r, x.bits)));
        return;
    }
    if v.op == IR_CONST && v.home < 0 {
        let c = v.constant & width_mask(x.bits);
        if x.bits < 64 || immediate_fits(c, 64) {
            x86("mov", str(size, addr, ", ", if x.bits == 64 { str(c as! i64) } else { str(c) }));
            return;
        }
    }
    let r = operand_register(the_value(x.c), i, if x.bits == 64 { 64 } else { 32 });
    x86("mov", str(addr, ", ", x86_register(r, x.bits)));
}
// A frame area's address as a value (B2.4: a local array passed by
// reference): lea of rsp and its offset.
fn select_frame(i: i64) {
    let x = ctx.ir_values[i];
    var d = -1;
    let hint = x.hint;
    if hint >= 0 && !(hint == RCX && now.asm_cl) && register_free(hint, i) { d = hint; now.flow_used |= 1 << d; }
    if d < 0 { d = free_register(i); }
    lea(d, 64, RSP, -1, 1, frame_offset(x.constant));
    define(i, d);
}
// B3: gg_globals' address plus its constant, where something but a load or
// store of no index reads it (a callee's reference, a slice's data, an
// element's base): lea of it, RIP-relative.
fn select_global(i: i64) {
    let x = ctx.ir_values[i];
    var d = -1;
    let hint = x.hint;
    if hint >= 0 && !(hint == RCX && now.asm_cl) && register_free(hint, i) { d = hint; now.flow_used |= 1 << d; }
    if d < 0 { d = free_register(i); }
    lea(d, 64, GLOBALS_BASE, -1, 1, x.constant as! i64);
    define(i, d);
}
fn select_lit(i: i64) {
    let x = ctx.ir_values[i];
    var d = -1;
    let hint = x.hint;
    if hint >= 0 && !(hint == RCX && now.asm_cl) && register_free(hint, i) { d = hint; now.flow_used |= 1 << d; }
    if d < 0 { d = free_register(i); }
    lea(d, 64, LITS_BASE, -1, 1, x.constant as! i64);
    define(i, d);
}
// B3: the marker place_base gives a place of gg_globals addressed from rip.
const GLOBALS_BASE = -2;
const LITS_BASE = -3;
// A bounds check: cmp of the 64-bit index with the length, and a jump to the
// panic path where the index is not below it (jae), or for a slice's bound
// above it (ja), as the processor predicts never taken.
fn select_check(i: i64) {
    let x = ctx.ir_values[i];
    let a = ctx.ir_values[the_value(x.a)]; let b = ctx.ir_values[the_value(x.b)];
    let above = x.constant != 0;
    if b.op == IR_CONST && b.constant < 2147483648 {
        let ra = operand_register(the_value(x.a), i, 64);
        x86("cmp", str(x86_register(ra, 64), ", ", b.constant));
        panic_jump_to(if above { "a" } else { "ae" }, x.index);
        return;
    }
    if a.op == IR_CONST && a.constant < 2147483648 {
        // index >= len is len <= index; index > len is len < index.
        let rb = operand_register(the_value(x.b), i, 64);
        x86("cmp", str(x86_register(rb, 64), ", ", a.constant));
        panic_jump_to(if above { "b" } else { "be" }, x.index);
        return;
    }
    let ra = operand_register(the_value(x.a), i, 64);
    now.asm_scratch |= 1 << ra;
    let rb = operand_register(the_value(x.b), i, 64);
    x86("cmp", str(x86_register(ra, 64), ", ", x86_register(rb, 64)));
    panic_jump_to(if above { "a" } else { "ae" }, x.index);
}

// B2.4: a variable in a slot whose block's result is its value at the start
// plus a constant, read by nothing else but comparisons with 0 for == or !=
// fused into the branch: the slot added to in place (inc, dec or add of
// memory), the branch reading the flags it leaves (ChaCha20's count of
// double rounds: dec qword [rsp+16] and jne, as clang counts it, where a
// load, an add, a store and a jne did). The value's `index` names the
// variable.
fn fuse_slot_rmw(first: i64, last: i64) {
    var i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.op == IR_KEEP && x.read && exit_reg(x.index) < 0 && entry_reg(x.index) < 0 && ctx.ir_vars[now.flow_vars + x.index].slot >= 0 && (x.bits == 64 || x.bits == 32) {
            let v = the_value(x.a);
            let y = ctx.ir_values[v];
            if (y.op == IR_ADD || y.op == IR_SUB) && y.bits == x.bits && y.a.past > 0 && y.b.past > 0 && ctx.ir_values[the_value(y.b)].op == IR_CONST && immediate_fits(ctx.ir_values[the_value(y.b)].constant, 64) {
                let l = ctx.ir_values[the_value(y.a)];
                if l.op == IR_LOAD && l.index == x.index && l.readers == 1 {
                    // Every other reader a fused comparison of it with 0, == or !=.
                    var ok = true;
                    var j = first;
                    while j <= last {
                        let z = ctx.ir_values[j];
                        if j != i && z.read && ((z.a.past > 0 && the_value(z.a) == v) || (z.b.past > 0 && the_value(z.b) == v) || (z.c.past > 0 && the_value(z.c) == v)) {
                            let zero = z.b.past > 0 && ctx.ir_values[the_value(z.b)].op == IR_CONST && ctx.ir_values[the_value(z.b)].constant == 0 && the_value(z.a) == v;
                            if !((z.op == IR_EQ || z.op == IR_NE) && z.fused && zero) { ok = false; }
                        }
                        j++;
                    }
                    if ok {
                        ctx.ir_values[the_value(y.a)].fused = true;
                        ctx.ir_values[v].fused = true; ctx.ir_values[v].rmw = true; ctx.ir_values[v].index = x.index;
                    }
                }
            }
        }
        i++;
    }
}
// Whether value f is read, from first to last, only as the base of loads and
// stores.
// B3: whether value f (an IR_GLOBAL) is read only as the base of loads and
// stores of no index, fused into another instruction or not: RIP-relative
// addressing takes no index register.
fn global_base_only(f: i64, first: i64, last: i64) -> bool {
    var j = first;
    while j <= last {
        let y = ctx.ir_values[j];
        if y.read || y.fused {
            let fa = y.a.past > 0 && the_value(y.a) == f;
            let fb = y.b.past > 0 && the_value(y.b) == f;
            let fc = y.c.past > 0 && the_value(y.c) == f;
            if fb || fc || (fa && ((y.op != IR_MLOAD && y.op != IR_MSTORE) || y.b.past > 0)) { return false; }
        }
        j++;
    }
    return true;
}
fn frame_base_only(f: i64, first: i64, last: i64) -> bool {
    var j = first;
    while j <= last {
        let y = ctx.ir_values[j];
        if y.read && !y.fused {
            let fa = y.a.past > 0 && the_value(y.a) == f;
            let fb = y.b.past > 0 && the_value(y.b) == f;
            let fc = y.c.past > 0 && the_value(y.c) == f;
            if fb || fc || (fa && y.op != IR_MLOAD && y.op != IR_MSTORE) { return false; }
        }
        j++;
    }
    return true;
}
// The registers each value would best be computed in: a variable's value at
// the block's end in its variable's register, a returned value in rax, and
// back from those, as `hints` does from a function's result.
fn block_hints(first: i64, last: i64) {
    var i = first;
    while i <= last { ctx.ir_values[i].hint = -1; i++; }
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.op == IR_KEEP {
            let v = the_value(x.a); let y = ctx.ir_values[v];
            if y.op != IR_CONST && y.op != IR_GET && y.hint < 0 && exit_reg(x.index) >= 0 { ctx.ir_values[v].hint = exit_reg(x.index); }
        }
        // An argument's value in its register.
        if x.op == IR_ARG && x.index < 6 {
            let v = the_value(x.a); let y = ctx.ir_values[v];
            if y.op != IR_CONST && y.op != IR_GET && y.op != IR_RESULT && y.hint < 0 { ctx.ir_values[v].hint = argument_register(x.index); }
        }
        // A dividend in rax, where div reads it, and a divisor away from rax
        // and rdx, which div writes.
        if x.op == IR_UDIV || x.op == IR_UMOD {
            let p = the_value(x.a); let q = the_value(x.b);
            let a0 = ctx.ir_values[p]; let b0 = ctx.ir_values[q];
            if a0.op != IR_CONST && a0.op != IR_GET && a0.op != IR_RESULT && a0.op != IR_LOAD && a0.hint < 0 && a0.last_use == i { ctx.ir_values[p].hint = RAX; }
            if b0.op != IR_CONST && b0.op != IR_GET && b0.op != IR_RESULT && b0.hint < 0 { ctx.ir_values[q].hint = R11; }
        }
        i++;
    }
    let t = ctx.ir_values[last];
    if t.op == IR_RETURN && t.a.past > 0 && ctx.ir_values[the_value(t.a)].op != IR_GET && ctx.ir_values[the_value(t.a)].op != IR_CONST { ctx.ir_values[the_value(t.a)].hint = RAX; }
    if t.op == IR_RETURN && t.b.past > 0 && ctx.ir_values[the_value(t.b)].op != IR_GET && ctx.ir_values[the_value(t.b)].op != IR_CONST { ctx.ir_values[the_value(t.b)].hint = RDX; }
    i = last - 1;
    while i >= first {
        let x = ctx.ir_values[i];
        let computed = x.op != IR_CONST && x.op != IR_GET && x.op != IR_KEEP && x.op != IR_SELECT && !is_compare(x.op);
        if x.read && x.hint >= 0 && computed && x.a.past > 0 {
            let a = the_value(x.a);
            var pick = -1;
            let fixed_a = ctx.ir_values[a].op == IR_GET || ctx.ir_values[a].op == IR_CONST;
            if ctx.ir_values[a].last_use == i && !fixed_a && !ctx.ir_values[a].fused { pick = a; }
            let commutes = x.op == IR_ADD || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR;
            if commutes && x.b.past > 0 && (pick < 0 || now.asm_hint_rule > 0) {
                let b = the_value(x.b);
                if ctx.ir_values[b].last_use == i && ctx.ir_values[b].op != IR_GET && ctx.ir_values[b].op != IR_CONST && !ctx.ir_values[b].fused && (pick < 0 || now.asm_hint_rule == 2 || b > a) { pick = b; }
            }
            if pick >= 0 && ctx.ir_values[pick].hint < 0 { ctx.ir_values[pick].hint = x.hint; }
        }
        if x.read && x.hint >= 0 && x.op == IR_SELECT {
            let b = the_value(x.b);
            if ctx.ir_values[b].last_use == i && ctx.ir_values[b].op != IR_GET && ctx.ir_values[b].op != IR_CONST && ctx.ir_values[b].hint < 0 { ctx.ir_values[b].hint = x.hint; }
        }
        i--;
    }
}

// The moves at the end of a block, values first..last: each variable's value
// at the end into its register, where it is not there; a register free at
// the end for a cycle of them; false where there is none.
fn block_moves(first: i64, last: i64) {
    ctx.flow_moves.resize(0);
    var i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.op == IR_KEEP && exit_reg(x.index) >= 0 {
            let dst = exit_reg(x.index);
            let y = ctx.ir_values[the_value(x.a)];
            let width = if x.bits == 64 { 64 } else { 32 };
            if y.op == IR_CONST && y.home < 0 { ctx.flow_moves.push(FlowMove { dst: dst, src: -1, value: if width == 64 { y.constant } else { y.constant & 4294967295 }, width: width }); }
            else if y.spill >= 0 { ctx.flow_moves.push(FlowMove { dst: dst, src: -1, width: width, slot: y.spill }); }
            else if y.home != dst { ctx.flow_moves.push(FlowMove { dst: dst, src: y.home, width: width }); }
        }
        i++;
    }
}
// A value into memory: its register's low 32 bits, or 64, or a constant an
// immediate holds (sign-extended for 64 bits), else through a register
// none of `busy` holds.
fn store_value(address: const u8[:], v: ValueId, width: i64, busy: i64) {
    let y = ctx.ir_values[v];
    if y.op == IR_CONST && y.home < 0 {
        let c = if width == 64 { y.constant } else { y.constant & 4294967295 };
        if width == 32 { x86("mov", str("dword ", address, ", ", c)); return; }
        if immediate_fits(c, 64) { x86("mov", str("qword ", address, ", ", c as! i64)); return; }
        var r = -1;
        for q in [RAX, RCX, RDX, RSI, RDI, R8, R9, R10, R11] { if busy & (1 << q) == 0 && r < 0 { r = q; } }
        if r < 0 { now.asm_failed = true; return; }
        load_constant(c, r);
        x86("mov", str(address, ", ", x86_register(r, 64)));
        return;
    }
    // A spilled value still in its slot: load it, then store.
    if y.home < 0 && y.spill >= 0 {
        var r = -1;
        for q in [RAX, RCX, RDX, RSI, RDI, R8, R9, R10, R11] { if busy & (1 << q) == 0 && r < 0 { r = q; } }
        if r < 0 { now.asm_failed = true; return; }
        spill_load(r, y.spill, 64);
        x86("mov", str(address, ", ", x86_register(r, width)));
        return;
    }
    x86("mov", str(address, ", ", x86_register(y.home, width)));
}
// The registers a call block's moves and stores read or write: its results'
// and arguments' values, and the variables' and arguments' registers.
fn call_busy(first: i64, last: i64) -> i64 {
    var busy = block_busy(first, last);
    var i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.op == IR_ARG {
            let y = ctx.ir_values[the_value(x.a)];
            if y.home >= 0 { busy |= 1 << y.home; }
            if x.index < 6 { busy |= 1 << argument_register(x.index); }
        }
        i++;
    }
    return busy;
}
// The end of a block that calls: each variable that lives in memory and
// each argument past the sixth stored, then the moves of the variables'
// values and the arguments into their registers, then the call.
fn call_exit(b: i64, first: i64, last: i64) {
    let t = ctx.ir_values[last];
    let blk = ctx.ir_blocks[b];
    let busy = call_busy(first, last);
    block_moves(first, last);
    var i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.op == IR_ARG && x.index < 6 {
            let dst = argument_register(x.index);
            let y = ctx.ir_values[the_value(x.a)];
            let width = if x.bits == 64 { 64 } else { 32 };
            if y.op == IR_CONST && y.home < 0 { ctx.flow_moves.push(FlowMove { dst: dst, src: -1, value: if width == 64 { y.constant } else { y.constant & 4294967295 }, width: width }); }
            else if y.spill >= 0 { ctx.flow_moves.push(FlowMove { dst: dst, src: -1, width: width, slot: y.spill }); }
            else if y.home != dst { ctx.flow_moves.push(FlowMove { dst: dst, src: y.home, width: width }); }
        }
        i++;
    }
    emit_moves(busy);
    block_seen(first, last);
    let callee = t.index;
    // A tail call (B2.4): the epilogue, then a jump to the callee, which
    // returns to this function's caller (X86WP's wpS_jmpH).
    if tail_call(b, first, last) {
        if now.flow_frame > 0 { x86("add", str("rsp, ", now.flow_frame)); }
        for r in [RBP, R15, R14, R13, R12, RBX] { if now.flow_pushed & (1 << r) != 0 { x86("pop", x86_register(r, 64)); } }
        x86("jmp", function_symbol(callee as SpecId));
        return;
    }
    x86("call", callee_symbol(callee));
    for r in 16 { if r != RBX && r < R12 { ctx.asm_bits[r] = RegisterBits {}; } }
    emit_jump(b, blk.target);
}
// B2.4: whether the call ending block b is in tail position: of a goose
// function, every argument in a register, and the block after it returning
// the call's result as it is, of the bits both promise alike (64, fewer than
// 32, or a boolean; a 32-bit one a C callee need not leave zero-extended, as
// this function's result must be), or returning nothing.
fn tail_call(b: i64, first: i64, last: i64) -> bool {
    let t = ctx.ir_values[last];
    if t.index < 0 || now.flow_result_hidden >= 0 || now.flow_result_struct.past > 0 || now.flow_result_slice { return false; }
    if ctx.nodes[the_node(ctx.symbols[ctx.specializations[t.index as SpecId].symbol].decl)].flags & 2 != 0 { return false; }
    var i = first;
    while i < last { let x = ctx.ir_values[i]; if x.op == IR_ARG && x.index >= 6 { return false; } i++; }
    let k = ctx.ir_blocks[ctx.ir_blocks[b].target];
    if k.sfirst < 0 { return false; }
    let r = ctx.ir_values[k.slast];
    if r.op != IR_RETURN || r.b.past > 0 { return false; }
    var j = k.sfirst;
    while j < k.slast { let y = ctx.ir_values[j]; if y.op != IR_RESULT && y.op != IR_GET && y.op != IR_CONST { return false; } j++; }
    if r.a.past == 0 { return true; }
    let v = ctx.ir_values[the_value(r.a)];
    if v.op != IR_RESULT || v.index != 0 || v.bits != r.bits || v.signed != r.signed || v.boolean != now.flow_result_boolean { return false; }
    return v.bits == 64 || v.bits < 32 || v.boolean;
}
// Emits the pending moves as a parallel move: a move first where nothing
// still to move reads its destination, a cycle broken through a register
// none of the moves touches and nothing live holds (`busy`), the constants
// last.
fn emit_moves(busy: i64) {
    var left = 0;
    for m in ctx.flow_moves { if m.src >= 0 { left++; } }
    while left > 0 {
        var progress = false;
        for k in 0..ctx.flow_moves.len {
            let m = ctx.flow_moves[k];
            if m.done || m.src < 0 { continue; }
            var read = false;
            for j in 0..ctx.flow_moves.len { if j != k && !ctx.flow_moves[j].done && ctx.flow_moves[j].src == m.dst { read = true; } }
            if read { continue; }
            x86("mov", str(x86_register(m.dst, m.width), ", ", x86_register(m.src, m.width)));
            copied(m.dst, m.src, m.width);
            ctx.flow_moves[k].done = true; left--; progress = true;
        }
        if left > 0 && !progress {
            var taken = busy;
            for m in ctx.flow_moves { if m.src >= 0 { taken |= 1 << m.src; } taken |= 1 << m.dst; }
            var scratch = -1;
            for r in [RAX, RCX, RDX, RSI, RDI, R8, R9, R10, R11, RBX, R12, R13, R14, R15, RBP] { if (r != RBP || now.flow_rbp) && taken & (1 << r) == 0 && scratch < 0 { scratch = r; } }
            // B2.6: or, in spill mode, through a spill slot: one register of
            // the cycle stored, its moves made from the slot after the rest.
            if scratch < 0 && now.asm_spill {
                var c = 0;
                while c < ctx.flow_moves.len && (ctx.flow_moves[c].done || ctx.flow_moves[c].src < 0) { c++; }
                if c >= ctx.flow_moves.len { now.asm_failed = true; return; }
                let held = ctx.flow_moves[c].src;
                let s = spill_slot(held);
                for j in 0..ctx.flow_moves.len { if !ctx.flow_moves[j].done && ctx.flow_moves[j].src == held { ctx.flow_moves[j].src = -1; ctx.flow_moves[j].slot = s; left--; } }
                continue;
            }
            if scratch < 0 { now.asm_failed = true; return; }
            now.flow_used |= 1 << scratch;
            var k = 0;
            while ctx.flow_moves[k].done || ctx.flow_moves[k].src < 0 { k++; }
            let src = ctx.flow_moves[k].src;
            x86("mov", str(x86_register(scratch, 64), ", ", x86_register(src, 64)));
            copied(scratch, src, 64);
            for j in 0..ctx.flow_moves.len { if !ctx.flow_moves[j].done && ctx.flow_moves[j].src == src { ctx.flow_moves[j].src = scratch; } }
        }
    }
    for m in ctx.flow_moves { if m.src < 0 && m.slot >= 0 { spill_load(m.dst, m.slot, m.width); } }
    for m in ctx.flow_moves { if m.src < 0 && m.slot < 0 { load_constant(m.value, m.dst); } }
}

// Appends block b's code, values first..last (its terminator last), or in a
// dry run counts it: false where it needs more registers than there are.
// `entry`: the function's first block, where every parameter's register
// holds the argument as it arrived.
fn assemble_block(b: i64, first: i64, last: i64, entry: bool) -> bool {
    let fv = now.flow_vars;
    now.asm_first = first; now.asm_scratch = 0; now.asm_cl_value = -1; now.asm_cl_mask = 0;
    now.asm_last = last; now.asm_pair_value = -1; now.asm_pair_register = -1; now.asm_tested = -1;
    now.flags_from = -1; now.flags_logic = -1; now.flags_key = ""; now.flags_arith = -1;
    while ctx.slot_held.len < 16 { ctx.slot_held.push(-1); }
    for r in 16 { ctx.slot_held[r] = -1; }
    while ctx.reg_known.len < 16 { ctx.reg_known.push(false); ctx.reg_value.push(0); }
    for r in 16 { ctx.reg_known[r] = false; }
    // B2.5: a block a branch alone reaches makes its own places of its
    // variables at its start (flow_residency: the loop's exit stores one).
    loc_fixups(b);
    // B2.5: at the entry, a register argument whose variable lives in a slot
    // (entry_moves stored it there) is still in its register, unless the
    // entry's moves gave that register to another parameter: read from it,
    // not from the slot just stored (ChaCha20's block loaded its sixteen
    // words through the state pointer reloaded from its slot, a store
    // forwarded to a load before any of them could start).
    if entry {
        var moved = 0;
        for v in fv..ctx.ir_vars.len {
            let x = ctx.ir_vars[v];
            if x.parameter >= 0 && x.register >= 0 && (x.stack_param >= 0 || x.parameter >= 6 || argument_register(x.parameter) != x.register) { moved |= 1 << x.register; }
        }
        for v in fv..ctx.ir_vars.len {
            let x = ctx.ir_vars[v];
            if x.parameter >= 0 && x.parameter < 6 && x.register < 0 && x.slot >= 0 && moved & (1 << argument_register(x.parameter)) == 0 { ctx.slot_held[argument_register(x.parameter)] = v; }
        }
    }
    now.asm_hoist_register = -1; now.asm_hoist_until = MaybeValue {};
    for r in 16 { ctx.asm_bits[r] = RegisterBits {}; }
    ctx.spill_taken.resize(0);
    var i = first;
    while i <= last {
        ctx.ir_values[i].home = -1; ctx.ir_values[i].last_use = -1; ctx.ir_values[i].read = false; ctx.ir_values[i].spill = -1;
        ctx.ir_values[i].readers = 0; ctx.ir_values[i].fused = false; ctx.ir_values[i].wide = false; ctx.ir_values[i].extensions = 0; ctx.ir_values[i].demand = 0; ctx.ir_values[i].rmw = false;
        let rop = ctx.ir_values[i].op;
        if rop == IR_KEEP || rop == IR_ARG || rop == IR_EFFECT || i == last { ctx.ir_values[i].read = true; }
        i++;
    }
    // Back from the roots: which values are read, by how many readers, and
    // which may extend them.
    i = last;
    while i >= first {
        let x = ctx.ir_values[i];
        if x.read {
            for operand in [x.a, x.b, x.c] {
                if operand.past == 0 { continue; }
                ctx.ir_values[the_value(operand)].read = true;
                ctx.ir_values[the_value(operand)].readers++;
            }
            let widens = x.op == IR_CONVERT && x.bits > ctx.ir_values[the_value(x.a)].bits && x.demand > ctx.ir_values[the_value(x.a)].bits;
            if x.op == IR_CONVERT && x.bits == 64 && (widens || x.bits <= ctx.ir_values[the_value(x.a)].bits) { ctx.ir_values[the_value(x.a)].wide = true; }
            if widens || (x.op == IR_SHR && x.bits < 32) { ctx.ir_values[the_value(x.a)].extensions++; }
            demand_operands(i);
        }
        i--;
    }
    // The fusions of `assemble_function`: a shifted operand into its sum's
    // lea, a count into cl; and a comparison into the branch or the select
    // that alone reads it.
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.read && x.op == IR_ADD {
            for k in 2 {
                let s = the_value(if k == 0 { x.b } else { x.a });
                let o = ctx.ir_values[the_value(if k == 0 { x.a } else { x.b })];
                let y = ctx.ir_values[s];
                if y.op != IR_SHL || y.readers != 1 || ctx.ir_values[the_value(y.b)].op != IR_CONST || x86_width(y) != x86_width(x) || o.fused { continue; }
                let n = ctx.ir_values[the_value(y.b)].constant & ((y.bits - 1) as u64);
                if n < 1 || n > 3 || ctx.ir_values[the_value(y.a)].op == IR_CONST { continue; }
                if o.op == IR_CONST && (n == 1 || !displacement_fits(o.constant, x86_width(x))) { continue; }
                ctx.ir_values[s].fused = true;
                break;
            }
        }
        if x.read && (x.op == IR_SHL || x.op == IR_SHR || x.op == IR_ROTL || x.op == IR_ROTR) {
            let c = ctx.ir_values[the_value(x.b)];
            let offset = c.op == IR_ADD && ctx.ir_values[the_value(c.b)].op == IR_CONST;
            if (c.op == IR_NEG || offset) && c.readers == 1 && ctx.ir_values[the_value(c.a)].op != IR_CONST { ctx.ir_values[the_value(x.b)].fused = true; }
        }
        i++;
    }
    // B2.3: a load of 32 or 64 bits that one + - & | ^ * reads alone, as its
    // second operand (or either, where it commutes), is that instruction's
    // memory operand (first_last: mov and add of memory, as clang writes it);
    // and a store of + - & | ^ of a load of the same place and something
    // else, each read there alone, is the operation on memory (set_lo:
    // add dword [rdi+4], 1). Neither moves a load past a store.
    fuse_memory(first, last);
    // B2.4: a frame area's address read only as the base of loads and stores
    // is no register: they address it from rsp.
    i = first;
    while i <= last {
        if ctx.ir_values[i].op == IR_FRAME && ctx.ir_values[i].read { ctx.ir_values[i].fused = frame_base_only(i, first, last); }
        // B3: and gg_globals' address, read only as such a base where no
        // index goes with it, is no register either: `[rel gg_globals+n]`.
        if ctx.ir_values[i].op == IR_GLOBAL && ctx.ir_values[i].read { ctx.ir_values[i].fused = global_base_only(i, first, last); }
        if ctx.ir_values[i].op == IR_LIT && ctx.ir_values[i].read { ctx.ir_values[i].fused = global_base_only(i, first, last); }
        i++;
    }
    // A comparison every reader of which is a branch or a select (as its
    // condition) is compared again at each, rather than kept as a boolean.
    i = first;
    while i <= last {
        let x = ctx.ir_values[i];
        ctx.ir_values[i].selectors = 0;
        i++;
    }
    i = first;
    while i <= last {
        let x = ctx.ir_values[i];
        if x.read && x.op == IR_BRANCH { ctx.ir_values[the_value(x.a)].selectors++; }
        if x.read && x.op == IR_SELECT { ctx.ir_values[the_value(x.c)].selectors++; }
        i++;
    }
    i = first;
    while i <= last {
        let x = ctx.ir_values[i];
        if x.read && (x.op == IR_BRANCH || x.op == IR_SELECT) {
            let c = if x.op == IR_BRANCH { the_value(x.a) } else { the_value(x.c) };
            let y = ctx.ir_values[c];
            if is_compare(y.op) && y.readers == y.selectors {
                ctx.ir_values[c].fused = true;
                // (z & k) == 0 or != 0, the & read there alone: test z, k.
                let p = ctx.ir_values[the_value(y.a)]; let q = ctx.ir_values[the_value(y.b)];
                if (y.op == IR_EQ || y.op == IR_NE) && q.op == IR_CONST && q.constant == 0 && p.op == IR_AND && p.readers == 1 {
                    let za = ctx.ir_values[the_value(p.a)]; let zb = ctx.ir_values[the_value(p.b)];
                    // A fused load has no register: test needs both sides in
                    // registers or an immediate, so leave such an & unfused.
                    if !za.fused && !zb.fused {
                        let k = if zb.op == IR_CONST { zb } else { za };
                        if k.op != IR_CONST || p.bits < 64 || immediate_fits(k.constant, 64) { ctx.ir_values[the_value(y.a)].fused = true; }
                    }
                }
            }
        }
        i++;
    }
    fuse_slot_rmw(first, last);
    // The last instruction that reads each value: a fused value's operands
    // are read where the value is, and the block's results at its end.
    i = last;
    while i >= first {
        let x = ctx.ir_values[i];
        if x.read && !x.fused {
            // A root's value is read at the block's end, where it moves; a
            // division kept for its panic alone lives no longer than itself.
            if x.op == IR_EFFECT { i--; continue; }
            let at = if (x.op == IR_KEEP && exit_reg(x.index) >= 0) || (x.op == IR_ARG && x.index < 6) { last } else { i };
            for operand in [x.a, x.b, x.c] {
                if operand.past == 0 { continue; }
                let o = the_value(operand);
                if ctx.ir_values[o].fused {
                    let y = ctx.ir_values[o];
                    if y.a.past > 0 && ctx.ir_values[the_value(y.a)].last_use < 0 { ctx.ir_values[the_value(y.a)].last_use = at; }
                    if (is_compare(y.op) || y.op == IR_MLOAD || y.op == IR_ADD || y.op == IR_SUB || y.op == IR_AND || y.op == IR_OR || y.op == IR_XOR) && y.b.past > 0 && ctx.ir_values[the_value(y.b)].last_use < 0 { ctx.ir_values[the_value(y.b)].last_use = at; }
                    // A test's & fused into its comparison: its operands too.
                    if is_compare(y.op) && ctx.ir_values[the_value(y.a)].fused && ctx.ir_values[the_value(y.a)].op == IR_AND {
                        let z = ctx.ir_values[the_value(y.a)];
                        for inner in [z.a, z.b] { if ctx.ir_values[the_value(inner)].last_use < 0 { ctx.ir_values[the_value(inner)].last_use = at; } }
                    }
                }
                if ctx.ir_values[o].last_use < 0 || ((x.op == IR_KEEP || x.op == IR_ARG || x.op == IR_EFFECT) && ctx.ir_values[o].last_use < at) { ctx.ir_values[o].last_use = at; }
            }
        }
        i--;
    }
    block_hints(first, last);
    // Each variable's value at the start in its register; a parameter that
    // nothing assigns keeps what is known of its argument's bits.
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.op == IR_GET {
            let v = ctx.ir_vars[fv + x.index];
            let r = entry_reg(x.index);
            ctx.ir_values[i].home = r;
            if entry && v.parameter >= 0 { set_bits(r, argument_bits(v)); }
            else { set_bits(r, v.facts); }
            // B2.6: a hoisted constant's register holds it (load_constant's
            // lea of a constant near it).
            if v.hoisted && r >= 0 { known_constant(r, v.hoist_value); }
        }
        // A call's result, in rax: nothing is known above its bits (a C
        // callee need not extend a 32-bit result).
        if x.op == IR_RESULT { ctx.ir_values[i].home = if x.index == 0 { RAX } else { RDX }; set_bits(ctx.ir_values[i].home, RegisterBits {}); }
        i++;
    }
    // The first constant no immediate holds loaded first, as in
    // assemble_function: after the leaves, so that their registers are
    // seen taken.
    var leaves = first;
    while leaves < last && (ctx.ir_values[leaves].op == IR_GET || ctx.ir_values[leaves].op == IR_RESULT) { leaves++; }
    if now.asm_hoist {
        i = first;
        while i < last && now.asm_hoist_register < 0 {
            let x = ctx.ir_values[i];
            let binary = x.op == IR_ADD || x.op == IR_SUB || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR;
            // And a comparison of 64-bit values with such a constant: loaded
            // once for all the comparisons with it (compare's bk2_u64: a > c
            // and a != c, which clang and GCC compare with one register,
            // timed 3% to 6% slower with c and c + 1 loaded apart).
            let compares = is_compare(x.op) && x.a.past > 0 && ctx.ir_values[the_value(x.a)].bits == 64;
            if x.read && ((!x.fused && binary && x.bits == 64) || compares) {
                for operand in [x.a, x.b] {
                    let c = the_value(operand);
                    if ctx.ir_values[c].op == IR_CONST && !immediate_fits(ctx.ir_values[c].constant, 64) && now.asm_hoist_register < 0 {
                        let r = free_register(leaves);
                        load_constant(ctx.ir_values[c].constant, r);
                        ctx.ir_values[c].home = r;
                        now.asm_hoist_register = r; now.asm_hoist_until = some_value(c);
                    }
                }
            }
            i++;
        }
    }
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        now.asm_scratch = 0;
        at_value(i);
        // A variable in memory: stored where its value is computed.
        if x.op == IR_KEEP && exit_reg(x.index) < 0 && exit_mem(x.index) {
            let y = ctx.ir_values[the_value(x.a)];
            if y.rmw {
                // The variable's slot itself, added to (B2.4).
                let c = ctx.ir_values[the_value(y.b)];
                let k = if y.op == IR_SUB { wrapped(0 - c.constant, 64, true) as! i64 } else { wrapped(c.constant, 64, true) as! i64 };
                let size = if x.bits == 64 { "qword " } else { "dword " };
                if k == 1 || k == -1 { x86(if k == 1 { "inc" } else { "dec" }, str(size, variable_address(x.index))); }
                else { x86("add", str(size, variable_address(x.index), ", ", k)); }
                note_arith(the_value(x.a), if x.bits == 64 { 64 } else { 32 });
                for r in 16 { if ctx.slot_held[r] == fv + x.index { ctx.slot_held[r] = -1; } }
                i++; continue;
            }
            if !(y.op == IR_LOAD && y.index == x.index) {
                if y.spill >= 0 { reload_value(the_value(x.a), i, -1); }
                var busy = 0;
                var j = now.asm_first;
                while j < i { let z = ctx.ir_values[j]; if z.home >= 0 && z.last_use >= i { busy |= 1 << z.home; } j++; }
                store_value(variable_address(x.index), the_value(x.a), if x.bits == 64 { 64 } else { 32 }, busy);
                for r in 16 { if ctx.slot_held[r] == fv + x.index { ctx.slot_held[r] = -1; } }
                if y.op != IR_CONST && y.home >= 0 && y.home < 16 && (x.bits == 64 || x.bits == 32) { ctx.slot_held[y.home] = fv + x.index; }
            }
            i++; continue;
        }
        // A stack argument is stored where it is ready, so its register is
        // free after that: a MEMORY-class struct of many eightbytes does
        // not keep every word live until the call.
        if x.op == IR_ARG && x.index >= 6 {
            if ctx.spill_taken.len > 0 { reload_operands(i); }
            var busy = 0;
            var j = now.asm_first;
            while j < i { let z = ctx.ir_values[j]; if z.home >= 0 && z.last_use >= i { busy |= 1 << z.home; } j++; }
            store_value(outgoing_address(x.index), the_value(x.a), 64, busy);
            i++; continue;
        }
        if !x.read || x.fused || x.op == IR_CONST || x.op == IR_GET || x.op == IR_KEEP || x.op == IR_ARG || x.op == IR_EFFECT || x.op == IR_RESULT { i++; continue; }
        // B2.6: its operands back in registers where they are spilled.
        if ctx.spill_taken.len > 0 { reload_operands(i); }
        if i >= ctx.ir_values.len { break; }
        if x.op == IR_ADD || x.op == IR_SUB || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR { select_binary(i); }
        else if x.op == IR_NEG || x.op == IR_NOT { select_unary(i); }
        else if x.op == IR_SHL || x.op == IR_SHR { select_shift(i); }
        else if x.op == IR_ROTL || x.op == IR_ROTR { select_rotate(i); }
        else if x.op == IR_CONVERT { select_convert(i); }
        else if is_compare(x.op) { select_compare(i); }
        else if x.op == IR_SELECT { select_select(i); }
        else if (x.op == IR_UDIV || x.op == IR_UMOD) && i == now.asm_pair_value { define(i, now.asm_pair_register); now.asm_pair_value = -1; now.asm_pair_register = -1; }
        else if x.op == IR_UDIV || x.op == IR_UMOD { select_udiv(i); }
        else if x.op == IR_LOAD { select_load(i); }
        else if x.op == IR_MLOAD { select_mload(i); }
        else if x.op == IR_MSTORE { select_mstore(i); }
        else if x.op == IR_CHECK { select_check(i); }
        else if x.op == IR_FRAME { select_frame(i); }
        else if x.op == IR_GLOBAL { select_global(i); }
        else if x.op == IR_LIT { select_lit(i); }
        else { now.asm_failed = true; }
        i++;
    }
    if ctx.spill_taken.len > 0 { reload_for_exit(first, last); }
    block_exit(b, first, last);
    return !now.asm_failed;
}

// The registers live at a block's end: its results' and its variables'.
fn block_busy(first: i64, last: i64) -> i64 {
    var busy = 0;
    var i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.op == IR_KEEP {
            if exit_reg(x.index) >= 0 { busy |= 1 << exit_reg(x.index); }
            let y = ctx.ir_values[the_value(x.a)];
            if y.home >= 0 { busy |= 1 << y.home; }
        }
        i++;
    }
    return busy;
}
// A jump to block t from the end of block b, unless t follows b; where t
// only returns a variable or a constant, the return itself, as clang
// duplicates it (a jump to the epilogue where the function pushes).
fn emit_jump(b: i64, t: i64) {
    if flow_next(b) == t { now.flow_falls = true; return; }
    let k = ctx.ir_blocks[t];
    if k.sfirst >= 0 {
        let r = ctx.ir_values[k.slast];
        if r.op == IR_RETURN && r.b.past == 0 && r.a.past > 0 {
            let v = ctx.ir_values[the_value(r.a)];
            var only = k.slast - k.sfirst <= 2;
            var i = k.sfirst;
            while i < k.slast { let y = ctx.ir_values[i]; if y.op != IR_GET && y.op != IR_CONST { only = false; } i++; }
            if only && (v.op == IR_CONST || (v.op == IR_GET && loc_in(t, v.index) >= 0)) {
                if v.op == IR_CONST { load_constant(if r.bits <= 32 { v.constant & 4294967295 } else { v.constant }, RAX); }
                else {
                    let reg = loc_in(t, v.index);
                    if r.bits == 64 { if reg != RAX { x86("mov", str("rax, ", x86_register(reg, 64))); } }
                    else if reg != RAX || (r.bits == 32 && !zero_above(reg, 32, 64)) { x86("mov", str("eax, ", x86_register(reg, 32))); }
                }
                if !has_epilogue() { x86("ret", ""); } else { x86("jmp", ".Lret"); }
                return;
            }
        }
    }
    x86("jmp", block_label(t));
    ctx.ir_blocks[t].labeled = true;
}
// The end of block b: its results into their variables' registers, then
// its terminator.
fn block_exit(b: i64, first: i64, last: i64) {
    now.asm_scratch = 0;
    at_value(last);
    let t = ctx.ir_values[last];
    let blk = ctx.ir_blocks[b];
    now.flow_falls = false;
    if t.op == IR_RETURN && t.b.past > 0 {
        // A struct's two eightbytes in rax and rdx, as one parallel move.
        ctx.flow_moves.resize(0);
        for k in 2 {
            let v = ctx.ir_values[the_value(if k == 0 { t.a } else { t.b })];
            let dst = if k == 0 { RAX } else { RDX };
            if v.op == IR_CONST && v.home < 0 { ctx.flow_moves.push(FlowMove { dst: dst, src: -1, value: v.constant, width: 64 }); }
            else if v.home != dst { ctx.flow_moves.push(FlowMove { dst: dst, src: v.home, width: 64 }); }
        }
        emit_moves(0);
        if !has_epilogue() { x86("ret", ""); }
        else if flow_next(b) >= 0 { x86("jmp", ".Lret"); }
        else { now.flow_falls = true; }
        return;
    }
    if t.op == IR_RETURN && t.a.past == 0 {
        // No result.
        if !has_epilogue() { x86("ret", ""); }
        else if flow_next(b) >= 0 { x86("jmp", ".Lret"); }
        else { now.flow_falls = true; }
        return;
    }
    if t.op == IR_RETURN {
        // The result in rax as the convention has it, as assemble_function
        // leaves it; then the epilogue.
        let r = ctx.ir_values[the_value(t.a)];
        if r.op == IR_CONST { load_constant(if t.bits <= 32 { r.constant & 4294967295 } else { r.constant }, RAX); }
        else if t.bits == 64 { if r.home != RAX { x86("mov", str("rax, ", x86_register(r.home, 64))); } }
        else if r.home != RAX || (t.bits == 32 && !zero_above(r.home, 32, 64)) { x86("mov", str("eax, ", x86_register(r.home, 32))); }
        if !has_epilogue() { x86("ret", ""); }
        else if flow_next(b) >= 0 { x86("jmp", ".Lret"); }
        else { now.flow_falls = true; }
        return;
    }
    if t.op == IR_CALL { call_exit(b, first, last); return; }
    let busy = block_busy(first, last);
    block_moves(first, last);
    if t.op == IR_JUMP { emit_moves(busy); block_seen(first, last); emit_jump(b, blk.target); return; }
    // A branch: the comparison after the moves, beside its jcc, unless a
    // move overwrites a register it reads; a constant condition a jump.
    let c = ctx.ir_values[the_value(t.a)];
    if c.op == IR_CONST { emit_moves(busy); block_seen(first, last); emit_jump(b, if c.constant != 0 { blk.target } else { blk.other }); return; }
    // The registers the comparison reads: a fused comparison's operands',
    // and a fused test's operands' for an & fused into it.
    var reads = 0;
    if c.fused && is_compare(c.op) {
        for operand in [c.a, c.b] {
            let y = ctx.ir_values[the_value(operand)];
            if y.home >= 0 { reads |= 1 << y.home; }
            if y.fused && y.op == IR_AND {
                for inner in [y.a, y.b] { let z = ctx.ir_values[the_value(inner)]; if z.home >= 0 { reads |= 1 << z.home; } }
            }
        }
    } else if c.home >= 0 { reads |= 1 << c.home; }
    var clobbers = false;
    for m in ctx.flow_moves { if reads & (1 << m.dst) != 0 { clobbers = true; } }
    var cc = "";
    if clobbers {
        now.asm_scratch = busy;
        cc = emit_condition(the_value(t.a), last);
        now.flags_live = true;
        emit_moves(busy);
        now.flags_live = false;
    } else {
        emit_moves(busy);
        now.asm_scratch = busy;
        cc = emit_condition(the_value(t.a), last);
    }
    block_seen(first, last);
    let next = flow_next(b);
    now.asm_loop_test = (blk.target >= 0 && ctx.ir_blocks[blk.target].counted) || (blk.other >= 0 && ctx.ir_blocks[blk.other].counted);
    if next == blk.other { x86(save_text(str("j", cc)), block_label(blk.target)); now.asm_loop_test = false; ctx.ir_blocks[blk.target].labeled = true; now.flow_falls = true; return; }
    if next == blk.target { x86(save_text(str("j", inverse_code(cc))), block_label(blk.other)); now.asm_loop_test = false; ctx.ir_blocks[blk.other].labeled = true; now.flow_falls = true; return; }
    x86(save_text(str("j", cc)), block_label(blk.target));
    now.asm_loop_test = false;
    ctx.ir_blocks[blk.target].labeled = true;
    emit_jump(b, blk.other);
}

// What is known of an argument's register as it arrives: an 8- or 16-bit
// one extended to 32 bits as its type is, nothing above bit 31.
fn argument_bits(x: IrVariable) -> RegisterBits {
    // An argument on the stack is read from its bytes alone, as clang's and
    // GCC's callees read it (load_variable): an 8- or 16-bit one extended
    // to 32 bits as its type is, a 32-bit one zero-extended to 64.
    if x.stack_param >= 0 {
        if x.bits == 64 { return RegisterBits {}; }
        if x.signed && !x.boolean { return RegisterBits { sign32_from: x.bits, sign64_from: x.bits }; }
        if x.bits == 32 { return RegisterBits { zero_from: 32 }; }
        return RegisterBits { zero_from: x.bits };
    }
    if x.bits >= 32 { return RegisterBits {}; }
    if x.signed { return RegisterBits { sign32_from: x.bits }; }
    return RegisterBits { zero32_from: x.bits };
}
fn meet_bits(a: RegisterBits, b: RegisterBits) -> RegisterBits {
    return RegisterBits { zero_from: if a.zero_from > b.zero_from { a.zero_from } else { b.zero_from }, zero32_from: if a.zero32_from > b.zero32_from { a.zero32_from } else { b.zero32_from }, sign32_from: if a.sign32_from > b.sign32_from { a.sign32_from } else { b.sign32_from }, sign64_from: if a.sign64_from > b.sign64_from { a.sign64_from } else { b.sign64_from } };
}
fn same_bits(a: RegisterBits, b: RegisterBits) -> bool { return a.zero_from == b.zero_from && a.zero32_from == b.zero32_from && a.sign32_from == b.sign32_from && a.sign64_from == b.sign64_from; }
// In a measuring run, what a block's end leaves known of each variable's
// register, met into what is seen of the variable.
fn block_seen(first: i64, last: i64) {
    if !now.flow_measure { return; }
    var i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.op == IR_KEEP && exit_reg(x.index) >= 0 {
            let v = now.flow_vars + x.index;
            ctx.ir_vars[v].seen = meet_bits(ctx.ir_vars[v].seen, ctx.asm_bits[exit_reg(x.index)]);
        }
        i++;
    }
}

// The argument registers moved into the parameters' registers where they
// differ, at the function's entry, as a parallel move.
fn entry_moves() {
    let fv = now.flow_vars;
    ctx.flow_moves.resize(0);
    // A register argument whose variable lives in a slot of its own (no
    // register was free for it, or fewer were allowed): stored there first,
    // before the moves below overwrite the argument registers.
    for v in fv..ctx.ir_vars.len {
        let x = ctx.ir_vars[v];
        if x.parameter < 0 || x.parameter >= 6 || x.register >= 0 || x.slot < 0 { continue; }
        x86("mov", str(variable_address(v - fv), ", ", x86_register(argument_register(x.parameter), if x.bits == 64 { 64 } else { 32 })));
    }
    var busy = 0;
    for v in fv..ctx.ir_vars.len {
        let x = ctx.ir_vars[v];
        if x.parameter < 0 || x.register < 0 { continue; }
        busy |= 1 << x.register;
        if x.stack_param >= 0 { continue; }
        let r = argument_register(x.parameter);
        busy |= 1 << r;
        set_bits(r, argument_bits(x));
        if r != x.register { ctx.flow_moves.push(FlowMove { dst: x.register, src: r, width: 64 }); }
    }
    emit_moves(busy);
    // An argument on the stack that has a register: loaded into it.
    for v in fv..ctx.ir_vars.len {
        let x = ctx.ir_vars[v];
        if x.parameter < 0 || x.register < 0 || x.stack_param < 0 { continue; }
        load_variable(x.register, v);
    }
}
// B2.5: the moves, loads and stores at the start of block b that make its
// variables' places its own (loc_in) from those its one predecessor, a
// branch, leaves (loc_out): a store, where a register's variable goes to
// its slot (the loop's exit); a load, the other way.
fn loc_fixups(b: i64) {
    if ctx.flow_loc.len == 0 || ctx.ir_blocks[b].preds != 1 { return; }
    // Its one predecessor, which must branch: its place in the layout, one
    // past it (0 for none).
    let fo = now.flow_order; let fv = now.flow_vars;
    var pred = 0 as OrderEnd;
    for q in fo..ctx.flow_order.len { let c = ctx.ir_blocks[ctx.flow_order[q]]; if c.target == b || c.other == b { pred = (q + 1) as OrderEnd; } }
    if pred == 0 { return; }
    let p = ctx.flow_order[pred - 1];
    if ctx.ir_blocks[p].other < 0 { return; }
    for v in fv..ctx.ir_vars.len {
        if !live_into(b, v) { continue; }
        let k = v - fv;
        let from = loc_out(p, k); let to = loc_in(b, k);
        let x = ctx.ir_vars[v];
        let width = if x.bits == 64 { 64 } else { 32 };
        if from >= 0 && to < 0 && x.slot >= 0 { x86("mov", str(variable_address(k), ", ", x86_register(from, width))); }
        else if from < 0 && to >= 0 { load_variable(to, v); }
        else if from >= 0 && to >= 0 && from != to { x86("mov", str(x86_register(to, 64), ", ", x86_register(from, 64))); copied(to, from, 64); }
    }
}
// The callee-saved registers a function pushes, in the order it pushes them.
fn callee_saved(mask: i64) -> i64 {
    var m = 0;
    for r in [RBX, R12, R13, R14, R15, RBP] { if mask & (1 << r) != 0 { m |= 1 << r; } }
    return m;
}
// Each block's best of the variants, in dry runs: false where none fits.
// The µop cache's count so far (uop_cache_count), saved and restored around
// a block's dry runs.
struct UopState { offset: i64, fuses: bool, ways: i64, window0: i64, used0: i64, room0: i64, window16: i64, used16: i64, room16: i64, total: i64, jcc: i64, last: i64 }
fn uop_save() -> UopState {
    return UopState { offset: now.uop_offset, fuses: now.uop_fuses, ways: now.uop_ways, window0: now.uop_window0, used0: now.uop_used0, room0: now.uop_room0, window16: now.uop_window16, used16: now.uop_used16, room16: now.uop_room16, total: now.uop_total, jcc: now.uop_jcc, last: now.uop_last };
}
fn uop_restore(u: UopState) {
    now.uop_offset = u.offset; now.uop_fuses = u.fuses; now.uop_ways = u.ways; now.uop_window0 = u.window0; now.uop_used0 = u.used0; now.uop_room0 = u.room0;
    now.uop_window16 = u.window16; now.uop_used16 = u.used16; now.uop_room16 = u.room16; now.uop_total = u.total; now.uop_jcc = u.jcc; now.uop_last = u.last;
}
// Each block's best of the variants, in dry runs: false where none fits.
// The fewest instructions win, and of those (b2-memory) the code that keeps
// the µop cache fitting from both starts, then the fewest ways, then the
// fewest extensions in place: the count runs on from the blocks before,
// after the prologue as far as it is known (the pushes of the registers the
// variables take, the frame, the entry's moves), so that a jump or a ret
// that would end at a 32-byte boundary (compare's br_eq_i16, 16 bytes,
// timed 17% to 18% slower than GCC's code from a start at 16 or 48) loses
// to a variant as long that does not.
fn flow_choose(entry: i64) -> bool {
    let fo = now.flow_order; let fv = now.flow_vars;
    uop_cache_reset();
    now.asm_dry = true;
    var saved = 0;
    for v in fv..ctx.ir_vars.len { if ctx.ir_vars[v].register >= 0 { saved |= 1 << ctx.ir_vars[v].register; } }
    for r in [RBX, R12, R13, R14, R15, RBP] { if saved & (1 << r) != 0 { x86("push", x86_register(r, 64)); } }
    if now.flow_slots > 0 || now.flow_max_args > 6 || now.flow_area > 0 { x86("sub", "rsp, 8"); }
    for r in 16 { ctx.asm_bits[r] = RegisterBits {}; }
    entry_moves();
    now.asm_dry = false;
    var state = uop_save();
    for k in fo..ctx.flow_order.len {
        let b = ctx.flow_order[k];
        now.cur_block = b;
        // B2.5: a variant that does not fit sets now.flow_pressure (free_
        // register), which asks flow_assemble_tries to lower the function
        // again with fewer registers for variables; only where no variant of
        // the block fits (with the source's order competing, some always
        // fails: tests/b4/chacha_state's double_round, which the stack-slot
        // rule then kept in C, went through every retry and the compiler's
        // 2 GB of data stack).
        let pressure = now.flow_pressure;
        var best = -1; var fewest = 0; var least_inplace = 0; var best_cached = false; var least_ways = 0;
        var best_state = state;
        let extra = if cl_orders(ctx.ir_blocks[b].sfirst, ctx.ir_blocks[b].slast) { 96 } else { 0 };
        let tries = 144 + extra;
        // B2.4: where the block reads variables in stack slots, each variant
        // again with one load of each for all its readers (SHARE_LOADS).
        let passes = if block_slot_loads(b) { 2 } else { 1 };
        // B2.6: order 6's 48 too, in a loop's block of no memory operation.
        let listed = ctx.ir_blocks[b].depth > 0 && block_list_order(b) && now.asm_x & 4096 == 0;
        var best_model = 0;
        // (The bound a variable: goose v2026.6 took t >= tries + 48 for false
        // in the loop where it was tries + (if listed { 96 } else { 48 }).)
        var rounds = tries + 48;
        if listed { rounds = rounds + 48; }
        for pass in passes {
        for t in rounds {
            // Order 5's 48 (B2.4), the source's order, compete with the
            // others in a loop's blocks since B2.5 (before, only where no
            // other fitted, as still outside loops): in a loop of chains,
            // each value read soon after it is computed, the block's results
            // computed in their variables' registers, where the other orders,
            // each result's operands depth first, compute one before a value
            // its variable's register still holds is read (tests/b5/
            // crowded's roomy: two copies and two lea a turn). Outside loops
            // it gained nothing and lost one: tests/b4/slices' window, its
            // slice's base computed before its index check, 5% slower than
            // GCC's code in latency (B2.4's order: 1% faster).
            if t >= tries && best >= 0 && (now.asm_x & 1 != 0 || ctx.ir_blocks[b].depth == 0) { break; }
            let sources = tries + 48;
            var s0 = t;
            if t >= sources { s0 = LIST_ORDER + (t - sources); }
            else if t >= tries { s0 = SOURCE_ORDER + (t - tries); }
            // Shared loads first: of variants alike, theirs (each slot's
            // load first in the block).
            let share = passes == 2 && pass == 0;
            let strategy = s0 + (if share { SHARE_LOADS } else { 0 });
            now.opt_share_loads = share;
            // Dry before the schedule: scheduled_block reuses this block's
            // slots only then, so a main of many blocks does not keep a copy
            // of each of the ~144 strategies (kernels' main, 2 GB of stacks).
            now.asm_dry = true; now.asm_count = 0; now.asm_inplace = 0; now.asm_failed = false;
            let ret = scheduled_block(ctx.ir_blocks[b].sfirst, ctx.ir_blocks[b].slast, strategy_order(s0, 144), strategy_reverse(s0, 144));
            now.opt_share_loads = false;
            strategy_flags(s0, 144);
            uop_restore(state);
            if listed { model_reset(); now.model_on = true; }
            let fits = assemble_block(b, now.opt_first, ret, b == entry);
            now.model_on = false;
            if listed { now.model_end = model_estimate(); }
            now.asm_dry = false;
            let cached = uop_cache_fits();
            let better = now.asm_count < fewest || (now.asm_count == fewest && ((cached && !best_cached) || (cached == best_cached && (now.uop_total < least_ways || (now.uop_total == least_ways && now.asm_inplace < least_inplace)))));
            // B2.6: of variants alike, order 6's where the model has it done
            // sooner.
            let alike = now.asm_count == fewest && cached == best_cached && now.uop_total == least_ways && now.asm_inplace == least_inplace;
            let sooner = listed && s0 >= LIST_ORDER && alike && now.model_end < best_model;
            if fits && (best < 0 || better || sooner) { best = strategy; fewest = now.asm_count; least_inplace = now.asm_inplace; best_cached = cached; least_ways = now.uop_total; best_state = uop_save(); best_model = now.model_end; }
        }
        }
        if best < 0 { now.cur_block = -1; return false; }
        now.flow_pressure = pressure;
        ctx.ir_blocks[b].strategy = best;
        state = best_state;
    }
    now.cur_block = -1;
    return true;
}
// The chosen code of every block, in a dry run: false where it does not fit.
fn flow_dry_run(entry: i64) -> bool {
    let fo = now.flow_order;
    now.asm_dry = true;
    for r in 16 { ctx.asm_bits[r] = RegisterBits {}; }
    entry_moves();
    var ok = true;
    for k in fo..ctx.flow_order.len {
        let b = ctx.flow_order[k];
        now.cur_block = b;
        let strategy = ctx.ir_blocks[b].strategy % SHARE_LOADS;
        now.opt_share_loads = ctx.ir_blocks[b].strategy >= SHARE_LOADS;
        let ret = scheduled_block(ctx.ir_blocks[b].sfirst, ctx.ir_blocks[b].slast, strategy_order(strategy, 144), strategy_reverse(strategy, 144));
        now.opt_share_loads = false;
        strategy_flags(strategy, 144);
        now.asm_failed = false;
        let fits = assemble_block(b, now.opt_first, ret, b == entry);
        if !fits { ok = false; }
    }
    now.cur_block = -1;
    now.asm_dry = false; now.asm_eliminable = false;
    return ok;
}
// The specializations a function's body calls (no builtin), pushed on
// ctx.reach_calls.
recursive fn calls_of(part: MaybeNode) {
    if part.past == 0 { return; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_FUNCTION { return; }
    if x.tag == N_CALL && x.builtin == 0 && x.callee.past > 0 { ctx.reach_calls.push(the_spec(x.callee)); }
    calls_of(x.a); calls_of(x.b); calls_of(x.c);
    var e = x.first.past;
    while e > 0 { calls_of(some_node(ctx.edges[e - 1].value)); e = ctx.edges[e - 1].next.past; }
}
// Whether `from` can call `to`, directly or through others.
fn reaches(from: SpecId, to: SpecId) -> bool {
    ctx.reach_seen.resize(0);
    ctx.reach_seen.resize(ctx.specializations.len, false);
    ctx.reach_work.resize(0);
    ctx.reach_work.push(from);
    ctx.reach_seen[from] = true;
    while ctx.reach_work.len > 0 {
        let s = ctx.reach_work.pop();
        if s == to { return true; }
        ctx.reach_calls.resize(0);
        calls_of(ctx.specializations[s].body);
        for c in ctx.reach_calls { if !ctx.reach_seen[c] { ctx.reach_seen[c] = true; ctx.reach_work.push(c); } }
    }
    return false;
}
// Whether a division the optimizer left (in the blocks laid out) is by a
// constant (one not a power of two, which it would have made a shift) or
// of 8 or 16 bits.
fn flow_divides_by_constant() -> bool {
    let fo = now.flow_order;
    for k in fo..ctx.flow_order.len {
        let blk = ctx.ir_blocks[ctx.flow_order[k]];
        var i = blk.sfirst;
        while i <= blk.slast {
            let x = ctx.ir_values[i];
            if (x.op == IR_UDIV || x.op == IR_UMOD) && (ctx.ir_values[the_value(x.b)].op == IR_CONST || x.bits < 32) { return true; }
            i++;
        }
    }
    return false;
}
// B2.4: whether no loop is left in the function's code, after unrolling.
fn flow_loop_free() -> bool {
    let fo = now.flow_order;
    for k in fo..ctx.flow_order.len { if ctx.ir_blocks[ctx.flow_order[k]].header { return false; } }
    return true;
}
// B2.5: why the function's loops stay in C, or "" where they are those the
// gate shows at least as fast as the C compilers' code: loops over an
// integer range, none inside another, whose turns read and write no memory
// and no stack slot, branch only to go round again, call nothing, and carry
// a value through a recurrence the C compilers can neither close, sum in
// vectors nor strength-reduce: some variable they change other than by a
// constant whose new value is not its old one combined by + - ^ | & * with
// terms the loop does not carry (fnv's and mix's main, an ARX round,
// ChaCha20's rounds once in registers). Sums of the counter (closed forms),
// reductions (vectorized), loops over memory (vectorized or unrolled),
// loops whose exit depends on the data and crowded loops stay in C, as
// B2.1 to B2.4 timed them.
fn flow_loops_why() -> const u8[:] {
    // A crowded loop whose turns read and write slots little, as clang's
    // allocator leaves ChaCha20's rounds (flow_residency: four of 102
    // instructions and the count), may go; one more of slots stays in C.
    if (now.flow_slots > 0 || now.flow_spills > 0) && now.loop_slot_insns * 16 > now.loop_insns { return "eligibility: a loop with stack slots"; }
    var recurrence = false;
    var tests = 0;
    let fo = now.flow_order;
    for k in fo..ctx.flow_order.len {
        let b = ctx.flow_order[k];
        let blk = ctx.ir_blocks[b];
        if blk.header && !blk.counted { return "eligibility: a loop not over an integer range"; }
        if blk.header && blk.depth > 1 { return "eligibility: a loop inside another"; }
        if blk.depth == 0 { continue; }
        let t = ctx.ir_values[blk.slast];
        if t.op == IR_BRANCH { tests++; }
        if t.op == IR_CALL { return "eligibility: a call in a loop"; }
        var i = blk.sfirst;
        while i < blk.slast {
            let x = ctx.ir_values[i];
            // (A variable's loads from its slot, IR_LOAD, are the slots'
            // traffic, which the first test measures.)
            if x.op == IR_MLOAD || x.op == IR_MSTORE || x.op == IR_CHECK || x.op == IR_FRAME || x.op == IR_GLOBAL || x.op == IR_LIT || x.op == IR_UDIV || x.op == IR_UMOD { return "eligibility: a loop over memory or dividing"; }
            if x.op == IR_KEEP && loop_recurrence(x) { recurrence = true; }
            i++;
        }
    }
    // (B2.6: one test for each loop; a short loop unrolled is two loops, its
    // remainder's and its unrolled turns', flow_unrolled.)
    var headers = 0;
    for k in fo..ctx.flow_order.len { if ctx.ir_blocks[ctx.flow_order[k]].header { headers++; } }
    if tests > headers { return "eligibility: a loop that branches but to go round again"; }
    if !recurrence { return "eligibility: a loop of sums or reductions the C compilers close or vectorize"; }
    // And a loop of few instructions a turn moves only where it runs many
    // turns: the C compilers unroll a short loop, close an affine recurrence
    // of constant trips (countdown's big_const, h * 33 + 5 forty times: clang
    // folds it to one product, 20 times faster) and strength-reduce it, and
    // of the 27 loops of 5 to 14 instructions the first B2.5 gate timed, 19
    // were slower than clang's code (regs' fib_pair 3.5 times, countdown's
    // range_u32 8.6). Loops of 24 or more (roomy's 32, mix's 43, ChaCha20's
    // 102) and loops of 2^16 constant trips or more (fnv's main, 8
    // instructions, 2^26 trips) timed even or faster.
    // B2.6: a short loop unrolled (flow_unrolled) is one loop of its
    // remainder's and its unrolled turns' blocks, which moves where its
    // copies fold (its unrolled turns no more than twice its remainder's
    // instructions: an affine step, h * K + 1 eight times one imul and one
    // add), its trips unknown and its binding 32 or 64 bits wide: the gate
    // timed those even with clang's code or faster (countdown's range_u32
    // 0.95, regs' fib_pair 0.96, swap2 1.00), where those whose copies do
    // not fold, or of few or known trips, or narrow, were slower (countdown's
    // range_i64 1.07, big_const 2.6, loops' for_u16 1.12, for_i32 1.58).
    // Else it counts as a loop of its unrolled turns' instructions over the
    // factor.
    var loops = 0; var long_runs = true;
    var rem_insns = 0; var main_insns = 0; var unrolled = false; var composed = true; var factor = 1;
    for k in fo..ctx.flow_order.len {
        let blk = ctx.ir_blocks[ctx.flow_order[k]];
        if blk.unrolled == 1 { rem_insns += blk.insns; }
        if blk.unrolled == 2 { main_insns += blk.insns; }
        if blk.header && blk.unrolled == 2 {
            unrolled = true;
            if blk.factor > factor { factor = blk.factor; }
            if blk.trips >= 0 || blk.narrow { composed = false; }
        }
        if blk.header && blk.unrolled == 0 { loops++; if blk.trips < 65536 { long_runs = false; } }
    }
    var effective = now.loop_insns - rem_insns - main_insns;
    if unrolled {
        loops++;
        long_runs = false;
        if composed && rem_insns > 0 && main_insns <= 2 * rem_insns { effective += 24; }
        else if factor > 0 { effective += main_insns / factor; }
    }
    if effective < 24 * loops && !long_runs && now.asm_x & 2048 == 0 { return "eligibility: a loop of few instructions a turn and few turns, which the C compilers unroll or close"; }
    return "";
}
// Whether a variable kept by `keep` in a loop's block changes by a
// recurrence: not as a reduction (reduction_of).
fn loop_recurrence(keep: IrValue) -> bool { return !reduction_of(the_value(keep.a), keep.index, 0); }
// Whether value v is variable `index`'s value at its block's start combined
// by + - ^ | & * with terms of no variable the loop carries, or chosen by
// a select of such between such (a counter, a sum, a count of the turns a
// test holds: what the C compilers close or vectorize).
recursive fn reduction_of(v: ValueId, index: i64, depth: i64) -> bool { return reduction_by(v, index, depth, -1); }
// The same, every operation of the chain of one kind (+ and - alike), `op`
// once the first sets it (-1 before): (x ^ b) * k is no reduction.
recursive fn reduction_by(v: ValueId, index: i64, depth: i64, op: i64) -> bool {
    let y = ctx.ir_values[v];
    if depth > 16 { return false; }
    if y.op == IR_GET { return y.index == index; }
    if y.op == IR_SELECT && y.a.past > 0 && y.b.past > 0 && y.c.past > 0 {
        return !reads_carried(the_value(y.c), 0) && reduction_by(the_value(y.a), index, depth + 1, op) && reduction_by(the_value(y.b), index, depth + 1, op);
    }
    let reducing = y.op == IR_ADD || y.op == IR_SUB || y.op == IR_XOR || y.op == IR_OR || y.op == IR_AND || y.op == IR_MUL;
    if !reducing || y.a.past == 0 || y.b.past == 0 { return false; }
    let kind = if y.op == IR_SUB { IR_ADD } else { y.op };
    if op >= 0 && kind != op { return false; }
    if reduction_by(the_value(y.a), index, depth + 1, kind) && !reads_carried(the_value(y.b), 0) { return true; }
    return y.op != IR_SUB && reduction_by(the_value(y.b), index, depth + 1, kind) && !reads_carried(the_value(y.a), 0);
}
// Whether value v reads a variable at its block's start that some block of
// the loop changes (but a counter's).
recursive fn reads_carried(v: ValueId, depth: i64) -> bool {
    let x = ctx.ir_values[v];
    if depth > 24 { return true; }
    if x.op == IR_GET {
        // A variable no block of a loop keeps is the loop's constant.
        let fo = now.flow_order;
        for k in fo..ctx.flow_order.len {
            let blk = ctx.ir_blocks[ctx.flow_order[k]];
            if blk.depth == 0 { continue; }
            var i = blk.sfirst;
            while i < blk.slast {
                let y = ctx.ir_values[i];
                if y.op == IR_KEEP && y.index == x.index {
                    let z = ctx.ir_values[the_value(y.a)];
                    let counter = (z.op == IR_ADD || z.op == IR_SUB) && z.a.past > 0 && z.b.past > 0 && ctx.ir_values[the_value(z.a)].op == IR_GET && ctx.ir_values[the_value(z.a)].index == x.index && ctx.ir_values[the_value(z.b)].op == IR_CONST;
                    // A block keeps a variable it leaves as it came, too.
                    let unchanged = z.op == IR_GET && z.index == x.index;
                    if !counter && !unchanged { return true; }
                }
                i++;
            }
        }
        return false;
    }
    for o in [x.a, x.b, x.c] { if o.past > 0 && reads_carried(the_value(o), depth + 1) { return true; } }
    return false;
}
// Whether every call of function id's code is one its C keeps a call: to
// a function that can call id back. A runtime helper (signed / and %) the
// C inlines.
fn flow_calls_kept(id: SpecId) -> bool {
    if now.flow_helpers & ((1 << HELPER_DIV) | (1 << HELPER_MOD)) != 0 { return false; }
    // B2.4: a callee the C would inline, which this lowering did not (its
    // shape), keeps the function in C; one the C calls too (recursion, a big
    // function called from several places) does not.
    for c in ctx.flow_callees { if c_inlines(c) { return false; } }
    return true;
}
// Lowers function id with flow.goose and assembles it into the file at
// `path`: each block's best of 72 variants (assemble_program's 36, the
// block's results ordered either way), chosen block by block in dry runs,
// with what each variable's register holds at a block's start settled
// across the blocks; then the callee-saved registers its code uses, pushed
// on entry and popped by the one epilogue every return reaches. False
// where it stays in C.
// Where a block needs more registers than there are, the function is
// lowered again with a block after each binding, so that each binding's
// value is a variable, in a register or a stack slot.
fn flow_assemble(id: SpecId, path: const u8[:]) -> bool {
    // B2.4: a local array kept in variables that a use sends to the frame
    // (flow_sroa_fail) is lowered again from the start, with it there.
    // B2.6: and a loop's 64-bit constant to hoist (flow_wide_scan).
    ctx.flow_memory_syms.resize(0);
    ctx.flow_wides.resize(0);
    now.flow_no_residency = false;
    now.flow_call_branchy = false;
    var taken = false;
    var tries = 0;
    // One retry for each local array a use sends to the frame, and for the
    // loops' 64-bit constants: a main of the tests has eight such arrays.
    while tries < 64 {
        now.flow_sroa_retry = false; now.flow_why = ""; now.flow_varlimit = false;
        taken = flow_assemble_tries(id, path);
        if taken { break; }
        if now.flow_sroa_retry { tries++; continue; }
        // B3, --all: inlining the backend's helpers at every call can take
        // more variables than FLOW_VARIABLES; lower again calling those
        // callees.
        if now.flow_all && now.flow_varlimit && !now.flow_call_branchy {
            now.flow_call_branchy = true;
            tries++;
            continue;
        }
        break;
    }
    now.flow_call_branchy = false;
    return taken;
}
fn flow_assemble_tries(id: SpecId, path: const u8[:]) -> bool {
    now.flow_pressure = false; now.flow_budget = 14;
    now.flow_resident_failed = false; now.asm_spill = false;
    var taken = flow_assemble_once(id, path);
    // B2.5: the loop's places of its variables (flow_residency) did not fit.
    if !taken && now.flow_resident_failed && !now.flow_sroa_retry {
        now.flow_no_residency = true; now.flow_pressure = false;
        taken = flow_assemble_once(id, path);
    }
    if now.flow_sroa_retry { return false; }
    if taken || !now.flow_pressure { return taken; }
    // B2.6: a block did not fit. The function with 14, 13 or 12 registers
    // for its variables and spills inside its blocks (spill_victim), the
    // cheapest of those, against the ways below, which split blocks and
    // give the variables fewer registers until the blocks fit: whichever
    // costs less, its instructions weighted by their loops' depth.
    let mark = asm_mark();
    if now.asm_x & 256 != 0 { write_stderr(str("== ", ctx.tokens[ctx.symbols[ctx.specializations[id].symbol].token].text, "\n")); }
    var spill_budget = -1; var spill_cost = 0;
    for budget in [14, 13, 12] {
        now.asm_spill = true; now.flow_pressure = false; now.flow_budget = budget;
        let ok = flow_assemble_once(id, path);
        now.asm_spill = false;
        asm_unwind(mark);
        if now.flow_sroa_retry { return false; }
        if now.asm_x & 256 != 0 { write_stderr(str("spill budget ", budget, ": ", if ok { "ok" } else { "no" }, " cost ", now.flow_cost, " spills ", now.flow_spills, " slots ", now.flow_slots, "\n")); }
        if ok && (spill_budget < 0 || now.flow_cost < spill_cost) { spill_budget = budget; spill_cost = now.flow_cost; }
    }
    now.flow_pressure = true; now.flow_budget = 14;
    taken = flow_assemble_retries(id, path);
    if now.asm_x & 256 != 0 { write_stderr(str("old ways: ", if taken { "ok" } else { "no" }, " cost ", now.flow_cost, " budget ", now.flow_budget, "\n")); }
    if now.flow_sroa_retry { return false; }
    if spill_budget >= 0 && (!taken || spill_cost < now.flow_cost) {
        if taken { asm_unwind(mark); }
        now.asm_spill = true; now.flow_pressure = false; now.flow_budget = spill_budget;
        taken = flow_assemble_once(id, path);
        if now.asm_x & 256 != 0 { write_stderr(str("chosen: spill budget ", spill_budget, " ", if taken { "ok" } else { "no" }, " cost ", now.flow_cost, " slots ", now.flow_slots, "\n")); }
        now.asm_spill = false; now.flow_budget = 14;
    }
    return taken;
}
// The ways B2.2 to B2.4 made a function whose block did not fit fit: fewer
// registers for the variables, then a block after each inlined call
// statement, then after each binding and each assignment.
fn flow_assemble_retries(id: SpecId, path: const u8[:]) -> bool {
    var taken = false;
    // B2.4: fewer registers for the variables first, a block's values in
    // the rest, before any block is split (an inlined body's values were
    // all in one block).
    var b0 = 12;
    while !taken && now.flow_pressure && b0 >= 8 && !now.flow_sroa_retry && now.flow_new {
        now.flow_pressure = false; now.flow_budget = b0;
        taken = flow_assemble_once(id, path);
        b0 = b0 - 1;
    }
    // Then a block after each inlined call statement of the function's own.
    b0 = 14;
    while !taken && now.flow_pressure && b0 >= 8 && !now.flow_sroa_retry && now.flow_new {
        now.flow_pressure = false; now.flow_budget = b0; now.flow_split_inline = true;
        taken = flow_assemble_once(id, path);
        now.flow_split_inline = false;
        b0 = b0 - 1;
    }
    if taken { now.flow_budget = 14; return true; }
    if !now.flow_pressure { return false; }
    // Then a block after each binding, and fewer registers for variables,
    // until the blocks' values fit beside them.
    let split = now.flow_split;
    now.flow_split = true;
    var budget = 14;
    while !taken && now.flow_pressure && budget >= 4 && !now.flow_sroa_retry {
        now.flow_pressure = false; now.flow_budget = budget;
        taken = flow_assemble_once(id, path);
        budget = budget - 2;
    }
    // Then a block after each assignment as well (B2.3).
    budget = 14;
    while !taken && now.flow_pressure && budget >= 4 && !now.flow_sroa_retry {
        now.flow_pressure = false; now.flow_budget = budget; now.flow_split_assignments = true;
        taken = flow_assemble_once(id, path);
        budget = budget - 2;
    }
    now.flow_split = split; now.flow_budget = 14; now.flow_split_assignments = false;
    return taken;
}
// B2.6: where the candidates so far end, to drop the candidate of a
// lowering that another replaces (flow_assemble_tries); its text stays in
// ctx.asm_text, which only the candidates' ranges of are written.
struct AsmMark { candidates: i64, callees: i64, islands: i64 }
fn asm_mark() -> AsmMark { return AsmMark { candidates: ctx.asm_candidates.len, callees: ctx.asm_callees.len, islands: ctx.asm_islands.len }; }
fn asm_unwind(m: AsmMark) {
    let nc = m.candidates; let ne = m.callees; let ni = m.islands;
    if nc >= 0 && nc <= ctx.asm_candidates.len { ctx.asm_candidates.resize(nc); }
    if ne >= 0 && ne <= ctx.asm_callees.len { ctx.asm_callees.resize(ne); }
    if ni >= 0 && ni <= ctx.asm_islands.len { ctx.asm_islands.resize(ni); }
}
fn flow_assemble_once(id: SpecId, path: const u8[:]) -> bool {
    now.sched_on = false; now.sched_block = -1; now.sched_base = -1; now.sched_at = 0;
    let lowered = flow_function(id);
    now.ir_pos = 0;
    if !lowered { return false; }
    flow_constants();
    flow_analyze();
    // B2.6: the loops' 64-bit constants in registers (flow.goose's FlowWide):
    // one not hoisted yet lowers the function again.
    let scanned = flow_wide_scan();
    if scanned { flow_live(); }
    if now.flow_sroa_retry { return false; }
    var fo = now.flow_order; let fv = now.flow_vars;
    let cl = flow_needs_cl();
    let colored = flow_color(cl);
    if !colored { return false; }
    flow_wide_used();
    // B2.5: a crowded loop's variables at its blocks' edges (flow_residency).
    let planned = flow_residency();
    if now.asm_x & 4 != 0 { flow_dump(ctx.tokens[ctx.symbols[ctx.specializations[id].symbol].token].text); }
    while ctx.asm_bits.len < 16 { ctx.asm_bits.push(RegisterBits {}); }
    now.asm_cl = cl; now.flow_mode = true; now.flow_pushed = 0; now.flow_frame = 0;
    now.flow_out = if now.flow_max_args > 6 { now.flow_max_args - 6 } else { 0 };
    let entry = now.flow_blocks;
    for k in fo..ctx.flow_order.len {
        let b = ctx.flow_order[k];
        now.cur_block = b;
        let r = optimize_block(b);
        ctx.ir_blocks[b].sfirst = now.opt_first; ctx.ir_blocks[b].slast = r;
    }
    now.cur_block = -1;
    // A branch whose condition the optimizer folded is a jump, and what only
    // its other edge reached is dropped from the layout.
    var folded = false;
    for k in fo..ctx.flow_order.len {
        let b = ctx.flow_order[k];
        let t = ctx.ir_values[ctx.ir_blocks[b].slast];
        if t.op == IR_BRANCH && ctx.ir_values[the_value(t.a)].op == IR_CONST {
            if ctx.ir_values[the_value(t.a)].constant == 0 { ctx.ir_blocks[b].target = ctx.ir_blocks[b].other; }
            ctx.ir_blocks[b].other = -1;
            ctx.ir_values[ctx.ir_blocks[b].slast].op = IR_JUMP;
            ctx.ir_values[ctx.ir_blocks[b].slast].a = MaybeValue {};
            folded = true;
        }
    }
    if folded { flow_relayout(); fo = now.flow_order; }
    // What each variable's register holds at the start of a block it comes
    // into: assumed of all at first, then weakened to what the code chosen
    // leaves at each block's end (and the arguments as they arrive), until
    // the code chosen leaves what it assumed.
    for v in fv..ctx.ir_vars.len {
        ctx.ir_vars[v].defined = ctx.ir_vars[v].parameter >= 0;
        ctx.ir_vars[v].facts = RegisterBits {};
    }
    for k in fo..ctx.flow_order.len {
        let blk = ctx.ir_blocks[ctx.flow_order[k]];
        for v in fv..ctx.ir_vars.len { if vs_has(blk.defs, v) && vs_has(blk.live_out, v) { ctx.ir_vars[v].defined = true; } }
    }
    for v in fv..ctx.ir_vars.len {
        if ctx.ir_vars[v].defined { ctx.ir_vars[v].facts = RegisterBits { zero_from: 0, zero32_from: 0, sign32_from: 1, sign64_from: 1 }; }
    }
    var ok = true;
    var round = 0;
    var settled = false;
    while ok && !settled {
        ok = flow_choose(entry);
        if !ok { break; }
        for v in fv..ctx.ir_vars.len {
            let x = ctx.ir_vars[v];
            ctx.ir_vars[v].seen = if x.parameter >= 0 { argument_bits(x) } else { RegisterBits { zero_from: 0, zero32_from: 0, sign32_from: 1, sign64_from: 1 } };
        }
        now.flow_measure = true;
        ok = flow_dry_run(entry);
        now.flow_measure = false;
        settled = true;
        for v in fv..ctx.ir_vars.len {
            if !ctx.ir_vars[v].defined { continue; }
            let f = meet_bits(ctx.ir_vars[v].facts, ctx.ir_vars[v].seen);
            if !same_bits(f, ctx.ir_vars[v].facts) { ctx.ir_vars[v].facts = f; settled = false; }
        }
        round++;
        if !settled && round >= 6 {
            // Nothing assumed, then, as at first in a block of B1.
            for v in fv..ctx.ir_vars.len { ctx.ir_vars[v].facts = RegisterBits {}; }
            ok = flow_choose(entry);
            settled = true;
        }
    }
    // Where the blocks do not fit with the loop's places, flow_assemble_tries
    // lowers it again with every variable in its own.
    if !ok && planned { now.flow_resident_failed = true; ctx.flow_loc.resize(0); }
    if !ok { flow_why("its blocks do not fit the registers"); now.flow_mode = false; return false; }
    // The registers the chosen code writes.
    now.flow_used = 0;
    for v in fv..ctx.ir_vars.len { if ctx.ir_vars[v].register >= 0 { now.flow_used |= 1 << ctx.ir_vars[v].register; } }
    now.flow_setcc = 0; now.flow_branches = 0; now.flow_loop_tests = 0; now.flow_cmovs = 0; now.flow_panics = 0; now.flow_panic_kinds = 0;
    now.loop_insns = 0; now.loop_slot_insns = 0; now.flow_counting = true;
    now.flow_spills = 0; now.flow_cost = 0;
    let fb = now.flow_blocks;
    for q in fb..ctx.ir_blocks.len { ctx.ir_blocks[q].insns = 0; }
    let measured = flow_dry_run(entry);
    now.flow_counting = false;
    if !measured { now.flow_mode = false; return false; }
    // (The pushes and pops of the registers the callee saves count too.)
    for r in [RBX, R12, R13, R14, R15, RBP] { if now.flow_used & (1 << r) != 0 { now.flow_cost += 2; } }
    let panics = now.flow_panics;
    let kinds = now.flow_panic_kinds;
    // The eligibility rule's second part: a function that keeps two or more
    // comparisons as values (setcc) stays in C. The C compilers combine such
    // booleans in byte registers (setl cl; setl al; and al, cl), which this
    // backend does not write, and its zeroing costs it two instructions to
    // their five, 17% on the i7-8700 (README).
    if now.flow_setcc >= 2 && !now.flow_all { flow_why_rule("eligibility: two setcc"); now.flow_mode = false; return false; }
    // The first part: a function with a loop left after unrolling stays in
    // C (the C compilers close, vectorize or unroll most loops, and win:
    // README). B2.4 timed the loops it takes beyond those (--all), and they
    // lose too: ChaCha20's rounds, which neither compiler vectorizes or
    // unrolls, 4% slower than clang's code (3% faster than GCC's), the whole
    // program 2% to 3.5% slower than clang's; tests/b5/crowded's roomy,
    // eleven words in registers, 7% and 12% slower than clang's and GCC's;
    // its crowd 16% and blake_rounds 4% to 6% slower than clang's (README).
    // B2.5: but the loops flow_loops_why lets through, which the gate times
    // at least as fast as the C compilers' code (README); `admitted` where
    // the function has loops and they are those.
    let loop_why = if flow_loop_free() { "" } else { flow_loops_why() };
    let admitted = !flow_loop_free() && loop_why.len == 0;
    if !now.flow_all && loop_why.len > 0 { flow_why_rule(loop_why); now.flow_mode = false; return false; }
    // And the third: a function whose code keeps a conditional branch, the
    // ifs that are not selects, stays in C. Its branches meet the C
    // compilers' layout and their choice of a branch or a cmov, which the
    // backend's do not match yet: three of tests/b2's five such functions
    // timed slower than clang's or GCC's code (README).
    if now.flow_branches > 0 && !now.flow_all { flow_why_rule("eligibility: a conditional branch"); now.flow_mode = false; return false; }
    // And the fourth: a function whose code has three or more cmov stays in
    // C. A long chain of selects pays every arm and every cmov on each call,
    // where the C compilers keep some of the tests as branches, which the
    // gate's inputs let the processor predict: five of tests/b2's seven such
    // functions timed slower than clang's or GCC's code, and none of the
    // 202 with one cmov or none (README).
    if now.flow_cmovs >= 3 && !now.flow_all { flow_why_rule("eligibility: three cmov"); now.flow_mode = false; return false; }
    // And B2.2's: a function that calls a goose function its C version would
    // inline, or the runtime (a signed / or %), stays in C: the C compilers
    // inline a static callee that is small or called once, and a call from
    // assembly cannot be inlined. A call to a function that can call this
    // one back (recursion) is a call in the C too. (README.)
    let kept = flow_calls_kept(id);
    if !now.flow_all && !kept { flow_why_rule("eligibility: a call the C inlines"); now.flow_mode = false; return false; }
    // And a division by a constant other than a power of two stays in C: the
    // C compilers multiply by its reciprocal, a few cycles, where div takes
    // some 26; and so does one of 8 or 16 bits, which clang divides with
    // div of 8 or 16 bits, some 3 cycles sooner than div of 32 (and which no
    // X86WP rule steps yet). (README.)
    if !now.flow_all && flow_divides_by_constant() { flow_why_rule("eligibility: a division by a constant or of 8 or 16 bits"); now.flow_mode = false; return false; }
    // And a function some of whose variables live in stack slots: the C
    // compilers' allocators spill better, or not at all (README).
    // B2.5: but a crowded loop the loop rule lets through, its slots' traffic
    // little (flow_residency: clang's spills of ChaCha20's rounds).
    // B2.6: and spills inside a block, likewise.
    if !now.flow_all && (now.flow_slots > 0 || now.flow_spills > 0) && !admitted { flow_why_rule("eligibility: stack slots"); now.flow_mode = false; return false; }
    // And one that reads a declared argument from the stack (a seventh or
    // later): the C compilers read it within the instruction that uses it
    // (an add, a cmp of memory), which the backend's forms do not, and
    // calls' seven, nine and ten timed 5% to 12% slower than their C
    // (README).
    if !now.flow_all && now.flow_stack_args { flow_why_rule("eligibility: an argument on the stack"); now.flow_mode = false; return false; }
    // B2.4: and one with a constant local array in the frame, which the C
    // compilers read from .rodata (memory.goose's mem_bind_array).
    if !now.flow_all && now.flow_rodata { flow_why_rule("eligibility: a constant local array, which the C reads from .rodata"); now.flow_mode = false; return false; }
    // And one with a loop this lowering unrolled (flow.goose's flow_for and
    // flow_for_each): the C compilers unroll it too, then fold it to a
    // closed form, vectorize it or fold its loads into its operations: of
    // the nine such functions of the tests, five timed slower than clang's
    // code (kernels' const_trip 3.2 times, memloops' reverse8 1.8, loops'
    // for_const 1.26, tests/b5's copy_sum 1.16 and dot4 1.12) and none
    // faster.
    // B2.5: but one whose loop the loop rule lets through, which is where its
    // time goes (ChaCha20's block, its last 16 additions a loop unrolled).
    if !now.flow_all && now.flow_unrolled && !admitted { flow_why_rule("eligibility: an unrolled loop"); now.flow_mode = false; return false; }
    // And one that inlines a callee with an 8- or 16-bit parameter or result
    // (inline.goose's flow_inline): the C compilers fold the conversions at
    // the call into the callee's arithmetic. Of the twelve such functions of
    // the tests, the first final runs timed five slower than clang's or
    // GCC's code (calls' nested_args 1.20 and 1.17, call_ten 1.08 and 1.06,
    // call_six 1.08 against GCC, narrow_results 1.17 against GCC, inline's
    // order 1.10 against clang) and none faster than both.
    if !now.flow_all && now.flow_narrow_inline { flow_why_rule("eligibility: an inlined callee of 8- or 16-bit parameters or result"); now.flow_mode = false; return false; }
    now.flow_pushed = callee_saved(now.flow_used);
    // The frame: the slots of the variables in memory and the stack
    // arguments of the calls, rsp 16-byte aligned at each call.
    now.flow_out = if now.flow_max_args > 6 { now.flow_max_args - 6 } else { 0 };
    now.flow_frame = 8 * (now.flow_slots + now.flow_out) + now.flow_area + 8 * now.flow_spills;
    // (The spill slots the measuring run took; the code written takes no
    // more, or it stays in C: its frame would be short.)
    let framed_spills = now.flow_spills;
    if now.flow_calls > 0 && (8 + 8 * pushed_count() + now.flow_frame) % 16 != 0 { now.flow_frame = now.flow_frame + 8; }
    // The file.
    let start = ctx.asm_text.len;
    let spec = ctx.specializations[id];
    let name = function_symbol(id);
    let token = ctx.tokens[ctx.symbols[spec.symbol].token];
    format(ctx.asm_text, "; goose-goose: ", token.text, "(");
    // Each parameter's type as the tests' harnesses read it: an integer's,
    // bool, &N for a reference to N bytes, [:]N for a slice of N-byte
    // elements, {N} for a struct of N bytes (B2.3).
    var comma = false;
    var e = ctx.nodes[spec.parameters].first.past;
    while e > 0 {
        let pty = symbol_type(the_symbol(ctx.nodes[ctx.edges[e - 1].value].symbol));
        if comma { format(ctx.asm_text, ", "); } comma = true;
        format(ctx.asm_text, header_type(pty));
        e = ctx.edges[e - 1].next.past;
    }
    let result_name = if now.flow_result_stacked { header_type(the_type(spec.result)) } else if now.flow_result_slice { header_type(the_type(spec.result)) } else if now.flow_result_struct.past > 0 { header_type(the_type(now.flow_result_struct)) } else if now.flow_result_void { "void" } else if now.flow_result_boolean { "bool" } else { type_name(now.flow_result_bits, now.flow_result_signed) };
    format(ctx.asm_text, ") -> ", result_name, ", line ", token.line, ", specialization ", id, "\n");
    format(ctx.asm_text, "section .text\nglobal ", name, "\n");
    // The functions it calls, but itself.
    var called: i64[>..<] = [];
    for k in fo..ctx.flow_order.len {
        let t = ctx.ir_values[ctx.ir_blocks[ctx.flow_order[k]].slast];
        if t.op != IR_CALL || t.index == id { continue; }
        var seen = false;
        for c in called { if c == t.index { seen = true; } }
        if !seen { called.push(t.index); }
    }
    for k in [HELPER_DIVISION_BY_ZERO, HELPER_INDEX, HELPER_SLICE] { if kinds & (1 << k) != 0 { called.push(-1 - k); } }
    for c in called { format(ctx.asm_text, "extern ", callee_symbol(c), "\n"); }
    // B3: the C's gg_globals, the data symbol of the global variables.
    if now.flow_globals { format(ctx.asm_text, "extern gg_globals\n"); }
    if now.flow_lits { format(ctx.asm_text, "extern gg_asm_lits\n"); }
    format(ctx.asm_text, name, ":\n");
    uop_cache_reset();
    now.asm_pos_written = -1; now.asm_pos = src_pos(ctx.symbols[spec.symbol].token);
    for r in [RBX, R12, R13, R14, R15, RBP] { if now.flow_pushed & (1 << r) != 0 { x86("push", x86_register(r, 64)); } }
    if now.flow_frame > 0 { x86("sub", str("rsp, ", now.flow_frame)); }
    for r in 16 { ctx.asm_bits[r] = RegisterBits {}; }
    entry_moves();
    now.flow_falls = true;
    for k in fo..ctx.flow_order.len {
        let b = ctx.flow_order[k];
        // A block no jump names and the one before does not fall into (every
        // jump to it became the return it holds) is no code.
        if !ctx.ir_blocks[b].labeled && !now.flow_falls { continue; }
        if ctx.ir_blocks[b].labeled { format(ctx.asm_text, block_label(b), ":\n"); }
        now.cur_block = b;
        let strategy = ctx.ir_blocks[b].strategy % SHARE_LOADS;
        now.opt_share_loads = ctx.ir_blocks[b].strategy >= SHARE_LOADS;
        let ret = scheduled_block(ctx.ir_blocks[b].sfirst, ctx.ir_blocks[b].slast, strategy_order(strategy, 144), strategy_reverse(strategy, 144));
        now.opt_share_loads = false;
        strategy_flags(strategy, 144);
        now.asm_failed = false;
        let fits = assemble_block(b, now.opt_first, ret, b == entry);
        if !fits { ok = false; }
    }
    if now.flow_spills > framed_spills { ok = false; }
    now.cur_block = -1;
    now.asm_eliminable = false;
    if has_epilogue() {
        // The ret after the pops, padded before the epilogue where it would
        // end at a multiple of 16 bytes (ret_padding).
        var length = 1;
        if now.flow_frame > 0 { length += instruction_bytes("add", save_text(str("rsp, ", now.flow_frame))); }
        for r in [RBP, R15, R14, R13, R12, RBX] { if now.flow_pushed & (1 << r) != 0 { length += if r >= 8 { 2 } else { 1 }; } }
        if (now.uop_offset + length) % 16 == 0 { uop_cache_count("nop", ""); format(ctx.asm_text, "\tnop\n"); }
        now.asm_epilogue = true;
        format(ctx.asm_text, ".Lret:\n");
        if now.flow_frame > 0 { x86("add", str("rsp, ", now.flow_frame)); }
        for r in [RBP, R15, R14, R13, R12, RBX] { if now.flow_pushed & (1 << r) != 0 { x86("pop", x86_register(r, 64)); } }
        x86("ret", "");
        now.asm_epilogue = false;
    }
    // The panic paths, of a zero divisor and (B2.3) of an index or a
    // slice's bounds: the runtime's gg_fail with its message, from a 16-byte
    // aligned stack; it does not return.
    // The panic paths start at a multiple of 16 bytes from the function's
    // start (dead filler before them), so that no call of theirs shares a
    // 32-byte window with the code that runs, from a start at 0 or at 16 (a
    // call crossing a boundary keeps its window out of the µop cache: the
    // JCC erratum; arrays' get8, eleven bytes, its panic's call across the
    // boundary from a start at 16).
    if kinds != 0 { now.uop_cold = true; panic_padding(); }
    for k in [HELPER_DIVISION_BY_ZERO, HELPER_INDEX, HELPER_SLICE] {
        if kinds & (1 << k) == 0 { continue; }
        format(ctx.asm_text, panic_label(k), ":\n");
        if (8 + 8 * pushed_count() + now.flow_frame) % 16 != 0 { x86("sub", "rsp, 8"); }
        x86("call", helper_name(k));
    }
    now.uop_cold = false;
    now.flow_mode = false; now.asm_cl = false;
    if !ok { return false; }
    // The callees that stay in C are defined with external linkage, and the
    // runtime's helpers the code calls are defined beside the runtime.
    // A candidate (B2.4): its file is written, and the callees that stay in
    // C and the runtime's helpers it calls are defined for it, only where
    // the callers rule keeps it in assembly (assemble_program).
    asm_candidate(id, path, start, now.flow_helpers | kinds);
    return true;
}
