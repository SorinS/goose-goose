// The IR's simplification, between lowering and the x86 backend. A lowered
// function is rebuilt after its values in ctx.ir_values, computing only what
// the result reads: an operation on constants is a constant, an identity
// gives an operand or a constant (x + 0, x * 1, x - x, x ^ x, a shift by a
// multiple of the width, a product by a power of two as a shift), the same
// operation on the same operands is computed once, and each chain of + and
// -, of ^, of & or of | is gathered into its terms, which cancel or combine
// (x ^ y ^ x is y, x + y + x is 2 * x + y), and combined again with the two
// ready soonest first, so that what is computed last waits least. Then
// `scheduled` puts the values in the order the result reads them, each
// operand just before its first reader, so that an operand's register is
// free after its last reader has run; the backend tries three orders of
// each operation's operands. Every rewrite computes what the C computes: in
// 64 bits, wrapped to the type, a shift's count taken modulo the width.

// A term of a chain being gathered: a value, how many times it counts (a
// coefficient for + and -, a parity for ^, presence for & and |), and
// whether nothing but the chain reads the old value it came from.
struct IrTerm { value: ValueId, count: u64, alone: bool = false }

// A value of the function being rebuilt, or the same value computed earlier
// in it: the same operation, type and operands, in either order where the
// operation commutes. A new value's depth is the cycles after the arguments
// it is ready at the soonest: a product takes three, a conversion that may
// leave the register as it is none, anything else one.
fn numbered(v: IrValue) -> ValueId {
    let commutes = v.op == IR_ADD || v.op == IR_MUL || v.op == IR_AND || v.op == IR_OR || v.op == IR_XOR;
    var i = ctx.ir_values.len;
    while i > now.opt_first {
        i--;
        let x = ctx.ir_values[i];
        if x.op != v.op || x.bits != v.bits || x.signed != v.signed || x.constant != v.constant || x.index != v.index || x.c.past != v.c.past || x.exact != v.exact || x.epoch != v.epoch || x.boolean != v.boolean { continue; }
        if x.a.past == v.a.past && x.b.past == v.b.past { return i as ValueId; }
        if commutes && x.a.past == v.b.past && x.b.past == v.a.past { return i as ValueId; }
    }
    var depth = 0;
    if v.a.past > 0 { depth = ctx.ir_values[the_value(v.a)].depth; }
    if v.b.past > 0 && ctx.ir_values[the_value(v.b)].depth > depth { depth = ctx.ir_values[the_value(v.b)].depth; }
    if v.c.past > 0 && ctx.ir_values[the_value(v.c)].depth > depth { depth = ctx.ir_values[the_value(v.c)].depth; }
    var cost = if v.op == IR_MUL { 3 } else { 1 };
    if v.op == IR_UDIV || v.op == IR_UMOD { cost = 20; }
    if v.op == IR_MLOAD { cost = 5; }
    if v.op == IR_MSTORE || v.op == IR_CHECK { cost = 0; }
    if v.op == IR_PARAM || v.op == IR_CONST || v.op == IR_RETURN || v.op == IR_GET || v.op == IR_RESULT || v.op == IR_LOAD || v.op == IR_FRAME || v.op == IR_GLOBAL || v.op == IR_LIT { cost = 0; }
    if v.op == IR_CONVERT && v.bits <= ctx.ir_values[the_value(v.a)].bits { cost = 0; }
    var w = v;
    w.depth = depth + cost;
    return ir_value(w);
}
fn constant(bits: i64, signed: bool, c: u64) -> ValueId { return numbered(IrValue { op: IR_CONST, bits: bits, signed: signed, constant: wrapped(c, bits, signed) }); }
// A constant shift count: every one has the same type, so that the same
// shift is numbered alike whatever its count's type was.
fn count_constant(n: u64) -> ValueId { return constant(64, true, n); }
fn log2(m: u64) -> u64 {
    var k = 0 as u64; var v = m;
    while v > 1 { v = v >> 1; k++; }
    return k;
}

// An operation on constants as the C computes it: in 64 bits, wrapped to
// the type; a shift's count modulo the width, >> arithmetic where signed.
fn folded(op: i64, bits: i64, signed: bool, x: u64, y: u64) -> u64 {
    if op == IR_ADD { return wrapped(x + y, bits, signed); }
    if op == IR_SUB { return wrapped(x - y, bits, signed); }
    if op == IR_MUL { return wrapped(x * y, bits, signed); }
    if op == IR_AND { return x & y; }
    if op == IR_OR { return x | y; }
    if op == IR_XOR { return x ^ y; }
    if op == IR_NEG { return wrapped(0 - x, bits, signed); }
    if op == IR_NOT { return wrapped(~x, bits, signed); }
    let n = y & ((bits - 1) as u64);
    if op == IR_SHL { return wrapped(x << n, bits, signed); }
    if op == IR_ROTL || op == IR_ROTR {
        let v = x & width_mask(bits);
        let k = if op == IR_ROTL { n } else { ((bits as u64) - n) & ((bits - 1) as u64) };
        if k == 0 { return x; }
        return wrapped((v << k) | (v >> ((bits as u64) - k)), bits, signed);
    }
    if signed { return wrapped(((x as! i64) >> n) as! u64, bits, signed); }
    return x >> n;
}

// A shift's or a rotate's count as the low bits that count: the width
// `bits` divides 2^8, so only the count modulo the width matters, which a
// conversion keeps, as an addition or a subtraction of a multiple of the
// width (w - n is -n) and a mask of every bit below the width.
recursive fn counted(v: ValueId, bits: i64) -> ValueId {
    let x = ctx.ir_values[v];
    let low = (bits - 1) as u64;
    if x.op == IR_CONVERT { return counted(the_value(x.a), bits); }
    if x.op == IR_ADD || x.op == IR_SUB || x.op == IR_AND {
        let p = ctx.ir_values[the_value(x.a)]; let q = ctx.ir_values[the_value(x.b)];
        if x.op == IR_SUB && p.op == IR_CONST && p.constant & low == 0 { return operation(IR_NEG, x.bits, x.signed, counted(the_value(x.b), bits), MaybeValue {}); }
        if x.op == IR_ADD && q.op == IR_CONST && q.constant & low == 0 { return counted(the_value(x.a), bits); }
        if x.op == IR_AND && q.op == IR_CONST && q.constant & low == low { return counted(the_value(x.a), bits); }
    }
    return v;
}
// An operation's value, simplified as the top of the file says. `second` is
// none for unary - and ~, and a shift's count, of any integer type, for <<
// and >>.
recursive fn operation(op: i64, bits: i64, signed: bool, first: ValueId, second: MaybeValue) -> ValueId {
    if is_compare(op) { return comparison(op, first, the_value(second)); }
    let x = ctx.ir_values[first];
    // Unsigned / and %: of constants folded, by 1 the dividend or 0; a zero
    // divisor is left, to panic where the C does.
    if op == IR_UDIV || op == IR_UMOD {
        let y = ctx.ir_values[the_value(second)];
        let m = width_mask(bits);
        if y.op == IR_CONST && y.constant & m != 0 {
            let d = y.constant & m;
            if x.op == IR_CONST { return constant(bits, signed, if op == IR_UDIV { (x.constant & m) / d } else { (x.constant & m) % d }); }
            // By a power of two: a shift, or a mask, as the C compilers write it.
            if d & (d - 1) == 0 {
                if op == IR_UDIV { return operation(IR_SHR, bits, signed, first, some_value(count_constant(log2(d)))); }
                return operation(IR_AND, bits, signed, first, some_value(constant(bits, signed, d - 1)));
            }
        }
        return numbered(IrValue { op: op, bits: bits, signed: signed, a: some_value(first), b: second });
    }
    if op == IR_NEG || op == IR_NOT {
        if x.op == IR_CONST { return constant(bits, signed, folded(op, bits, signed, x.constant, 0)); }
        if x.op == op && x.bits == bits && x.signed == signed { return the_value(x.a); }
        return numbered(IrValue { op: op, bits: bits, signed: signed, a: some_value(first) });
    }
    if op == IR_SHL || op == IR_SHR || op == IR_ROTL || op == IR_ROTR {
        // The count first: counted may add a value, and the table moves.
        let c = counted(the_value(second), bits);
        let count = ctx.ir_values[c];
        if count.op != IR_CONST {
            if x.op == IR_CONST && (x.constant == 0 || ((op == IR_ROTL || op == IR_ROTR) && x.constant == all_ones(bits, signed))) { return first; }
            return numbered(IrValue { op: op, bits: bits, signed: signed, a: some_value(first), b: some_value(c) });
        }
        let n = count.constant & ((bits - 1) as u64);
        if n == 0 { return first; }
        if x.op == IR_CONST { return constant(bits, signed, folded(op, bits, signed, x.constant, n)); }
        // A rotate by a constant is one left; of a rotate by a constant, one.
        if op == IR_ROTR { return operation(IR_ROTL, bits, signed, first, some_value(count_constant(((bits as u64) - n) & ((bits - 1) as u64)))); }
        if op == IR_ROTL {
            if x.op == IR_ROTL && x.bits == bits && ctx.ir_values[the_value(x.b)].op == IR_CONST {
                return operation(IR_ROTL, bits, signed, the_value(x.a), some_value(count_constant((n + ctx.ir_values[the_value(x.b)].constant) & ((bits - 1) as u64))));
            }
            return numbered(IrValue { op: op, bits: bits, signed: signed, a: some_value(first), b: some_value(count_constant(n)) });
        }
        // A shift by a constant of the same shift by a constant: one shift,
        // or for a total of the width or more, what shifting each bit out
        // leaves.
        if x.op == op && x.bits == bits && x.signed == signed && ctx.ir_values[the_value(x.b)].op == IR_CONST {
            let total = n + (ctx.ir_values[the_value(x.b)].constant & ((bits - 1) as u64));
            if total < bits as u64 { return operation(op, bits, signed, the_value(x.a), some_value(count_constant(total))); }
            if op == IR_SHL || !signed { return constant(bits, signed, 0); }
            return operation(op, bits, signed, the_value(x.a), some_value(count_constant((bits - 1) as u64)));
        }
        // A narrowed value widened again with zeros, shifted left by at
        // least the bits the narrowing dropped: the value shifted (B2.3:
        // structs' swapped, its fields packed back into rax, is a rotate,
        // as clang writes it).
        if op == IR_SHL && x.op == IR_CONVERT && !x.signed && x.bits == bits {
            let y = ctx.ir_values[the_value(x.a)];
            if y.op == IR_CONVERT && y.bits < bits && y.a.past > 0 && ctx.ir_values[the_value(y.a)].bits == bits && n >= (bits - y.bits) as u64 {
                return operation(IR_SHL, bits, signed, converted_to(the_value(y.a), bits, signed), some_value(count_constant(n)));
            }
        }
        // (z + c) << k is (z << k) + (c << k), which lea takes whole.
        if op == IR_SHL && x.op == IR_ADD && x.bits == bits && x.signed == signed && ctx.ir_values[the_value(x.b)].op == IR_CONST {
            let shifted = operation(IR_SHL, bits, signed, the_value(x.a), some_value(count_constant(n)));
            return operation(IR_ADD, bits, signed, shifted, some_value(constant(bits, signed, ctx.ir_values[the_value(x.b)].constant << n)));
        }
        return numbered(IrValue { op: op, bits: bits, signed: signed, a: some_value(first), b: some_value(count_constant(n)) });
    }
    // & and | of two comparisons of the same operands.
    if (op == IR_AND || op == IR_OR) && bits == 8 {
        let k = combined_compare(op, first, the_value(second));
        if k.past > 0 { return the_value(k); }
    }
    // + - * & | ^, with a constant second where the operation commutes.
    var a = first; var b = the_value(second);
    let commutes = op != IR_SUB;
    if commutes && ctx.ir_values[a].op == IR_CONST { let t = a; a = b; b = t; }
    let p = ctx.ir_values[a]; let q = ctx.ir_values[b];
    if p.op == IR_CONST && q.op == IR_CONST { return constant(bits, signed, folded(op, bits, signed, p.constant, q.constant)); }
    let ones = all_ones(bits, signed);
    if q.op == IR_CONST {
        let c = q.constant;
        if c == 0 && (op == IR_ADD || op == IR_SUB || op == IR_OR || op == IR_XOR) { return a; }
        // A mask of all the bits a logical right shift by s leaves, of a
        // w-bit value, changes nothing; one of fewer than 32 - s bits of a
        // 64-bit value reads bits below 32 alone, which 32-bit operations
        // compute (next_byte's (i * K) >> 24 & 255 is imul and shr of 32
        // bits).
        if op == IR_AND && p.op == IR_SHR && !p.signed && p.bits == bits && ctx.ir_values[the_value(p.b)].op == IR_CONST {
            let shift = ctx.ir_values[the_value(p.b)].constant & ((bits - 1) as u64);
            let kept = width_mask(bits) >> shift;
            if c & kept == kept { return a; }
            if bits == 64 && shift < 32 && c & width_mask(bits) <= (4294967295 as u64) >> shift {
                let low = truncated(the_value(p.a));
                let narrow = operation(IR_AND, 32, false, operation(IR_SHR, 32, false, low, some_value(count_constant(shift))), some_value(constant(32, false, c)));
                return converted_to(narrow, 64, signed);
            }
        }
        // (z op c1) op c2 is z op (c1 op c2), for + ^ & |, and (B2.6) for *:
        // a product of products by constants is one product, which `placed`
        // decomposes where clang would (x * 3 * 5 two leas still), and an
        // affine step unrolled, (h * a + b) * a + b, is h * a^2 + (a * b + b):
        // countdown's range_u32 and big_const, which clang folds so.
        if (op == IR_ADD || op == IR_XOR || op == IR_AND || op == IR_OR || op == IR_MUL) && p.op == op && p.bits == bits && p.signed == signed && ctx.ir_values[the_value(p.b)].op == IR_CONST {
            return operation(op, bits, signed, the_value(p.a), some_value(constant(bits, signed, folded(op, bits, signed, ctx.ir_values[the_value(p.b)].constant, c))));
        }
        if c == 0 && (op == IR_MUL || op == IR_AND) { return b; }
        // x - c as x + -c, which an immediate holds more often.
        if op == IR_SUB { return operation(IR_ADD, bits, signed, a, some_value(constant(bits, signed, 0 - c))); }
        if c == ones && op == IR_AND { return a; }
        if c == ones && op == IR_OR { return b; }
        if c == ones && op == IR_XOR { return operation(IR_NOT, bits, signed, a, MaybeValue {}); }
        if c == ones && op == IR_MUL { return operation(IR_NEG, bits, signed, a, MaybeValue {}); }
        let m = c & width_mask(bits);
        if op == IR_MUL && m & (m - 1) == 0 { return operation(IR_SHL, bits, signed, a, some_value(count_constant(log2(m)))); }
    }
    if p.op == IR_CONST && op == IR_SUB {
        if p.constant == 0 { return operation(IR_NEG, bits, signed, b, MaybeValue {}); }
        if p.constant == ones { return operation(IR_NOT, bits, signed, b, MaybeValue {}); }
    }
    if a == b {
        if op == IR_SUB || op == IR_XOR { return constant(bits, signed, 0); }
        if op == IR_AND || op == IR_OR { return a; }
    }
    // (p * q) * r, p a leaf (an argument, a variable's value) and q, r
    // computed, q ready no sooner than r: p * (q * r), as deep, the leaf
    // multiplied last, one product after it rather than two. fac_minus's
    // (a * y) * y timed 50% slower in latency than GCC's a * (y * y).
    if op == IR_MUL && p.op != IR_CONST && q.op != IR_CONST {
        for k in 2 {
            let outer = if k == 0 { a } else { b };
            let other = if k == 0 { b } else { a };
            let m = ctx.ir_values[outer];
            if m.op != IR_MUL || m.bits != bits || m.signed != signed || is_leaf(other) || ctx.ir_values[other].op == IR_CONST { continue; }
            let m1 = the_value(m.a); let m2 = the_value(m.b);
            if ctx.ir_values[m1].op == IR_CONST || ctx.ir_values[m2].op == IR_CONST || is_leaf(m1) == is_leaf(m2) { continue; }
            let leaf = if is_leaf(m1) { m1 } else { m2 };
            let inner = if is_leaf(m1) { m2 } else { m1 };
            if ctx.ir_values[inner].depth < ctx.ir_values[other].depth { continue; }
            return operation(IR_MUL, bits, signed, leaf, some_value(operation(IR_MUL, bits, signed, inner, some_value(other))));
        }
    }
    return numbered(IrValue { op: op, bits: bits, signed: signed, a: some_value(a), b: some_value(b) });
}
// A value no instruction computes: an argument, a variable's value at a
// block's start.
fn is_leaf(v: ValueId) -> bool { let op = ctx.ir_values[v].op; return op == IR_PARAM || op == IR_GET; }

