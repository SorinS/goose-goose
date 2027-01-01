// The assembly backend's IR: straight-line three-address code on virtual
// registers. Each value is one instruction's result and has a type, a width
// in bits and a signedness; an operation's operands have its type, and a
// conversion is explicit. Lowering takes only what it can mirror exactly: a
// function of integers whose body is bindings and a return, with each cast
// where c_expression and c_into put theirs. Anything else stays in C.
const IR_PARAM = 1;
const IR_CONST = 2;
const IR_ADD = 3;
const IR_SUB = 4;
const IR_MUL = 5;
const IR_AND = 6;
const IR_OR = 7;
const IR_XOR = 8;
const IR_SHL = 9;
const IR_SHR = 10;
const IR_NEG = 11;
const IR_NOT = 12;
const IR_CONVERT = 13;
const IR_RETURN = 14;
// Rotates, which optimize.goose makes of shifts: a's bits rotated left or
// right by b modulo the width.
const IR_ROTL = 15;
const IR_ROTR = 16;

// `index` is a parameter's position, and `constant` a constant's value as
// its register holds it, sign- or zero-extended from the width. A shift's
// count, b, is of any integer type and is taken modulo the width; >> is
// arithmetic for a signed value. A conversion wraps a to its type.
// optimize.goose's: how many values the result reads read this one, the
// last that does, the value that replaces it, and how many cycles after the
// arguments it is ready at the soonest.
// B2.3's memory operations (memory.goose): `epoch`, the stores before a
// load in its block, so that only loads between the same stores are
// numbered alike; `seq`, a memory operation's place in the block's order.
// The rest is the backend's: whether the result reads it, how many
// values read it, and how many of them may extend it (a right shift of 8
// or 16 bits, a conversion to a wider type), whether a conversion to 64
// bits reads it, whether its
// reader's lea computes it, the last
// instruction that reads it, the register it would best be computed in,
// and its register.
struct IrValue {
    op: i64,
    bits: i64,
    signed: bool,
    a: MaybeValue = MaybeValue {},
    b: MaybeValue = MaybeValue {},
    c: MaybeValue = MaybeValue {},
    boolean: bool = false,
    exact: bool = false,
    constant: u64 = 0,
    index: i64 = 0,
    uses: i64 = 0,
    user: MaybeValue = MaybeValue {},
    map: MaybeValue = MaybeValue {},
    depth: i64 = 0,
    read: bool = false,
    readers: i64 = 0,
    extensions: i64 = 0,
    wide: bool = false,
    fused: bool = false,
    last_use: i64 = -1,
    hint: i64 = -1,
    home: i64 = -1,
    selectors: i64 = 0,
    counted: bool = false,
    demand: i64 = 0,
    epoch: i64 = 0,
    seq: i64 = 0,
    rmw: bool = false,
    // The Goose source line the value comes from, its file's index above
    // bit 32 (src_pos); 0 for none. Only `--lines` reads it (%line).
    pos: i64 = 0,
    // B2.6: the spill slot that holds the value while it is in none of the
    // registers (x86.goose's spill_register), -1 where it is in its own.
    spill: i64 = -1,
}
// A parameter's or local's value in the function being lowered.
struct IrName { symbol: SymbolId, value: ValueId }

