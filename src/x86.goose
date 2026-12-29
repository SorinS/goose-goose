// x86-64 System V code for lowered functions, written as NASM text in the
// form Graken's asm_text_nasm reads: `section .text`, `global`, the label,
// the instructions and `ret`, destination first, only forms Doppio's
// allowed-instruction list marks `allowed`, no stack frame and no memory.
// Nothing is spelled the way nasm (and goose-asm) would assemble as another
// instruction than the text says: `imul` with an immediate takes three
// operands, `mov r64, n` is only written for an n that 32 bits cannot hold
// zero-extended, and `movsxd rax, eax`, which nasm writes as cdqe, is not
// written at all. Arguments arrive in rdi, rsi, rdx, rcx and r8, the result
// leaves in rax, and only the registers the caller saves hold values. A
// function that needs more registers stays in C.
//
// What a register holds for a value: a 64-bit value fills it. An 8- or
// 16-bit value is kept sign- or zero-extended to 64 bits as its type is
// signed or not; its operations are done in 32 bits (& | ^ ~ of a signed one
// in 64), and a result that can leave that form is extended again. A 32-bit
// value is the low half, and the upper half is undefined unless something
// needs it: SysV leaves an argument's undefined, as clang does nothing to
// it, while any operation that writes a 32-bit register writes zeros there.
// It is extended only where a conversion to 64 bits needs the upper half to
// be what C's conversion gives (zeros for an unsigned value, copies of the
// sign for a signed one) and it is not known to be, and as the result,
// which leaves rax zero-extended, the proofs' contract.
const RAX = 0;
const RCX = 1;
const RDX = 2;
const RSI = 6;
const RDI = 7;
const R8 = 8;
const R9 = 9;
const R10 = 10;
const R11 = 11;
// What a register holds above a value of fewer than 64 bits: anything,
// zeros, or copies of the value's top bit.
const EXT_ANY = 0;
const EXT_ZERO = 1;
const EXT_SIGN = 2;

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
fn argument_register(index: i64) -> i64 {
    if index == 0 { return RDI; }
    if index == 1 { return RSI; }
    if index == 2 { return RDX; }
    if index == 3 { return RCX; }
    return R8;
}
fn x86(mnemonic: const u8[:], operands: const u8[:]) {
    if operands.len == 0 { format(ctx.asm_text, "\t", mnemonic, "\n"); return; }
    format(ctx.asm_text, "\t", mnemonic, "\t", operands, "\n");
}
fn type_name(bits: i64, signed: bool) -> const u8[:] { return save_text(str(if signed { "i" } else { "u" }, bits)); }