// The low 32 bits of a 64-bit value, as an unsigned 32-bit value: + - * &
// | ^ ~ unary - and << by less than 32 of 64-bit values, whose low 32 bits
// depend on their operands' low 32 bits alone, computed in 32 bits.
recursive fn truncated(v: ValueId) -> ValueId {
    let x = ctx.ir_values[v];
    if x.bits == 64 && (x.op == IR_ADD || x.op == IR_SUB || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR) {
        let a = truncated(the_value(x.a));
        return operation(x.op, 32, false, a, some_value(truncated(the_value(x.b))));
    }
    if x.bits == 64 && (x.op == IR_NOT || x.op == IR_NEG) { return operation(x.op, 32, false, truncated(the_value(x.a)), MaybeValue {}); }
    if x.bits == 64 && x.op == IR_SHL && ctx.ir_values[the_value(x.b)].op == IR_CONST && ctx.ir_values[the_value(x.b)].constant & 63 < 32 {
        return operation(IR_SHL, 32, false, truncated(the_value(x.a)), x.b);
    }
    return converted_to(v, 32, false);
}
// A value converted to a type as ir_convert converts it, and a conversion
// of a conversion as one conversion where it is one: narrowed to no more
// than the middle type's width, or widened twice with no sign extended in
// between.
recursive fn converted_to(v: ValueId, bits: i64, signed: bool) -> ValueId {
    let x = ctx.ir_values[v];
    if x.bits == bits && x.signed == signed { return v; }
    if x.op == IR_CONST { return constant(bits, signed, x.constant); }
    // A value narrowed exactly (flow.goose's range bindings: the wider value
    // is one of the narrow type, extended as it is) widened again is the
    // wider value converted: the same value.
    if x.op == IR_CONVERT && x.exact && bits >= x.bits { return converted_to(the_value(x.a), bits, signed); }
    if x.op == IR_CONVERT {
        let inner = ctx.ir_values[the_value(x.a)];
        if bits <= x.bits || (x.bits > inner.bits && (x.signed == inner.signed || !inner.signed)) { return converted_to(the_value(x.a), bits, signed); }
        // A logical right shift by k narrowed to w bits and widened back
        // (to its own width): the shift itself where its value fits in w bits
        // (k >= width - w), and its top bit is clear where the narrow type
        // is signed (B2.3: a struct's high field, taken from its eightbyte and
        // packed again).
        if bits > x.bits && inner.op == IR_SHR && !inner.signed && inner.bits == bits && inner.b.past > 0 && ctx.ir_values[the_value(inner.b)].op == IR_CONST {
            let k = ctx.ir_values[the_value(inner.b)].constant & ((bits - 1) as u64);
            let drop = (bits - x.bits) as u64;
            if k > drop || (k == drop && !x.signed) { return converted_to(the_value(x.a), bits, signed); }
        }
    }
    return numbered(IrValue { op: IR_CONVERT, bits: bits, signed: signed, a: some_value(v) });
}