// The width in bits of an integer type of 1, 2, 4 or 8 bytes, and 0 for any
// other type. B3: an index or bound type is the unsigned integer of its
// width (shapes' Slot).
fn ir_bits(ty: TypeId) -> i64 {
    let t = ctx.types[ty];
    if t.kind != T_INTEGER { return 0; }
    if t.owner.past > 0 && t.flags & (INT_INDEX | INT_BOUND) == 0 { return 0; }
    if t.bytes == 1 || t.bytes == 2 || t.bytes == 4 || t.bytes == 8 { return t.bytes * 8; }
    return 0;
}
fn ir_signed(ty: TypeId) -> bool {
    let t = ctx.types[ty];
    if t.flags & (INT_INDEX | INT_BOUND) != 0 { return false; }
    return t.flags & INT_UNSIGNED == 0;
}
// A value of `bits` bits as a 64-bit register holds it: its low bits, sign-
// or zero-extended. C's conversion to the type does the same.
fn wrapped(value: u64, bits: i64, signed: bool) -> u64 {
    if bits >= 64 { return value; }
    let mask = ((1 as u64) << bits) - 1;
    let low = value & mask;
    if signed && (low >> (bits - 1)) & 1 != 0 { return low | ~mask; }
    return low;
}
fn ir_value(v: IrValue) -> ValueId {
    var w = v;
    if w.pos == 0 { w.pos = now.ir_pos; }
    // B3: a dry-run schedule of a block reuses the values the previous
    // strategy of that block wrote, so a main of many blocks (each call
    // ends one) does not fill the 2 GB of data stacks with 144 copies.
    if now.sched_on {
        if now.sched_at < ctx.ir_values.len { ctx.ir_values[now.sched_at] = w; }
        else { ctx.ir_values.push(w); }
        let id = now.sched_at as ValueId;
        now.sched_at++;
        return id;
    }
    ctx.ir_values.push(w);
    return (ctx.ir_values.len - 1) as ValueId;
}
// A token's place in the source, as a value's `pos` holds it: its file's
// index above bit 32, its line below.
fn src_pos(t: TokenId) -> i64 { let k = ctx.tokens[t]; return ((k.file as i64) << 32) | k.line; }
fn ir_operation(op: i64, ty: TypeId, a: ValueId, b: MaybeValue) -> ValueId {
    return ir_value(IrValue { op: op, bits: ir_bits(ty), signed: ir_signed(ty), a: some_value(a), b: b });
}
// A value converted to another type, as a C cast converts it: the value
// itself where the types are the same, and a constant folded at once.
fn ir_convert(v: ValueId, ty: TypeId) -> ValueId {
    let bits = ir_bits(ty); let signed = ir_signed(ty);
    let x = ctx.ir_values[v];
    if x.bits == bits && x.signed == signed { return v; }
    if x.op == IR_CONST { return ir_value(IrValue { op: IR_CONST, bits: bits, signed: signed, constant: wrapped(x.constant, bits, signed) }); }
    return ir_value(IrValue { op: IR_CONVERT, bits: bits, signed: signed, a: some_value(v) });
}
// The values of `bits` bits whose bits are all one, and the mask of a
// width.
fn width_mask(bits: i64) -> u64 { return if bits >= 64 { 18446744073709551615 } else { ((1 as u64) << bits) - 1 }; }
fn all_ones(bits: i64, signed: bool) -> u64 { return wrapped(18446744073709551615, bits, signed); }
fn bound_value(symbol: SymbolId) -> MaybeValue {
    for name in ctx.ir_names[now.lower_names..] { if name.symbol == symbol { return some_value(name.value); } }
    return MaybeValue {};
}

