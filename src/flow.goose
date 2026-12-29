// B2.1: functions with control flow, lowered to basic blocks of the IR of
// lower.goose. Each local of the function (a parameter, a `let` or `var`
// binding, a range's hidden index and bound) is a variable, and a variable
// has one register for the whole function. Inside a block the values are
// the straight-line IR: a variable read before the block assigns it is an
// IR_GET, a leaf whose register is the variable's, and the block ends with
// an IR_KEEP for each variable it assigns (the variable holds that value
// after the block) and its terminator, IR_JUMP, IR_BRANCH or IR_RETURN.
// So each block goes through optimize.goose and x86.goose as a straight-
// line function with several results. Booleans are 8-bit unsigned values
// that hold 0 or 1. A function the lowering does not take stays in C:
// anything but integer and boolean locals, calls, memory, `/` and `%`
// (which call the runtime), `match`, a range's counter; and, unless --all
// asks for them, what the eligibility rules keep in C because the C
// compilers write it faster: loops, and booleans of several comparisons
// (x86.goose).

// A variable's value at the block's start: `index` is the variable (from
// the function's first). A block's result: variable `index` holds a after
// the block. Comparisons of a and b, of their type, as booleans. a if c
// holds, else b. The terminators: a branch on a boolean, a jump.
const IR_GET = 17;
const IR_KEEP = 18;
const IR_EQ = 19;
const IR_NE = 20;
const IR_LT = 21;
const IR_LE = 22;
const IR_GT = 23;
const IR_GE = 24;
const IR_SELECT = 25;
const IR_BRANCH = 26;
const IR_JUMP = 27;

// B2.2, calls. A call ends its block: its arguments are roots of the block
// (IR_ARG, `index` the argument's position, the stack base last), the call
// its terminator (IR_CALL, `index` the callee's specialization, or -1 - k
// for the runtime's helper k), which goes on to `target`; the block after
// it starts with the callee's result in rax (IR_RESULT, a leaf). Every
// variable live across a call is in a register the callee saves or in a
// stack slot. Unsigned / and % (IR_UDIV, IR_UMOD) are computed in the block
// whether or not anything reads them (IR_EFFECT, a root): a zero divisor
// panics as the C's does. Signed / and % call the runtime's gg_div and
// gg_mod, as the C does, since idiv has no X86WP rule yet. IR_LOAD reads a
// variable that lives in a stack slot.
const IR_CALL = 28;
const IR_ARG = 29;
const IR_RESULT = 30;
const IR_UDIV = 31;
const IR_UMOD = 32;
const IR_EFFECT = 33;
const IR_LOAD = 34;
// The runtime's helpers the assembly calls, each a global wrapper the C
// defines beside the runtime (emitter.goose): gg_div, gg_mod, and gg_fail
// with the message of a zero divisor.
const HELPER_DIV = 0;
const HELPER_MOD = 1;
const HELPER_DIVISION_BY_ZERO = 2;
// B2.3: gg_fail with gg_index's message and with gg_sub's.
const HELPER_INDEX = 3;
const HELPER_SLICE = 4;
fn helper_name(k: i64) -> const u8[:] {
    if k == HELPER_DIV { return "gg_asm_div"; }
    if k == HELPER_MOD { return "gg_asm_mod"; }
    if k == HELPER_INDEX { return "gg_asm_index_out_of_bounds"; }
    if k == HELPER_SLICE { return "gg_asm_slice_out_of_bounds"; }
    return "gg_asm_division_by_zero";
}
// The local label of a helper's panic path.
fn panic_label(k: i64) -> const u8[:] {
    if k == HELPER_INDEX { return ".Lbounds"; }
    if k == HELPER_SLICE { return ".Lslice"; }
    return ".Lpanic";
}

fn is_compare(op: i64) -> bool { return op >= IR_EQ && op <= IR_GE; }
// The comparison that holds where op does not, and the one of the operands
// swapped.
fn inverse_compare(op: i64) -> i64 {
    if op == IR_EQ { return IR_NE; }
    if op == IR_NE { return IR_EQ; }
    if op == IR_LT { return IR_GE; }
    if op == IR_GE { return IR_LT; }
    if op == IR_LE { return IR_GT; }
    return IR_LE;
}
fn swapped_compare(op: i64) -> i64 {
    if op == IR_LT { return IR_GT; }
    if op == IR_GT { return IR_LT; }
    if op == IR_LE { return IR_GE; }
    if op == IR_GE { return IR_LE; }
    return op;
}
// A comparison of constants of `bits` bits, as their type compares them.
fn compared(op: i64, bits: i64, signed: bool, x: u64, y: u64) -> bool {
    let a = wrapped(x, bits, signed); let b = wrapped(y, bits, signed);
    if op == IR_EQ { return a == b; }
    if op == IR_NE { return a != b; }
    var less = a < b;
    if signed { less = (a as! i64) < (b as! i64); }
    if op == IR_LT { return less; }
    if op == IR_GE { return !less; }
    if op == IR_GT { return a != b && !less; }
    return a == b || less;
}

// A block: its values first..last, the last its terminator; a jump's
// target, or a branch's when its condition holds and `other` when not; the
// variables live into and out of it, read before it assigns them, and
// assigned in it, as masks of the function's variables; whether a back
// edge reaches it; and what the backend chose for it.
struct IrBlock {
    first: i64 = -1,
    last: i64 = -1,
    target: i64 = -1,
    other: i64 = -1,
    refs: i64 = 0,
    header: bool = false,
    live_in: u64 = 0,
    live_out: u64 = 0,
    uses: u64 = 0,
    defs: u64 = 0,
    reached: bool = false,
    place: i64 = -1,
    labeled: bool = false,
    strategy: i64 = 0,
    sfirst: i64 = -1,
    slast: i64 = -1,
}
// A variable: the local it is (none for a hidden one), its type, its
// argument's position for a parameter, whether anything assigns it after
// its definition, its value in the block being lowered and whether the
// block assigned it, its register, and whether a return reads it.
struct IrVariable {
    symbol: MaybeSymbol = MaybeSymbol {},
    bits: i64,
    signed: bool,
    boolean: bool = false,
    parameter: i64 = -1,
    assigned: bool = false,
    current: MaybeValue = MaybeValue {},
    dirty: bool = false,
    register: i64 = -1,
    returned: bool = false,
    facts: RegisterBits = RegisterBits {},
    seen: RegisterBits = RegisterBits {},
    defined: bool = false,
    leaf: MaybeValue = MaybeValue {},
    written: bool = false,
    slot: i64 = -1,
    stack_param: i64 = -1,
}
// A value of the open block kept for after a call that a later operand
// makes: a constant (variable -1) is made again, anything else is a
// variable's value, read again after the call.
struct FlowCarry { variable: i64 = -1, constant: u64 = 0, bits: i64 = 0, signed: bool = false, boolean: bool = false, value: i64 = -1 }
// A loop or block being lowered: where `continue` goes (-1 for a block,
// which it passes through) and where `break` goes.
struct FlowControl { again: i64, done: i64 }
// A variable's value and whether the block assigned it, saved while an
// arm of an if-converted `if` runs.
struct FlowArm { current: MaybeValue, dirty: bool }
// A move at a block's end, or at the function's entry: the low `width`
// bits of register src, or the constant `value` where src is -1, into dst.
struct FlowMove { dst: i64, src: i64, value: u64 = 0, width: i64 = 64, done: bool = false }
// A local's variable, and for a range's binding the index it reads.
struct FlowName { symbol: SymbolId, variable: i64, view_bits: i64 = 0, view_signed: bool = false, len_var: i64 = -1, kind: i64 = 0 }
// A loop-invariant expression computed before its loop, into a variable.
struct FlowHoist { node: NodeId, variable: i64, constant: u64 = 0, bits: i64 = 0 }

// The width of a type the lowering takes: an integer's, or 8 for a boolean.
fn flow_bits(ty: TypeId) -> i64 {
    if ctx.types[ty].kind == T_BOOL { return 8; }
    return ir_bits(ty);
}
fn flow_signed(ty: TypeId) -> bool { return ctx.types[ty].kind != T_BOOL && ir_signed(ty); }
fn flow_boolean(ty: TypeId) -> bool { return ctx.types[ty].kind == T_BOOL; }

fn flow_fail() { now.flow_failed = true; }
fn flow_constant(bits: i64, signed: bool, c: u64) -> ValueId { return ir_value(IrValue { op: IR_CONST, bits: bits, signed: signed, constant: wrapped(c, bits, signed) }); }
// A boolean as the constant a register holds: 1 or 0.
fn bit_of(c: bool) -> u64 { if c { return 1; } return 0; }
fn flow_bool(c: bool) -> ValueId { return ir_value(IrValue { op: IR_CONST, bits: 8, signed: false, boolean: true, constant: bit_of(c) }); }

fn flow_new_block() -> i64 { ctx.ir_blocks.push(IrBlock {}); return ctx.ir_blocks.len - 1; }
fn flow_open() -> bool { return now.flow_block >= 0; }
// Starts block b: no variable has a value in it yet.
fn flow_start(b: i64) {
    ctx.ir_blocks[b].first = ctx.ir_values.len;
    now.flow_block = b;
    for v in now.flow_vars..ctx.ir_vars.len { ctx.ir_vars[v].current = MaybeValue {}; ctx.ir_vars[v].dirty = false; ctx.ir_vars[v].leaf = MaybeValue {}; }
}
// Ends the open block with its results and the terminator `op` (IR_JUMP to
// target, IR_BRANCH on a to target or other, IR_RETURN of a).
fn flow_end(op: i64, a: MaybeValue, target: i64, other: i64) {
    let b = now.flow_block;
    if b < 0 { return; }
    for v in now.flow_vars..ctx.ir_vars.len {
        let x = ctx.ir_vars[v];
        if x.dirty && x.current.past > 0 { ir_value(IrValue { op: IR_KEEP, bits: x.bits, signed: x.signed, a: x.current, boolean: x.boolean, index: v - now.flow_vars }); }
    }
    var bits = 0; var signed = false;
    if a.past > 0 { bits = ctx.ir_values[the_value(a)].bits; signed = ctx.ir_values[the_value(a)].signed; }
    if op == IR_RETURN { bits = now.flow_result_bits; signed = now.flow_result_signed; }
    let t = ir_value(IrValue { op: op, bits: bits, signed: signed, a: a });
    ctx.ir_blocks[b].last = t;
    ctx.ir_blocks[b].target = target; ctx.ir_blocks[b].other = other;
    if target >= 0 { ctx.ir_blocks[target].refs++; }
    if other >= 0 { ctx.ir_blocks[other].refs++; }
    now.flow_block = -1;
}
fn flow_jump(target: i64) { flow_end(IR_JUMP, MaybeValue {}, target, -1); }
// Goes on in block b after the open block: in the open block itself where
// nothing else reaches b (no jump to it so far, and it heads no loop, so
// none comes later), else after a jump to it, or not at all where neither
// the open block nor a jump reaches it.
fn flow_enter(b: i64) {
    if flow_open() && ctx.ir_blocks[b].refs == 0 && !ctx.ir_blocks[b].header { return; }
    if flow_open() { flow_jump(b); }
    if ctx.ir_blocks[b].refs == 0 && !ctx.ir_blocks[b].header { return; }
    flow_start(b);
}

// ---- Variables --------------------------------------------------------------