// The chain an operation is part of: + and - and unary - make one, and ^,
// & and | one each; 0 for none.
fn family(op: i64) -> i64 {
    if op == IR_ADD || op == IR_SUB || op == IR_NEG { return IR_ADD; }
    if op == IR_XOR || op == IR_AND || op == IR_OR { return op; }
    return 0;
}
// Whether old value v is gathered into the chain of the one value that
// reads it, being of its family and type, rather than computed.
fn inside_chain(v: ValueId) -> bool {
    let x = ctx.ir_values[v];
    if x.uses != 1 || x.user.past == 0 || family(x.op) == 0 { return false; }
    let u = ctx.ir_values[the_value(x.user)];
    return family(u.op) == family(x.op) && u.bits == x.bits && u.signed == x.signed;
}
// Gathers old value v's chain into ctx.ir_terms after `mark`, v counting
// `count` times: through each operation of the family inside it, and each
// other value rebuilt as a term, the same value counting again.
recursive fn gather(v: ValueId, count: u64, fam: i64, root: bool, mark: i64) {
    let x = ctx.ir_values[v];
    if (root || inside_chain(v)) && family(x.op) == fam {
        if x.op == IR_NEG { gather(the_value(x.a), 0 - count, fam, false, mark); return; }
        gather(the_value(x.a), count, fam, false, mark);
        gather(the_value(x.b), if x.op == IR_SUB { 0 - count } else { count }, fam, false, mark);
        return;
    }
    // B2.6: in a sum, a product by a constant of a sum read only there that
    // holds a product by a constant itself is that sum's terms, counted the
    // constant times more: an affine step unrolled, s = 3s + (i + k) eight
    // times, gathers into 6561s, a multiple of i and a constant (loops'
    // for_u8, as clang folds it), where each copy took a lea and an add.
    if fam == IR_ADD && x.op == IR_MUL && x.b.past > 0 && ctx.ir_values[the_value(x.b)].op == IR_CONST && x.a.past > 0 {
        let a = the_value(x.a);
        let y = ctx.ir_values[a];
        if family(y.op) == IR_ADD && y.uses == 1 && y.bits == x.bits && y.signed == x.signed && (product_term(y.a) || product_term(y.b)) {
            gather(a, count * ctx.ir_values[the_value(x.b)].constant, fam, true, mark);
            return;
        }
    }
    var n = rebuilt(v);
    var k = count;
    // In a sum, a multiple of a value is that value counted more times.
    while fam == IR_ADD {
        let y = ctx.ir_values[n];
        if y.bits != x.bits || y.signed != x.signed { break; }
        if y.op == IR_NEG { k = 0 - k; }
        else if y.op == IR_MUL && ctx.ir_values[the_value(y.b)].op == IR_CONST { k = k * ctx.ir_values[the_value(y.b)].constant; }
        else if y.op == IR_SHL && ctx.ir_values[the_value(y.b)].op == IR_CONST { k = k << ctx.ir_values[the_value(y.b)].constant; }
        else { break; }
        n = the_value(y.a);
    }
    gather_term(n, k, x.uses == 1, mark);
}
// Whether old value o is a product by a constant (a * c, a << c).
fn product_term(o: MaybeValue) -> bool {
    if o.past == 0 { return false; }
    let y = ctx.ir_values[the_value(o)];
    return (y.op == IR_MUL || y.op == IR_SHL) && y.b.past > 0 && ctx.ir_values[the_value(y.b)].op == IR_CONST;
}
// Term n counted k times more among the terms after `mark`.
fn gather_term(n: ValueId, k: u64, alone: bool, mark: i64) {
    var i = if mark < 0 { 0 } else { mark };
    while i < ctx.ir_terms.len {
        if ctx.ir_terms[i].value == n { ctx.ir_terms[i].count = ctx.ir_terms[i].count + k; ctx.ir_terms[i].alone = false; return; }
        i++;
    }
    ctx.ir_terms.push(IrTerm { value: n, count: k, alone: alone });
}
// x * y + c * x as x * (y + c), and -(x * y) + c * x as x * (c - y), among
// the terms after `mark`, where y + c is a value already there, or c - y
// is ~y or -y, so that the sum costs no more: vars' x * x - x, x = a + 1,
// is x * a, and -(a * b + a) is a * ~b.
fn factored(bits: i64, signed: bool, mark: i64) {
    var i = mark;
    while i < ctx.ir_terms.len {
        let p = ctx.ir_values[ctx.ir_terms[i].value];
        let m = ctx.ir_terms[i].count;
        let minus = m == width_mask(bits);
        if (m == 1 || minus) && p.op == IR_MUL && ctx.ir_values[the_value(p.b)].op != IR_CONST {
            var j = mark;
            while j < ctx.ir_terms.len {
                let t = ctx.ir_terms[j];
                if j != i && t.count != 0 && (t.value == the_value(p.a) || t.value == the_value(p.b)) {
                    let other = if t.value == the_value(p.a) { the_value(p.b) } else { the_value(p.a) };
                    let before = ctx.ir_values.len;
                    let c = constant(bits, signed, t.count);
                    let sum = if minus { operation(IR_SUB, bits, signed, c, some_value(other)) } else { operation(IR_ADD, bits, signed, other, some_value(c)) };
                    let s = ctx.ir_values[sum];
                    let cheap = sum < before || ((s.op == IR_NOT || s.op == IR_NEG) && the_value(s.a) == other);
                    if cheap && s.op != IR_CONST {
                        ctx.ir_terms[i].value = operation(IR_MUL, bits, signed, t.value, some_value(sum));
                        ctx.ir_terms[i].count = 1;
                        ctx.ir_terms[j].count = 0;
                        break;
                    }
                }
                j++;
            }
        }
        i++;
    }
}
// When the added terms after `mark` (before `limit`) but term `skip` are
// ready at the latest, as their depth says, a coefficient other than 1
// counting a product's three cycles; -1 where there are none.
fn term_ready(skip: i64, bits: i64, mark: i64, limit: i64) -> i64 {
    var latest = -1;
    var i = mark;
    while i < limit {
        let k = ctx.ir_terms[i].count;
        if i != skip && k != 0 && !subtracted(k, bits) {
            var d = ctx.ir_values[ctx.ir_terms[i].value].depth;
            if k != 1 { d = d + 3; }
            if d > latest { latest = d; }
        }
        i++;
    }
    return latest;
}
// Whether a term counted k times (k reduced to the width) is better
// subtracted, counted -k times: where -k is smaller and a product by it
// costs less than imul (1, a power of two, 3, 5, 9), as a subtraction or a
// shift or a lea; a product by any other is imul either way.
fn subtracted(k: u64, bits: i64) -> bool {
    let n = wrapped(0 - k, bits, false);
    let cheap = n == 3 || n == 5 || n == 9 || (n != 0 && n & (n - 1) == 0);
    return n < k && cheap;
}
// The term after `mark` still to combine, of the kind (1 added, 2
// subtracted) that is ready soonest, the first of those ready alike; -1 for
// none.
fn soonest(mark: i64, kind: u64) -> i64 {
    var best = -1;
    var i = mark;
    while i < ctx.ir_terms.len {
        if ctx.ir_terms[i].count == kind && (best < 0 || ctx.ir_values[ctx.ir_terms[i].value].depth < ctx.ir_values[ctx.ir_terms[best].value].depth) { best = i; }
        i++;
    }
    return best;
}
// The terms of a kind after `mark` combined by `op`, the two ready soonest
// first each time; none where there are none.
// The term after `mark` of the kind ready soonest, as `soonest` picks it,
// but among those ready alike one that does not read value `v`: then a
// leaf v read by another term too dies at that term, which may compute in
// place (target's rcx_value, (d << a) ^ (c >> b) ^ d, as GCC writes it:
// d ^ (c >> b) first, then d shifted in place, a mov fewer, 8% faster).
fn soonest_apart(mark: i64, kind: u64, v: ValueId) -> i64 {
    let best = soonest(mark, kind);
    if best < 0 || !now.opt_apart || !is_leaf(v) { return best; }
    let depth = ctx.ir_values[ctx.ir_terms[best].value].depth;
    var i = mark;
    while i < ctx.ir_terms.len {
        let t = ctx.ir_values[ctx.ir_terms[i].value];
        if ctx.ir_terms[i].count == kind && t.depth == depth && t.a.past != some_value(v).past && t.b.past != some_value(v).past { return i; }
        i++;
    }
    return best;
}
fn combined(op: i64, bits: i64, signed: bool, mark: i64, kind: u64) -> MaybeValue {
    while true {
        let i = soonest(mark, kind);
        if i < 0 { return MaybeValue {}; }
        ctx.ir_terms[i].count = 0;
        let j = soonest_apart(mark, kind, ctx.ir_terms[i].value);
        if j < 0 { return some_value(ctx.ir_terms[i].value); }
        ctx.ir_terms[j].value = operation(op, bits, signed, ctx.ir_terms[i].value, some_value(ctx.ir_terms[j].value));
    }
    return MaybeValue {};
}
// Whether count m, of any integer type, is w - n or -n for a width w, w a
// multiple of the width modulo the count's type: then m and -n are the same
// modulo the width, as the count's width is at least 8 and so a multiple of
// the width (8, 16, 32 or 64) modulo it.
fn negated_count(m: ValueId, n: ValueId, bits: i64) -> bool {
    let x = ctx.ir_values[m];
    if x.op == IR_NEG && the_value(x.a) == n { return true; }
    if x.op != IR_SUB || the_value(x.b) != n { return false; }
    let c = ctx.ir_values[the_value(x.a)];
    return c.op == IR_CONST && c.constant & ((bits - 1) as u64) == 0;
}
// Rotates among the added terms of a chain after `mark`: x << k and
// x >> (w - k) of an unsigned x, constants with k not a multiple of the
// width, combined by +, ^ or |, are a rotate left by k, as their bits do
// not overlap; and combined by |, x << n and x >> (w - n) are a rotate left
// by n, and x >> n and x << (w - n) one right by n, for any count n: a
// count that is a multiple of the width shifts by none, and x | x is x.
fn rotates(fam: i64, bits: i64, mark: i64) {
    var i = mark;
    while i < ctx.ir_terms.len {
        let p = ctx.ir_values[ctx.ir_terms[i].value];
        if ctx.ir_terms[i].count == 1 && (p.op == IR_SHL || p.op == IR_SHR) && !p.signed {
            var j = i + 1;
            while j < ctx.ir_terms.len {
                let q = ctx.ir_values[ctx.ir_terms[j].value];
                if ctx.ir_terms[j].count == 1 && (q.op == IR_SHL || q.op == IR_SHR) && q.op != p.op && q.a.past == p.a.past {
                    let left = if p.op == IR_SHL { p } else { q };
                    let right = if p.op == IR_SHL { q } else { p };
                    let x = the_value(left.a);
                    let lc = ctx.ir_values[the_value(left.b)]; let rc = ctx.ir_values[the_value(right.b)];
                    var rotate = MaybeValue {};
                    if lc.op == IR_CONST && rc.op == IR_CONST {
                        let k = lc.constant & ((bits - 1) as u64);
                        if k != 0 && k + (rc.constant & ((bits - 1) as u64)) == bits as u64 { rotate = some_value(operation(IR_ROTL, bits, false, x, some_value(count_constant(k)))); }
                    } else if fam == IR_OR && lc.op != IR_CONST && negated_count(the_value(right.b), the_value(left.b), bits) {
                        rotate = some_value(operation(IR_ROTL, bits, false, x, left.b));
                    } else if fam == IR_OR && rc.op != IR_CONST && negated_count(the_value(left.b), the_value(right.b), bits) {
                        rotate = some_value(operation(IR_ROTR, bits, false, x, right.b));
                    }
                    if rotate.past > 0 {
                        ctx.ir_terms[i].value = the_value(rotate);
                        ctx.ir_terms[j].count = 0;
                        break;
                    }
                }
                j++;
            }
        }
        i++;
    }
}
// Terms of a chain of ^, & or | after `mark` that are the same shift or
// rotate by the same count: (a >> n) ^ (c >> n) is (a ^ c) >> n, as each bit
// of the result is the operation on the two bits shifted there (and the
// sign bits an arithmetic shift copies are the operation's on the signs).
// One shift fewer, of two micro-ops where the count is in cl: clang writes
// rcx_negated so, and the backend's three shifts timed 12.5% slower.
fn shifted_alike(fam: i64, bits: i64, signed: bool, mark: i64) {
    var i = mark;
    while i < ctx.ir_terms.len {
        let p = ctx.ir_values[ctx.ir_terms[i].value];
        let shift = p.op == IR_SHL || p.op == IR_SHR || p.op == IR_ROTL || p.op == IR_ROTR;
        if ctx.ir_terms[i].count != 0 && shift && p.bits == bits && p.signed == signed {
            var j = i + 1;
            while j < ctx.ir_terms.len {
                let q = ctx.ir_values[ctx.ir_terms[j].value];
                if ctx.ir_terms[j].count != 0 && q.op == p.op && q.bits == bits && q.signed == signed && q.b.past == p.b.past {
                    let p2 = ctx.ir_values[ctx.ir_terms[i].value];
                    let inner = operation(fam, bits, signed, the_value(p2.a), some_value(the_value(q.a)));
                    ctx.ir_terms[i].value = operation(p.op, bits, signed, inner, p.b);
                    ctx.ir_terms[j].count = 0;
                }
                j++;
            }
        }
        i++;
    }
}
// An expression of & | ^ ~ and constants over one value, `base`, bit by
// bit: each bit of it is 0, 1, the base's bit or its inverse, which is
// (base & a) ^ b, of at most two instructions: a has the bits the base's
// decide, and b those that are 1 or inverted. `operations` counts the
// expression's & | ^ ~. Not ok where two values are in it, or a value of
// another type.
struct BitForm { ok: bool = false, base: MaybeValue = MaybeValue {}, a: u64 = 0, b: u64 = 0, operations: i64 = 0 }
recursive fn bit_form(v: ValueId, bits: i64, signed: bool) -> BitForm {
    let x = ctx.ir_values[v];
    let mask = width_mask(bits);
    if x.op == IR_CONST { return BitForm { ok: true, b: x.constant & mask }; }
    // B2.5: a value narrowed and widened again with zeros is its low bits;
    // a value shifted left by k whose form's base is a right shift by k is
    // the bits of what that shifted, from k up (which of the right shift's
    // bits come from above the width the left shift drops). So fields
    // packed back from one value's own bits are that value: memcalls'
    // quad_of, whose first eightbyte, a as! u16 | ((a >> 16) as! u16) << 16 |
    // ((a >> 32) as! u32) << 32, clang sees is a.
    if x.op == IR_CONVERT && !x.signed && x.bits == bits && x.a.past > 0 {
        let y = ctx.ir_values[the_value(x.a)];
        if y.op == IR_CONVERT && y.bits < bits && y.a.past > 0 && ctx.ir_values[the_value(y.a)].bits == bits && ctx.ir_values[the_value(y.a)].signed == signed {
            let f = bit_form(the_value(y.a), bits, signed);
            if f.ok && f.base.past > 0 { let low = width_mask(y.bits); return BitForm { ok: true, base: f.base, a: f.a & low, b: f.b & low, operations: f.operations }; }
        }
    }
    if x.op == IR_SHL && x.bits == bits && x.signed == signed && x.b.past > 0 && ctx.ir_values[the_value(x.b)].op == IR_CONST {
        let k = ctx.ir_values[the_value(x.b)].constant & ((bits - 1) as u64);
        let f = bit_form(the_value(x.a), bits, signed);
        if k > 0 && f.ok && f.base.past > 0 {
            let r = ctx.ir_values[the_value(f.base)];
            if r.op == IR_SHR && r.bits == bits && r.b.past > 0 && ctx.ir_values[the_value(r.b)].op == IR_CONST && (ctx.ir_values[the_value(r.b)].constant & ((bits - 1) as u64)) == k && r.a.past > 0 {
                return BitForm { ok: true, base: r.a, a: (f.a << k) & mask, b: (f.b << k) & mask, operations: f.operations + 1 };
            }
        }
    }
    let logic = x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR || x.op == IR_NOT;
    if !logic || x.bits != bits || x.signed != signed {
        // Anything else as rebuilt, which may be a constant (-c is).
        let n = rebuilt(v);
        if ctx.ir_values[n].op == IR_CONST { return BitForm { ok: true, b: ctx.ir_values[n].constant & mask }; }
        return BitForm { ok: true, base: some_value(n), a: mask };
    }
    let f = bit_form(the_value(x.a), bits, signed);
    if !f.ok { return f; }
    if x.op == IR_NOT { return BitForm { ok: true, base: f.base, a: f.a, b: f.b ^ mask, operations: f.operations + 1 }; }
    let g = bit_form(the_value(x.b), bits, signed);
    if !g.ok || (f.base.past > 0 && g.base.past > 0 && f.base.past != g.base.past) { return BitForm {}; }
    let base = if f.base.past > 0 { f.base } else { g.base };
    let operations = f.operations + g.operations + 1;
    if x.op == IR_XOR { return BitForm { ok: true, base: base, a: f.a ^ g.a, b: f.b ^ g.b, operations: operations }; }
    // A bit constant in one operand gives the result, or the other's bit;
    // the base's bit in both gives it, or with its inverse 0 for & and 1
    // for |.
    let fc = ~f.a & mask; let gc = ~g.a & mask;
    let both = f.a & g.a;
    let same = ~(f.b ^ g.b) & mask;
    if x.op == IR_AND {
        let zero = (fc & ~f.b) | (gc & ~g.b);
        let take_g = fc & f.b & ~zero;
        let take_f = gc & g.b & ~zero & ~take_g;
        return BitForm { ok: true, base: base, a: ((take_g & g.a) | (take_f & f.a) | (both & same)) & mask, b: ((take_g & g.b) | (take_f & f.b) | (both & same & f.b)) & mask, operations: operations };
    }
    let one = (fc & f.b) | (gc & g.b);
    let take_g = fc & ~f.b & ~one;
    let take_f = gc & ~g.b & ~one & ~take_g;
    return BitForm { ok: true, base: base, a: ((take_g & g.a) | (take_f & f.a) | (both & same)) & mask, b: (one | (take_g & g.b) | (take_f & f.b) | (both & same & f.b) | (both & ~same)) & mask, operations: operations };
}
// (base & a) ^ b, with what is no instruction left out.
fn from_bit_form(f: BitForm, bits: i64, signed: bool) -> ValueId {
    let base = the_value(f.base);
    let masked = if f.a == width_mask(bits) { base } else { operation(IR_AND, bits, signed, base, some_value(constant(bits, signed, f.a))) };
    return operation(IR_XOR, bits, signed, masked, some_value(constant(bits, signed, f.b)));
}
// A chain's value: its terms gathered, the constants among them folded into
// one, the terms that cancel left out, a term counted more than once
// multiplied, and the rest combined ready soonest first: for + and -, those
// added, the constant among them, and those subtracted, summed, subtracted
// from them once.
recursive fn chain(v: ValueId) -> ValueId {
    let x = ctx.ir_values[v];
    let fam = family(x.op); let bits = x.bits; let signed = x.signed;
    if fam != IR_ADD {
        let f = bit_form(v, bits, signed);
        if f.ok && f.base.past > 0 && f.operations >= 2 { return from_bit_form(f, bits, signed); }
    }
    let mark = ctx.ir_terms.len;
    gather(v, 1, fam, true, mark);
    var total = if fam == IR_AND { all_ones(bits, signed) } else { 0 as u64 };
    var added = 0;
    var i = mark;
    while i < ctx.ir_terms.len {
        let t = ctx.ir_terms[i];
        let c = ctx.ir_values[t.value];
        if c.op == IR_CONST {
            if fam == IR_ADD { total = wrapped(total + t.count * c.constant, bits, signed); }
            if fam == IR_XOR && t.count & 1 == 1 { total = total ^ c.constant; }
            if fam == IR_OR { total = total | c.constant; }
            if fam == IR_AND { total = total & c.constant; }
            ctx.ir_terms[i].count = 0;
        } else if fam == IR_XOR { ctx.ir_terms[i].count = t.count & 1; }
        else if fam == IR_ADD {
            // A coefficient, reduced to the width: 0 drops the term.
            ctx.ir_terms[i].count = wrapped(t.count, bits, false);
            if ctx.ir_terms[i].count != 0 && !subtracted(ctx.ir_terms[i].count, bits) { added++; }
        } else { ctx.ir_terms[i].count = 1; }
        i++;
    }
    // Adjacent narrow loads of one place's bytes, each shifted to its bytes'
    // place, as one wider load (B2.4).
    if fam == IR_OR || fam == IR_ADD { combined_loads(bits, signed, mark, fam == IR_ADD); }
    if fam == IR_ADD {
        factored(bits, signed, mark);
        // A term z + c counted k times is z counted k times and k * c: where
        // nothing else reads it; and (B2.6) where z, or the w of z = w * m,
        // is another term too, which it adds to (spills' across_call, p + 9t
        // of p = a + 1 and t = 5a: 46a + 1, as clang folds it), or where z
        // is a product by a constant that k multiplies (an affine step
        // unrolled, a * (h * a + b): h * a^2 + a * b).
        added = 0;
        i = mark;
        while i < ctx.ir_terms.len {
            let k = ctx.ir_terms[i].count;
            let y = ctx.ir_values[ctx.ir_terms[i].value];
            if k != 0 && y.op == IR_ADD && y.bits == bits && y.signed == signed && ctx.ir_values[the_value(y.b)].op == IR_CONST {
                var z = the_value(y.a);
                var m = 1 as u64;
                let w = ctx.ir_values[z];
                let scaled = w.op == IR_MUL && w.bits == bits && w.signed == signed && ctx.ir_values[the_value(w.b)].op == IR_CONST;
                let base = if scaled { the_value(w.a) } else { z };
                var other = -1;
                var j = mark;
                while j < ctx.ir_terms.len {
                    if j != i && ctx.ir_terms[j].count != 0 && (ctx.ir_terms[j].value == z || ctx.ir_terms[j].value == base) && other < 0 { other = j; }
                    j++;
                }
                if other >= ctx.ir_terms.len { other = -1; }
                if ctx.ir_terms[i].alone || other >= 0 || (k != 1 && scaled) {
                    total = wrapped(total + k * ctx.ir_values[the_value(y.b)].constant, bits, signed);
                    if other >= 0 && other < ctx.ir_terms.len && ctx.ir_terms[other].value == base && scaled { z = base; m = ctx.ir_values[the_value(w.b)].constant; }
                    ctx.ir_terms[i].value = z;
                    ctx.ir_terms[i].count = wrapped(k * m, bits, false);
                    if other >= 0 && other < ctx.ir_terms.len { ctx.ir_terms[other].count = wrapped(ctx.ir_terms[other].count + k * m, bits, false); ctx.ir_terms[i].count = 0; }
                }
            }
            i++;
        }
        i = mark;
        while i < ctx.ir_terms.len {
            if ctx.ir_terms[i].count != 0 && !subtracted(ctx.ir_terms[i].count, bits) { added++; }
            i++;
        }
        // 7x beside another term added is 8x, lea's index of the sum, less
        // x: two instructions where 7x alone takes two and its sum a third.
        // But the sum and the subtraction then come after the other terms,
        // a cycle more on their path: where they are ready later than x by
        // more than a cycle, 7x is computed beside them instead, as clang
        // does (mul's sum_i16, a * 17 + b * 7, timed 14% slower in latency
        // as (17a + 8b) - b).
        if added >= 2 {
            let terms = ctx.ir_terms.len;
            i = mark;
            while i < terms {
                if ctx.ir_terms[i].count == 7 && term_ready(i, bits, mark, terms) <= ctx.ir_values[ctx.ir_terms[i].value].depth + 1 {
                    ctx.ir_terms[i].count = 8;
                    ctx.ir_terms.push(IrTerm { value: ctx.ir_terms[i].value, count: width_mask(bits) });
                }
                i++;
            }
        }
    }
    // A coefficient whose negation is the smaller is subtracted, as the
    // product by its negation; but with nothing to subtract it from, the
    // first that is not 1 or -1 is added, a product by itself.
    if fam == IR_ADD {
        i = mark;
        while i < ctx.ir_terms.len {
            let k = ctx.ir_terms[i].count;
            if k != 0 {
                var negative = subtracted(k, bits);
                if negative && added == 0 && total == 0 && wrapped(0 - k, bits, false) != 1 { negative = false; added++; }
                let magnitude = if negative { wrapped(0 - k, bits, false) } else { k };
                if magnitude != 1 { ctx.ir_terms[i].value = operation(IR_MUL, bits, signed, ctx.ir_terms[i].value, some_value(constant(bits, signed, magnitude))); }
                if negative { ctx.ir_terms[i].count = 2; } else { ctx.ir_terms[i].count = 1; }
            }
            i++;
        }
    }
    if fam != IR_AND { rotates(fam, bits, mark); }
    if fam != IR_ADD { shifted_alike(fam, bits, signed, mark); }
    let op = if fam == IR_ADD { IR_ADD } else { fam };
    // The constant is a term ready at once, so it joins the term ready
    // soonest, off the path of the one ready last; one that changes nothing
    // is left out.
    let identity = if fam == IR_AND { all_ones(bits, signed) } else { 0 as u64 };
    if total != identity { ctx.ir_terms.push(IrTerm { value: constant(bits, signed, total), count: 1 }); }
    let positive = combined(op, bits, signed, mark, 1);
    var result = positive;
    if fam == IR_ADD {
        // What is subtracted, summed first, then subtracted once.
        let subtracted = combined(IR_ADD, bits, signed, mark, 2);
        if subtracted.past > 0 {
            if positive.past > 0 { result = some_value(operation(IR_SUB, bits, signed, the_value(positive), subtracted)); }
            else { result = some_value(operation(IR_NEG, bits, signed, the_value(subtracted), MaybeValue {})); }
        }
    }
    ctx.ir_terms.resize(mark);
    if result.past == 0 { return constant(bits, signed, identity); }
    return the_value(result);
}

