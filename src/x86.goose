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
fn argument_register(index: i64) -> i64 {
    if index == 0 { return RDI; }
    if index == 1 { return RSI; }
    if index == 2 { return RDX; }
    if index == 3 { return RCX; }
    return R8;
}
// An instruction, appended to asm_text, or in a dry run counted.
fn x86(mnemonic: const u8[:], operands: const u8[:]) {
    if now.asm_dry { now.asm_count++; return; }
    if operands.len == 0 { format(ctx.asm_text, "\t", mnemonic, "\n"); return; }
    format(ctx.asm_text, "\t", mnemonic, "\t", operands, "\n");
}
fn type_name(bits: i64, signed: bool) -> const u8[:] { return save_text(str(if signed { "i" } else { "u" }, bits)); }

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
    if r == now.asm_hoist_register && i <= now.asm_hoist_until { return false; }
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
    if r == now.asm_hoist_register && i < now.asm_hoist_until { return false; }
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
    if hint >= 0 && !(hint == RCX && now.asm_cl) && register_free(hint, i) { return hint; }
    for r in [RDX, RSI, RDI, R8, R9, R10, R11, RCX, RAX] {
        if r == RCX && now.asm_cl { continue; }
        if register_free(r, i) { return r; }
    }
    now.asm_failed = true;
    return RAX;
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
    if value <= 4294967295 { x86("mov", str(x86_register(r, 32), ", ", value)); set_bits(r, value_bits(value, 32)); }
    else { x86("mov", str(x86_register(r, 64), ", ", value as! i64)); set_bits(r, value_bits(value, 64)); }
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
// The low `bits` of register s, zero- or sign-extended to `to` bits (32 or
// 64; a zero extension to 32 is one to 64), into register d at instruction
// i, or into another free register where s and d are both rax and nasm
// would write the extension as cwde or cdqe. Returns the register.
fn extend(i: i64, s: i64, d: i64, bits: i64, signed: bool, to: i64) -> i64 {
    let from = x86_register(s, bits);
    if !signed {
        if bits == 32 { x86("mov", str(x86_register(d, 32), ", ", from)); copied(d, s, 32); }
        else { x86("movzx", str(x86_register(d, 32), ", ", from)); set_bits(d, RegisterBits { zero_from: bits }); }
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
fn define(i: i64, d: i64) { ctx.ir_values[i].home = d; }

// + - * & | ^: `op d, b` with d a's register or a copy of a, b an
// immediate where it fits. d never takes b's register while b is read. A
// product by an immediate is `imul d, a, n`: nasm writes `imul d, n` as that.
fn select_binary(i: i64) {
    let x = ctx.ir_values[i];
    var a = the_value(x.a); var b = the_value(x.b);
    let commutes = x.op != IR_SUB;
    if commutes && ctx.ir_values[a].op == IR_CONST && ctx.ir_values[b].op != IR_CONST { let t = a; a = b; b = t; }
    let width = x86_width(x);
    if x.op == IR_ADD && select_add(i, a, b, width) { return; }
    let mnemonic = x86_mnemonic(x.op);
    let right = ctx.ir_values[b];
    let logic = x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR;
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
        if logic { set_bits(d, logic_bits(x.op, before, value_bits(right.constant, width), width)); } else { wrote(d, width); }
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
    if logic { set_bits(d, logic_bits(x.op, p, q, width)); } else { wrote(d, width); }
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
        let e = extend(i, ra, ra, x.bits, x.signed, if x.signed && (wide || ctx.ir_values[a].wide) { 64 } else { 32 });
        ctx.ir_values[a].home = e; ra = e; extended = true;
    }
    if x.op == IR_SHR && x.bits < 32 && !extended {
        var target = if dies(a, i) && (ctx.ir_values[a].op == IR_CONST || extensible(a, i)) { ra } else { free_register(i) };
        if target == ra && ctx.ir_values[i].hint >= 0 && ctx.ir_values[i].hint != ra && register_free(ctx.ir_values[i].hint, i) { target = ctx.ir_values[i].hint; }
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
    if x.bits <= source.bits || (!source.signed && zero_above(ra, source.bits, to)) || (source.signed && sign_above(ra, source.bits, to)) {
        if x.bits > source.bits { ctx.ir_values[a].extensions--; }
        define(i, ra); return;
    }
    if extend_once(a, i) {
        ra = extend(i, ra, ra, source.bits, source.signed, if source.signed && source.wide { 64 } else { to });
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
    var target = if dies(a, i) && extensible(a, i) { ra } else { free_register(i) };
    if target == ra && x.hint >= 0 && x.hint != ra && register_free(x.hint, i) { target = x.hint; }
    define(i, extend(i, ra, target, source.bits, source.signed, to));
}

// Appends the code of a lowered function, values first..last, to asm_text:
// false where it needs more registers than the caller saves.
fn assemble_function(id: SpecId, first: i64, last: i64) -> bool {
    now.asm_first = first; now.asm_scratch = 0; now.asm_failed = false; now.asm_cl = false;
    now.asm_cl_value = -1; now.asm_cl_mask = 0;
    while ctx.asm_bits.len < 16 { ctx.asm_bits.push(RegisterBits {}); }
    for r in 16 { ctx.asm_bits[r] = RegisterBits {}; }
    // Back from the return: which values are read, the last instruction
    // that reads each, and whether a shift needs cl.
    var i = first;
    var parameters = 0;
    while i <= last {
        let x = ctx.ir_values[i];
        ctx.ir_values[i].home = -1; ctx.ir_values[i].last_use = -1; ctx.ir_values[i].read = false;
        ctx.ir_values[i].readers = 0; ctx.ir_values[i].fused = false; ctx.ir_values[i].wide = false; ctx.ir_values[i].extensions = 0;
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
            if x.op == IR_CONVERT && x.bits == 64 { ctx.ir_values[the_value(x.a)].wide = true; }
            if (x.op == IR_CONVERT && x.bits > ctx.ir_values[the_value(x.a)].bits) || (x.op == IR_SHR && x.bits < 32) { ctx.ir_values[the_value(x.a)].extensions++; }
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
    }
    hints(first, last, parameters);
    // Each argument where it arrives: an 8- or 16-bit one extended to 32
    // bits as its type is, as C callers pass it, and nothing known above bit
    // 31 of any narrower than 64 bits; the
    // fourth, in rcx, moves to a free register where a shift needs cl, and
    // cl still holds it as a count. (Kept in rcx until cl had to change, it
    // saved a move in tests/b1/counts.goose's arrives, and timed 25% slower
    // in its types, on the i7-8700, where it was masked in place first.)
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
        if x.home == RCX && now.asm_cl {
            now.asm_cl_value = i;
            if x.last_use >= 0 {
                let d = free_register(first + parameters);
                x86("mov", str(x86_register(d, 64), ", rcx"));
                copied(d, RCX, 64);
                ctx.ir_values[i].home = d;
            }
        }
        i++;
    }
    // The first constant that no immediate holds (a 64-bit one, for a
    // product or a mask) is loaded first, with now.asm_hoist: the machine
    // ran fmix64 and splitmix 12% slower with it loaded where it is read
    // (GCC's loop, an i7-8700), and as fast loaded first, as GCC does.
    now.asm_hoist_register = -1; now.asm_hoist_until = -1;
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
                        now.asm_hoist_register = r; now.asm_hoist_until = c;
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
    let r = ctx.ir_values[the_value(ctx.ir_values[last].a)];
    if r.op == IR_CONST { load_constant(if r.bits <= 32 { r.constant & 4294967295 } else { r.constant }, RAX); }
    else if r.bits == 64 { if r.home != RAX { x86("mov", str("rax, ", x86_register(r.home, 64))); } }
    else if r.home != RAX || (r.bits == 32 && !zero_above(r.home, 32, 64)) { x86("mov", str("eax, ", x86_register(r.home, 32))); }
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
        let simplified = optimize_function(first, the_value(returned));
        let simple_first = now.opt_first;
        // The orders of operands, the operand that takes its value's
        // register, whether a value several readers extend is extended once,
        // and whether the first big constant is loaded first, each tried in a
        // dry run that counts the instructions: the fewest wins, the first of
        // those alike (the constant loaded first, unless that does not fit).
        var best = -1; var fewest = 0;
        for strategy in 36 {
            let ret = scheduled(simple_first, simplified, strategy % 3);
            now.asm_dry = true; now.asm_count = 0; now.asm_hint_rule = (strategy / 3) % 3; now.asm_extend_once = (strategy / 9) % 2 == 1; now.asm_hoist = strategy < 18;
            let fits = assemble_function(id, now.opt_first, ret);
            now.asm_dry = false;
            if fits && (best < 0 || now.asm_count < fewest) { best = strategy; fewest = now.asm_count; }
        }
        if best < 0 { continue; }
        let ret = scheduled(simple_first, simplified, best % 3);
        now.asm_hint_rule = (best / 3) % 3; now.asm_extend_once = (best / 9) % 2 == 1; now.asm_hoist = best < 18;
        let start = ctx.asm_text.len;
        let fits = assemble_function(id, now.opt_first, ret);
        if !fits { continue; }
        if !write_file(str(directory, separator, "gg_function_", id, ".asm"), ctx.asm_text[start..]) { write_stderr("cannot write assembly output\n"); exit(1); }
        ctx.specializations[id].assembly = true;
    }
}