fn flow_new_variable(symbol: MaybeSymbol, ty: TypeId) -> i64 {
    if ctx.ir_vars.len - now.flow_vars >= 64 { flow_fail(); }
    ctx.ir_vars.push(IrVariable { symbol: symbol, bits: flow_bits(ty), signed: flow_signed(ty), boolean: flow_boolean(ty) });
    return ctx.ir_vars.len - 1;
}
fn flow_hidden(bits: i64, signed: bool) -> i64 {
    if ctx.ir_vars.len - now.flow_vars >= 64 { flow_fail(); }
    ctx.ir_vars.push(IrVariable { bits: bits, signed: signed, assigned: true });
    return ctx.ir_vars.len - 1;
}
fn flow_variable_of(symbol: SymbolId) -> i64 {
    var i = ctx.flow_names.len;
    while i > now.flow_names { i--; if ctx.flow_names[i].symbol == symbol { return ctx.flow_names[i].variable; } }
    return -1;
}
fn flow_name(symbol: SymbolId, v: i64) { ctx.flow_names.push(FlowName { symbol: symbol, variable: v }); }
fn flow_view_of(symbol: SymbolId) -> FlowName {
    var i = ctx.flow_names.len;
    while i > now.flow_names { i--; if ctx.flow_names[i].symbol == symbol { return ctx.flow_names[i]; } }
    return FlowName { symbol: symbol, variable: -1 };
}
fn flow_is_assigned(symbol: SymbolId) -> bool {
    for i in now.flow_assigned..ctx.flow_assigned.len { if ctx.flow_assigned[i] == symbol { return true; } }
    return false;
}
// A variable's value in the open block: its value there, or its value at
// the block's start.
fn flow_read(v: i64) -> ValueId {
    let x = ctx.ir_vars[v];
    if x.current.past > 0 { return the_value(x.current); }
    if x.leaf.past > 0 { ctx.ir_vars[v].current = x.leaf; return the_value(x.leaf); }
    let g = ir_value(IrValue { op: IR_GET, bits: x.bits, signed: x.signed, boolean: x.boolean, index: v - now.flow_vars });
    ctx.ir_vars[v].current = some_value(g);
    ctx.ir_vars[v].leaf = some_value(g);
    return g;
}
fn flow_write(v: i64, value: ValueId) {
    let x = ctx.ir_vars[v];
    var w = value;
    if !x.boolean { w = ir_convert_to(value, x.bits, x.signed); }
    ctx.ir_vars[v].current = some_value(w);
    ctx.ir_vars[v].dirty = true;
    ctx.ir_vars[v].written = true;
}
// A value converted to a width and signedness, as ir_convert does to a type.
recursive fn ir_convert_to(v: ValueId, bits: i64, signed: bool) -> ValueId {
    let x = ctx.ir_values[v];
    if x.bits == bits && x.signed == signed { return v; }
    if x.op == IR_CONVERT && x.exact && bits >= x.bits { return ir_convert_to(the_value(x.a), bits, signed); }
    if x.op == IR_CONST { return ir_value(IrValue { op: IR_CONST, bits: bits, signed: signed, constant: wrapped(x.constant, bits, signed) }); }
    return ir_value(IrValue { op: IR_CONVERT, bits: bits, signed: signed, a: some_value(v) });
}

// Which locals anything assigns: an assignment's target names its symbol.
recursive fn flow_mark_assigned(part: MaybeNode) {
    if part.past == 0 { return; }
    let n = the_node(part); let x = ctx.nodes[n];
    if x.tag == N_ASSIGN && x.a.past > 0 && ctx.nodes[the_node(x.a)].tag == N_NAME && ctx.nodes[the_node(x.a)].symbol.past > 0 {
        ctx.flow_assigned.push(the_symbol(ctx.nodes[the_node(x.a)].symbol));
    }
    flow_mark_assigned(x.a); flow_mark_assigned(x.b); flow_mark_assigned(x.c);
    var e = x.first.past;
    while e > 0 { flow_mark_assigned(some_node(ctx.edges[e - 1].value)); e = ctx.edges[e - 1].next.past; }
}

// ---- Expressions ----------------------------------------------------------

// Whether an expression is small and pure enough to be computed whatever a
// condition says, as an arm of a select: names, literals, casts, unary
// operators and at most `budget` binary ones, none of / or %.
recursive fn flow_cheap(n: NodeId, budget: i64) -> i64 {
    if budget < 0 { return -1; }
    let x = ctx.nodes[n];
    if x.tag == N_NAME || x.tag == N_INT || x.tag == N_BOOL { return budget; }
    if x.tag == N_CAST && x.a.past > 0 { return flow_cheap(the_node(x.a), budget); }
    if x.tag == N_UNARY && x.a.past > 0 {
        let op = ctx.tokens[x.token].text;
        if op == "(" || op == "!" { return flow_cheap(the_node(x.a), budget); }
        if op == "-" || op == "~" { return flow_cheap(the_node(x.a), budget - 1); }
        return -1;
    }
    if x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 {
        let op = ctx.tokens[x.token].text;
        if op == "/" || op == "%" { return -1; }
        let left = flow_cheap(the_node(x.a), budget - 1);
        if left < 0 { return -1; }
        return flow_cheap(the_node(x.b), left);
    }
    return -1;
}
// Whether a condition is pure: it is computed whether a branch or a select
// reads it, so that only a select's arms count against what a select may
// compute.
fn flow_pure(n: NodeId) -> bool { return flow_cheap(n, 16) >= 0; }
// The arm of an `if` value as one expression: a block of no statements and
// a value.
recursive fn flow_arm(part: MaybeNode) -> MaybeNode {
    if part.past == 0 { return MaybeNode {}; }
    let x = ctx.nodes[the_node(part)];
    if x.tag != N_BLOCK { return part; }
    if x.first.past > 0 || x.a.past == 0 { return MaybeNode {}; }
    return flow_arm(x.a);
}
// Whether an `if` value is a select: both arms cheap, the condition cheap.
fn flow_selectable(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag != N_IF || x.c.past == 0 { return false; }
    let a = flow_arm(x.b); let b = flow_arm(x.c);
    if a.past == 0 || b.past == 0 { return false; }
    return flow_pure(the_node(x.a)) && flow_cheap(the_node(a), 2) >= 0 && flow_cheap(the_node(b), 2) >= 0;
}
fn flow_select(c: ValueId, a: ValueId, b: ValueId) -> ValueId {
    let x = ctx.ir_values[a];
    return ir_value(IrValue { op: IR_SELECT, bits: x.bits, signed: x.signed, a: some_value(a), b: some_value(b), c: some_value(c), boolean: x.boolean });
}
// A comparison of two values of one type, folded where both are constants.
fn flow_compare(op: i64, a: ValueId, b: ValueId) -> ValueId {
    let x = ctx.ir_values[a]; let y = ctx.ir_values[b];
    if x.op == IR_CONST && y.op == IR_CONST { return flow_bool(compared(op, x.bits, x.signed, x.constant, y.constant)); }
    return ir_value(IrValue { op: op, bits: 8, signed: false, a: some_value(a), b: some_value(b), boolean: true });
}
// The boolean that holds where v does not: a comparison inverted, a
// constant flipped, otherwise v ^ 1.
fn flow_not(v: ValueId) -> ValueId {
    let x = ctx.ir_values[v];
    if is_compare(x.op) { return ir_value(IrValue { op: inverse_compare(x.op), bits: 8, signed: false, a: x.a, b: x.b, boolean: true }); }
    if x.op == IR_CONST { return flow_bool(x.constant == 0); }
    return ir_value(IrValue { op: IR_XOR, bits: 8, signed: false, a: some_value(v), b: some_value(flow_bool(true)), boolean: true });
}

// ---- Calls ---------------------------------------------------------------------