// A comparison of a and b of one type, a boolean: two constants folded, a
// constant second, the same value compared with itself folded, and the
// unsigned comparisons with 0 and 1 that are tests of 0 written as such.
recursive fn comparison(op: i64, first: ValueId, second: ValueId) -> ValueId {
    var o = op; var a = first; var b = second;
    let p0 = ctx.ir_values[a]; let q0 = ctx.ir_values[b];
    if p0.op == IR_CONST && q0.op == IR_CONST { return constant(8, false, bit_of(compared(o, p0.bits, p0.signed, p0.constant, q0.constant))); }
    if p0.op == IR_CONST { o = swapped_compare(o); a = second; b = first; }
    if a == b { return constant(8, false, bit_of(o == IR_EQ || o == IR_LE || o == IR_GE)); }
    let p = ctx.ir_values[a]; let q = ctx.ir_values[b];
    // (x & m) == m for m of one bit is (x & m) != 0, a test.
    if (o == IR_EQ || o == IR_NE) && p.op == IR_AND && q.op == IR_CONST {
        let k = ctx.ir_values[the_value(p.b)];
        let m = q.constant & width_mask(p.bits);
        if k.op == IR_CONST && k.constant & width_mask(p.bits) == m && m != 0 && m & (m - 1) == 0 {
            return comparison(inverse_compare(o), a, constant(p.bits, p.signed, 0));
        }
    }
    if q.op == IR_CONST && !p.signed {
        let c = wrapped(q.constant, p.bits, false);
        if c == 0 && o == IR_GT { o = IR_NE; }
        if c == 0 && o == IR_LE { o = IR_EQ; }
        if c == 0 && o == IR_GE { return constant(8, false, 1); }
        if c == 0 && o == IR_LT { return constant(8, false, 0); }
        if c == 1 && o == IR_LT { o = IR_EQ; b = constant(p.bits, false, 0); }
        if c == 1 && o == IR_GE { o = IR_NE; b = constant(p.bits, false, 0); }
    }
    // Against the type's least or greatest value: a constant, or == and !=.
    if q.op == IR_CONST {
        let c = wrapped(q.constant, p.bits, p.signed);
        let least = if p.signed { wrapped((1 as u64) << (p.bits - 1), p.bits, true) } else { 0 as u64 };
        let most = if p.signed { ((1 as u64) << (p.bits - 1)) - 1 } else { width_mask(p.bits) };
        if (o == IR_LT && c == least) || (o == IR_GT && c == most) { return constant(8, false, 0); }
        if (o == IR_GE && c == least) || (o == IR_LE && c == most) { return constant(8, false, 1); }
        if (o == IR_LE && c == least) || (o == IR_GE && c == most) { o = IR_EQ; }
        if (o == IR_GT && c == least) || (o == IR_LT && c == most) { o = IR_NE; }
    }
    return numbered(IrValue { op: o, bits: 8, signed: false, a: some_value(a), b: some_value(b), boolean: true });
}
// c ? k : 0 as a value computed already, where it is one: c itself for a
// boolean c and k 1; z & m for c a test that bit m of z is set and k m.
fn selected_bit(c: ValueId, k: u64, bits: i64) -> MaybeValue {
    let x = ctx.ir_values[c];
    if x.op == IR_NE && ctx.ir_values[the_value(x.b)].op == IR_CONST && ctx.ir_values[the_value(x.b)].constant == 0 {
        let p = ctx.ir_values[the_value(x.a)];
        if p.op == IR_AND && ctx.ir_values[the_value(p.b)].op == IR_CONST {
            let m = ctx.ir_values[the_value(p.b)].constant & width_mask(p.bits);
            if m == k && m != 0 && m & (m - 1) == 0 && m <= width_mask(bits) && p.bits <= bits { return some_value(the_value(x.a)); }
        }
    }
    // A comparison would be kept as a value (setcc) for it: only a boolean
    // that is a value already.
    if k == 1 && boolean_value(c) && !is_compare(x.op) { return some_value(c); }
    return MaybeValue {};
}
// What value v is where comparison x of p and q (holding, or not, as holds
// says) means p == q: the arm of a select whose comparison of p and q that
// decides, 0 for p - q, q - p and p ^ q; v itself otherwise.
recursive fn where_equal(v: ValueId, x: IrValue, holds: bool) -> MaybeValue {
    let z = ctx.ir_values[v];
    if z.op == IR_SELECT {
        let d = decided(x, holds, the_value(z.c));
        if d < 0 { return some_value(v); }
        return where_equal(if d == 1 { the_value(z.a) } else { the_value(z.b) }, x, holds);
    }
    let same = (z.a.past == x.a.past && z.b.past == x.b.past) || (z.a.past == x.b.past && z.b.past == x.a.past);
    if (z.op == IR_SUB || z.op == IR_XOR) && z.b.past > 0 && same { return some_value(constant(z.bits, z.signed, 0)); }
    return some_value(v);
}
// c ? ones : 0 where c tests that bit j of z is set: the bit copied into
// every bit, (z << (31 - j)) >> 31 arithmetic in 32 bits (63 in 64), two
// instructions off the other arm's path, as clang and GCC write `if z & m
// != 0 { x ^= ones; }`.
fn spread_bit(c: ValueId, bits: i64) -> MaybeValue {
    let x = ctx.ir_values[c];
    if x.op != IR_NE || ctx.ir_values[the_value(x.b)].op != IR_CONST || ctx.ir_values[the_value(x.b)].constant != 0 { return MaybeValue {}; }
    let p = ctx.ir_values[the_value(x.a)];
    if p.op != IR_AND || ctx.ir_values[the_value(p.b)].op != IR_CONST || p.bits > bits { return MaybeValue {}; }
    let m = ctx.ir_values[the_value(p.b)].constant & width_mask(p.bits);
    if m == 0 || m & (m - 1) != 0 { return MaybeValue {}; }
    let wide: i64 = if bits > 32 { 64 } else { 32 };
    let top = (wide - 1) as u64;
    let up = operation(IR_SHL, wide, false, converted_to(the_value(p.a), wide, false), some_value(count_constant(top - log2(m))));
    let spread = operation(IR_SHR, wide, true, converted_to(up, wide, true), some_value(count_constant(top)));
    return some_value(converted_to(spread, bits, false));
}
// Whether a value is a boolean, 0 or 1: a comparison, a boolean leaf, a
// constant 0 or 1, or & | ^ of booleans.
recursive fn boolean_value(v: ValueId) -> bool {
    let x = ctx.ir_values[v];
    if is_compare(x.op) || x.boolean { return true; }
    if x.op == IR_CONST { return x.constant == 0 || x.constant == 1; }
    if (x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR) && x.bits == 8 { return boolean_value(the_value(x.a)) && boolean_value(the_value(x.b)); }
    return false;
}
// What comparison c says of comparison y, where c holds (holds true) or
// does not: 1 that y holds, 0 that it does not, -1 neither (or another
// operand).
fn decided(x: IrValue, holds: bool, y: ValueId) -> i64 {
    let z = ctx.ir_values[y];
    if !is_compare(z.op) { return -1; }
    var zo = z.op;
    if x.a.past == z.b.past && x.b.past == z.a.past { zo = swapped_compare(zo); }
    else if x.a.past != z.a.past || x.b.past != z.b.past { return -1; }
    let known = if holds { outcomes(x.op) } else { 7 & ~outcomes(x.op) };
    if known & outcomes(zo) == 0 { return 0; }
    if known & ~outcomes(zo) == 0 { return 1; }
    return -1;
}
// The outcomes (less 1, equal 2, greater 4) where comparison op holds, and
// the comparison of such a set (-1 for none or all).
fn outcomes(op: i64) -> i64 {
    if op == IR_EQ { return 2; }
    if op == IR_NE { return 5; }
    if op == IR_LT { return 1; }
    if op == IR_LE { return 3; }
    if op == IR_GT { return 4; }
    return 6;
}
fn of_outcomes(m: i64) -> i64 {
    if m == 1 { return IR_LT; }
    if m == 2 { return IR_EQ; }
    if m == 3 { return IR_LE; }
    if m == 4 { return IR_GT; }
    if m == 5 { return IR_NE; }
    if m == 6 { return IR_GE; }
    return -1;
}
// Two comparisons of the same operands combined by & or |: one comparison
// of the outcomes either or both admit, or a constant; none otherwise.
fn combined_compare(op: i64, first: ValueId, second: ValueId) -> MaybeValue {
    let x = ctx.ir_values[first]; let y = ctx.ir_values[second];
    if !is_compare(x.op) || !is_compare(y.op) { return MaybeValue {}; }
    // Two values of one type tested against 0 alike: x < 0 || y < 0 is
    // (x | y) < 0, x < 0 && y < 0 is (x & y) < 0, x >= 0 && y >= 0 is
    // (x | y) >= 0, x == 0 && y == 0 is (x | y) == 0, x != 0 || y != 0 is
    // (x | y) != 0, as clang writes them.
    let p = ctx.ir_values[the_value(x.a)]; let q = ctx.ir_values[the_value(y.a)];
    let xz = ctx.ir_values[the_value(x.b)]; let yz = ctx.ir_values[the_value(y.b)];
    if x.op == y.op && xz.op == IR_CONST && xz.constant == 0 && yz.op == IR_CONST && yz.constant == 0 && p.bits == q.bits && p.signed == q.signed && x.a.past != y.a.past {
        var joined = -1;
        if p.signed && x.op == IR_LT { joined = if op == IR_OR { IR_OR } else { IR_AND }; }
        if p.signed && x.op == IR_GE && op == IR_AND { joined = IR_OR; }
        if x.op == IR_EQ && op == IR_AND { joined = IR_OR; }
        if x.op == IR_NE && op == IR_OR { joined = IR_OR; }
        if joined >= 0 {
            let v = operation(joined, p.bits, p.signed, the_value(x.a), y.a);
            return some_value(comparison(x.op, v, the_value(x.b)));
        }
    }
    var yo = y.op;
    if x.a.past == y.b.past && x.b.past == y.a.past { yo = swapped_compare(yo); }
    else if x.a.past != y.a.past || x.b.past != y.b.past { return MaybeValue {}; }
    let m = if op == IR_AND { outcomes(x.op) & outcomes(yo) } else { outcomes(x.op) | outcomes(yo) };
    if m == 0 { return some_value(constant(8, false, 0)); }
    if m == 7 { return some_value(constant(8, false, 1)); }
    return some_value(comparison(of_outcomes(m), the_value(x.a), the_value(x.b)));
}
// c ? a : b: a constant condition taking an arm, two arms alike one.
recursive fn selection(c: ValueId, a: ValueId, b: ValueId) -> ValueId {
    let x = ctx.ir_values[c];
    if x.op == IR_CONST { return if x.constant != 0 { a } else { b }; }
    if a == b { return a; }
    // A condition of comparisons joined by & or |, or inverted, as selects
    // of each, as clang writes them: c1 && c2 ? a : b is c1 ? (c2 ? a : b) :
    // b, c1 || c2 ? a : b is c1 ? a : (c2 ? a : b), and !c swaps the arms.
    if (x.op == IR_AND || x.op == IR_OR) && x.bits == 8 && boolean_value(the_value(x.a)) && boolean_value(the_value(x.b)) {
        if x.op == IR_AND { return selection(the_value(x.a), selection(the_value(x.b), a, b), b); }
        return selection(the_value(x.a), a, selection(the_value(x.b), a, b));
    }
    if x.op == IR_XOR && x.bits == 8 && boolean_value(the_value(x.a)) && ctx.ir_values[the_value(x.b)].op == IR_CONST && ctx.ir_values[the_value(x.b)].constant == 1 { return selection(the_value(x.a), b, a); }
    // c ? y op k : y for op + ^ |, where c ? k : 0 is a value already: a
    // boolean c and k 1 (c itself), or a test of one bit m of z and k m
    // (z & m). Then y op that, one instruction on y's path, as clang
    // writes it (`if f { n += 1; }` is n + f).
    let then_arm = ctx.ir_values[a];
    if (then_arm.op == IR_ADD || then_arm.op == IR_XOR || then_arm.op == IR_OR) && the_value(then_arm.a) == b && ctx.ir_values[the_value(then_arm.b)].op == IR_CONST {
        let k = ctx.ir_values[the_value(then_arm.b)].constant & width_mask(then_arm.bits);
        let bit = selected_bit(c, k, then_arm.bits);
        if bit.past > 0 { return operation(then_arm.op, then_arm.bits, then_arm.signed, b, some_value(converted_to(the_value(bit), then_arm.bits, then_arm.signed))); }
    }
    // And c ? ~y : y, y ^ (c ? ones : 0), where c tests one bit.
    if then_arm.op == IR_NOT && the_value(then_arm.a) == b {
        let mask = spread_bit(c, then_arm.bits);
        if mask.past > 0 { return operation(IR_XOR, then_arm.bits, then_arm.signed, b, some_value(converted_to(the_value(mask), then_arm.bits, then_arm.signed))); }
    }
    // p == q ? k : e, where e is k wherever p == q holds: e, a comparison
    // and a cmov less, which neither C compiler sees (`if a == b { return
    // 0; } if a < b { return b - a; } return a - b;`). Likewise p != q ?
    // e : k.
    if x.op == IR_EQ || x.op == IR_NE {
        let k = if x.op == IR_EQ { a } else { b };
        let e = if x.op == IR_EQ { b } else { a };
        let kv = ctx.ir_values[k];
        if kv.op == IR_CONST {
            let w = where_equal(e, x, x.op == IR_EQ);
            if w.past > 0 {
                let wv = ctx.ir_values[the_value(w)];
                if wv.op == IR_CONST && wv.bits == kv.bits && wv.signed == kv.signed && wv.constant == kv.constant { return e; }
            }
        }
    }
    // An arm that is a select on a comparison of the same operands, which
    // the condition decides: its arm.
    if is_compare(x.op) {
        let p = ctx.ir_values[a];
        if p.op == IR_SELECT {
            let d = decided(x, true, the_value(p.c));
            if d >= 0 { return selection(c, if d == 1 { the_value(p.a) } else { the_value(p.b) }, b); }
        }
        let q = ctx.ir_values[b];
        if q.op == IR_SELECT {
            let d = decided(x, false, the_value(q.c));
            if d >= 0 { return selection(c, a, if d == 1 { the_value(q.a) } else { the_value(q.b) }); }
        }
    }
    let y = ctx.ir_values[a];
    let z = ctx.ir_values[b];
    // c ? 1 : 0 is c, 0 or 1 in its register; c ? 0 : 1 is !c.
    if y.op == IR_CONST && z.op == IR_CONST && y.bits >= 8 {
        if wrapped(y.constant, y.bits, false) == 1 && z.constant == 0 { return converted_to(c, y.bits, y.signed); }
        if y.constant == 0 && wrapped(z.constant, z.bits, false) == 1 {
            let n = if is_compare(x.op) { comparison(inverse_compare(x.op), the_value(x.a), the_value(x.b)) } else { operation(IR_XOR, 8, false, c, some_value(constant(8, false, 1))) };
            return converted_to(n, y.bits, y.signed);
        }
    }
    return numbered(IrValue { op: IR_SELECT, bits: y.bits, signed: y.signed, a: some_value(a), b: some_value(b), c: some_value(c) });
}