// What c_expression computes for a node, in the node's own type: none where
// it is not an integer expression the backend takes.
recursive fn lower_expression(n: NodeId) -> MaybeValue {
    let x = ctx.nodes[n];
    if x.ty.past == 0 || ir_bits(the_type(x.ty)) == 0 { return MaybeValue {}; }
    let ty = the_type(x.ty);
    if x.tag == N_INT { return some_value(ir_value(IrValue { op: IR_CONST, bits: ir_bits(ty), signed: ir_signed(ty), constant: wrapped(x.bits, ir_bits(ty), ir_signed(ty)) })); }
    // Only the function's own parameters and locals: a global is memory.
    if x.tag == N_NAME {
        if x.symbol.past == 0 || symbol_type(the_symbol(x.symbol)) != ty { return MaybeValue {}; }
        return bound_value(the_symbol(x.symbol));
    }
    if x.tag == N_UNARY && x.a.past > 0 {
        let op = ctx.tokens[x.token].text;
        let inner = the_node(x.a);
        // A grouping is its operand, as c_expression returns it.
        if op == "(" {
            if ctx.nodes[inner].ty != x.ty { return MaybeValue {}; }
            return lower_expression(inner);
        }
        if op != "-" && op != "~" { return MaybeValue {}; }
        let a = lower_expression(inner);
        if a.past == 0 { return MaybeValue {}; }
        return some_value(ir_operation(if op == "-" { IR_NEG } else { IR_NOT }, ty, ir_convert(the_value(a), ty), MaybeValue {}));
    }
    if x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 {
        let op = ctx.tokens[x.token].text;
        var kind = 0;
        if op == "+" { kind = IR_ADD; }
        if op == "-" { kind = IR_SUB; }
        if op == "*" { kind = IR_MUL; }
        if op == "&" { kind = IR_AND; }
        if op == "|" { kind = IR_OR; }
        if op == "^" { kind = IR_XOR; }
        if op == "<<" { kind = IR_SHL; }
        if op == ">>" { kind = IR_SHR; }
        if kind == 0 { return MaybeValue {}; }
        // Each operand in the type it is computed in (operand_type), which
        // for all but a shift's count is the operation's.
        let a = lower_operand(the_node(x.a)); let b = lower_operand(the_node(x.b));
        if a.past == 0 || b.past == 0 { return MaybeValue {}; }
        let left = ctx.ir_values[the_value(a)]; let right = ctx.ir_values[the_value(b)];
        if left.bits != ir_bits(ty) || left.signed != ir_signed(ty) { return MaybeValue {}; }
        if kind != IR_SHL && kind != IR_SHR && (right.bits != left.bits || right.signed != left.signed) { return MaybeValue {}; }
        return some_value(ir_operation(kind, ty, the_value(a), b));
    }
    if x.tag == N_CAST && x.a.past > 0 && !is_index(ty) {
        let a = lower_expression(the_node(x.a));
        if a.past == 0 { return MaybeValue {}; }
        return some_value(ir_convert(the_value(a), ty));
    }
    return MaybeValue {};
}
recursive fn lower_operand(n: NodeId) -> MaybeValue {
    let v = lower_expression(n);
    let ty = operand_type(n);
    if v.past == 0 || ir_bits(ty) == 0 { return MaybeValue {}; }
    return some_value(ir_convert(the_value(v), ty));
}
// `let` or `var` with one name and an initializer, which c_into converts to
// the local's type.
fn lower_binding(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if (x.flags != 0 && x.flags != 1) || child_count(n) != 1 || x.b.past == 0 || child_count(the_node(x.b)) != 1 { return false; }
    let symbol = ctx.nodes[the_node(first_child(n))].symbol;
    if symbol.past == 0 || ir_bits(symbol_type(the_symbol(symbol))) == 0 { return false; }
    let v = lower_expression(the_node(first_child(the_node(x.b))));
    if v.past == 0 { return false; }
    ctx.ir_names.push(IrName { symbol: the_symbol(symbol), value: ir_convert(the_value(v), symbol_type(the_symbol(symbol))) });
    return true;
}
// A function's IR, ending in its IR_RETURN: none where it has a parameter,
// a result, a statement or an expression the backend does not take, or
// anything that could need memory. Parameters come first, in order.
fn lower_function(id: SpecId) -> MaybeValue {
    let spec = ctx.specializations[id];
    let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    if decl.flags & 6 != 0 || symbol_function(spec.symbol).past > 0 || spec.result.past == 0 || spec.body.past == 0 { return MaybeValue {}; }
    let result = the_type(spec.result);
    if ir_bits(result) == 0 || ctx.types[result].size_class != 0 { return MaybeValue {}; }
    // Every name the body declares is an integer local: no temporaries, no
    // nested functions, nothing variable in size.
    for s in ctx.symbols {
        if s.scope == 0 || ctx.scopes[s.scope].function != some_spec(id) { continue; }
        if s.kind != 2 || s.ty.past == 0 || ir_bits(the_type(s.ty)) == 0 { return MaybeValue {}; }
    }
    now.lower_names = ctx.ir_names.len;
    now.ir_pos = src_pos(ctx.symbols[spec.symbol].token);
    // The sixth argument register holds `base`, which nothing here reads.
    var index = 0;
    var e = ctx.nodes[spec.parameters].first.past;
    while e > 0 {
        let symbol = ctx.nodes[ctx.edges[e - 1].value].symbol;
        if symbol.past == 0 || index >= 5 { return MaybeValue {}; }
        let ty = symbol_type(the_symbol(symbol));
        if ir_bits(ty) == 0 { return MaybeValue {}; }
        ctx.ir_names.push(IrName { symbol: the_symbol(symbol), value: ir_value(IrValue { op: IR_PARAM, bits: ir_bits(ty), signed: ir_signed(ty), index: index }) });
        index++; e = ctx.edges[e - 1].next.past;
    }
    let body = ctx.nodes[the_node(spec.body)];
    if body.tag != N_BLOCK { return MaybeValue {}; }
    var returned = MaybeValue {};
    e = body.first.past;
    while e > 0 {
        let statement = ctx.edges[e - 1].value; let next = ctx.edges[e - 1].next.past;
        let x = ctx.nodes[statement];
        now.ir_pos = src_pos(x.token);
        if x.tag == N_BIND {
            if !lower_binding(statement) { return MaybeValue {}; }
        } else if x.tag == N_EXPR_STMT && next == 0 && body.a.past == 0 && x.a.past > 0 && ctx.nodes[the_node(x.a)].tag == N_RETURN {
            // `return v;`, last: c_statement converts v to the result type.
            let r = the_node(x.a);
            if ctx.nodes[r].a.past > 0 || child_count(r) != 1 { return MaybeValue {}; }
            let v = lower_expression(the_node(first_child(r)));
            if v.past == 0 { return MaybeValue {}; }
            returned = some_value(ir_convert(the_value(v), result));
        } else { return MaybeValue {}; }
        e = next;
    }
    // A body's last value instead of a return, which c_into converts too.
    // `{ return v }` is not one: its C assigns the result again after it.
    if body.a.past > 0 {
        if ctx.nodes[the_node(body.a)].tag == N_RETURN { return MaybeValue {}; }
        let v = lower_expression(the_node(body.a));
        if v.past == 0 { return MaybeValue {}; }
        returned = some_value(ir_convert(the_value(v), result));
    }
    if returned.past == 0 { return MaybeValue {}; }
    return some_value(ir_operation(IR_RETURN, result, the_value(returned), MaybeValue {}));
}