// The value whose register holds v: v, or for a conversion that leaves the
// register as it is, its operand's.
fn holder(v: ValueId) -> ValueId { return the_value(ctx.ir_values[v].same); }
// The extension a value's type keeps it in.
fn typed_ext(x: IrValue) -> i64 { return if x.signed { EXT_SIGN } else { EXT_ZERO }; }
// Whether the register of a value `source` holds it converted to `to`'s
// type, as the model keeps values: any 32-bit type, whose upper half may be
// anything; a 64-bit type where `source` is extended as its own type is,
// which is C's conversion; and for an 8- or 16-bit type, a wider one where
// only an unsigned value widens to a signed one, and the same type.
fn same_register(source: IrValue, to: IrValue) -> bool {
    if to.bits == 32 { return true; }
    if to.bits == 64 { return source.bits == 64 || source.ext == typed_ext(source); }
    if to.bits > source.bits { return !source.signed || to.signed; }
    return to.bits == source.bits && to.signed == source.signed;
}
// Whether register r is free at instruction i: no value defined before i
// and read at i or later is in it, and no constant loaded for i.
fn register_free(r: i64, i: i64) -> bool {
    if now.asm_scratch & (1 << r) != 0 { return false; }
    var j = now.asm_first;
    while j < i {
        let x = ctx.ir_values[j];
        if x.home == r && x.last_use >= i { return false; }
        j++;
    }
    return true;
}
// A free register at instruction i: rax first, rcx only where no shift
// needs cl. None fails the function, which then stays in C.
fn free_register(i: i64) -> i64 {
    for r in [RAX, RDX, RSI, RDI, R8, R9, R10, R11, RCX] {
        if r == RCX && now.asm_cl { continue; }
        if register_free(r, i) { return r; }
    }
    now.asm_failed = true;
    return RAX;
}
// Loads a constant with the shortest form that holds it: a 32-bit
// destination for one of 32 bits, which zeroes the upper half (nasm writes
// `mov r64, n` for such an n as that), and otherwise `mov r64, n`, which
// nasm writes with a sign-extended 32-bit field where n fits one and with
// the 64-bit field (movabsq) where it does not.
fn load_constant(value: u64, r: i64) {
    if value <= 4294967295 { x86("mov", str(x86_register(r, 32), ", ", value)); }
    else { x86("mov", str(x86_register(r, 64), ", ", value as! i64)); }
}
// The register an operand is in at instruction i: its holder's, or for a
// constant one it is loaded into for i alone.
fn operand_register(v: ValueId, i: i64) -> i64 {
    let x = ctx.ir_values[v];
    if x.op == IR_CONST {
        let r = free_register(i);
        load_constant(x.constant, r);
        now.asm_scratch |= 1 << r;
        return r;
    }
    return ctx.ir_values[holder(v)].home;
}
// Whether nothing reads the operand's register after instruction i.
fn dies(v: ValueId, i: i64) -> bool {
    if ctx.ir_values[v].op == IR_CONST { return true; }
    return ctx.ir_values[holder(v)].last_use == i;
}
// Where instruction i, an operation `width` bits wide, computes from
// operand a in place: a's register if nothing reads it later, or a copy of
// it in a free register, of the bits the operation reads.
fn in_place(a: ValueId, ra: i64, i: i64, width: i64) -> i64 {
    if dies(a, i) { return ra; }
    let d = free_register(i);
    x86("mov", str(x86_register(d, width), ", ", x86_register(ra, width)));
    return d;
}
// The low `bits` of register s, extended as the type is, into register d at
// instruction i, or into another free register where d and s are both rax
// and the extension is movsxd's (cdqe to nasm). Returns the register.
fn extend(i: i64, s: i64, d: i64, bits: i64, signed: bool) -> i64 {
    let from = x86_register(s, bits);
    if bits == 64 { if s != d { x86("mov", str(x86_register(d, 64), ", ", from)); } return d; }
    if bits == 32 && signed {
        var e = d;
        if s == RAX && d == RAX { now.asm_scratch |= 1 << RAX; e = free_register(i); }
        x86("movsxd", str(x86_register(e, 64), ", ", from));
        return e;
    }
    if bits == 32 { x86("mov", str(x86_register(d, 32), ", ", from)); return d; }
    x86(if signed { "movsx" } else { "movzx" }, str(x86_register(d, if signed { 64 } else { 32 }), ", ", from));
    return d;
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

// The width an operation is done in, and whether its result needs extending
// again: + - * << and unary - in 32 bits leave garbage above an 8- or 16-bit
// result, while & | ^ keep either extension (in 64 bits for a signed value)
// and ~ keeps it where it is done in 64. A 32-bit value's operations are
// done in 32 bits, whatever its upper half holds.
fn x86_width(x: IrValue) -> i64 {
    if x.bits == 64 { return 64; }
    if x.bits < 32 && x.signed && (x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR || x.op == IR_NOT) { return 64; }
    return 32;
}
fn rewidens(x: IrValue) -> bool {
    if x.bits >= 32 { return false; }
    return x.op == IR_ADD || x.op == IR_SUB || x.op == IR_MUL || x.op == IR_SHL || x.op == IR_NEG;
}
fn x86_mnemonic(op: i64) -> const u8[:] {
    if op == IR_ADD { return "add"; }
    if op == IR_SUB { return "sub"; }
    if op == IR_MUL { return "imul"; }
    if op == IR_AND { return "and"; }
    if op == IR_OR { return "or"; }
    return "xor";
}
// The result of instruction i is in register d.
fn define(i: i64, d: i64) {
    let x = ctx.ir_values[i];
    var r = d;
    if rewidens(x) { r = extend(i, d, d, x.bits, x.signed); }
    ctx.ir_values[i].home = r;
}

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
    let right = ctx.ir_values[b];
    if right.op == IR_CONST && immediate_fits(right.constant, width) {
        let ra = operand_register(a, i);
        if x.op == IR_MUL {
            let d = if dies(a, i) { ra } else { free_register(i) };
            x86(mnemonic, str(x86_register(d, width), ", ", x86_register(ra, width), ", ", immediate(right, width)));
            define(i, d); return;
        }
        let d = in_place(a, ra, i, width);
        x86(mnemonic, str(x86_register(d, width), ", ", immediate(right, width)));
        define(i, d); return;
    }
    let ra = operand_register(a, i); let rb = operand_register(b, i);
    if !dies(a, i) && commutes && dies(b, i) {
        x86(mnemonic, str(x86_register(rb, width), ", ", x86_register(ra, width)));
        define(i, rb); return;
    }
    let d = in_place(a, ra, i, width);
    x86(mnemonic, str(x86_register(d, width), ", ", x86_register(rb, width)));
    define(i, d);
}
// - and ~ in place. ~ of an unsigned 8- or 16-bit value flips its bits
// alone, so that its upper ones stay zero.
fn select_unary(i: i64) {
    let x = ctx.ir_values[i];
    let a = the_value(x.a);
    let width = x86_width(x);
    let d = in_place(a, operand_register(a, i), i, width);
    if x.op == IR_NEG { x86("neg", x86_register(d, width)); }
    else if x.bits < 32 && !x.signed { x86("xor", str(x86_register(d, 32), ", ", ((1 as u64) << x.bits) - 1)); }
    else { x86("not", x86_register(d, width)); }
    define(i, d);
}
// << and >>, the count taken modulo the width. A constant count is masked
// here. Any other goes to cl, which x86 masks to 5 bits for 8-, 16- and
// 32-bit shifts and to 6 for 64-bit ones, so an 8- or 16-bit count is
// masked first. A signed 8- or 16-bit >> is done in 64 bits on the extended
// value, where it keeps the extension.
fn select_shift(i: i64) {
    let x = ctx.ir_values[i];
    let a = the_value(x.a); let b = the_value(x.b);
    let count = ctx.ir_values[b];
    let name = if x.op == IR_SHL { "shl" } else if x.signed { "sar" } else { "shr" };
    let width = if x.bits == 64 || (x.bits < 32 && x.op == IR_SHR && x.signed) { 64 } else { 32 };
    if count.op == IR_CONST {
        let d = in_place(a, operand_register(a, i), i, width);
        x86(name, str(x86_register(d, width), ", ", count.constant & ((x.bits - 1) as u64)));
        define(i, d); return;
    }
    x86("mov", str("ecx, ", x86_register(operand_register(b, i), 32)));
    if x.bits < 32 { x86("and", str("ecx, ", x.bits - 1)); }
    let d = in_place(a, operand_register(a, i), i, width);
    x86(name, str(x86_register(d, width), ", cl"));
    define(i, d);
}
// A conversion that changes the register, into a's register or a free one:
// to 64 bits, a 32-bit value extended as its own type is (C's conversion);
// to 32 bits, the low half, with zeros above it; to 8 or 16 bits, the low
// bits extended as the new type is.
fn select_convert(i: i64) {
    let x = ctx.ir_values[i];
    let a = the_value(x.a);
    let source = ctx.ir_values[a];
    let ra = operand_register(a, i);
    let d = if dies(a, i) { ra } else { free_register(i) };
    var r = d;
    if x.bits == 64 { r = extend(i, ra, d, source.bits, source.signed); }
    else if x.bits == 32 { r = extend(i, ra, d, 32, false); }
    else { r = extend(i, ra, d, x.bits, x.signed); }
    ctx.ir_values[i].home = r;
}