// Old value v's new value, rebuilt once.
recursive fn rebuilt(v: ValueId) -> ValueId {
    let x = ctx.ir_values[v];
    if x.map.past > 0 { return the_value(x.map); }
    var n = v;
    if x.op == IR_CONST { n = constant(x.bits, x.signed, x.constant); }
    // A frame area's address (B2.4): numbered by its offset; and (B3)
    // gg_globals' at an offset.
    else if x.op == IR_FRAME { n = numbered(IrValue { op: IR_FRAME, bits: 64, signed: false, constant: x.constant }); }
    else if x.op == IR_GLOBAL { n = numbered(IrValue { op: IR_GLOBAL, bits: 64, signed: false, constant: x.constant }); }
    else if x.op == IR_LIT { n = numbered(IrValue { op: IR_LIT, bits: 64, signed: false, constant: x.constant }); }
    else if x.op == IR_MLOAD || x.op == IR_MSTORE || x.op == IR_CHECK { n = rebuilt_memory(v); }
    else if x.op == IR_SELECT {
        let c = rebuilt(the_value(x.c)); let a = rebuilt(the_value(x.a));
        n = selection(c, a, rebuilt(the_value(x.b)));
    }
    else if x.op == IR_CONVERT && x.exact {
        let a = rebuilt(the_value(x.a));
        n = if ctx.ir_values[a].bits == x.bits && ctx.ir_values[a].signed == x.signed { a } else { numbered(IrValue { op: IR_CONVERT, bits: x.bits, signed: x.signed, a: some_value(a), exact: true }) };
    }
    else if x.op == IR_CONVERT { n = converted_to(rebuilt(the_value(x.a)), x.bits, x.signed); }
    else if family(x.op) != 0 { n = chain(v); }
    else if x.b.past == 0 { n = operation(x.op, x.bits, x.signed, rebuilt(the_value(x.a)), MaybeValue {}); }
    else {
        let a = rebuilt(the_value(x.a));
        n = operation(x.op, x.bits, x.signed, a, some_value(rebuilt(the_value(x.b))));
    }
    // A division keeps its place in the block's order (memory.goose): its
    // panic and a bounds check's come in the order the C reaches them.
    if (x.op == IR_UDIV || x.op == IR_UMOD) && ctx.ir_values[n].op == x.op && ctx.ir_values[n].seq == 0 { ctx.ir_values[n].seq = x.seq; }
    // Its source line (`--lines`), where the value is a new one.
    if ctx.ir_values[n].pos == 0 { ctx.ir_values[n].pos = x.pos; }
    ctx.ir_values[v].map = some_value(n);
    return n;
}