// Whether evaluating a part calls a function: a call that is no builtin, or
// a signed / or %, which calls the runtime.
recursive fn flow_has_call(part: MaybeNode) -> bool {
    if part.past == 0 { return false; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_FUNCTION { return false; }
    if x.tag == N_CALL && x.builtin == 0 { return true; }
    if x.tag == N_BINARY && x.ty.past > 0 && flow_signed_division(the_node(part)) { return true; }
    if flow_has_call(x.a) || flow_has_call(x.b) || flow_has_call(x.c) { return true; }
    var e = x.first.past;
    while e > 0 { if flow_has_call(some_node(ctx.edges[e - 1].value)) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// Whether a part may do more than compute a value: a call, or a / or % (a
// zero divisor panics), which a short-circuit operand then runs only where
// the C does.
recursive fn flow_effects(part: MaybeNode) -> bool {
    if part.past == 0 { return false; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_FUNCTION { return false; }
    if x.tag == N_CALL || x.tag == N_INDEX || x.tag == N_SLICE { return true; }
    if x.tag == N_BINARY && (ctx.tokens[x.token].text == "/" || ctx.tokens[x.token].text == "%") { return true; }
    if flow_effects(x.a) || flow_effects(x.b) || flow_effects(x.c) { return true; }
    var e = x.first.past;
    while e > 0 { if flow_effects(some_node(ctx.edges[e - 1].value)) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
fn flow_signed_division(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    let op = ctx.tokens[x.token].text;
    if op != "/" && op != "%" { return false; }
    let ty = the_type(x.ty);
    return ctx.types[ty].kind == T_INTEGER && ir_signed(ty);
}
// Value v of the open block kept across a call that comes before its
// reader: a constant is made again after it, the value a variable holds is
// read again from it, and anything else is kept in a hidden variable.
fn flow_carry(v: ValueId) -> FlowCarry {
    let x = ctx.ir_values[v];
    if x.op == IR_CONST { return FlowCarry { constant: x.constant, bits: x.bits, signed: x.signed, boolean: x.boolean }; }
    for k in now.flow_vars..ctx.ir_vars.len { if ctx.ir_vars[k].current.past == some_value(v).past { return FlowCarry { variable: k }; } }
    let h = flow_hidden(x.bits, x.signed);
    ctx.ir_vars[h].boolean = x.boolean;
    flow_write(h, v);
    return FlowCarry { variable: h };
}
fn flow_uncarry(c: FlowCarry) -> ValueId {
    if c.variable < 0 { return ir_value(IrValue { op: IR_CONST, bits: c.bits, signed: c.signed, boolean: c.boolean, constant: c.constant }); }
    return flow_read(c.variable);
}
// The variable that holds the stack base, the argument after the declared
// ones, which every call passes on (an assembly function uses no stack
// slot of goose's runtime, so its callees' base is its own).
fn flow_base() -> i64 {
    if now.flow_base_var < 0 {
        let v = flow_hidden(64, true);
        ctx.ir_vars[v].parameter = now.flow_base_slot;
        if now.flow_base_slot >= 6 { ctx.ir_vars[v].stack_param = now.flow_base_slot - 6; }
        ctx.ir_vars[v].assigned = false;
        now.flow_base_var = v;
    }
    return now.flow_base_var;
}
// A value as an argument register holds it: an 8- or 16-bit one, and a
// boolean, extended to 32 bits as its type is, which C callees built by
// clang rely on.
fn flow_argument(v: ValueId) -> ValueId {
    let x = ctx.ir_values[v];
    if x.bits >= 32 { return v; }
    if x.boolean { return ir_value(IrValue { op: IR_CONVERT, bits: 32, signed: false, a: some_value(v) }); }
    return ir_convert_to(v, 32, x.signed);
}
// Ends the open block with a call of `callee` (a specialization, or -1 - k
// for helper k) on the values from ctx.flow_call_args[mark..] (the caller
// drops them after), the stack base after them, and starts the block after
// it. Returns the result, a
// leaf in rax, where `bits` is not 0.
fn flow_emit_call(callee: i64, mark: i64, bits: i64, signed: bool, boolean: bool, base: bool) -> MaybeValue {
    var k = 0;
    for i in mark..ctx.flow_call_args.len {
        let v = flow_argument(ctx.flow_call_args[i]);
        let y = ctx.ir_values[v];
        ir_value(IrValue { op: IR_ARG, bits: y.bits, signed: y.signed, a: some_value(v), boolean: y.boolean, index: k });
        k++;
    }
    if base { ir_value(IrValue { op: IR_ARG, bits: 64, signed: true, a: some_value(flow_read(flow_base())), index: k }); k++; }
    if k > now.flow_max_args { now.flow_max_args = k; }
    let after = flow_new_block();
    flow_end(IR_CALL, MaybeValue {}, after, -1);
    ctx.ir_values[ctx.ir_values.len - 1].index = callee;
    ctx.ir_values[ctx.ir_values.len - 1].bits = bits;
    ctx.ir_values[ctx.ir_values.len - 1].signed = signed;
    ctx.ir_values[ctx.ir_values.len - 1].boolean = boolean;
    now.flow_calls++;
    flow_start(after);
    if bits == 0 { return MaybeValue {}; }
    return some_value(ir_value(IrValue { op: IR_RESULT, bits: bits, signed: signed, boolean: boolean, index: 0 }));
}
// A call of a goose function, as c_call makes it: each argument evaluated
// in order and converted to its parameter's type, kept across the calls of
// the arguments after it; then the call. Its value, or none for a function
// of no result (`statement`), or none with the lowering failed where it is
// not one the backend takes: a builtin, a foreign or nested function, a
// parameter or a result but an integer or a boolean.
recursive fn flow_call(n: NodeId, statement: bool) -> MaybeValue {
    let x = ctx.nodes[n];
    if x.builtin != 0 || x.callee.past == 0 { flow_fail(); return MaybeValue {}; }
    let id = the_spec(x.callee);
    let spec = ctx.specializations[id];
    let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    if decl.flags & 6 != 0 || symbol_function(spec.symbol).past > 0 || spec.body.past == 0 { flow_fail(); return MaybeValue {}; }
    var bits = 0; var signed = false; var boolean = false;
    if spec.result.past > 0 && ctx.types[the_type(spec.result)].kind != T_VOID {
        let r = the_type(spec.result);
        if flow_bits(r) == 0 || ctx.types[r].size_class != 0 { flow_fail(); return MaybeValue {}; }
        bits = flow_bits(r); signed = flow_signed(r); boolean = flow_boolean(r);
    }
    if bits == 0 && !statement { flow_fail(); return MaybeValue {}; }
    // The arguments, each kept across the calls the arguments after it make.
    let mark = ctx.flow_carries.len;
    var e = x.first.past; var p = ctx.nodes[spec.parameters].first.past;
    while e > 0 && p > 0 {
        let expected = symbol_type(the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol));
        if flow_bits(expected) == 0 { flow_fail(); return MaybeValue {}; }
        let arg = ctx.edges[e - 1].value;
        let v = flow_expression(arg);
        if v.past == 0 || now.flow_failed || !flow_open() { flow_fail(); return MaybeValue {}; }
        var w = the_value(v);
        if flow_boolean(expected) { if !ctx.ir_values[w].boolean { flow_fail(); return MaybeValue {}; } }
        else {
            if ctx.ir_values[w].boolean { flow_fail(); return MaybeValue {}; }
            w = ir_convert(w, expected);
        }
        let next = ctx.edges[e - 1].next.past;
        var later = false;
        var f = next;
        while f > 0 { if flow_has_call(some_node(ctx.edges[f - 1].value)) { later = true; } f = ctx.edges[f - 1].next.past; }
        if later { ctx.flow_carries.push(flow_carry(w)); }
        else { ctx.flow_carries.push(FlowCarry { variable: -2, value: w }); }
        e = next; p = ctx.edges[p - 1].next.past;
    }
    if e > 0 || p > 0 { flow_fail(); return MaybeValue {}; }
    let args = ctx.flow_call_args.len;
    for i in mark..ctx.flow_carries.len {
        let c = ctx.flow_carries[i];
        if c.variable == -2 { ctx.flow_call_args.push(c.value as ValueId); }
        else { ctx.flow_call_args.push(flow_uncarry(c)); }
    }
    ctx.flow_carries.resize(mark);
    ctx.flow_callees.push(id);
    let r = flow_emit_call(id, args, bits, signed, boolean, true);
    ctx.flow_call_args.resize(args);
    return r;
}
// a / b or a % b of an integer type, as c_binary computes it: an unsigned
// one in the block, a signed one by the runtime's gg_div or gg_mod on both
// sign-extended to 64 bits, the result wrapped to the type.
fn flow_divide(op: const u8[:], ty: TypeId, a: ValueId, b: ValueId) -> MaybeValue {
    let bits = ir_bits(ty); let signed = ir_signed(ty);
    if !signed {
        let v = ir_value(IrValue { op: if op == "/" { IR_UDIV } else { IR_UMOD }, bits: bits, signed: false, a: some_value(a), b: some_value(b), seq: mem_next_seq() });
        ir_value(IrValue { op: IR_EFFECT, bits: bits, signed: false, a: some_value(v) });
        now.flow_divides = true;
        return some_value(v);
    }
    let mark = ctx.flow_call_args.len;
    ctx.flow_call_args.push(ir_convert_to(a, 64, true));
    ctx.flow_call_args.push(ir_convert_to(b, 64, true));
    now.flow_helpers |= 1 << (if op == "/" { HELPER_DIV } else { HELPER_MOD });
    let r = flow_emit_call(-1 - (if op == "/" { HELPER_DIV } else { HELPER_MOD }), mark, 64, true, false, false);
    ctx.flow_call_args.resize(mark);
    return some_value(ir_convert_to(the_value(r), bits, signed));
}
// `a && b` or `a || b` where b may call or panic: b evaluated only where a
// does not decide, as the C's `if` does, into a hidden boolean.
fn flow_short_circuit(n: NodeId, and: bool) -> MaybeValue {
    let x = ctx.nodes[n];
    let a = flow_expression(the_node(x.a));
    if a.past == 0 || !ctx.ir_values[the_value(a)].boolean || !flow_open() { return MaybeValue {}; }
    let h = flow_hidden(8, false);
    ctx.ir_vars[h].boolean = true;
    flow_write(h, the_value(a));
    let right = flow_new_block(); let join = flow_new_block();
    if and { flow_end(IR_BRANCH, a, right, join); } else { flow_end(IR_BRANCH, a, join, right); }
    flow_start(right);
    let b = flow_expression(the_node(x.b));
    if b.past == 0 || !ctx.ir_values[the_value(b)].boolean || !flow_open() { flow_fail(); return MaybeValue {}; }
    flow_write(h, the_value(b));
    flow_jump(join);
    flow_start(join);
    return some_value(flow_read(h));
}

// What c_expression computes for a node, in the node's own type, in the
// open block: none where the lowering does not take it.
recursive fn flow_expression(n: NodeId) -> MaybeValue {
    let x = ctx.nodes[n];
    if x.ty.past == 0 { return MaybeValue {}; }
    let ty = the_type(x.ty);
    if flow_bits(ty) == 0 || !flow_open() { return MaybeValue {}; }
    var h = ctx.flow_hoists.len;
    while h > 0 { h--; if ctx.flow_hoists[h].node == n { return some_value(flow_read(ctx.flow_hoists[h].variable)); } }
    if x.tag == N_INT { return some_value(flow_constant(ir_bits(ty), ir_signed(ty), x.bits)); }
    if x.tag == N_BOOL { return some_value(flow_bool(ctx.tokens[x.token].text == "true")); }
    // B2.3: an element, a field, a length (memory.goose).
    if x.tag == N_MEMBER || x.tag == N_INDEX { return mem_expression(n); }
    if x.tag == N_NAME {
        if x.symbol.past == 0 { return MaybeValue {}; }
        let v = flow_variable_of(the_symbol(x.symbol));
        if v < 0 || symbol_type(the_symbol(x.symbol)) != ty { return MaybeValue {}; }
        let view = flow_view_of(the_symbol(x.symbol));
        if view.view_bits > 0 {
            // A range's binding of an 8- or 16-bit type: the 32-bit index,
            // which holds a value of the type, narrowed exactly.
            if view.view_bits != flow_bits(ty) || view.view_signed != flow_signed(ty) { return MaybeValue {}; }
            return some_value(ir_value(IrValue { op: IR_CONVERT, bits: view.view_bits, signed: view.view_signed, a: some_value(flow_read(v)), exact: true }));
        }
        if ctx.ir_vars[v].bits != flow_bits(ty) || ctx.ir_vars[v].signed != flow_signed(ty) { return MaybeValue {}; }
        return some_value(flow_read(v));
    }
    if x.tag == N_UNARY && x.a.past > 0 {
        let op = ctx.tokens[x.token].text;
        let inner = the_node(x.a);
        if op == "(" {
            if ctx.nodes[inner].ty != x.ty { return MaybeValue {}; }
            return flow_expression(inner);
        }
        if op == "!" {
            if !flow_boolean(ty) { return MaybeValue {}; }
            let a = flow_expression(inner);
            if a.past == 0 { return MaybeValue {}; }
            return some_value(flow_not(the_value(a)));
        }
        if (op != "-" && op != "~") || flow_boolean(ty) { return MaybeValue {}; }
        let a = flow_expression(inner);
        if a.past == 0 { return MaybeValue {}; }
        return some_value(ir_operation(if op == "-" { IR_NEG } else { IR_NOT }, ty, ir_convert(the_value(a), ty), MaybeValue {}));
    }
    if x.tag == N_CALL { return flow_call(n, false); }
    if x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 {
        let op = ctx.tokens[x.token].text;
        if op == "&&" || op == "||" {
            // b runs only where a does not decide when it may call or panic.
            if flow_effects(x.b) { return flow_short_circuit(n, op == "&&"); }
            // Both operands are pure and total here, so both are computed.
            let a = flow_expression(the_node(x.a)); let b = flow_expression(the_node(x.b));
            if a.past == 0 || b.past == 0 { return MaybeValue {}; }
            return some_value(ir_value(IrValue { op: if op == "&&" { IR_AND } else { IR_OR }, bits: 8, signed: false, a: a, b: b, boolean: true }));
        }
        var compare = 0;
        if op == "==" { compare = IR_EQ; }
        if op == "!=" { compare = IR_NE; }
        if op == "<" { compare = IR_LT; }
        if op == "<=" { compare = IR_LE; }
        if op == ">" { compare = IR_GT; }
        if op == ">=" { compare = IR_GE; }
        var kind = 0;
        if op == "+" { kind = IR_ADD; }
        if op == "-" { kind = IR_SUB; }
        if op == "*" { kind = IR_MUL; }
        if op == "&" { kind = IR_AND; }
        if op == "|" { kind = IR_OR; }
        if op == "^" { kind = IR_XOR; }
        if op == "<<" { kind = IR_SHL; }
        if op == ">>" { kind = IR_SHR; }
        let divide = op == "/" || op == "%";
        if compare == 0 && ((kind == 0 && !divide) || flow_boolean(ty)) { return MaybeValue {}; }
        // a, then b: a kept across the calls b makes.
        let a0 = flow_operand(the_node(x.a));
        if a0.past == 0 { return MaybeValue {}; }
        let carried = flow_has_call(x.b);
        var carry = FlowCarry {};
        if carried { carry = flow_carry(the_value(a0)); }
        let b = flow_operand(the_node(x.b));
        if b.past == 0 || now.flow_failed || !flow_open() { return MaybeValue {}; }
        let a = if carried { some_value(flow_uncarry(carry)) } else { a0 };
        if compare > 0 {
            let p = ctx.ir_values[the_value(a)]; let q = ctx.ir_values[the_value(b)];
            if p.bits != q.bits || p.signed != q.signed { return MaybeValue {}; }
            return some_value(flow_compare(compare, the_value(a), the_value(b)));
        }
        let left = ctx.ir_values[the_value(a)]; let right = ctx.ir_values[the_value(b)];
        if left.bits != ir_bits(ty) || left.signed != ir_signed(ty) { return MaybeValue {}; }
        if kind != IR_SHL && kind != IR_SHR && (right.bits != left.bits || right.signed != left.signed) { return MaybeValue {}; }
        if divide { return flow_divide(op, ty, the_value(a), the_value(b)); }
        return some_value(ir_operation(kind, ty, the_value(a), b));
    }
    if x.tag == N_CAST && x.a.past > 0 && !is_index(ty) && !flow_boolean(ty) {
        let a = flow_expression(the_node(x.a));
        if a.past == 0 || ctx.ir_values[the_value(a)].boolean { return MaybeValue {}; }
        return some_value(ir_convert(the_value(a), ty));
    }
    if x.tag == N_IF && flow_selectable(n) {
        let c = flow_expression(the_node(x.a));
        let a = flow_operand(the_node(flow_arm(x.b))); let b = flow_operand(the_node(flow_arm(x.c)));
        if c.past == 0 || a.past == 0 || b.past == 0 { return MaybeValue {}; }
        return some_value(flow_select(the_value(c), ir_convert_to(the_value(a), flow_bits(ty), flow_signed(ty)), ir_convert_to(the_value(b), flow_bits(ty), flow_signed(ty))));
    }
    return MaybeValue {};
}
// An operand in the type it is computed in (operand_type).
recursive fn flow_operand(n: NodeId) -> MaybeValue {
    let v = flow_expression(n);
    let ty = operand_type(n);
    if v.past == 0 || flow_bits(ty) == 0 { return MaybeValue {}; }
    if flow_boolean(ty) { return if ctx.ir_values[the_value(v)].boolean { v } else { MaybeValue {} }; }
    return some_value(ir_convert(the_value(v), ty));
}

// ---- Conditions -------------------------------------------------------------

// Ends the open block with branches to t where the boolean node n holds and
// to f where it does not: && and || as jumps, ! as the targets swapped.
recursive fn flow_condition(n: NodeId, t: i64, f: i64) {
    if !flow_open() { return; }
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { flow_condition(the_node(x.a), t, f); return; }
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "!" { flow_condition(the_node(x.a), f, t); return; }
    if x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 && (ctx.tokens[x.token].text == "&&" || ctx.tokens[x.token].text == "||") {
        let middle = flow_new_block();
        if ctx.tokens[x.token].text == "&&" { flow_condition(the_node(x.a), middle, f); }
        else { flow_condition(the_node(x.a), t, middle); }
        flow_enter(middle);
        flow_condition(the_node(x.b), t, f);
        return;
    }
    let v = flow_expression(n);
    if v.past == 0 || !ctx.ir_values[the_value(v)].boolean { flow_fail(); return; }
    let c = ctx.ir_values[the_value(v)];
    if c.op == IR_CONST { flow_jump(if c.constant != 0 { t } else { f }); return; }
    flow_end(IR_BRANCH, v, t, f);
}

// ---- Statements -------------------------------------------------------------

// Where a value goes: a variable, the function's result, or nowhere.
const FLOW_DISCARD = -1;
const FLOW_RETURN = -2;

fn flow_store(dest: i64, v: ValueId) {
    if dest == FLOW_DISCARD { return; }
    if dest == FLOW_RETURN {
        var r = v;
        if !ctx.ir_values[v].boolean { r = ir_convert_to(v, now.flow_result_bits, now.flow_result_signed); }
        flow_end(IR_RETURN, some_value(r), -1, -1);
        return;
    }
    flow_write(dest, v);
}
// Lowers node n into dest, as c_into does: an `if` or a block as control
// flow, anything else as a value.
recursive fn flow_into(n: NodeId, dest: i64) {
    if !flow_open() || now.flow_failed { return; }
    let x = ctx.nodes[n];
    // An if every arm of which returns a cheap value, an else-if chain
    // among them: one select each.
    if x.tag == N_IF && x.c.past > 0 && (dest == FLOW_RETURN || dest == FLOW_DISCARD) && flow_else_returns(n, 3) {
        let r = flow_else_returned(n);
        if r.past == 0 { flow_fail(); return; }
        flow_store(FLOW_RETURN, the_value(r));
        return;
    }
    if x.tag == N_IF && x.a.past > 0 && x.b.past > 0 && !(dest != FLOW_DISCARD && flow_selectable(n)) {
        if x.c.past == 0 && dest != FLOW_DISCARD { flow_fail(); return; }
        if dest == FLOW_DISCARD {
            let converted = flow_assign_select(n);
            if converted { return; }
        }
        let then_block = flow_new_block();
        let else_block = if x.c.past > 0 { flow_new_block() } else { -1 };
        let join = flow_new_block();
        let other = if x.c.past > 0 { else_block } else { join };
        flow_condition(the_node(x.a), then_block, other);
        flow_enter(then_block);
        flow_into(the_node(x.b), dest);
        if x.c.past > 0 {
            if flow_open() { flow_jump(join); }
            flow_enter(else_block);
            flow_into(the_node(x.c), dest);
        }
        flow_enter(join);
        return;
    }
    if x.tag == N_BLOCK {
        var e = x.first.past;
        while e > 0 && !now.flow_failed {
            if !flow_open() { return; }
            // The rest a chain of returns of cheap values: one select each.
            if flow_return_chain(e, if dest == FLOW_RETURN { x.a } else { MaybeNode {} }, 3) {
                let r = flow_returned(e, if dest == FLOW_RETURN { x.a } else { MaybeNode {} });
                if r.past == 0 { flow_fail(); return; }
                flow_store(FLOW_RETURN, the_value(r));
                return;
            }
            flow_statement(ctx.edges[e - 1].value);
            e = ctx.edges[e - 1].next.past;
        }
        if x.a.past > 0 { flow_into(the_node(x.a), dest); }
        else if dest != FLOW_DISCARD && flow_open() { flow_fail(); }
        return;
    }
    if x.tag == N_RETURN || x.tag == N_BREAK || x.tag == N_CONTINUE {
        // `{ return v }` gives a value, which goose-goose's C assigns after
        // the return: a C compiler refuses it.
        if dest != FLOW_DISCARD { flow_fail(); return; }
        flow_statement(n);
        return;
    }
    if x.tag == N_WHILE || x.tag == N_LOOP || x.tag == N_FOR || x.tag == N_EARLY {
        if dest != FLOW_DISCARD { flow_fail(); return; }
        flow_statement(n);
        return;
    }
    // A struct result (memory.goose).
    if dest == FLOW_RETURN && now.flow_result_struct.past > 0 { mem_return_struct(n); return; }
    let v = flow_expression(n);
    if v.past == 0 {
        // An expression that is not a value, or not one the lowering takes.
        flow_fail(); return;
    }
    flow_store(dest, the_value(v));
}
// `if c { ... }`, with an `else { ... }` or not, whose arms are at most
// three assignments of cheap values to locals and `let` bindings of cheap
// values, four operators in all: each local either arm assigns as a
// select, x = c ? x_then : x_else, the arms computed in turn on what they
// read. False where it is not that.
fn flow_assign_select(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if !flow_pure(the_node(x.a)) { return false; }
    let a = flow_arm_cost(x.b);
    if a < 0 { return false; }
    var b = 0;
    if x.c.past > 0 { b = flow_arm_cost(x.c); if b < 0 { return false; } }
    if a + b > 6 { return false; }
    let c = flow_expression(the_node(x.a));
    if c.past == 0 || !ctx.ir_values[the_value(c)].boolean { flow_fail(); return true; }
    // Each arm run on the values the variables have here; what each
    // assigns is its value after the arm.
    let count = ctx.ir_vars.len;
    var before = ctx.flow_arm.len;
    for v in now.flow_vars..count { ctx.flow_arm.push(FlowArm { current: ctx.ir_vars[v].current, dirty: ctx.ir_vars[v].dirty }); ctx.ir_vars[v].written = false; }
    let ran = flow_arm_run(x.b);
    if !ran { flow_fail(); return true; }
    // What the then arm assigned, and the variables as they were for the
    // else arm (what an arm only read stays read).
    let then_mark = ctx.flow_arm.len;
    for v in now.flow_vars..count { ctx.flow_arm.push(FlowArm { current: ctx.ir_vars[v].current, dirty: ctx.ir_vars[v].written }); }
    for v in now.flow_vars..count {
        if ctx.ir_vars[v].written {
            ctx.ir_vars[v].current = ctx.flow_arm[before + v - now.flow_vars].current;
            ctx.ir_vars[v].dirty = ctx.flow_arm[before + v - now.flow_vars].dirty;
        }
        ctx.ir_vars[v].written = false;
    }
    if x.c.past > 0 {
        let ran_else = flow_arm_run(x.c);
        if !ran_else { flow_fail(); return true; }
    }
    for v in now.flow_vars..count {
        let k = v - now.flow_vars;
        let then_wrote = ctx.flow_arm[then_mark + k].dirty;
        let else_wrote = ctx.ir_vars[v].written;
        if !then_wrote && !else_wrote { continue; }
        let old = ctx.flow_arm[before + k].current;
        let ev = if else_wrote { the_value(ctx.ir_vars[v].current) } else { flow_read_at(v, old) };
        let tv = if then_wrote { the_value(ctx.flow_arm[then_mark + k].current) } else { flow_read_at(v, old) };
        ctx.ir_vars[v].current = old;
        ctx.ir_vars[v].dirty = ctx.flow_arm[before + k].dirty;
        flow_write(v, flow_select(the_value(c), tv, ev));
    }
    ctx.flow_arm.resize(before);
    return true;
}
// A variable's value as it was before the arms: its value then, or its
// value at the block's start.
fn flow_read_at(v: i64, old: MaybeValue) -> ValueId {
    if old.past > 0 { return the_value(old); }
    ctx.ir_vars[v].current = MaybeValue {};
    return flow_read(v);
}
// The operators an arm of only cheap assignments and bindings computes,
// at most three statements; -1 where it is anything else. An empty arm, or
// a pure expression whose value is discarded (`if x < y { x; }`), computes
// nothing.
fn flow_arm_cost(part: MaybeNode) -> i64 {
    let x = ctx.nodes[the_node(part)];
    if x.tag != N_BLOCK || x.a.past > 0 { return -1; }
    let count = child_count(the_node(part));
    if count > 3 { return -1; }
    var cost = 0;
    var e = x.first.past;
    while e > 0 {
        let s = ctx.edges[e - 1].value;
        let y = ctx.nodes[s];
        if y.tag == N_ASSIGN {
            if y.a.past == 0 || ctx.nodes[the_node(y.a)].tag != N_NAME || ctx.nodes[the_node(y.a)].symbol.past == 0 { return -1; }
            if flow_variable_of(the_symbol(ctx.nodes[the_node(y.a)].symbol)) < 0 { return -1; }
            let op = ctx.tokens[y.token].text;
            if op == "/=" || op == "%=" || op == ".=" { return -1; }
            if op != "=" { cost++; }
            if y.b.past > 0 {
                let r = flow_cheap(the_node(y.b), 2);
                if r < 0 { return -1; }
                cost = cost + 2 - r;
            }
        } else if y.tag == N_BIND {
            if (y.flags != 0 && y.flags != 1) || child_count(s) != 1 || y.b.past == 0 || child_count(the_node(y.b)) != 1 { return -1; }
            let r = flow_cheap(the_node(first_child(the_node(y.b))), 2);
            if r < 0 { return -1; }
            cost = cost + 2 - r;
        } else if y.tag == N_EXPR_STMT {
            if y.a.past > 0 && !flow_pure(the_node(y.a)) { return -1; }
        } else { return -1; }
        e = ctx.edges[e - 1].next.past;
    }
    return cost;
}
// Runs an arm's statements on the variables' values (flow_arm_cost said
// what they are); false where one is not taken.
fn flow_arm_run(part: MaybeNode) -> bool {
    var e = ctx.nodes[the_node(part)].first.past;
    while e > 0 {
        flow_statement(ctx.edges[e - 1].value);
        if now.flow_failed || !flow_open() { return false; }
        e = ctx.edges[e - 1].next.past;
    }
    return true;
}
// The value an assignment gives its variable v, as c_statement computes it.
fn flow_assigned_value(n: NodeId, v: i64) -> MaybeValue {
    let x = ctx.nodes[n];
    let op = ctx.tokens[x.token].text;
    let target = ctx.ir_vars[v];
    let ty = symbol_type(the_symbol(ctx.nodes[the_node(x.a)].symbol));
    if op == "=" {
        let r = flow_expression(the_node(x.b));
        if r.past == 0 { return MaybeValue {}; }
        if target.boolean { return if ctx.ir_values[the_value(r)].boolean { r } else { MaybeValue {} }; }
        if ctx.ir_values[the_value(r)].boolean { return MaybeValue {}; }
        return some_value(ir_convert(the_value(r), ty));
    }
    if target.boolean { return MaybeValue {}; }
    var kind = 0;
    if op == "+=" || op == "++" { kind = IR_ADD; }
    if op == "-=" || op == "--" { kind = IR_SUB; }
    if op == "*=" { kind = IR_MUL; }
    if op == "&=" { kind = IR_AND; }
    if op == "|=" { kind = IR_OR; }
    if op == "^=" { kind = IR_XOR; }
    if op == "<<=" { kind = IR_SHL; }
    if op == ">>=" { kind = IR_SHR; }
    let divide = op == "/=" || op == "%=";
    if kind == 0 && !divide { return MaybeValue {}; }
    // Where the right side calls, it comes first: the C reads the old value
    // before it, but no call can change a local, and a call ends the block.
    let calls = flow_has_call(x.b);
    var old = if calls { 0 as ValueId } else { flow_read(v) };
    var right = MaybeValue {};
    if x.b.past > 0 {
        let r = flow_expression(the_node(x.b));
        if r.past == 0 || ctx.ir_values[the_value(r)].boolean || now.flow_failed || !flow_open() { return MaybeValue {}; }
        right = some_value(ir_convert(the_value(r), ty));
    }
    if calls { old = flow_read(v); }
    if right.past == 0 { right = some_value(flow_constant(target.bits, target.signed, 1)); }
    if divide { return flow_divide(op[..1], ty, old, the_value(right)); }
    return some_value(ir_operation(kind, ty, old, right));
}

// The value of a statement `return v;`, or of an arm `{ return v; }` or `{
// return v }` where v is cheap; none otherwise.
recursive fn flow_return_of(n: NodeId) -> MaybeNode {
    let x = ctx.nodes[n];
    if x.tag == N_EXPR_STMT && x.a.past > 0 { return flow_return_of(the_node(x.a)); }
    if x.tag == N_RETURN && x.a.past == 0 && child_count(n) == 1 {
        let v = the_node(first_child(n));
        if flow_cheap(v, 2) >= 0 { return some_node(v); }
        return MaybeNode {};
    }
    if x.tag == N_BLOCK {
        if x.first.past > 0 && x.a.past == 0 && child_count(n) == 1 { return flow_return_of(the_node(first_child(n))); }
        if x.first.past == 0 && x.a.past > 0 && ctx.nodes[the_node(x.a)].tag == N_RETURN { return flow_return_of(the_node(x.a)); }
    }
    return MaybeNode {};
}
// Whether the statements from edge e on, and then the block's value
// `last` where there is one, are a chain of at most `budget` `if c {
// return x; }` (or with `else { return y; }`) ending in `return y;` or the
// value, every condition and value cheap: what c ? x : y computes.
recursive fn flow_return_chain(e: i64, last: MaybeNode, budget: i64) -> bool {
    if e == 0 { return last.past > 0 && flow_cheap(the_node(last), 2) >= 0 && budget < 3; }
    let s = ctx.edges[e - 1].value;
    let x = ctx.nodes[s];
    let next = ctx.edges[e - 1].next.past;
    if flow_return_of(s).past > 0 { return budget < 3; }
    if x.tag != N_IF || budget <= 0 || !flow_pure(the_node(x.a)) || flow_return_of(the_node(x.b)).past == 0 { return false; }
    if x.c.past > 0 { return flow_else_returns(the_node(x.c), budget - 1); }
    return flow_return_chain(next, last, budget - 1);
}
// Whether an else arm returns a cheap value: `{ return v; }`, or `if c {
// return x; } else ...` of an else-if chain, at most `budget` ifs more.
recursive fn flow_else_returns(n: NodeId, budget: i64) -> bool {
    if flow_return_of(n).past > 0 { return true; }
    let x = ctx.nodes[n];
    if x.tag != N_IF || x.c.past == 0 || budget <= 0 || !flow_pure(the_node(x.a)) || flow_return_of(the_node(x.b)).past == 0 { return false; }
    return flow_else_returns(the_node(x.c), budget - 1);
}
recursive fn flow_else_returned(n: NodeId) -> MaybeValue {
    let r = flow_return_of(n);
    if r.past > 0 { return flow_result_value(the_node(r)); }
    let x = ctx.nodes[n];
    let c = flow_expression(the_node(x.a));
    let a = flow_result_value(the_node(flow_return_of(the_node(x.b))));
    let b = flow_else_returned(the_node(x.c));
    if c.past == 0 || a.past == 0 || b.past == 0 || !ctx.ir_values[the_value(c)].boolean { return MaybeValue {}; }
    return some_value(flow_select(the_value(c), the_value(a), the_value(b)));
}
// The value such a chain returns, in the result's type.
recursive fn flow_returned(e: i64, last: MaybeNode) -> MaybeValue {
    if e == 0 { return flow_result_value(the_node(last)); }
    let s = ctx.edges[e - 1].value;
    let x = ctx.nodes[s];
    let r = flow_return_of(s);
    if r.past > 0 { return flow_result_value(the_node(r)); }
    let c = flow_expression(the_node(x.a));
    let a = flow_result_value(the_node(flow_return_of(the_node(x.b))));
    var b = MaybeValue {};
    if x.c.past > 0 { b = flow_else_returned(the_node(x.c)); }
    else { b = flow_returned(ctx.edges[e - 1].next.past, last); }
    if c.past == 0 || a.past == 0 || b.past == 0 || !ctx.ir_values[the_value(c)].boolean { return MaybeValue {}; }
    return some_value(flow_select(the_value(c), the_value(a), the_value(b)));
}
// A node's value as the function returns it: converted to the result type.
fn flow_result_value(n: NodeId) -> MaybeValue {
    let v = flow_expression(n);
    if v.past == 0 || ctx.ir_values[the_value(v)].boolean != now.flow_result_boolean { return MaybeValue {}; }
    if now.flow_result_boolean { return v; }
    return some_value(ir_convert_to(the_value(v), now.flow_result_bits, now.flow_result_signed));
}

// ---- Loop-invariant expressions ----------------------------------------------

// The symbols a loop may change: those assigned in it and those it binds.
recursive fn flow_variants(part: MaybeNode) {
    if part.past == 0 { return; }
    let n = the_node(part); let x = ctx.nodes[n];
    if x.tag == N_ASSIGN && x.a.past > 0 && ctx.nodes[the_node(x.a)].symbol.past > 0 { ctx.flow_variant.push(the_symbol(ctx.nodes[the_node(x.a)].symbol)); }
    if x.tag == N_BIND {
        var e = x.first.past;
        while e > 0 { let s = ctx.nodes[ctx.edges[e - 1].value].symbol; if s.past > 0 { ctx.flow_variant.push(the_symbol(s)); } e = ctx.edges[e - 1].next.past; }
    }
    if x.tag == N_FOR && x.a.past > 0 && ctx.nodes[the_node(x.a)].symbol.past > 0 { ctx.flow_variant.push(the_symbol(ctx.nodes[the_node(x.a)].symbol)); }
    flow_variants(x.a); flow_variants(x.b); flow_variants(x.c);
    var e = x.first.past;
    while e > 0 { flow_variants(some_node(ctx.edges[e - 1].value)); e = ctx.edges[e - 1].next.past; }
}
fn flow_is_variant(s: SymbolId, mark: i64) -> bool {
    for i in mark..ctx.flow_variant.len { if ctx.flow_variant[i] == s { return true; } }
    return false;
}
// Whether n is a pure expression of names the loop does not change, and
// how many operators it has (-1 where it is not one).
recursive fn flow_invariant(n: NodeId, mark: i64) -> i64 {
    let x = ctx.nodes[n];
    if x.ty.past == 0 || flow_bits(the_type(x.ty)) == 0 { return -1; }
    if x.tag == N_INT || x.tag == N_BOOL { return 0; }
    if x.tag == N_NAME {
        if x.symbol.past == 0 || flow_variable_of(the_symbol(x.symbol)) < 0 || flow_is_variant(the_symbol(x.symbol), mark) { return -1; }
        return 0;
    }
    if x.tag == N_CAST && x.a.past > 0 { return flow_invariant(the_node(x.a), mark); }
    if x.tag == N_UNARY && x.a.past > 0 {
        let op = ctx.tokens[x.token].text;
        if op != "(" && op != "!" && op != "-" && op != "~" { return -1; }
        let a = flow_invariant(the_node(x.a), mark);
        if a < 0 { return -1; }
        return if op == "(" { a } else { a + 1 };
    }
    if x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 {
        let op = ctx.tokens[x.token].text;
        if op == "/" || op == "%" { return -1; }
        let a = flow_invariant(the_node(x.a), mark);
        let b = flow_invariant(the_node(x.b), mark);
        if a < 0 || b < 0 { return -1; }
        return a + b + 1;
    }
    return -1;
}
// The loop's invariant expressions worth a register, at most `room` of
// them, each computed now (before the loop) into a variable its readers in
// the loop read: an expression with an operator, or a 64-bit constant no
// immediate holds (one variable each).
recursive fn flow_hoist_in(part: MaybeNode, mark: i64, room: i64) -> i64 {
    if part.past == 0 || room <= 0 || now.flow_failed { return room; }
    let n = the_node(part); let x = ctx.nodes[n];
    var left = room;
    let operators = flow_invariant(n, mark);
    let expression = x.tag == N_UNARY || x.tag == N_BINARY || x.tag == N_CAST || x.tag == N_INT;
    if operators >= 0 && expression {
        var already = false;
        for h in ctx.flow_hoists { if h.node == n { already = true; } }
        let ty = operand_type(n);
        var wide = false;
        var c = 0 as u64;
        if x.tag == N_INT && ir_bits(ty) == 64 { c = wrapped(x.bits, 64, ir_signed(ty)); wide = !immediate_fits(c, 64); }
        if !already && (operators >= 1 || wide) {
            // A constant already held for the loop is read again.
            var same = -1;
            if wide { for h in ctx.flow_hoists { if h.bits == 64 && h.constant == c && h.variable >= 0 && same < 0 && x.tag == N_INT { same = h.variable; } } }
            if same >= 0 { ctx.flow_hoists.push(FlowHoist { node: n, variable: same, constant: c, bits: 64 }); return left; }
            let v = flow_expression(n);
            if v.past == 0 { return left; }
            let y = ctx.ir_values[the_value(v)];
            if y.op == IR_CONST && !wide { return left; }
            let hv = flow_hidden(y.bits, y.signed);
            ctx.ir_vars[hv].boolean = y.boolean;
            flow_write(hv, the_value(v));
            ctx.flow_hoists.push(FlowHoist { node: n, variable: hv, constant: c, bits: if wide { 64 } else { 0 } });
            return left - 1;
        }
        if operators >= 1 || x.tag == N_INT { return left; }
    }
    if x.tag == N_FUNCTION { return left; }
    left = flow_hoist_in(x.a, mark, left); left = flow_hoist_in(x.b, mark, left); left = flow_hoist_in(x.c, mark, left);
    var e = x.first.past;
    while e > 0 { left = flow_hoist_in(some_node(ctx.edges[e - 1].value), mark, left); e = ctx.edges[e - 1].next.past; }
    return left;
}
// Before loop n: what its parts (`parts`: the condition, the body) change,
// and their invariant expressions hoisted. Returns the hoists' mark, for
// flow_unhoist after the loop.
fn flow_hoist(n: NodeId, a: MaybeNode, b: MaybeNode) -> i64 {
    let mark = ctx.flow_hoists.len;
    let vmark = ctx.flow_variant.len;
    flow_variants(some_node(n));
    var room = 4;
    room = flow_hoist_in(a, vmark, room);
    room = flow_hoist_in(b, vmark, room);
    ctx.flow_variant.resize(vmark);
    return mark;
}
fn flow_unhoist(mark: i64) { ctx.flow_hoists.resize(mark); }

// The control that `continue` reaches: the innermost loop's.
fn flow_again() -> i64 {
    var i = ctx.flow_controls.len;
    while i > now.flow_controls { i--; if ctx.flow_controls[i].again >= 0 { return ctx.flow_controls[i].again; } }
    return -1;
}
fn flow_done() -> i64 {
    if ctx.flow_controls.len <= now.flow_controls { return -1; }
    return ctx.flow_controls[ctx.flow_controls.len - 1].done;
}

recursive fn flow_statement(n: NodeId) {
    if !flow_open() || now.flow_failed { return; }
    let x = ctx.nodes[n];
    if x.tag == N_BIND {
        if (x.flags != 0 && x.flags != 1) || child_count(n) != 1 { flow_fail(); return; }
        let name = ctx.nodes[the_node(first_child(n))];
        if name.symbol.past == 0 { flow_fail(); return; }
        let s = the_symbol(name.symbol);
        // A slice or a struct value (memory.goose).
        if flow_bits(symbol_type(s)) == 0 && mem_bind(n, s) { return; }
        if flow_bits(symbol_type(s)) == 0 { flow_fail(); return; }
        let v = flow_new_variable(name.symbol, symbol_type(s));
        if flow_is_assigned(s) { ctx.ir_vars[v].assigned = true; }
        flow_name(s, v);
        if x.b.past == 0 { return; }
        if child_count(the_node(x.b)) != 1 { flow_fail(); return; }
        let init = the_node(first_child(the_node(x.b)));
        let t = ctx.nodes[init].tag;
        if (t == N_IF && !flow_selectable(init)) || t == N_BLOCK { flow_into(init, v); return; }
        let value = flow_expression(init);
        if value.past == 0 || ctx.ir_values[the_value(value)].boolean != ctx.ir_vars[v].boolean { flow_fail(); return; }
        flow_write(v, the_value(value));
        // Lowered again for registers: a block after each binding.
        if now.flow_split && flow_open() && ctx.ir_values[the_value(value)].op != IR_CONST {
            let next = flow_new_block();
            flow_jump(next);
            flow_start(next);
        }
        return;
    }
    if x.tag == N_ASSIGN {
        // To an element, a field, a struct or a slice (memory.goose).
        if mem_assign(n) { return; }
        if x.a.past == 0 || ctx.nodes[the_node(x.a)].tag != N_NAME || ctx.nodes[the_node(x.a)].symbol.past == 0 { flow_fail(); return; }
        let v = flow_variable_of(the_symbol(ctx.nodes[the_node(x.a)].symbol));
        if v < 0 { flow_fail(); return; }
        let op = ctx.tokens[x.token].text;
        if op == "=" && x.b.past > 0 {
            let t = ctx.nodes[the_node(x.b)].tag;
            if (t == N_IF && !flow_selectable(the_node(x.b))) || t == N_BLOCK { flow_into(the_node(x.b), v); return; }
        }
        let value = flow_assigned_value(n, v);
        if value.past == 0 { flow_fail(); return; }
        flow_write(v, the_value(value));
        // Lowered again for registers: a block after each assignment too,
        // where values of many variables are live at once (tests/b4's
        // double_round: sixteen words of state and the pointer).
        if now.flow_split && flow_open() && ctx.ir_values[the_value(value)].op != IR_CONST && now.flow_split_assignments {
            let next = flow_new_block();
            flow_jump(next);
            flow_start(next);
        }
        return;
    }
    if x.tag == N_EXPR_STMT {
        if x.a.past == 0 { return; }
        let inner = the_node(x.a);
        let t = ctx.nodes[inner].tag;
        if t == N_RETURN || t == N_BREAK || t == N_CONTINUE || t == N_IF || t == N_BLOCK || t == N_WHILE || t == N_LOOP || t == N_FOR || t == N_EARLY { flow_statement(inner); return; }
        // A call for what it does, its value unused.
        if t == N_CALL { flow_call(inner, true); return; }
        // A pure expression's value, unused: nothing to compute (but a
        // division, which may panic, as a root of its own).
        if flow_expression(inner).past == 0 { flow_fail(); }
        return;
    }
    if x.tag == N_RETURN {
        // `return;` of a function of no result.
        if now.flow_result_void && x.a.past == 0 && child_count(n) == 0 { flow_end(IR_RETURN, MaybeValue {}, -1, -1); return; }
        if x.a.past > 0 || child_count(n) != 1 { flow_fail(); return; }
        let r = the_node(first_child(n));
        let t = ctx.nodes[r].tag;
        if (t == N_IF && !flow_selectable(r)) || t == N_BLOCK { flow_into(r, FLOW_RETURN); return; }
        if now.flow_result_struct.past > 0 { mem_return_struct(r); return; }
        let v = flow_expression(r);
        if v.past == 0 || ctx.ir_values[the_value(v)].boolean != now.flow_result_boolean { flow_fail(); return; }
        flow_store(FLOW_RETURN, the_value(v));
        return;
    }
    if x.tag == N_BREAK || x.tag == N_CONTINUE {
        let target = if x.tag == N_BREAK { flow_done() } else { flow_again() };
        if target < 0 { flow_fail(); return; }
        flow_jump(target);
        return;
    }
    if x.tag == N_IF || x.tag == N_BLOCK { flow_into(n, FLOW_DISCARD); return; }
    if x.tag == N_WHILE {
        // Rotated: the test before the loop and again at its bottom.
        let hoisted = flow_hoist(n, x.a, x.b);
        let body = flow_new_block(); let latch = flow_new_block(); let exit = flow_new_block();
        ctx.ir_blocks[body].header = true;
        flow_condition(the_node(x.a), body, exit);
        ctx.flow_controls.push(FlowControl { again: latch, done: exit });
        flow_enter(body);
        flow_into(the_node(x.b), FLOW_DISCARD);
        ctx.flow_controls.pop();
        flow_enter(latch);
        flow_condition(the_node(x.a), body, exit);
        flow_unhoist(hoisted);
        flow_enter(exit);
        return;
    }
    if x.tag == N_LOOP {
        let hoisted = flow_hoist(n, x.a, MaybeNode {});
        let body = flow_new_block(); let exit = flow_new_block();
        ctx.ir_blocks[body].header = true;
        ctx.flow_controls.push(FlowControl { again: body, done: exit });
        flow_enter(body);
        flow_into(the_node(x.a), FLOW_DISCARD);
        ctx.flow_controls.pop();
        if flow_open() { flow_jump(body); }
        flow_unhoist(hoisted);
        flow_enter(exit);
        return;
    }
    if x.tag == N_EARLY {
        let exit = flow_new_block();
        ctx.flow_controls.push(FlowControl { again: -1, done: exit });
        flow_into(the_node(x.a), FLOW_DISCARD);
        ctx.flow_controls.pop();
        flow_enter(exit);
        return;
    }
    if x.tag == N_FOR { flow_for(n); return; }
    flow_fail();
}
// `for i in lo..hi` and `for i in n` (lo 0): the index a hidden variable of
// the binding's type T, which holds every value from lo to hi and so stays
// exact in T, where goose-goose's C counts in int64 and compares with hi's
// type; the bound hi computed once, before the loop; rotated as `while`.
recursive fn flow_for(n: NodeId) {
    let x = ctx.nodes[n];
    if x.flags != 0 || x.first.past > 0 || x.a.past == 0 || x.b.past == 0 || x.c.past == 0 { flow_fail(); return; }
    let name = ctx.nodes[the_node(x.a)];
    if name.symbol.past == 0 { flow_fail(); return; }
    let ty = symbol_type(the_symbol(name.symbol));
    if ir_bits(ty) == 0 { flow_fail(); return; }
    let bits = ir_bits(ty); let signed = ir_signed(ty);
    let over = ctx.nodes[the_node(x.b)];
    var lo = MaybeValue {}; var hi = MaybeValue {};
    if over.tag == N_RANGE {
        lo = flow_expression(the_node(over.a));
        if lo.past > 0 && flow_has_call(over.b) {
            let c = flow_carry(the_value(lo));
            hi = flow_expression(the_node(over.b));
            if !flow_open() { flow_fail(); return; }
            lo = some_value(flow_uncarry(c));
        } else { hi = flow_expression(the_node(over.b)); }
    } else {
        if over.ty.past == 0 || the_type(over.ty) != ty { flow_fail(); return; }
        lo = some_value(flow_constant(bits, signed, 0)); hi = flow_expression(the_node(x.b));
    }
    if lo.past == 0 || hi.past == 0 || ctx.ir_values[the_value(lo)].boolean || ctx.ir_values[the_value(hi)].boolean { flow_fail(); return; }
    // An 8- or 16-bit index is kept in 32 bits, extended as its type is:
    // every value it takes, lo to hi, is one of the type, so the 32-bit
    // comparison and sum are the type's, and its binding is the index
    // narrowed exactly.
    let wbits = if bits < 32 { 32 } else { bits };
    let index = flow_hidden(wbits, signed);
    if wbits != bits { ctx.flow_names.push(FlowName { symbol: the_symbol(name.symbol), variable: index, view_bits: bits, view_signed: signed }); }
    else { flow_name(the_symbol(name.symbol), index); }
    flow_write(index, ir_convert_to(ir_convert_to(the_value(lo), bits, signed), wbits, signed));
    // The bound: a constant, a variable nothing assigns (read where it is
    // compared), or a hidden variable.
    let h = ir_convert_to(ir_convert_to(the_value(hi), bits, signed), wbits, signed);
    let hv = ctx.ir_values[h];
    var bound_variable = -1; var bound_constant = 0 as u64; var bound_is_constant = false;
    let vmark = ctx.flow_variant.len;
    flow_variants(some_node(n));
    var steady = false;
    if hv.op == IR_GET {
        let w = ctx.ir_vars[now.flow_vars + hv.index];
        // A hidden variable is an outer loop's, which nothing in this loop
        // assigns; a local, where nothing in this loop assigns it.
        steady = w.bits == wbits && w.signed == signed && (w.symbol.past == 0 || !flow_is_variant(the_symbol(w.symbol), vmark));
    }
    ctx.flow_variant.resize(vmark);
    if hv.op == IR_CONST { bound_is_constant = true; bound_constant = hv.constant; }
    else if steady { bound_variable = now.flow_vars + hv.index; }
    else { bound_variable = flow_hidden(wbits, signed); flow_write(bound_variable, h); }
    let hoisted = flow_hoist(n, x.c, MaybeNode {});
    let body = flow_new_block(); let latch = flow_new_block(); let exit = flow_new_block();
    ctx.ir_blocks[body].header = true;
    flow_range_test(index, bound_variable, bound_is_constant, bound_constant, body, exit);
    ctx.flow_controls.push(FlowControl { again: latch, done: exit });
    flow_enter(body);
    flow_into(the_node(x.c), FLOW_DISCARD);
    ctx.flow_controls.pop();
    flow_enter(latch);
    if flow_open() {
        flow_write(index, ir_value(IrValue { op: IR_ADD, bits: wbits, signed: signed, a: some_value(flow_read(index)), b: some_value(flow_constant(wbits, signed, 1)) }));
        flow_range_test(index, bound_variable, bound_is_constant, bound_constant, body, exit);
    }
    flow_unhoist(hoisted);
    flow_enter(exit);
}
fn flow_range_test(index: i64, bound_variable: i64, bound_is_constant: bool, bound_constant: u64, body: i64, exit: i64) {
    let x = ctx.ir_vars[index];
    let bound = if bound_is_constant { flow_constant(x.bits, x.signed, bound_constant) } else { flow_read(bound_variable) };
    let c = flow_compare(IR_LT, flow_read(index), bound);
    let cv = ctx.ir_values[c];
    if cv.op == IR_CONST { flow_jump(if cv.constant != 0 { body } else { exit }); return; }
    flow_end(IR_BRANCH, some_value(c), body, exit);
}

// ---- The function -------------------------------------------------------------

recursive fn flow_has_loop(part: MaybeNode) -> bool {
    if part.past == 0 { return false; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_WHILE || x.tag == N_LOOP || x.tag == N_FOR { return true; }
    if flow_has_loop(x.a) || flow_has_loop(x.b) || flow_has_loop(x.c) { return true; }
    var e = x.first.past;
    while e > 0 { if flow_has_loop(some_node(ctx.edges[e - 1].value)) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}

// The blocks of a function the lowering takes, from now.flow_blocks on, the
// first its entry; false where it does not take it. Its variables are from
// now.flow_vars on, the parameters first.
fn flow_function(id: SpecId) -> bool {
    let spec = ctx.specializations[id];
    let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    if decl.flags & 6 != 0 || symbol_function(spec.symbol).past > 0 || spec.result.past == 0 || spec.body.past == 0 { return false; }
    let result = the_type(spec.result);
    // An integer or a boolean, or (B2.3) a struct of them, or none.
    let struct_result = mem_kind(result) == MEM_STRUCT;
    let void_result = ctx.types[result].kind == T_VOID;
    if (flow_bits(result) == 0 && !struct_result && !void_result) || ctx.types[result].size_class != 0 { return false; }
    // Every name the body declares is an integer or boolean local, or a
    // reference, a slice or a struct value (memory.goose); a struct
    // literal's temporary is nothing the lowering keeps.
    for s in ctx.symbols {
        if s.scope == 0 || ctx.scopes[s.scope].function != some_spec(id) { continue; }
        if s.ty.past == 0 { return false; }
        let st = the_type(s.ty);
        if s.kind == 4 && ctx.types[st].kind == T_STRUCT { continue; }
        if s.kind != 2 || (flow_bits(st) == 0 && mem_kind(st) == MEM_NONE) { return false; }
    }
    now.flow_blocks = ctx.ir_blocks.len; now.flow_vars = ctx.ir_vars.len; now.flow_names = ctx.flow_names.len;
    now.flow_controls = ctx.flow_controls.len; now.flow_failed = false; now.flow_block = -1; now.flow_assigned = ctx.flow_assigned.len;
    ctx.flow_hoists.resize(0); ctx.flow_variant.resize(0);
    ctx.flow_callees.resize(0); ctx.flow_carries.resize(0); ctx.flow_call_args.resize(0);
    now.flow_base_var = -1; now.flow_calls = 0; now.flow_divides = false; now.flow_helpers = 0; now.flow_max_args = 0;
    now.flow_fields = ctx.flow_fields.len; ctx.flow_struct_values.resize(0);
    now.mem_seq = 0; now.mem_epoch = 0; now.flow_memory = false; now.flow_stack_args = false;
    now.flow_result_struct = MaybeType {}; now.flow_result_hidden = -1;
    now.flow_result_bits = flow_bits(result); now.flow_result_signed = flow_signed(result); now.flow_result_boolean = flow_boolean(result);
    now.flow_result_void = void_result;
    flow_mark_assigned(spec.body);
    // The arguments, as SysV places them: each eightbyte in the next of rdi,
    // rsi, rdx, rcx, r8 and r9, and past them on the stack; a slice's two, or
    // a struct's two, both in registers or both on the stack, which leaves a
    // register for the arguments after. A struct result of the MEMORY class
    // takes rdi first, for the pointer to where it goes.
    var gpr = 0; var stack = 0;
    if struct_result {
        now.flow_result_struct = some_type(result);
        now.flow_result_bits = 64; now.flow_result_signed = false; now.flow_result_boolean = false;
        if !mem_in_registers(result) {
            let h = flow_hidden(64, false);
            ctx.ir_vars[h].parameter = 0; ctx.ir_vars[h].assigned = false;
            now.flow_result_hidden = h;
            gpr = 1;
        }
    }
    var index = 0;
    var e = ctx.nodes[spec.parameters].first.past;
    while e > 0 {
        let symbol = ctx.nodes[ctx.edges[e - 1].value].symbol;
        if symbol.past == 0 { return false; }
        let s = the_symbol(symbol);
        let ty = symbol_type(s);
        let kind = mem_kind(ty);
        if flow_bits(ty) == 0 && kind == MEM_NONE { return false; }
        if kind == MEM_STRUCT && !mem_in_registers(ty) { return false; }
        let words = if kind == MEM_SLICE { 2 } else if kind == MEM_STRUCT { mem_eightbytes(ty) } else { 1 };
        var slot = 0;
        if gpr + words <= 6 { slot = gpr; gpr += words; } else { slot = 6 + stack; stack += words; now.flow_stack_args = true; }
        if kind == MEM_NONE {
            let v = flow_new_variable(symbol, ty);
            ctx.ir_vars[v].parameter = slot;
            if slot >= 6 { ctx.ir_vars[v].stack_param = slot - 6; }
            if flow_is_assigned(s) { ctx.ir_vars[v].assigned = true; }
            flow_name(s, v);
        } else {
            // A reference's pointer, a slice's pointer and length, a struct's
            // eightbytes: hidden 64-bit variables, each in its slot.
            var parts: i64[>..<] = [];
            for k in words {
                let v = flow_hidden(64, kind == MEM_SLICE && k == 1);
                ctx.ir_vars[v].parameter = slot + k;
                if slot + k >= 6 { ctx.ir_vars[v].stack_param = slot + k - 6; }
                ctx.ir_vars[v].assigned = false;
                parts.push(v);
            }
            if kind == MEM_REF { ctx.flow_names.push(FlowName { symbol: s, variable: parts[0], kind: MEM_REF }); }
            if kind == MEM_SLICE {
                if flow_is_assigned(s) { ctx.ir_vars[parts[0]].assigned = true; ctx.ir_vars[parts[1]].assigned = true; }
                ctx.flow_names.push(FlowName { symbol: s, variable: parts[0], len_var: parts[1], kind: MEM_SLICE });
            }
            if kind == MEM_STRUCT { ctx.flow_names.push(FlowName { symbol: s, variable: parts[0], len_var: if words == 2 { parts[1] } else { -1 }, kind: MEM_STRUCT }); }
        }
        index++; e = ctx.edges[e - 1].next.past;
    }
    now.flow_params = index;
    now.flow_base_slot = if gpr < 6 { gpr } else { 6 + stack };
    let body = ctx.nodes[the_node(spec.body)];
    if body.tag != N_BLOCK { return false; }
    // The eligibility rule's first part: a function with a loop stays in C,
    // unless --all asks for it (the C compilers unroll, vectorize or close
    // most loops, and win; README).
    if !now.flow_all && flow_has_loop(spec.body) { return false; }
    let entry = flow_new_block();
    flow_start(entry);
    // A struct argument's fields, each a variable, taken from its
    // eightbytes: its bits at its offset (memory.goose).
    if !mem_unpack_struct_parameters(spec) { return false; }
    // The body's value, or a return on each path.
    if body.a.past > 0 && ctx.nodes[the_node(body.a)].tag == N_RETURN { return false; }
    // The body's value is the result, but of a function of no result (whose
    // body may end in a loop, a statement with no semicolon).
    flow_into(the_node(spec.body), if body.a.past > 0 && !void_result { FLOW_RETURN } else { FLOW_DISCARD });
    ctx.flow_controls.resize(now.flow_controls);
    // A function of no result returns at its end.
    if void_result && !now.flow_failed && flow_open() { flow_end(IR_RETURN, MaybeValue {}, -1, -1); }
    if now.flow_failed || flow_open() { now.flow_block = -1; return false; }
    return true;
}

// ---- The CFG: empty blocks, the layout, liveness ------------------------------

// A variable's bit in a block's masks.
fn flow_bit(v: i64) -> u64 { return (1 as u64) << (v - now.flow_vars); }
// Where a jump to block b goes: past each empty block (no value but its
// jump), but not round a loop of them.
fn flow_follow(b: i64) -> i64 {
    var x = b; var steps = 0;
    while steps < 64 {
        let k = ctx.ir_blocks[x];
        if k.first < 0 || k.first != k.last || ctx.ir_values[k.last].op != IR_JUMP || k.target == x { return x; }
        x = k.target; steps++;
    }
    return b;
}
recursive fn flow_reach(b: i64) {
    if b < 0 || ctx.ir_blocks[b].reached { return; }
    ctx.ir_blocks[b].reached = true;
    flow_reach(ctx.ir_blocks[b].target);
    flow_reach(ctx.ir_blocks[b].other);
}
// Jumps threaded past empty blocks, the blocks the entry reaches laid out
// in the order they were made (rotated loops, as the lowering made them),
// what each reads before it assigns and what it assigns, and the
// variables live into and out of each.
fn flow_analyze() {
    let first = now.flow_blocks; let limit = ctx.ir_blocks.len;
    for b in first..limit {
        if ctx.ir_blocks[b].target >= 0 { ctx.ir_blocks[b].target = flow_follow(ctx.ir_blocks[b].target); }
        if ctx.ir_blocks[b].other >= 0 { ctx.ir_blocks[b].other = flow_follow(ctx.ir_blocks[b].other); }
    }
    flow_reach(first);
    // The layout: the blocks reached, in the order the lowering started them,
    // which is the order of their first values.
    now.flow_order = ctx.flow_order.len;
    for b in first..limit { if ctx.ir_blocks[b].reached { ctx.flow_order.push(b); } }
    var p = now.flow_order + 1;
    while p < ctx.flow_order.len {
        var q = p;
        while q > now.flow_order && ctx.ir_blocks[ctx.flow_order[q - 1]].first > ctx.ir_blocks[ctx.flow_order[q]].first {
            let t = ctx.flow_order[q]; ctx.flow_order[q] = ctx.flow_order[q - 1]; ctx.flow_order[q - 1] = t;
            q--;
        }
        p++;
    }
    for k in now.flow_order..ctx.flow_order.len { ctx.ir_blocks[ctx.flow_order[k]].place = k - now.flow_order; }
    for b in first..limit {
        if !ctx.ir_blocks[b].reached { continue; }
        var uses = 0 as u64; var defs = 0 as u64;
        var i = ctx.ir_blocks[b].first;
        while i <= ctx.ir_blocks[b].last {
            let x = ctx.ir_values[i];
            if x.op == IR_GET { uses |= flow_bit(now.flow_vars + x.index); }
            if x.op == IR_KEEP { defs |= flow_bit(now.flow_vars + x.index); }
            if x.op == IR_RETURN && x.a.past > 0 {
                var r = ctx.ir_values[the_value(x.a)];
                if r.op == IR_CONVERT { r = ctx.ir_values[the_value(r.a)]; }
                if r.op == IR_GET { ctx.ir_vars[now.flow_vars + r.index].returned = true; }
            }
            i++;
        }
        ctx.ir_blocks[b].uses = uses; ctx.ir_blocks[b].defs = defs;
    }
    var changed = true;
    while changed {
        changed = false;
        var b = limit;
        while b > first {
            b--;
            let k = ctx.ir_blocks[b];
            if !k.reached { continue; }
            var out = 0 as u64;
            if k.target >= 0 { out |= ctx.ir_blocks[k.target].live_in; }
            if k.other >= 0 { out |= ctx.ir_blocks[k.other].live_in; }
            let into = k.uses | (out & ~k.defs);
            if into != k.live_in || out != k.live_out { changed = true; ctx.ir_blocks[b].live_in = into; ctx.ir_blocks[b].live_out = out; }
        }
    }
}
// The layout again, after branches became jumps: the blocks still reached,
// in the order they were.
fn flow_relayout() {
    let first = now.flow_blocks; let limit = ctx.ir_blocks.len;
    let old = now.flow_order; let end = ctx.flow_order.len;
    for b in first..limit { ctx.ir_blocks[b].reached = false; }
    flow_reach(first);
    now.flow_order = ctx.flow_order.len;
    for k in old..end { if ctx.ir_blocks[ctx.flow_order[k]].reached { ctx.flow_order.push(ctx.flow_order[k]); } }
    for k in now.flow_order..ctx.flow_order.len { ctx.ir_blocks[ctx.flow_order[k]].place = k - now.flow_order; }
}
// A variable every definition of which is the same constant, and which no
// argument defines, is that constant wherever it is read: its reads become
// the constant.
fn flow_constants() {
    let count = ctx.ir_vars.len - now.flow_vars;
    for k in 0..count {
        let v = now.flow_vars + k;
        if ctx.ir_vars[v].parameter >= 0 { continue; }
        var seen = false; var same = true; var c = 0 as u64;
        for b in now.flow_blocks..ctx.ir_blocks.len {
            let blk = ctx.ir_blocks[b];
            if blk.first < 0 { continue; }
            var i = blk.first;
            while i < blk.last {
                let x = ctx.ir_values[i];
                if x.op == IR_KEEP && x.index == k {
                    let y = ctx.ir_values[the_value(x.a)];
                    if y.op != IR_CONST || (seen && y.constant != c) { same = false; }
                    seen = true; c = y.constant;
                }
                i++;
            }
        }
        if !seen || !same { continue; }
        for b in now.flow_blocks..ctx.ir_blocks.len {
            let blk = ctx.ir_blocks[b];
            if blk.first < 0 { continue; }
            var i = blk.first;
            while i < blk.last {
                if ctx.ir_values[i].op == IR_GET && ctx.ir_values[i].index == k { ctx.ir_values[i].op = IR_CONST; ctx.ir_values[i].constant = c; }
                i++;
            }
        }
    }
}
// The block after b in the layout, or -1.
fn flow_next(b: i64) -> i64 {
    let k = now.flow_order + ctx.ir_blocks[b].place + 1;
    if k < ctx.flow_order.len { return ctx.flow_order[k]; }
    return -1;
}
// Whether any shift or rotate takes its count from a register: then cl is
// the counts', and no variable lives in rcx.
fn flow_needs_cl() -> bool {
    for b in now.flow_blocks..ctx.ir_blocks.len {
        if !ctx.ir_blocks[b].reached { continue; }
        var i = ctx.ir_blocks[b].first;
        while i <= ctx.ir_blocks[b].last {
            let x = ctx.ir_values[i];
            if (x.op == IR_SHL || x.op == IR_SHR || x.op == IR_ROTL || x.op == IR_ROTR) && ctx.ir_values[the_value(x.b)].op != IR_CONST { return true; }
            i++;
        }
    }
    return false;
}

// ---- Registers for the variables ----------------------------------------------

// One register for each variable live anywhere, the same wherever it is:
// no two variables live in one block share one. A parameter takes its
// argument's register where it can, a variable a return reads rax, then
// the registers the caller saves, then those it does not (rbx, r12 to r15:
// the function pushes and pops them); rbp stays the frame pointer, rcx is
// the counts' where a shift needs cl. False where they do not fit.
// Two variables interfere where both come into one block or both leave
// one: a block's results move into their registers at its end, after its
// last read of what came in, so a variable that dies in a block and one it
// defines may share a register. A variable prefers the register of one a
// block copies into it, or computes it from in place, where that one dies
// there.
// Since B2.2, a variable live across a call (into the block after one)
// takes a register the callee saves; where a function divides, none takes
// rax or rdx, which div writes; and a variable that finds no register lives
// in a stack slot of its own (`slot`), or an argument on the stack in its
// own slot of the caller's frame (`stack_param`), instead of the function
// staying in C.
fn flow_color(cl: bool) -> bool {
    let count = ctx.ir_vars.len - now.flow_vars;
    // The variables live across a call, and whether any division is left.
    var across = 0 as u64;
    var divides = false;
    for b in now.flow_blocks..ctx.ir_blocks.len {
        let blk = ctx.ir_blocks[b];
        if !blk.reached { continue; }
        if ctx.ir_values[blk.last].op == IR_CALL && blk.target >= 0 { across |= ctx.ir_blocks[blk.target].live_in; }
        var i = blk.first;
        while i <= blk.last { let op = ctx.ir_values[i].op; if op == IR_UDIV || op == IR_UMOD { divides = true; } i++; }
    }
    now.flow_slots = 0;
    var k = 0;
    while k < count {
        let v = now.flow_vars + k;
        let bit = flow_bit(v);
        var taken = 0;
        var live = false;
        var prefer = 0;
        for b in now.flow_blocks..ctx.ir_blocks.len {
            let blk = ctx.ir_blocks[b];
            if !blk.reached { continue; }
            if (blk.live_in | blk.live_out) & bit == 0 { continue; }
            live = true;
            var j = 0;
            while j < count {
                let w = now.flow_vars + j;
                let both = (blk.live_in & bit != 0 && blk.live_in & flow_bit(w) != 0) || (blk.live_out & bit != 0 && blk.live_out & flow_bit(w) != 0);
                if j != k && both && ctx.ir_vars[w].register >= 0 { taken |= 1 << ctx.ir_vars[w].register; }
                j++;
            }
            if blk.live_out & bit != 0 && blk.defs & bit != 0 {
                var i = blk.first;
                while i < blk.last {
                    let x = ctx.ir_values[i];
                    if x.op == IR_KEEP && now.flow_vars + x.index == v {
                        var y = ctx.ir_values[the_value(x.a)];
                        var depth = 0;
                        while y.op != IR_GET && y.a.past > 0 && depth < 4 { y = ctx.ir_values[the_value(y.a)]; depth++; }
                        if y.op == IR_GET && blk.live_out & flow_bit(now.flow_vars + y.index) == 0 && ctx.ir_vars[now.flow_vars + y.index].register >= 0 { prefer |= 1 << ctx.ir_vars[now.flow_vars + y.index].register; }
                    }
                    i++;
                }
            }
        }
        // An argument on the stack stays in its slot of the caller's frame,
        // read where it is read, as clang reads one: loaded on entry, the ten
        // arguments of calls' ten took two registers the callee saves more
        // than clang's code, which was 12% faster.
        if live && ctx.ir_vars[v].stack_param >= 0 { k++; continue; }
        if live {
            let x = ctx.ir_vars[v];
            // The registers it may not take: rcx where a shift needs cl, those
            // the caller saves where it lives across a call, rax and rdx
            // where the function divides.
            var barred = 0;
            if cl { barred |= 1 << RCX; }
            if across & bit != 0 { barred |= (1 << RAX) | (1 << RCX) | (1 << RDX) | (1 << RSI) | (1 << RDI) | (1 << R8) | (1 << R9) | (1 << R10) | (1 << R11); }
            if divides { barred |= (1 << RAX) | (1 << RDX); }
            let blocked = taken | barred;
            var pick = -1;
            if x.parameter >= 0 && x.parameter < 6 {
                let r = argument_register(x.parameter);
                if blocked & (1 << r) == 0 { pick = r; }
            }
            if pick < 0 && x.returned && blocked & (1 << RAX) == 0 { pick = RAX; }
            if pick < 0 {
                for r in [RAX, RCX, RDX, RSI, RDI, R8, R9, R10, R11, RBX, R12, R13, R14, R15] {
                    if prefer & (1 << r) != 0 && blocked & (1 << r) == 0 && pick < 0 { pick = r; }
                }
            }
            if pick < 0 {
                for r in [RDX, RSI, RDI, R8, R9, R10, R11, RCX, RAX, RBX, R12, R13, R14, R15] {
                    if blocked & (1 << r) == 0 { pick = r; break; }
                }
            }
            // Fewer registers for the variables where a block's values did not
            // fit beside them (flow_assemble's retries): a variable that would
            // take more than `flow_budget` registers among those live with it
            // goes to memory.
            if pick >= 0 && now.flow_budget < 14 {
                var n = 0;
                for r in 16 { if taken & (1 << r) != 0 { n++; } }
                if n >= now.flow_budget { pick = -1; }
            }
            if pick >= 0 { ctx.ir_vars[v].register = pick; }
            else if x.stack_param < 0 {
                // A stack slot of its own (none is shared).
                ctx.ir_vars[v].slot = now.flow_slots;
                now.flow_slots++;
            }
        }
        k++;
    }
    return true;
}
// Whether variable v lives in memory: in a slot of its own, or in its
// argument's slot of the caller's frame.
fn in_memory(v: i64) -> bool {
    let x = ctx.ir_vars[v];
    return x.register < 0 && (x.slot >= 0 || x.stack_param >= 0);
}