// Appends the code of a lowered function, values first..last, to asm_text:
// false where it needs more registers than the caller saves.
fn assemble_function(id: SpecId, first: i64, last: i64) -> bool {
    now.asm_first = first; now.asm_scratch = 0; now.asm_failed = false; now.asm_cl = false;
    // Which register holds each value, and what it holds above a value of
    // fewer than 64 bits: a 32-bit argument's upper half is undefined, any
    // other 32-bit value's zero, as the operation that writes it leaves it,
    // and an 8- or 16-bit value is extended as its type is. Then, back from
    // the return, which values are read, the last instruction that reads
    // each register, and whether a shift needs cl.
    var i = first;
    var parameters = 0;
    while i <= last {
        let x = ctx.ir_values[i];
        ctx.ir_values[i].same = some_value(i as ValueId); ctx.ir_values[i].home = -1; ctx.ir_values[i].last_use = -1; ctx.ir_values[i].read = false;
        var ext = if x.bits == 32 && x.op != IR_CONST { EXT_ZERO } else { typed_ext(x) };
        if x.op == IR_PARAM {
            parameters++;
            if x.bits == 32 { ext = EXT_ANY; }
        }
        if x.op == IR_CONVERT {
            let source = ctx.ir_values[the_value(x.a)];
            if source.op != IR_CONST && same_register(source, x) {
                ctx.ir_values[i].same = source.same;
                if x.bits == 32 { ext = if source.bits == 64 { EXT_ANY } else { source.ext }; }
            }
        }
        ctx.ir_values[i].ext = ext;
        i++;
    }
    ctx.ir_values[last].read = true;
    i = last;
    while i >= first {
        let x = ctx.ir_values[i];
        if x.read {
            if (x.op == IR_SHL || x.op == IR_SHR) && ctx.ir_values[the_value(x.b)].op != IR_CONST { now.asm_cl = true; }
            for operand in [x.a, x.b] {
                if operand.past == 0 { continue; }
                ctx.ir_values[the_value(operand)].read = true;
                let h = holder(the_value(operand));
                if ctx.ir_values[h].last_use < 0 { ctx.ir_values[h].last_use = i; }
            }
        }
        i--;
    }
    let spec = ctx.specializations[id];
    let name = save_text(str("gg_function_", id));
    let token = ctx.tokens[ctx.symbols[spec.symbol].token];
    format(ctx.asm_text, "; goose-goose: ", token.text, "(");
    for p in parameters {
        let x = ctx.ir_values[first + p];
        if p > 0 { format(ctx.asm_text, ", "); }
        format(ctx.asm_text, type_name(x.bits, x.signed));
    }
    format(ctx.asm_text, ") -> ", type_name(ctx.ir_values[last].bits, ctx.ir_values[last].signed), ", line ", token.line, ", specialization ", id, "\n");
    format(ctx.asm_text, "section .text\nglobal ", name, "\n", name, ":\n");
    // Each 8- or 16-bit argument used is extended as its type is, where it
    // arrives; one in rcx moves where a shift needs cl.
    i = first;
    while i < first + parameters {
        if ctx.ir_values[i].last_use >= 0 { ctx.ir_values[i].home = argument_register(ctx.ir_values[i].index); }
        i++;
    }
    i = first;
    while i < first + parameters {
        let x = ctx.ir_values[i];
        if x.last_use >= 0 {
            if x.home == RCX && now.asm_cl {
                let d = free_register(first + parameters);
                if x.bits == 32 { x86("mov", str(x86_register(d, 32), ", ecx")); ctx.ir_values[i].home = d; }
                else { ctx.ir_values[i].home = extend(first + parameters, RCX, d, x.bits, x.signed); }
            } else if x.bits < 32 { extend(first + parameters, x.home, x.home, x.bits, x.signed); }
        }
        i++;
    }
    // Nothing is computed that nothing reads: none of these operations traps.
    i = first + parameters;
    while i < last {
        let x = ctx.ir_values[i];
        now.asm_scratch = 0;
        if !x.read { i++; continue; }
        if x.op == IR_ADD || x.op == IR_SUB || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR { select_binary(i); }
        else if x.op == IR_NEG || x.op == IR_NOT { select_unary(i); }
        else if x.op == IR_SHL || x.op == IR_SHR { select_shift(i); }
        else if x.op == IR_CONVERT && holder(i as ValueId) == i as ValueId { select_convert(i); }
        i++;
    }
    // The result in rax: a 32-bit one zero-extended, which a 32-bit mov does
    // where the operation that wrote it has not; any other as the model
    // keeps it.
    now.asm_scratch = 0;
    let result = the_value(ctx.ir_values[last].a);
    let r = ctx.ir_values[result];
    if r.op == IR_CONST { load_constant(if r.bits == 32 { r.constant & 4294967295 } else { r.constant }, RAX); }
    else {
        let home = ctx.ir_values[holder(result)].home;
        if r.bits == 32 { if home != RAX || r.ext != EXT_ZERO { x86("mov", str("eax, ", x86_register(home, 32))); } }
        else if home != RAX { x86("mov", str(if r.bits < 32 && !r.signed { "eax, " } else { "rax, " }, x86_register(home, if r.bits < 32 && !r.signed { 32 } else { 64 }))); }
    }
    x86("ret", "");
    return !now.asm_failed;
}
// Lowers and assembles each function the backend takes, into one file
// gg_function_<id>.asm each in the directory, and marks it to be declared
// extern in the C, without a body.
fn assemble_program(directory: const u8[:]) {
    let separator = if directory.len > 0 && directory[directory.len - 1] == '/' { "" } else { "/" };
    for spec, i in ctx.specializations {
        let id = i as SpecId;
        let first = ctx.ir_values.len;
        let returned = lower_function(id);
        if returned.past == 0 { continue; }
        let optimized = optimize_function(first, the_value(returned));
        let start = ctx.asm_text.len;
        if !assemble_function(id, now.opt_first, optimized) { continue; }
        if !write_file(str(directory, separator, "gg_function_", id, ".asm"), ctx.asm_text[start..]) { write_stderr("cannot write assembly output\n"); exit(1); }
        ctx.specializations[id].assembly = true;
    }
}