// A memory operation rebuilt (memory.goose): its operands rebuilt, a
// constant index folded into the displacement, and a bounds check that
// always holds (a constant index under a constant length, an unsigned index
// of fewer bits than the length can count, an index masked below it)
// dropped: the check of a 64-bit 0 against 1, which nothing emits.
recursive fn rebuilt_memory(v: ValueId) -> ValueId {
    let x = ctx.ir_values[v];
    var y = x;
    y.map = MaybeValue {}; y.uses = 0; y.user = MaybeValue {};
    if x.a.past > 0 { y.a = some_value(rebuilt(the_value(x.a))); }
    if x.b.past > 0 { y.b = some_value(rebuilt(the_value(x.b))); }
    if x.c.past > 0 { y.c = some_value(rebuilt(the_value(x.c))); }
    if (x.op == IR_MLOAD || x.op == IR_MSTORE) && y.b.past > 0 && ctx.ir_values[the_value(y.b)].op == IR_CONST {
        let k = ctx.ir_values[the_value(y.b)].constant as! i64;
        let disp = (y.constant as! i64) + k * y.index;
        if disp >= -2147483648 && disp <= 2147483647 { y.constant = disp as! u64; y.b = MaybeValue {}; }
    }
    // A base that is p + q, of no index: [p+q], as a slice's moved pointer
    // is read (slices' tail_first: movzx eax, byte [rdi+rdx], clang's); a
    // base that is p + c: the displacement grows by c.
    if (x.op == IR_MLOAD || x.op == IR_MSTORE) && y.a.past > 0 {
        let base = ctx.ir_values[the_value(y.a)];
        if base.op == IR_ADD && base.bits == 64 && base.b.past > 0 {
            let q = ctx.ir_values[the_value(base.b)];
            if q.op == IR_CONST {
                let disp = (y.constant as! i64) + (q.constant as! i64);
                if disp >= -2147483648 && disp <= 2147483647 { y.constant = disp as! u64; y.a = base.a; }
            } else if y.b.past == 0 && ctx.ir_values[the_value(base.a)].op != IR_CONST {
                y.a = base.a; y.b = base.b; y.index = 1;
            }
        }
    }
    // A base of gg_globals at an offset (B3: a reference to a global, an
    // inlined callee's): gg_globals at 0, the offset in the displacement, so
    // that every place of gg_globals has one base.
    if (x.op == IR_MLOAD || x.op == IR_MSTORE) && y.a.past > 0 && ctx.ir_values[the_value(y.a)].op == IR_GLOBAL && ctx.ir_values[the_value(y.a)].constant != 0 {
        let disp = (y.constant as! i64) + (ctx.ir_values[the_value(y.a)].constant as! i64);
        if disp >= -2147483648 && disp <= 2147483647 { y.constant = disp as! u64; y.a = some_value(numbered(IrValue { op: IR_GLOBAL, bits: 64, signed: false, constant: 0 })); }
    }
    // An index q << k: q at a scale 2^k times larger, up to 8 (from_array:
    // [rdi+rsi*4]); an index q + c: q, the displacement c times the scale
    // larger (last_byte: [rdi+rsi-1]), as the C compilers address them.
    if (x.op == IR_MLOAD || x.op == IR_MSTORE) && y.b.past > 0 {
        var more = true;
        while more {
            more = false;
            let q = ctx.ir_values[the_value(y.b)];
            // Through a change of signedness alone (a slice's offset).
            if q.op == IR_CONVERT && q.bits == 64 && q.a.past > 0 && ctx.ir_values[the_value(q.a)].bits == 64 { y.b = q.a; more = true; continue; }
            if q.bits != 64 || q.b.past == 0 || ctx.ir_values[the_value(q.b)].op != IR_CONST { break; }
            let k = ctx.ir_values[the_value(q.b)].constant;
            var shift = -1;
            if q.op == IR_SHL && k <= 3 { shift = k as! i64; }
            if q.op == IR_MUL && (k == 1 || k == 2 || k == 4 || k == 8) { shift = if k == 1 { 0 } else if k == 2 { 1 } else if k == 4 { 2 } else { 3 }; }
            if shift >= 0 && (y.index << shift) <= 8 {
                y.index = y.index << shift; y.b = q.a; more = true;
            } else if q.op == IR_ADD && ctx.ir_values[the_value(q.a)].op != IR_CONST {
                let c = k as! i64;
                if c >= -2147483648 && c <= 2147483647 {
                    let disp = (y.constant as! i64) + c * y.index;
                    if disp >= -2147483648 && disp <= 2147483647 { y.constant = disp as! u64; y.b = q.a; more = true; }
                }
            }
        }
    }
    // A check of x - c against x, for a constant 0 < c < 2^63: it panics
    // where x < c, which is the check of c against x, `above` (last_byte's
    // t = s[^1..] checks len - 1 > len: len == 0; cmp rsi, 1; jb .Lslice).
    if x.op == IR_CHECK && y.a.past > 0 && y.b.past > 0 {
        let d = ctx.ir_values[the_value(y.a)];
        if d.op == IR_ADD && d.bits == 64 && d.a.past > 0 && the_value(d.a) == the_value(y.b) && d.b.past > 0 && ctx.ir_values[the_value(d.b)].op == IR_CONST {
            let k = ctx.ir_values[the_value(d.b)].constant;
            if k >= 9223372036854775809 {
                y.a = some_value(constant(64, true, (~k) + 1)); y.constant = 1;
            }
        }
    }
    if x.op == IR_CHECK && check_holds(the_value(y.a), the_value(y.b), y.constant != 0) { return constant(64, true, 0); }
    // A check of c - x against a constant length, where a check earlier in
    // the block holds x at most m: c - x is in c - m..c (for c >= m), under
    // the length where c is (arrays' xor_pair: a[i] ^ a[3 - i], which clang
    // checks once).
    if x.op == IR_CHECK && ctx.ir_values[the_value(y.b)].op == IR_CONST {
        let d = ctx.ir_values[the_value(y.a)];
        let len = ctx.ir_values[the_value(y.b)].constant;
        if d.op == IR_SUB && d.bits == 64 && d.a.past > 0 && d.b.past > 0 && ctx.ir_values[the_value(d.a)].op == IR_CONST {
            let c = ctx.ir_values[the_value(d.a)].constant;
            let under = if y.constant != 0 { c <= len } else { c < len };
            var j = now.opt_first;
            while under && c < 9223372036854775808 && j < ctx.ir_values.len {
                let z = ctx.ir_values[j];
                if z.op == IR_CHECK && z.seq < y.seq && z.a.past > 0 && the_value(z.a) == the_value(d.b) && ctx.ir_values[the_value(z.b)].op == IR_CONST {
                    let l = ctx.ir_values[the_value(z.b)].constant;
                    if l < 9223372036854775808 && (z.constant != 0 || l >= 1) {
                        let m = if z.constant != 0 { l } else { l - 1 };
                        if c >= m { return constant(64, true, 0); }
                    }
                }
                j++;
            }
        }
    }
    // A load after a store of the same place and width, with no store
    // between that may write any of its bytes: the value stored (arrays'
    // bump32, a[i] += 1 then a[i], which clang returns from the register;
    // read back through memory it timed 68% slower in latency). Since B2.4
    // past stores to other bytes of the same base (ChaCha20's state, each
    // word stored by one quarter round and read by the next of the other
    // round).
    if x.op == IR_MLOAD {
        var j = ctx.ir_values.len;
        while j > now.opt_first {
            j--;
            let z = ctx.ir_values[j];
            if z.op != IR_MSTORE || z.epoch >= y.epoch { continue; }
            if z.bits == y.bits && z.boolean == y.boolean && z.a.past == y.a.past && z.b.past == y.b.past && z.constant == y.constant && z.index == y.index && z.c.past > 0 {
                let v = the_value(z.c);
                if ctx.ir_values[v].bits == y.bits && ctx.ir_values[v].signed == y.signed { return v; }
                break;
            }
            if !disjoint_places(z, y) { break; }
        }
    }
    return numbered(y);
}
// B2.4: a term of an | or + chain that is a narrow load's bytes at their
// place: an unsigned load of 8 or 16 bits zero-extended, shifted left by a
// multiple of 8 or not. Its load, or none, and the shift.
struct LoadPiece { load: MaybeValue = MaybeValue {}, shift: i64 = 0 }
fn term_piece(t: IrTerm, add: bool) -> LoadPiece {
    if t.count == 1 { return load_piece(t.value); }
    // A + chain's coefficient 2^k, k a multiple of 8: a shift by k.
    if !add || t.count == 0 || t.count & (t.count - 1) != 0 { return LoadPiece {}; }
    let k = log2(t.count) as! i64;
    if k % 8 != 0 { return LoadPiece {}; }
    var p = load_piece(t.value);
    if p.load.past == 0 || p.shift != 0 { return LoadPiece {}; }
    p.shift = k;
    return p;
}
fn load_piece(v: ValueId) -> LoadPiece {
    var x = ctx.ir_values[v];
    var shift = 0;
    if x.op == IR_SHL && x.b.past > 0 && ctx.ir_values[the_value(x.b)].op == IR_CONST {
        let k = ctx.ir_values[the_value(x.b)].constant & ((x.bits - 1) as u64);
        if k % 8 != 0 { return LoadPiece {}; }
        shift = k as! i64;
        x = ctx.ir_values[the_value(x.a)];
    }
    if x.op != IR_CONVERT || x.signed || x.a.past == 0 { return LoadPiece {}; }
    let l = ctx.ir_values[the_value(x.a)];
    if l.op != IR_MLOAD || l.signed || l.boolean || (l.bits != 8 && l.bits != 16) { return LoadPiece {}; }
    return LoadPiece { load: x.a, shift: shift };
}
// The terms of a chain from `mark` that are pieces of one place's
// consecutive bytes, the first at shift 0 and each the next width up, taken
// as one load of 16, 32 or 64 bits, zero-extended (t[0] | t[1] << 8, t[0] +
// t[1] * 256: one 16-bit load, as clang reads them). Each piece's load had
// its check (they stay, and come first), and no store lies between them
// (one epoch).
fn combined_loads(bits: i64, signed: bool, mark: i64, add: bool) {
    let end = ctx.ir_terms.len;
    var i = mark;
    while i < end {
        let t = ctx.ir_terms[i];
        let p0 = term_piece(t, add);
        if p0.load.past == 0 || p0.shift != 0 { i++; continue; }
        let l0 = ctx.ir_values[the_value(p0.load)];
        let w = l0.bits;
        // The longest run from l0: pieces j = 1.. at disp + j * w / 8 and
        // shift j * w.
        var n = 1;
        var more = true;
        while more && (n + 1) * w <= bits && (n + 1) * w <= 64 {
            more = false;
            var j = mark;
            while j < end {
                let u = ctx.ir_terms[j];
                let pj = term_piece(u, add);
                if pj.load.past > 0 && pj.shift == n * w {
                    let lj = ctx.ir_values[the_value(pj.load)];
                    if lj.bits == w && lj.a.past == l0.a.past && lj.b.past == l0.b.past && (lj.b.past == 0 || lj.index == l0.index) && lj.epoch == l0.epoch && (lj.constant as! i64) == (l0.constant as! i64) + n * (w / 8) { more = true; }
                }
                j++;
            }
            if more { n++; }
        }
        // A width a load has: 16, 32 or 64 bits.
        while n > 1 && n * w != 16 && n * w != 32 && n * w != 64 { n--; }
        if n < 2 { i++; continue; }
        var seq = l0.seq;
        for k in 1..n {
            var j = mark;
            while j < end {
                let u = ctx.ir_terms[j];
                let pj = term_piece(u, add);
                if pj.load.past > 0 && pj.shift == k * w {
                    let lj = ctx.ir_values[the_value(pj.load)];
                    if lj.bits == w && lj.a.past == l0.a.past && lj.b.past == l0.b.past && (lj.b.past == 0 || lj.index == l0.index) && lj.epoch == l0.epoch && (lj.constant as! i64) == (l0.constant as! i64) + k * (w / 8) {
                        if lj.seq < seq { seq = lj.seq; }
                        ctx.ir_terms[j].count = 0;
                        break;
                    }
                }
                j++;
            }
        }
        var wide = l0;
        wide.bits = n * w; wide.signed = false; wide.seq = seq;
        wide.map = MaybeValue {}; wide.uses = 0; wide.user = MaybeValue {};
        let load = numbered(wide);
        ctx.ir_values[load].seq = seq;
        ctx.ir_terms[i].value = converted_to(load, bits, signed);
        ctx.ir_terms[i].count = 1;
        i++;
    }
    // B2.5: two bytes in the other order, the first shifted up by 8 (a
    // big-endian 16-bit field): one 16-bit load rotated by 8, movzx of a word
    // and rol ax, 8, as clang and GCC write it (combine's be16 timed 1.10
    // to 1.12 times their code in latency with two byte loads).
    if bits < 16 { return; }
    i = mark;
    while i < end {
        let hi = term_piece(ctx.ir_terms[i], add);
        if hi.load.past == 0 || hi.shift != 8 || ctx.ir_terms[i].count == 0 { i++; continue; }
        let lh = ctx.ir_values[the_value(hi.load)];
        if lh.bits != 8 { i++; continue; }
        var j = mark;
        while j < end {
            let lo = term_piece(ctx.ir_terms[j], add);
            if j != i && lo.load.past > 0 && lo.shift == 0 && ctx.ir_terms[j].count != 0 {
                let ll = ctx.ir_values[the_value(lo.load)];
                if ll.bits == 8 && ll.a.past == lh.a.past && ll.b.past == lh.b.past && (ll.b.past == 0 || ll.index == lh.index) && ll.epoch == lh.epoch && (ll.constant as! i64) == (lh.constant as! i64) + 1 {
                    var wide = lh;
                    wide.bits = 16; wide.signed = false; wide.seq = if ll.seq < lh.seq { ll.seq } else { lh.seq };
                    wide.map = MaybeValue {}; wide.uses = 0; wide.user = MaybeValue {};
                    let load = numbered(wide);
                    ctx.ir_values[load].seq = wide.seq;
                    let swapped = operation(IR_ROTL, 16, false, load, some_value(count_constant(8)));
                    ctx.ir_terms[i].value = converted_to(swapped, bits, signed);
                    ctx.ir_terms[i].count = 1;
                    ctx.ir_terms[j].count = 0;
                    break;
                }
            }
            j++;
        }
        i++;
    }
}
// B2.4: whether two loads or stores touch no byte in common, as far as
// their addresses show: the same base and the same index (or none), their
// displacements apart by at least the one's width.
fn disjoint_places(x: IrValue, y: IrValue) -> bool {
    if x.a.past != y.a.past || x.b.past != y.b.past || (x.b.past > 0 && x.index != y.index) { return false; }
    let xs = x.constant as! i64; let ys = y.constant as! i64;
    let xn = if x.bits < 8 { 1 } else { x.bits / 8 }; let yn = if y.bits < 8 { 1 } else { y.bits / 8 };
    return xs + xn <= ys || ys + yn <= xs;
}
// B2.4: whether store s is dead: a later store of the block writes the
// same bytes, and between them (in the block's order) no load may read them
// and no check or division may panic (gg_fail sees the memory).
fn dead_store(s: ValueId) -> bool {
    let x = ctx.ir_values[s];
    if x.op != IR_MSTORE { return false; }
    var later = -1;
    var j = now.opt_first;
    while j < ctx.ir_values.len {
        let z = ctx.ir_values[j];
        if z.op == IR_MSTORE && z.seq > x.seq && z.bits == x.bits && z.a.past == x.a.past && z.b.past == x.b.past && z.constant == x.constant && (z.b.past == 0 || z.index == x.index) {
            if later < 0 || z.seq < ctx.ir_values[later].seq { later = j; }
        }
        j++;
    }
    if later < 0 { return false; }
    let until = ctx.ir_values[later].seq;
    j = now.opt_first;
    while j < ctx.ir_values.len {
        let z = ctx.ir_values[j];
        if z.seq > x.seq && z.seq < until {
            if z.op == IR_MLOAD && !disjoint_places(z, x) { return false; }
            if z.op == IR_CHECK || z.op == IR_UDIV || z.op == IR_UMOD { return false; }
        }
        j++;
    }
    return true;
}
// Whether the bounds check of index a against length b, panicking where a
// >= b (or a > b, `above`) as unsigned 64-bit values, always passes.
fn check_holds(a: ValueId, b: ValueId, above: bool) -> bool {
    var x = ctx.ir_values[a]; let y = ctx.ir_values[b];
    // Through a zero extension of a value & k (arrays' low_index: a[i & 15]
    // of a u8 i, which clang leaves unchecked).
    if x.op == IR_CONVERT && x.a.past > 0 && !x.signed {
        let z = ctx.ir_values[the_value(x.a)];
        if z.op == IR_AND && !z.signed && z.bits < 64 { x = z; }
    }
    // index > itself, and 0 > anything, never.
    if above && (a == b || (x.op == IR_CONST && x.constant == 0)) { return true; }
    if y.op != IR_CONST { return false; }
    let len = y.constant;
    if len >= 9223372036854775808 { return false; }
    if x.op == IR_CONST { return if above { x.constant <= len } else { x.constant < len }; }
    // An unsigned value of `bits` bits widened: below 2^bits.
    var top = 0 as u64;
    if x.op == IR_CONVERT && x.a.past > 0 {
        let z = ctx.ir_values[the_value(x.a)];
        if !z.signed && z.bits < 64 && !z.boolean { top = (1 as u64) << z.bits; }
        if z.boolean { top = 2; }
    }
    // A value & k: at most k.
    if x.op == IR_AND && x.b.past > 0 && ctx.ir_values[the_value(x.b)].op == IR_CONST {
        let k = ctx.ir_values[the_value(x.b)].constant & width_mask(x.bits);
        if k < 9223372036854775807 && (top == 0 || k + 1 < top) { top = k + 1; }
    }
    if top == 0 { return false; }
    return if above { top - 1 <= len } else { top <= len };
}

// The parameters of values first..last copied after them, in order, each
// the new value of its old one.
fn copied_parameters(first: i64, last: ValueId) {
    var i = first;
    while i <= last {
        let x = ctx.ir_values[i];
        ctx.ir_values[i].map = MaybeValue {};
        if x.op == IR_PARAM {
            let n = ir_value(IrValue { op: IR_PARAM, bits: x.bits, signed: x.signed, index: x.index });
            ctx.ir_values[i].map = some_value(n);
        }
        i++;
    }
}
// A value of the order being scheduled, made there.
fn placed_value(op: i64, bits: i64, signed: bool, a: ValueId, b: MaybeValue) -> ValueId { return ir_value(IrValue { op: op, bits: bits, signed: signed, a: some_value(a), b: b }); }
fn placed_constant(bits: i64, signed: bool, c: u64) -> ValueId { return ir_value(IrValue { op: IR_CONST, bits: bits, signed: signed, constant: wrapped(c, bits, signed) }); }
fn placed_shift(bits: i64, signed: bool, a: ValueId, k: u64) -> ValueId { return placed_value(IR_SHL, bits, signed, a, some_value(placed_constant(64, true, k))); }
fn placed_times(bits: i64, signed: bool, a: ValueId, m: u64) -> ValueId { return placed_value(IR_MUL, bits, signed, a, some_value(placed_constant(bits, signed, m))); }
fn power_of_two(v: i64) -> bool { return v > 0 && v & (v - 1) == 0; }
// A product by a constant as shifts, sums and products by 3, 5 or 9, each
// of which lea or a shift computes in a cycle, where clang and GCC write it
// so (imul takes three cycles): 2^k * m and m * n for m and n of 3, 5 and
// 9 (shifts and leas), 1 + 2^k * m (two leas), 2^k - 1 and 2^k + 1 (a shift
// and a subtraction or a sum), -m (a lea and a negation) and 1 - 2^k; none
// for any other, which imul computes.
fn decomposed(x: ValueId, c: u64, bits: i64, signed: bool) -> MaybeValue {
    let v = wrapped(c, bits, true) as! i64;
    if v == -9223372036854775807 - 1 { return MaybeValue {}; }
    let a = if v < 0 { 0 - v } else { v };
    let small = a == 3 || a == 5 || a == 9;
    if v < 0 {
        if small { return some_value(placed_value(IR_NEG, bits, signed, placed_times(bits, signed, x, a as! u64), MaybeValue {})); }
        if a >= 7 && power_of_two(a + 1) { return some_value(placed_value(IR_SUB, bits, signed, x, some_value(placed_shift(bits, signed, x, log2((a + 1) as! u64))))); }
        return MaybeValue {};
    }
    if small { return MaybeValue {}; }
    for m in [3, 5, 9] {
        if a % m == 0 && power_of_two(a / m) && a / m >= 2 { return some_value(placed_times(bits, signed, placed_shift(bits, signed, x, log2((a / m) as! u64)), m as! u64)); }
    }
    for m in [3, 5, 9] {
        for n in [3, 5, 9] {
            if a == m * n { return some_value(placed_times(bits, signed, placed_times(bits, signed, x, m as! u64), n as! u64)); }
        }
    }
    for m in [3, 5, 9] {
        for k in [1, 2, 3] {
            if a == 1 + (m << k) { return some_value(placed_value(IR_ADD, bits, signed, x, some_value(placed_shift(bits, signed, placed_times(bits, signed, x, m as! u64), k as! u64)))); }
        }
    }
    if a >= 7 && power_of_two(a + 1) { return some_value(placed_value(IR_SUB, bits, signed, placed_shift(bits, signed, x, log2((a + 1) as! u64)), some_value(x))); }
    // 17x is 9x + 8x, two leas ([x + x*8], then [t + x*8]), where 16x + x
    // takes a copy of x, a shift and an add: mul's sum_i16, a * 17 + b * 7,
    // timed 16% slower in throughput than GCC's code with the copy.
    if a == 17 { return some_value(placed_value(IR_ADD, bits, signed, placed_times(bits, signed, x, 9), some_value(placed_shift(bits, signed, x, 3)))); }
    if a >= 17 && power_of_two(a - 1) { return some_value(placed_value(IR_ADD, bits, signed, placed_shift(bits, signed, x, log2((a - 1) as! u64)), some_value(x))); }
    return MaybeValue {};
}
// Old value v copied after the values being scheduled, its operands first:
// the one ready later first (order 0), so that the longest chain comes
// first and the machine starts it first, the first operand's first (1), or
// the second's (2); each value lands just before the first that reads it.
// A product by a constant is decomposed here, after the chains, which
// would gather its parts into a product again.
recursive fn placed(v: ValueId, order: i64) -> ValueId {
    let x = ctx.ir_values[v];
    // A variable in a stack slot of its own is loaded again for each reader,
    // just before it, rather than held in a register from its first reader
    // to its last (an argument on the stack is loaded once in a block).
    if x.op == IR_LOAD && ctx.ir_vars[now.flow_vars + x.index].slot >= 0 && !now.opt_share_loads { return ir_value(IrValue { op: IR_LOAD, bits: x.bits, signed: x.signed, boolean: x.boolean, index: x.index, pos: x.pos }); }
    if x.map.past > 0 { return the_value(x.map); }
    var y = x;
    var second_first = order == 2;
    if (order == 0 || order == 3) && x.b.past > 0 && ctx.ir_values[the_value(x.b)].depth > ctx.ir_values[the_value(x.a)].depth { second_first = true; }
    // Orders 3 and 4: of the operands of + * & | ^, the one whose shifts
    // read the count in cl least changed goes first (cl_rank), so that cl is
    // masked, negated or offset in place after the shifts by the count
    // itself, as GCC orders rcx_masked's and clang neg_after's; and in order
    // 4, of two alike, a shift itself, so that shifts by cl, of three µops
    // each, come together and fill the µop cache's ways of six (rcx_masked:
    // two shifts and their xor with the count in that order need four ways
    // in a window, the shifts together three).
    if order >= 3 && x.b.past > 0 && (x.op == IR_ADD || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR) {
        let ra = cl_rank(the_value(x.a), 0); let rb = cl_rank(the_value(x.b), 0);
        if ra >= 0 && rb >= 0 && ra != rb { second_first = rb < ra; }
        else if order == 4 && ra >= 0 && rb >= 0 {
            let sa = shift_root(the_value(x.a)); let sb = shift_root(the_value(x.b));
            if sa != sb { second_first = sb; }
        }
    }
    if second_first && x.b.past > 0 { y.b = some_value(placed(the_value(x.b), order)); }
    if x.a.past > 0 { y.a = some_value(placed(the_value(x.a), order)); }
    if !second_first && x.b.past > 0 { y.b = some_value(placed(the_value(x.b), order)); }
    // A select's condition after its arms, beside the cmov that reads it.
    if x.c.past > 0 { y.c = some_value(placed(the_value(x.c), order)); }
    if x.op == IR_MUL && ctx.ir_values[the_value(y.b)].op == IR_CONST {
        let d = decomposed(the_value(y.a), ctx.ir_values[the_value(y.b)].constant, x.bits, x.signed);
        if d.past > 0 { ctx.ir_values[v].map = d; return the_value(d); }
    }
    y.map = MaybeValue {}; y.uses = 0; y.user = MaybeValue {};
    let n = ir_value(y);
    ctx.ir_values[v].map = some_value(n);
    return n;
}
// How a value's shifts by a variable count change the count in cl, for
// order 3 of `placed`: -1 where it neither shifts by a variable count nor
// reads such a count as a value; 0 where it reads the count as it is (a
// 32- or 64-bit shift, a rotate, the count as a value); 1 or 2 where a 16-
// or an 8-bit shift masks it; 3 where it shifts by -n or n + c, which cl
// computes in place. The greatest of its parts'.
recursive fn cl_rank(v: ValueId, depth: i64) -> i64 {
    let x = ctx.ir_values[v];
    if depth > 10 { return -1; }
    if x.counted { return 0; }
    var r = -1;
    var k = 0;
    if (x.op == IR_SHL || x.op == IR_SHR || x.op == IR_ROTL || x.op == IR_ROTR) && x.b.past > 0 && ctx.ir_values[the_value(x.b)].op != IR_CONST {
        let c = ctx.ir_values[the_value(x.b)];
        if (x.op == IR_SHL || x.op == IR_SHR) && x.bits < 32 { k = if x.bits == 16 { 1 } else { 2 }; }
        if c.op == IR_NEG || (c.op == IR_ADD && c.b.past > 0 && ctx.ir_values[the_value(c.b)].op == IR_CONST) { k = 3; }
        r = k;
        if x.a.past > 0 { let s = cl_rank(the_value(x.a), depth + 1); if s > r { r = s; } }
        return r;
    }
    for o in [x.a, x.b, x.c] { if o.past > 0 { let s = cl_rank(the_value(o), depth + 1); if s > r { r = s; } } }
    return r;
}
// Whether a value is a shift or rotate by a variable count, or one
// converted.
recursive fn shift_root(v: ValueId) -> bool {
    let x = ctx.ir_values[v];
    if x.op == IR_CONVERT && x.a.past > 0 { return shift_root(the_value(x.a)); }
    return (x.op == IR_SHL || x.op == IR_SHR || x.op == IR_ROTL || x.op == IR_ROTR) && x.b.past > 0 && ctx.ir_values[the_value(x.b)].op != IR_CONST;
}
// Whether values first..last have two or more shifts by variable counts,
// one of which changes its count (cl_rank above 0), so that order 3 can
// differ from order 0; and each count's value marked `counted`.
fn cl_orders(first: i64, last: i64) -> bool {
    var shifts = 0; var changed = false;
    var i = first;
    while i <= last { ctx.ir_values[i].counted = false; i++; }
    i = first;
    while i <= last {
        let x = ctx.ir_values[i];
        if (x.op == IR_SHL || x.op == IR_SHR || x.op == IR_ROTL || x.op == IR_ROTR) && x.b.past > 0 && ctx.ir_values[the_value(x.b)].op != IR_CONST {
            shifts++;
            var c = the_value(x.b);
            let y = ctx.ir_values[c];
            if (x.op == IR_SHL || x.op == IR_SHR) && x.bits < 32 { changed = true; }
            if y.op == IR_NEG || (y.op == IR_ADD && y.b.past > 0 && ctx.ir_values[the_value(y.b)].op == IR_CONST) { changed = true; c = the_value(y.a); }
            if ctx.ir_values[c].op == IR_PARAM || ctx.ir_values[c].op == IR_GET || ctx.ir_values[c].op == IR_LOAD { ctx.ir_values[c].counted = true; }
        }
        i++;
    }
    return shifts >= 2 && changed;
}

// Whether stores mem_ops[q..r] each write their own bytes at a constant
// offset from one base, of no index.
fn disjoint_stores(q: i64, r: i64) -> bool {
    for t in q..r {
        let x = ctx.ir_values[ctx.mem_ops[t]];
        let y = ctx.ir_values[ctx.mem_ops[q]];
        if !x.exact || x.b.past > 0 || x.a.past != y.a.past || x.c.past == 0 { return false; }
        for u in q..t {
            let z = ctx.ir_values[ctx.mem_ops[u]];
            let xs = x.constant as! i64; let zs = z.constant as! i64;
            let xn = if x.bits < 8 { 1 } else { x.bits / 8 }; let zn = if z.bits < 8 { 1 } else { z.bits / 8 };
            if xs < zs + zn && zs < xs + xn { return false; }
        }
    }
    return true;
}
// Whether value v reads a load, through its operands.
recursive fn reads_load(v: ValueId, depth: i64) -> bool {
    let x = ctx.ir_values[v];
    if x.op == IR_MLOAD { return true; }
    if depth > 12 { return true; }
    for o in [x.a, x.b, x.c] { if o.past > 0 && reads_load(the_value(o), depth + 1) { return true; } }
    return false;
}
// The simplified values first..last copied after them in the order the
// result reads them, as `placed` orders them; now.opt_first is the new
// first value. Returns the new IR_RETURN.
fn scheduled(first: i64, last: ValueId, order: i64) -> ValueId {
    now.opt_first = ctx.ir_values.len;
    copied_parameters(first, last);
    let result = ctx.ir_values[last];
    let r = placed(the_value(result.a), order);
    return ir_value(IrValue { op: IR_RETURN, bits: result.bits, signed: result.signed, a: some_value(r) });
}

// Rebuilds a lowered function, values first..last with its IR_RETURN last,
// simplified as the top of the file says, after them in ctx.ir_values: the
// parameters first, all of them, then what the result reads, the new
// IR_RETURN last. Returns the new IR_RETURN; now.opt_first is the new first
// value. `scheduled` then orders them.
fn optimize_function(first: i64, last: ValueId) -> ValueId {
    // How many values the result reads read each, and the last to.
    var i = first;
    while i <= last { ctx.ir_values[i].uses = 0; ctx.ir_values[i].user = MaybeValue {}; i++; }
    ctx.ir_values[last].uses = 1;
    i = last;
    while i >= first {
        let x = ctx.ir_values[i];
        if x.uses > 0 {
            for operand in [x.a, x.b] {
                if operand.past == 0 { continue; }
                ctx.ir_values[the_value(operand)].uses++;
                ctx.ir_values[the_value(operand)].user = some_value(i as ValueId);
            }
        }
        i--;
    }
    now.opt_first = ctx.ir_values.len;
    copied_parameters(first, last);
    // Each value the result reads, in the source's order, so that a
    // rewrite finds the values written before it (a factor computed
    // already); a value gathered into its reader's chain is not computed.
    i = first;
    while i < last {
        if ctx.ir_values[i].uses > 0 && ctx.ir_values[i].op != IR_PARAM && !inside_chain(i as ValueId) { rebuilt(i as ValueId); }
        i++;
    }
    let ret = ctx.ir_values[last];
    let r = rebuilt(the_value(ret.a));
    return ir_value(IrValue { op: IR_RETURN, bits: ret.bits, signed: ret.signed, a: some_value(r) });
}

// ---- Blocks (flow.goose) ------------------------------------------------------

// The leaves of values first..last (parameters and variables' values at
// the block's start) copied after them, in order, each the new value of its
// old one; every other value's new value cleared.
fn copied_leaves(first: i64, last: i64) {
    var i = first;
    while i <= last { ctx.ir_values[i].map = MaybeValue {}; i++; }
    // The registers' values first, then the loads of variables in memory: an
    // assembly block takes a register as free where no value before it holds
    // one (x86's register_free), so a load among the registers' values could
    // take the register of one after it (B2.5: flow_residency's loads of a
    // word at a block's end took the register of a word passing through).
    for pass in 2 {
        i = first;
        while i <= last {
            let x = ctx.ir_values[i];
            if x.op == IR_PARAM || x.op == IR_GET || x.op == IR_RESULT {
                // A variable that lives in memory is loaded where it is read.
                let load = x.op == IR_GET && entry_mem(x.index);
                if load == (pass == 1) {
                    let n = ir_value(IrValue { op: if load { IR_LOAD } else { x.op }, bits: x.bits, signed: x.signed, boolean: x.boolean, index: x.index });
                    ctx.ir_values[i].map = some_value(n);
                }
            }
            i++;
        }
    }
}
// The value among the leaves copied from now.opt_first on that is variable
// v's at the block's start, made where there is none.
fn block_leaf(index: i64) -> ValueId {
    // B2.5: a variable in memory at the block's entry is loaded (where it is
    // read: placed's loads of slots), not a register's value.
    let load = entry_mem(index);
    var i = now.opt_first;
    let end = if now.sched_on { now.sched_at } else { ctx.ir_values.len };
    while i < end {
        let x = ctx.ir_values[i];
        if (x.op == IR_GET || x.op == IR_LOAD) && x.index == index && (x.op == IR_LOAD) == load { return i as ValueId; }
        i++;
    }
    let v = ctx.ir_vars[now.flow_vars + index];
    return ir_value(IrValue { op: if load { IR_LOAD } else { IR_GET }, bits: v.bits, signed: v.signed, boolean: v.boolean, index: index });
}
// Rebuilds block b, as optimize_function a function, after its values in
// ctx.ir_values: its leaves first, then what its roots read, then its
// roots: an IR_KEEP of each variable live after the block, the value it
// assigns or, where it assigns none, the value it came in with, and the
// terminator last. Returns the new terminator; now.opt_first is the new
// first value.
fn optimize_block(b: i64) -> ValueId {
    let blk = ctx.ir_blocks[b];
    let first = blk.first; let last = blk.last;
    var i = first;
    while i <= last { ctx.ir_values[i].uses = 0; ctx.ir_values[i].user = MaybeValue {}; i++; }
    ctx.ir_values[last].uses = 1;
    i = last;
    while i >= first {
        let x = ctx.ir_values[i];
        if x.op == IR_KEEP && vs_has(blk.live_out, now.flow_vars + x.index) { ctx.ir_values[i].uses = 1; }
        // A call's arguments and a division that may panic are roots too.
        if x.op == IR_ARG || x.op == IR_EFFECT { ctx.ir_values[i].uses = 1; }
        if ctx.ir_values[i].uses > 0 {
            for operand in [x.a, x.b, x.c] {
                if operand.past == 0 { continue; }
                ctx.ir_values[the_value(operand)].uses++;
                ctx.ir_values[the_value(operand)].user = some_value(i as ValueId);
            }
        }
        i--;
    }
    now.opt_first = ctx.ir_values.len;
    copied_leaves(first, last);
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.uses > 0 && x.op != IR_PARAM && x.op != IR_GET && x.op != IR_KEEP && x.op != IR_ARG && x.op != IR_EFFECT && x.op != IR_RESULT && !inside_chain(i as ValueId) { rebuilt(i as ValueId); }
        i++;
    }
    // The roots: the values first, then the roots after them.
    var kept = VarSet {};
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.op == IR_KEEP && x.uses > 0 { rebuilt(the_value(x.a)); kept = vs_with(kept, now.flow_vars + x.index); }
        if x.op == IR_ARG || x.op == IR_EFFECT { rebuilt(the_value(x.a)); }
        i++;
    }
    let t = ctx.ir_values[last];
    var ta = MaybeValue {};
    if t.a.past > 0 { ta = some_value(rebuilt(the_value(t.a))); }
    // A struct result's second eightbyte (memory.goose).
    var tb = MaybeValue {};
    if t.op == IR_RETURN && t.b.past > 0 { tb = some_value(rebuilt(the_value(t.b))); }
    // B2.6: the 64-bit constants hoisted before the loop read from their
    // registers (flow.goose's FlowWide).
    wide_substitute(b, now.opt_first);
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        // A store a later one overwrites, nothing reading it between: none
        // (B2.4).
        let dead = x.op == IR_EFFECT && dead_store(rebuilt(the_value(x.a)));
        if ((x.op == IR_KEEP && x.uses > 0) || x.op == IR_ARG || x.op == IR_EFFECT) && !dead { ir_value(IrValue { op: x.op, bits: x.bits, signed: x.signed, a: some_value(rebuilt(the_value(x.a))), boolean: x.boolean, index: x.index, pos: x.pos }); }
        i++;
    }
    for k in 0..(ctx.ir_vars.len - now.flow_vars) {
        // A variable in memory that the block leaves as it was stays there.
        if vs_has(blk.live_out, now.flow_vars + k) && !vs_has(kept, now.flow_vars + k) && !(entry_mem(k) && exit_mem(k)) {
            let v = ctx.ir_vars[now.flow_vars + k];
            ir_value(IrValue { op: IR_KEEP, bits: v.bits, signed: v.signed, a: some_value(block_leaf(k)), boolean: v.boolean, index: k });
        }
    }
    return ir_value(IrValue { op: t.op, bits: t.bits, signed: t.signed, a: ta, b: tb, boolean: t.boolean, index: t.index, pos: t.pos });
}
// The simplified values of a block, first..last, copied after them in the
// order its roots read them, as `scheduled` orders a function's: the leaves
// first, then each root's operands (the variables' in order, then the
// terminator's, so that a branch's comparison comes last), then the roots.
// Returns the new terminator; now.opt_first is the new first value.
// B2.4: a variable in memory whose value is placed is stored at once
// (flush_memory_keeps), whatever else the block places first: ChaCha20's
// block loads its sixteen words of state in order, each into a variable,
// and with the stores of those in slots after all sixteen loads no block
// fit the registers.
fn flush_memory_keeps(first: i64, last: i64, done: bool[>..<]&) {
    var i = first;
    while i < last {
        let x = ctx.ir_values[i];
        if x.op == IR_KEEP && !done[i - first] && exit_mem(x.index) && ctx.ir_values[the_value(x.a)].map.past > 0 {
            done[i - first] = true;
            ir_value(IrValue { op: IR_KEEP, bits: x.bits, signed: x.signed, a: ctx.ir_values[the_value(x.a)].map, boolean: x.boolean, index: x.index, pos: x.pos });
        }
        i++;
    }
}
// B2.6: order 6, a list schedule of a block's values (one of no memory
// operation and no division, whose order matters): each value once its
// operands are placed, the one whose longest path of latencies to the
// block's end is longest first (a product's three cycles, a load's five),
// of those alike the one the lowering made first; so that independent
// chains interleave, the longest started first, as GCC orders tests/b5/
// crowded's roomy (its three chains of add, xor and rol), where the
// source's order runs them one after another.
fn list_latency(x: IrValue) -> i64 {
    if x.op == IR_MUL { return 3; }
    if x.op == IR_MLOAD || x.op == IR_LOAD { return 5; }
    if x.op == IR_CONST || x.op == IR_GET || x.op == IR_PARAM || x.op == IR_RESULT || x.op == IR_KEEP || x.op == IR_ARG || x.op == IR_EFFECT { return 0; }
    return 1;
}
struct ListItem { height: i64 = 0, done: bool = false, work: bool = false, finish: i64 = 0 }
fn list_schedule(first: i64, last: i64) {
    if first < 0 || last <= first || last >= ctx.ir_values.len { return; }
    let l = last as ValueId;
    var items: ListItem[>..<] = [];
    for v0 in first..last { items.push(ListItem {}); }
    // Each value's longest path to the end: its readers' (with theirs)
    // and its own latency, from the end back.
    var k = items.len;
    while k >= 0 {
        let vk = first + k;
        if vk < 0 || vk >= ctx.ir_values.len { return; }
        let v = vk as ValueId;
        let x = ctx.ir_values[v];
        if x.op == IR_MLOAD || x.op == IR_MSTORE || x.op == IR_CHECK || x.op == IR_UDIV || x.op == IR_UMOD { return; }
        let leaf = x.op == IR_CONST || x.op == IR_GET || x.op == IR_PARAM || x.op == IR_RESULT || x.op == IR_LOAD;
        let root = x.op == IR_KEEP || x.op == IR_ARG || x.op == IR_EFFECT || k == items.len;
        var h = list_latency(x);
        if k < items.len { h += items[k].height; if !leaf && !root { items[k].work = true; } }
        for o in [x.a, x.b, x.c] {
            if o.past == 0 { continue; }
            let r = the_value(o) - first;
            if r >= 0 && r < items.len && items[r].height < h { items[r].height = h; }
        }
        k--;
    }
    // A branch's condition and what it compares come last (placed with the
    // terminator), so that the comparison is a loop's decrement's flags, as
    // in the other orders.
    let t = ctx.ir_values[l];
    if t.op == IR_BRANCH && t.a.past > 0 {
        let c = the_value(t.a) - first;
        if c >= 0 && c < items.len {
            items[c].work = false;
            let cv = ctx.ir_values[the_value(t.a)];
            for o in [cv.a, cv.b] { if o.past > 0 { let r = the_value(o) - first; if r >= 0 && r < items.len { items[r].work = false; } } }
        }
    }
    // Cycle by cycle, four a cycle: of the values whose operands are done
    // by then (each a latency after it starts), the one of the longest path
    // first; so that the next of one chain waits a cycle, while another's
    // takes the slot.
    var left = 0;
    for it in items { if it.work { left++; } }
    var cycle = 0;
    while left > 0 && cycle < 100000 {
        var slots = 4;
        while slots > 0 {
            var pick = -1; var best = -1;
            for q in 0..items.len {
                let vq = first + q;
                if !items[q].work || items[q].done || vq < 0 || vq >= ctx.ir_values.len { continue; }
                let x = ctx.ir_values[vq as ValueId];
                var ready = true;
                for o in [x.a, x.b, x.c] {
                    if o.past == 0 { continue; }
                    let r = the_value(o) - first;
                    if r >= 0 && r < items.len && items[r].work && (!items[r].done || items[r].finish > cycle) { ready = false; }
                }
                let priority = items[q].height + list_latency(x);
                if ready && priority > best { best = priority; pick = q; }
            }
            let vp = first + pick;
            if pick < 0 || pick >= items.len || vp < 0 || vp >= ctx.ir_values.len { break; }
            let v = vp as ValueId;
            items[pick].done = true;
            items[pick].finish = cycle + list_latency(ctx.ir_values[v]);
            left--;
            slots--;
            placed(v, 0);
        }
        cycle++;
    }
}
fn scheduled_block(first: i64, last: i64, order: i64, reverse: bool) -> ValueId {
    // B3: dry runs of one block reuse the previous strategy's slots.
    if now.asm_dry && now.sched_block == now.cur_block && now.sched_base >= 0 {
        now.opt_first = now.sched_base;
    } else {
        now.sched_base = ctx.ir_values.len;
        now.sched_block = now.cur_block;
        now.opt_first = now.sched_base;
    }
    now.sched_at = now.opt_first;
    now.sched_on = now.asm_dry;
    copied_leaves(first, last);
    var kept: bool[>..<] = [];
    for j0 in first..last { kept.push(false); }
    // One load of each variable in a slot for all its readers (B2.4's
    // SHARE_LOADS variants): first in the block, so that it has arrived when
    // they read it (ChaCha20's block: a quarter round's c, read after the
    // three steps of d).
    if now.opt_share_loads {
        var j = first;
        while j < last {
            let y = ctx.ir_values[j];
            if y.op == IR_LOAD && ctx.ir_vars[now.flow_vars + y.index].slot >= 0 { placed(j as ValueId, order); }
            j++;
        }
    }
    // Order 5 (B2.4): every value where the lowering made it, the source's
    // order, its operands before it; a variable in memory stored as soon as
    // its value is there. For a block of many results over long shared
    // chains (ChaCha20's double round, inlined: eight quarter rounds), where
    // placing each result's operands depth first keeps parts of every
    // quarter round live at once.
    if order == 5 {
        var j = first;
        while j < last {
            let y = ctx.ir_values[j];
            if y.op != IR_KEEP && y.op != IR_ARG && y.op != IR_EFFECT && y.op != IR_CONST && y.op != IR_GET && y.op != IR_RESULT && y.op != IR_PARAM {
                placed(j as ValueId, 0);
                flush_memory_keeps(first, last, kept);
            }
            j++;
        }
    }
    // B2.6: order 6, the list scheduler's (a block of no memory operation).
    if order == 6 { list_schedule(first, last); }
    // B2.3: a block with loads, stores or bounds checks places them first,
    // and its divisions, in the block's order (`seq`), whatever the order of
    // its results: a load after the stores before it and before those after
    // it, a check before what it guards, the panics as the C reaches them.
    ctx.mem_ops.resize(0);
    var memory = false;
    var j = first;
    while j < last {
        let op = ctx.ir_values[j].op;
        if op == IR_MLOAD || op == IR_MSTORE || op == IR_CHECK { memory = true; }
        if (op == IR_MLOAD || op == IR_MSTORE || op == IR_CHECK || op == IR_UDIV || op == IR_UMOD) && ctx.ir_values[j].seq > 0 { ctx.mem_ops.push(j as ValueId); }
        j++;
    }
    if memory {
        var p = 1;
        while p < ctx.mem_ops.len {
            var q = p;
            while q > 0 && ctx.ir_values[ctx.mem_ops[q - 1]].seq > ctx.ir_values[ctx.mem_ops[q]].seq {
                let t = ctx.mem_ops[q]; ctx.mem_ops[q] = ctx.mem_ops[q - 1]; ctx.mem_ops[q - 1] = t;
                q--;
            }
            p++;
        }
        // As clang orders ChaCha20's quarter round (chacha_state's quarter
        // timed 15% to 19% slower than clang's code otherwise): the checks
        // of a stretch between divisions first, up to its first store, where
        // they read no load (a check reads no memory, and comes no later for
        // it; one after a store stays after it, as in clang's code: arrays'
        // set_other and store_load, their second check before the store,
        // timed 5% to 8% slower in latency than clang's); then the
        // loads and stores in order, a run of stores after the values all of
        // them store; or, in the dry runs of `reverse`, each store after its
        // value alone (structs' mixed_set: m.b = v, then v >> 16 in place, as
        // clang writes it, where the other order copies v first).
        var k = 0;
        while k < ctx.mem_ops.len {
            var end = k;
            while end < ctx.mem_ops.len && ctx.ir_values[ctx.mem_ops[end]].op != IR_UDIV && ctx.ir_values[ctx.mem_ops[end]].op != IR_UMOD { end++; }
            for q in k..end {
                let v = ctx.mem_ops[q];
                if ctx.ir_values[v].op == IR_MSTORE { break; }
                if ctx.ir_values[v].op == IR_CHECK && !reads_load(v, 0) { placed(v, order); }
            }
            var q = k;
            while q < end {
                let v = ctx.mem_ops[q];
                if ctx.ir_values[v].op == IR_MSTORE {
                    var r = q;
                    while r < end && ctx.ir_values[ctx.mem_ops[r]].op == IR_MSTORE { r++; }
                    if !reverse {
                        for t in q..r {
                            let w = ctx.ir_values[ctx.mem_ops[t]];
                            if w.c.past > 0 { placed(the_value(w.c), order); }
                        }
                    }
                    // Of a struct result written through the hidden pointer,
                    // which the caller reads back, the stores of constants
                    // first: they wait on nothing, and a store waiting on its
                    // value holds back the stores after it (structs'
                    // make_mixed, its stores in field order, timed 5% slower in
                    // latency than GCC's code, which stores the argument read
                    // last after the first).
                    if disjoint_stores(q, r) {
                        for t in q..r { if ctx.ir_values[the_value(ctx.ir_values[ctx.mem_ops[t]].c)].op == IR_CONST { placed(ctx.mem_ops[t], order); } }
                    }
                    for t in q..r { placed(ctx.mem_ops[t], order); }
                    q = r;
                } else { placed(v, order); q++; }
                if now.flow_new { flush_memory_keeps(first, last, kept); }
            }
            if end < ctx.mem_ops.len { placed(ctx.mem_ops[end], order); }
            k = end + 1;
        }
    }
    var i = first;
    while i < last {
        let k = if reverse { last - 1 - (i - first) } else { i };
        let x = ctx.ir_values[k];
        if x.op == IR_KEEP || x.op == IR_ARG || x.op == IR_EFFECT {
            let v = placed(the_value(x.a), order);
            // A variable in memory is stored as soon as its value is there,
            // which frees its register.
            if x.op == IR_KEEP && exit_mem(x.index) && !kept[k - first] { ir_value(IrValue { op: IR_KEEP, bits: x.bits, signed: x.signed, a: some_value(v), boolean: x.boolean, index: x.index, pos: x.pos }); }
        }
        i++;
    }
    let t = ctx.ir_values[last];
    var ta = MaybeValue {};
    if t.a.past > 0 { ta = some_value(placed(the_value(t.a), order)); }
    var tb = MaybeValue {};
    if t.op == IR_RETURN && t.b.past > 0 { tb = some_value(placed(the_value(t.b), order)); }
    i = first;
    while i < last {
        let x = ctx.ir_values[i];
        let memory = x.op == IR_KEEP && exit_mem(x.index);
        if (x.op == IR_KEEP && !memory) || x.op == IR_ARG || x.op == IR_EFFECT { ir_value(IrValue { op: x.op, bits: x.bits, signed: x.signed, a: some_value(placed(the_value(x.a), order)), boolean: x.boolean, index: x.index, pos: x.pos }); }
        i++;
    }
    let done = ir_value(IrValue { op: t.op, bits: t.bits, signed: t.signed, a: ta, b: tb, boolean: t.boolean, index: t.index, pos: t.pos });
    now.sched_on = false;
    return done;
}
