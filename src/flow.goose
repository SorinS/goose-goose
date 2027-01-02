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
// B3: no helper, but the C's gg_globals itself, a data symbol the file
// declares extern and the C defines with external linkage.
const HELPER_GLOBALS = 5;
// B3, --all: gg_equal of two slices; append, push, resize, clear and pop of
// a resizable array; opening a local one; rendering into one (`str`); and
// closing the stacks a function opened. Each a C wrapper beside the runtime.
const HELPER_EQUAL = 6;
const HELPER_APPEND = 7;
const HELPER_PUSH = 8;
const HELPER_RESIZE = 9;
const HELPER_CLEAR = 10;
const HELPER_POP = 11;
const HELPER_OPEN = 12;
const HELPER_INTEGER = 13;
const HELPER_UNSIGNED = 14;
const HELPER_BOOL = 15;
const HELPER_CLOSE = 16;
// B3, --all: no helper, but the C's gg_asm_lits, the bytes of the string
// literals assembly names.
const HELPER_LITS = 17;
// B3, --all: exit(n), as the C's builtin.
const HELPER_EXIT = 18;
// B3, --all: gg_get_stack of a data-stack id, the pointer a gg_reference holds.
const HELPER_STACK = 19;
// B3, --all: abort(text) and assert(c), as the C's builtins.
const HELPER_ABORT = 20;
const HELPER_ASSERT = 21;
// B3, --all: print(...), rendered into a temporary array then written.
const HELPER_WRITE = 22;
// B3, --all: a float as bits in a general register: strtod of a literal,
// integer conversions, arithmetic, and gg_float / gg_float32 into a
// resizable array (`str` of an f32 or an f64).
const HELPER_FLOAT = 23;
const HELPER_FLOAT32 = 24;
const HELPER_F64_TEXT = 25;
const HELPER_I_TO_F64 = 26;
const HELPER_U_TO_F64 = 27;
const HELPER_F64_ADD = 28;
const HELPER_F64_SUB = 29;
const HELPER_F64_MUL = 30;
const HELPER_F64_DIV = 31;
const HELPER_F64_NEG = 32;
const HELPER_I_TO_F32 = 33;
const HELPER_U_TO_F32 = 34;
const HELPER_F32_ADD = 35;
const HELPER_F32_SUB = 36;
const HELPER_F32_MUL = 37;
const HELPER_F32_DIV = 38;
const HELPER_F32_NEG = 39;
const HELPER_F32_TO_F64 = 40;
const HELPER_F64_TO_F32 = 41;
// Why a function that reads or writes a global variable stays in C without
// --all (memory.goose's global variables).
fn global_why() -> const u8[:] { return "a global variable: no form Graken's reader takes reaches the C's gg_globals ([rel gg_globals+n]); --all takes it"; }
fn helper_name(k: i64) -> const u8[:] {
    if k == HELPER_DIV { return "gg_asm_div"; }
    if k == HELPER_MOD { return "gg_asm_mod"; }
    if k == HELPER_INDEX { return "gg_asm_index_out_of_bounds"; }
    if k == HELPER_SLICE { return "gg_asm_slice_out_of_bounds"; }
    if k == HELPER_EQUAL { return "gg_asm_equal"; }
    if k == HELPER_APPEND { return "gg_asm_append"; }
    if k == HELPER_PUSH { return "gg_asm_push"; }
    if k == HELPER_RESIZE { return "gg_asm_resize"; }
    if k == HELPER_CLEAR { return "gg_asm_clear"; }
    if k == HELPER_POP { return "gg_asm_pop"; }
    if k == HELPER_OPEN { return "gg_asm_open"; }
    if k == HELPER_INTEGER { return "gg_asm_integer"; }
    if k == HELPER_UNSIGNED { return "gg_asm_unsigned"; }
    if k == HELPER_BOOL { return "gg_asm_bool"; }
    if k == HELPER_CLOSE { return "gg_asm_close"; }
    if k == HELPER_EXIT { return "gg_asm_exit"; }
    if k == HELPER_STACK { return "gg_asm_stack"; }
    if k == HELPER_ABORT { return "gg_asm_abort"; }
    if k == HELPER_ASSERT { return "gg_asm_assert"; }
    if k == HELPER_WRITE { return "gg_asm_write_stdout"; }
    if k == HELPER_FLOAT { return "gg_asm_float"; }
    if k == HELPER_FLOAT32 { return "gg_asm_float32"; }
    if k == HELPER_F64_TEXT { return "gg_asm_f64_text"; }
    if k == HELPER_I_TO_F64 { return "gg_asm_i_to_f64"; }
    if k == HELPER_U_TO_F64 { return "gg_asm_u_to_f64"; }
    if k == HELPER_F64_ADD { return "gg_asm_f64_add"; }
    if k == HELPER_F64_SUB { return "gg_asm_f64_sub"; }
    if k == HELPER_F64_MUL { return "gg_asm_f64_mul"; }
    if k == HELPER_F64_DIV { return "gg_asm_f64_div"; }
    if k == HELPER_F64_NEG { return "gg_asm_f64_neg"; }
    if k == HELPER_I_TO_F32 { return "gg_asm_i_to_f32"; }
    if k == HELPER_U_TO_F32 { return "gg_asm_u_to_f32"; }
    if k == HELPER_F32_ADD { return "gg_asm_f32_add"; }
    if k == HELPER_F32_SUB { return "gg_asm_f32_sub"; }
    if k == HELPER_F32_MUL { return "gg_asm_f32_mul"; }
    if k == HELPER_F32_DIV { return "gg_asm_f32_div"; }
    if k == HELPER_F32_NEG { return "gg_asm_f32_neg"; }
    if k == HELPER_F32_TO_F64 { return "gg_asm_f32_to_f64"; }
    if k == HELPER_F64_TO_F32 { return "gg_asm_f64_to_f32"; }
    return "gg_asm_division_by_zero";
}
// B3, --all: a reference to a resizable array, two words (header and stack).
fn mem_fat_ref(ty: TypeId) -> bool {
    return ctx.types[ty].kind == T_REFERENCE && ctx.types[ty].element.past > 0 && stacked(the_type(ctx.types[ty].element));
}
// An extern fn's C name, for a call from assembly.
fn extern_symbol(id: SpecId) -> const u8[:] { return foreign_name(id); }
// B2.5: a statement the lowering does not take, which reads integer and
// boolean locals and assigns none (a print), is a call of a C function of
// its own, an island, which runs it on those locals' values; so main moves
// to assembly with the loops that call its leaves (fnv's and mix's), its
// prints called in C. An IR_CALL's `index` for island k is ISLAND_CALLEE - k.
// The island is defined in the C (emitter.goose's emit_island) only where a
// function that calls it ships.
struct Island { node: NodeId, spec: SpecId, first: i64, count: i64, used: bool = false }
const ISLAND_CALLEE = -100;
fn island_symbol(k: i64) -> const u8[:] { return save_text(str("gg_island_", k)); }
// The symbol of a call's callee: a goose function's, an island's or a
// runtime helper's.
fn callee_symbol(c: i64) -> const u8[:] {
    if c >= 0 {
        let decl = ctx.nodes[the_node(ctx.symbols[ctx.specializations[c as SpecId].symbol].decl)];
        if decl.flags & 2 != 0 { return extern_symbol(c as SpecId); }
        return function_symbol(c as SpecId);
    }
    if c <= ISLAND_CALLEE { return island_symbol(ISLAND_CALLEE - c); }
    return helper_name(-1 - c);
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
// B2.5: a block's id, an index of ctx.ir_blocks (the layout's ctx.flow_order
// holds them), as the front end's tables have theirs.
type BlockId = u32;
// And where a function's own begin, in the blocks, the variables and the
// layout (now.flow_blocks, flow_vars, flow_order): none is negative, so
// that a loop from one to its table's end indexes it without a check.
// B3: plain integers, so the IR tables can shrink after each function.
type BlockEnd = u32;
type VarEnd = u32;
type OrderEnd = u32;
struct IrBlock {
    first: i64 = -1,
    last: i64 = -1,
    target: i64 = -1,
    other: i64 = -1,
    refs: i64 = 0,
    header: bool = false,
    live_in: VarSet = VarSet {},
    live_out: VarSet = VarSet {},
    uses: VarSet = VarSet {},
    defs: VarSet = VarSet {},
    reached: bool = false,
    place: i64 = -1,
    labeled: bool = false,
    strategy: i64 = 0,
    sfirst: i64 = -1,
    slast: i64 = -1,
    depth: i64 = 0,
    // B2.5: a loop's header that counts its trips over an integer range
    // (up to its bound, or down to 0), and how many trips where its bounds
    // are constants (-1 where they are not).
    counted: bool = false,
    trips: i64 = -1,
    // B2.5: how many of the layout's blocks go to it (flow_residency).
    preds: i64 = 0,
    // B2.6: a block of a short loop unrolled (flow_unrolled): 1 of the
    // remainder's loop, 2 of the unrolled turns'; the unrolled header's
    // factor, and whether the loop's binding is narrower than 32 bits; and
    // the block's instructions in the measuring run (flow_loops_why).
    unrolled: i64 = 0,
    factor: i64 = 0,
    narrow: bool = false,
    insns: i64 = 0,
}
// A set of the function's variables, variable now.flow_vars + k at bit k %
// 64 of word k / 64: since B2.4 an inlined callee's parameters and locals
// are variables of its caller too, more than the 64 of a word. B3: a main
// of the tests inlines mix at every call, past 512.
const FLOW_VARIABLES = 2048;
struct VarSet { w: u64[32] = [0; 32] }
fn vs_has(s: VarSet, v: i64) -> bool { let k = v - now.flow_vars; return (s.w[k >> 6] >> (k & 63)) & 1 != 0; }
fn vs_with(s: VarSet, v: i64) -> VarSet { var t = s; let k = v - now.flow_vars; t.w[k >> 6] |= (1 as u64) << (k & 63); return t; }
fn vs_without(s: VarSet, v: i64) -> VarSet { var t = s; let k = v - now.flow_vars; if k >= 0 && k < FLOW_VARIABLES { t.w[k >> 6] &= ~((1 as u64) << (k & 63)); } return t; }
fn vs_union(a: VarSet, b: VarSet) -> VarSet { var t = a; for k in 32 { t.w[k] |= b.w[k]; } return t; }
fn vs_minus(a: VarSet, b: VarSet) -> VarSet { var t = a; for k in 32 { t.w[k] &= ~b.w[k]; } return t; }
fn vs_meets(a: VarSet, b: VarSet) -> bool { for k in 32 { if a.w[k] & b.w[k] != 0 { return true; } } return false; }
fn vs_equal(a: VarSet, b: VarSet) -> bool { for k in 32 { if a.w[k] != b.w[k] { return false; } } return true; }
// Whether variable v is live into or out of block b.
fn live_into(b: i64, v: i64) -> bool { let k = v - now.flow_vars; return (ctx.ir_blocks[b].live_in.w[k >> 6] >> (k & 63)) & 1 != 0; }
fn live_out_of(b: i64, v: i64) -> bool { let k = v - now.flow_vars; return (ctx.ir_blocks[b].live_out.w[k >> 6] >> (k & 63)) & 1 != 0; }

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
    // B2.5: how many of a crowded loop's blocks read or keep it, where two
    // or more do (flow_residency).
    reads: i64 = 0,
    // B2.6: one of an outermost loop's placeholders for a 64-bit constant
    // (FlowWide), and the constant it holds once filled.
    hoisted: bool = false,
    hoist_value: u64 = 0,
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
// bits of register src, or the constant `value` where src is -1, into dst;
// B2.6: or, where src is -1 and `slot` is not, spill slot `slot`'s.
struct FlowMove { dst: i64, src: i64, value: u64 = 0, width: i64 = 64, done: bool = false, slot: i64 = -1 }
// A local's variable, and for a range's binding the index it reads. Since
// B2.4 also: a name of a constant (FLOW_CONSTANT, `constant`); a local array
// in the frame (MEM_LOCAL, at `frame` among its areas) or in variables
// (MEM_ELEMS, `count` of them from `variable`, for `root`, the array's own
// local); a struct argument of SysV's MEMORY class (MEM_STRUCT, `words`
// eightbytes from `variable`).
// A range's binding knows (B2.4) that it is at least 0 (`ranged`) and below
// `hi_const` (where that is 0 or more) or the length of slice `hi_slice`,
// which its loop does not change: an index of it there is no check.
struct FlowName { symbol: SymbolId, variable: i64, view_bits: i64 = 0, view_signed: bool = false, len_var: i64 = -1, kind: i64 = 0, constant: u64 = 0, frame: i64 = -1, count: i64 = 0, root: MaybeSymbol = MaybeSymbol {}, words: i64 = 0, ranged: bool = false, hi_const: i64 = -1, hi_slice: MaybeSymbol = MaybeSymbol {} }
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
// The lowering failed for a reason --why reports (the first one).
fn flow_fail_why(reason: const u8[:]) {
    if !now.flow_failed && now.flow_why.len == 0 { now.flow_why = reason; }
    now.flow_failed = true;
}
fn flow_why(reason: const u8[:]) { if now.flow_why.len == 0 { now.flow_why = reason; } }
// An eligibility rule's reason, which comes after the blocks fit: it is the
// one that kept the function in C, whatever an earlier try that did not fit
// recorded.
fn flow_why_rule(reason: const u8[:]) { now.flow_why = reason; }
fn flow_constant(bits: i64, signed: bool, c: u64) -> ValueId { return ir_value(IrValue { op: IR_CONST, bits: bits, signed: signed, constant: wrapped(c, bits, signed) }); }
// A boolean as the constant a register holds: 1 or 0.
fn bit_of(c: bool) -> u64 { if c { return 1; } return 0; }
fn flow_bool(c: bool) -> ValueId { return ir_value(IrValue { op: IR_CONST, bits: 8, signed: false, boolean: true, constant: bit_of(c) }); }

fn flow_new_block() -> i64 { ctx.ir_blocks.push(IrBlock { depth: now.flow_depth }); return ctx.ir_blocks.len - 1; }
fn flow_open() -> bool { return now.flow_block >= 0; }
// Starts block b: no variable has a value in it yet. An inlined body's
// return that left its block open first jumps to the code after the call.
fn flow_start(b: i64) {
    let fv = now.flow_vars;
    let open = ctx.flow_inlines.len;
    if open > 0 && ctx.flow_inlines[open - 1].pending >= 0 {
        let p = ctx.flow_inlines[open - 1].pending;
        ctx.flow_inlines[open - 1].pending = -1;
        now.flow_block = p;
        flow_jump(ctx.flow_inlines[open - 1].join);
    }
    ctx.ir_blocks[b].first = ctx.ir_values.len;
    now.flow_block = b;
    for v in fv..ctx.ir_vars.len { ctx.ir_vars[v].current = MaybeValue {}; ctx.ir_vars[v].dirty = false; ctx.ir_vars[v].leaf = MaybeValue {}; }
}
// Ends the open block with its results and the terminator `op` (IR_JUMP to
// target, IR_BRANCH on a to target or other, IR_RETURN of a).
// abort and exit do not return: the block ends, with a dummy result the
// caller never reads.
fn flow_noreturn() {
    if !flow_open() || now.flow_failed { return; }
    mem_close_stacks();
    if now.flow_result_void && !now.flow_result_slice {
        flow_end(IR_RETURN, MaybeValue {}, -1, -1);
        return;
    }
    if now.flow_result_slice {
        let z = flow_constant(64, false, 0);
        flow_end(IR_RETURN, some_value(z), -1, -1);
        ctx.ir_values[ctx.ir_values.len - 1].b = some_value(z);
        return;
    }
    if now.flow_result_struct.past > 0 {
        let ty = the_type(now.flow_result_struct);
        if now.flow_result_hidden >= 0 {
            flow_end(IR_RETURN, MaybeValue {}, -1, -1);
            return;
        }
        let z = flow_constant(64, false, 0);
        flow_end(IR_RETURN, some_value(z), -1, -1);
        if mem_in_registers(ty) && mem_eightbytes(ty) == 2 { ctx.ir_values[ctx.ir_values.len - 1].b = some_value(z); }
        return;
    }
    let bits = if now.flow_result_bits > 0 { now.flow_result_bits } else { 64 };
    flow_end(IR_RETURN, some_value(flow_constant(bits, now.flow_result_signed, 0)), -1, -1);
}
fn flow_end(op: i64, a: MaybeValue, target: i64, other: i64) {
    let fv = now.flow_vars;
    let b = now.flow_block;
    if b < 0 { return; }
    for v in fv..ctx.ir_vars.len {
        let x = ctx.ir_vars[v];
        if x.dirty && x.current.past > 0 { ir_value(IrValue { op: IR_KEEP, bits: x.bits, signed: x.signed, a: x.current, boolean: x.boolean, index: v - fv }); }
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
    if ctx.ir_vars.len - now.flow_vars >= FLOW_VARIABLES { now.flow_varlimit = true; flow_fail(); return now.flow_vars; }
    ctx.ir_vars.push(IrVariable { symbol: symbol, bits: flow_bits(ty), signed: flow_signed(ty), boolean: flow_boolean(ty) });
    return ctx.ir_vars.len - 1;
}
fn flow_hidden(bits: i64, signed: bool) -> i64 {
    if ctx.ir_vars.len - now.flow_vars >= FLOW_VARIABLES { now.flow_varlimit = true; flow_fail(); return now.flow_vars; }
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
// a signed / or %, which calls the runtime. Since B2.4 a call that is
// inlined straight (inline.goose) calls nothing and ends no block, and one
// inlined with branches ends the block as a call does.
recursive fn flow_has_call(part: MaybeNode) -> bool {
    if part.past == 0 { return false; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_FUNCTION { return false; }
    if x.tag == N_CALL && (x.builtin == 0 || (now.flow_all && (x.builtin == 20 || x.builtin == 21 || x.builtin == 22 || x.builtin == 23 || x.builtin == 24 || x.builtin == 25 || (x.builtin >= 10 && x.builtin <= 14)))) && !(x.builtin == 0 && x.callee.past > 0 && inline_straight(the_spec(x.callee))) { return true; }
    // B3, --all: a float value is made by the runtime's helpers, which end the block.
    if now.flow_all && x.ty.past > 0 && ctx.types[the_type(x.ty)].kind == T_FLOAT { return true; }
    // B3, --all: an `if` value that is no select ends the block.
    if now.flow_all && x.tag == N_IF && !flow_selectable(the_node(part)) { return true; }
    if x.tag == N_BINARY && x.ty.past > 0 && flow_signed_division(the_node(part)) { return true; }
    // B3, --all: == and != of slices call gg_equal, which ends the block.
    if x.tag == N_BINARY && flow_slice_compare(the_node(part)) { return true; }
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
    if x.tag == N_BINARY && flow_slice_compare(the_node(part)) { return true; }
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
// B3, --all: == or != of slices, which the lowering calls gg_equal for.
fn flow_slice_compare(n: NodeId) -> bool {
    if !now.flow_all { return false; }
    let x = ctx.nodes[n];
    if x.tag != N_BINARY || x.a.past == 0 || x.b.past == 0 { return false; }
    let op = ctx.tokens[x.token].text;
    if op != "==" && op != "!=" { return false; }
    let at = decay(value_of(the_node(x.a))).ty;
    let bt = decay(value_of(the_node(x.b))).ty;
    let a_slice = ctx.types[at].kind == T_SLICE || stacked(at) || (ctx.types[at].kind == T_ARRAY && ctx.types[at].flags == 0);
    let b_slice = ctx.types[bt].kind == T_SLICE || stacked(bt) || (ctx.types[bt].kind == T_ARRAY && ctx.types[bt].flags == 0);
    return a_slice && b_slice;
}
// Value v of the open block kept across a call that comes before its
// reader: a constant is made again after it, the value a variable holds is
// read again from it, and anything else is kept in a hidden variable.
fn flow_carry(v: ValueId) -> FlowCarry {
    let fv = now.flow_vars;
    let x = ctx.ir_values[v];
    if x.op == IR_CONST { return FlowCarry { constant: x.constant, bits: x.bits, signed: x.signed, boolean: x.boolean }; }
    for k in fv..ctx.ir_vars.len { if ctx.ir_vars[k].current.past == some_value(v).past { return FlowCarry { variable: k }; } }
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
// Since B2.4 each argument's eightbyte has its slot (ctx.flow_call_slots,
// beside ctx.flow_call_args): 0 to 5 the registers, 6 on the stack; the
// stack base's is `base_slot` (-1 for none).
recursive fn flow_emit_call(callee: i64, mark: i64, bits: i64, signed: bool, boolean: bool, base_slot: i64) -> MaybeValue {
    var top = 0;
    for i in mark..ctx.flow_call_args.len {
        let v = flow_argument(ctx.flow_call_args[i]);
        let y = ctx.ir_values[v];
        let slot = ctx.flow_call_slots[i];
        ir_value(IrValue { op: IR_ARG, bits: y.bits, signed: y.signed, a: some_value(v), boolean: y.boolean, index: slot });
        if slot + 1 > top { top = slot + 1; }
    }
    if base_slot >= 0 {
        var base = flow_read(flow_base());
        if now.flow_data_slots > 0 { base = ir_value(IrValue { op: IR_ADD, bits: 64, signed: true, a: some_value(base), b: some_value(flow_constant(64, true, now.flow_data_slots as! u64)) }); }
        ir_value(IrValue { op: IR_ARG, bits: 64, signed: true, a: some_value(base), index: base_slot }); if base_slot + 1 > top { top = base_slot + 1; }
    }
    if top > now.flow_max_args { now.flow_max_args = top; }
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
    if x.builtin != 0 {
        if now.flow_all && x.builtin >= 10 && x.builtin <= 14 {
            if x.builtin == 14 {
                let p = mem_pop_value(n);
                if p.ok { return p.value; }
            } else if mem_array_builtin(n) { return MaybeValue {}; }
        }
        if now.flow_all && x.builtin == 22 {
            if !mem_format(n) { flow_fail(); }
            return MaybeValue {};
        }
        if now.flow_all && x.builtin == 25 {
            if child_count(n) != 1 { flow_fail(); return MaybeValue {}; }
            let v = flow_expression(the_node(first_child(n)));
            if v.past == 0 { flow_fail(); return MaybeValue {}; }
            let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
            ctx.flow_call_args.push(ir_convert_to(the_value(v), 64, true)); ctx.flow_call_slots.push(0);
            now.flow_helpers |= 1 << HELPER_EXIT;
            flow_emit_call(-1 - HELPER_EXIT, mark, 0, false, false, -1);
            ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
            flow_noreturn();
            return MaybeValue {};
        }
        if now.flow_all && x.builtin == 23 {
            if child_count(n) != 1 { flow_fail(); return MaybeValue {}; }
            let v = flow_expression(the_node(first_child(n)));
            if v.past == 0 || !ctx.ir_values[the_value(v)].boolean { flow_fail(); return MaybeValue {}; }
            let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
            ctx.flow_call_args.push(the_value(v)); ctx.flow_call_slots.push(0);
            now.flow_helpers |= 1 << HELPER_ASSERT;
            flow_emit_call(-1 - HELPER_ASSERT, mark, 0, false, false, -1);
            ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
            return MaybeValue {};
        }
        if now.flow_all && x.builtin == 24 {
            if child_count(n) != 1 { flow_fail(); return MaybeValue {}; }
            let s = mem_slice_of(the_node(first_child(n)));
            if !s.ok || now.flow_failed || !flow_open() { flow_fail(); return MaybeValue {}; }
            let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
            ctx.flow_call_args.push(the_value(s.data)); ctx.flow_call_slots.push(0);
            ctx.flow_call_args.push(ir_convert_to(the_value(s.len), 64, true)); ctx.flow_call_slots.push(1);
            now.flow_helpers |= 1 << HELPER_ABORT;
            flow_emit_call(-1 - HELPER_ABORT, mark, 0, false, false, -1);
            ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
            flow_noreturn();
            return MaybeValue {};
        }
        flow_fail(); return MaybeValue {};
    }
    if x.callee.past == 0 { flow_fail(); return MaybeValue {}; }
    let id = the_spec(x.callee);
    let spec = ctx.specializations[id];
    let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    // B3, --all: an extern fn, called as C calls it (no stack base).
    if now.flow_all && decl.flags & 2 != 0 { return flow_extern_call(n, id, statement); }
    if decl.flags & 6 != 0 || spec.body.past == 0 { flow_fail(); return MaybeValue {}; }
    // B3: a nested function that reads nothing of its parent; one that
    // captures stays in C.
    if symbol_function(spec.symbol).past > 0 && nested_captures(id) {
        // B3, --all: a capturing nested function, inlined into its parent
        // where that is taken, else called with the parent pointer.
        if now.flow_all && flow_inlinable(id) { return flow_inline(n, id, statement); }
        if !now.flow_all { flow_fail(); return MaybeValue {}; }
    }
    // B2.4: a callee the C inlines, lowered in place (inline.goose); one the
    // values around this call took for straight but that is not inlined
    // here after all (too deep) is no call this lowering can make.
    if flow_inlinable(id) { return flow_inline(n, id, statement); }
    if inline_straight(id) { flow_fail(); return MaybeValue {}; }
    var bits = 0; var signed = false; var boolean = false;
    if spec.result.past > 0 && ctx.types[the_type(spec.result)].kind != T_VOID {
        let r = the_type(spec.result);
        // A struct result is taken where a struct value is (memory.goose's
        // mem_call_struct).
        if now.flow_all && stacked(r) {
            if !statement { flow_fail(); return MaybeValue {}; }
            let frame = flow_frame_area(16);
            let slot = now.flow_data_slots; now.flow_data_slots++;
            mem_open_stacked(frame, slot);
            if !mem_call_stacked(n, mem_frame(frame), mem_stack_ptr(slot)) { flow_fail(); }
            return MaybeValue {};
        }
        // B3, --all: a discarded slice result, as a statement.
        if now.flow_all && statement && mem_kind(r) == MEM_SLICE {
            let s = mem_call_slice(n);
            if !s.ok { flow_fail(); }
            return MaybeValue {};
        }
        // B3, --all: a discarded struct result, as a statement
        // (`flow_emit_call(...);` of a MaybeValue).
        if now.flow_all && statement && mem_kind(r) == MEM_STRUCT {
            let mark = ctx.flow_struct_values.len;
            if !mem_call_struct(n, r) || now.flow_failed || !flow_open() { ctx.flow_struct_values.resize(mark); flow_fail(); return MaybeValue {}; }
            ctx.flow_struct_values.resize(mark);
            return MaybeValue {};
        }
        if flow_bits(r) == 0 || ctx.types[r].size_class != 0 { flow_fail(); return MaybeValue {}; }
        bits = flow_bits(r); signed = flow_signed(r); boolean = flow_boolean(r);
    }
    if bits == 0 && !statement { flow_fail(); return MaybeValue {}; }
    let args = ctx.flow_call_args.len;
    let slots = ctx.flow_call_slots.len;
    let base_slot = flow_call_arguments(n, id, false);
    if base_slot < 0 { flow_fail(); return MaybeValue {}; }
    ctx.flow_callees.push(id);
    if now.flow_all && nested_captures(id) { capture_flush(); }
    let r = flow_emit_call(id, args, bits, signed, boolean, base_slot);
    if now.flow_all && nested_captures(id) { capture_reload(); }
    ctx.flow_call_args.resize(args); ctx.flow_call_slots.resize(slots);
    return r;
}
// B3, --all: a call of an extern fn, as the C calls it: arguments as goose
// passes them, no stack base, the C name. Runtime externs of scalars, slices
// and references; one that crosses goose's boundary stays in C.
recursive fn flow_extern_call(n: NodeId, id: SpecId, statement: bool) -> MaybeValue {
    let spec = ctx.specializations[id];
    if spec.result.past == 0 { flow_fail(); return MaybeValue {}; }
    if boundary_extern(id) { flow_fail(); return MaybeValue {}; }
    var e = ctx.nodes[spec.parameters].first.past;
    while e > 0 {
        let ty = symbol_type(the_symbol(ctx.nodes[ctx.edges[e - 1].value].symbol));
        if flow_bits(ty) == 0 && mem_kind(ty) == MEM_NONE { flow_fail(); return MaybeValue {}; }
        if mem_kind(ty) == MEM_STRUCT { flow_fail(); return MaybeValue {}; }
        e = ctx.edges[e - 1].next.past;
    }
    let result = the_type(spec.result);
    var bits = 0; var signed = false; var boolean = false;
    if ctx.types[result].kind != T_VOID {
        if flow_bits(result) == 0 || ctx.types[result].size_class != 0 { flow_fail(); return MaybeValue {}; }
        bits = flow_bits(result); signed = flow_signed(result); boolean = flow_boolean(result);
    }
    if bits == 0 && !statement { flow_fail(); return MaybeValue {}; }
    let args = ctx.flow_call_args.len;
    let slots = ctx.flow_call_slots.len;
    let placed = flow_call_arguments(n, id, false);
    if placed < 0 { flow_fail(); return MaybeValue {}; }
    ctx.flow_callees.push(id);
    let r = flow_emit_call(id, args, bits, signed, boolean, -1);
    ctx.flow_call_args.resize(args); ctx.flow_call_slots.resize(slots);
    return r;
}
// The arguments of call n of function id, as c_call evaluates them (each
// kept across the calls the arguments after it make), pushed on
// ctx.flow_call_args as eightbytes with their slots in ctx.flow_call_slots,
// as SysV places them (B2.4): a scalar's and a reference's one in the next
// register; a slice's two, and a struct's of the INTEGER class (16 bytes or
// fewer, every field at its alignment) its one or two, in registers or on
// the stack together, which leaves a register for the arguments after; a
// struct of the MEMORY class on the stack, its bytes in order. `hidden`: a
// struct result's pointer takes rdi first. Returns the stack base's slot,
// or -1 where an argument is not one the lowering takes.
recursive fn flow_call_arguments(n: NodeId, id: SpecId, hidden: bool) -> i64 {
    let x = ctx.nodes[n];
    let spec = ctx.specializations[id];
    let mark = ctx.flow_carries.len;
    var e = x.first.past; var p = ctx.nodes[spec.parameters].first.past;
    while e > 0 && p > 0 {
        let expected = symbol_type(the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol));
        let arg = ctx.edges[e - 1].value;
        let next = ctx.edges[e - 1].next.past;
        var later = false;
        var f = next;
        while f > 0 { if flow_has_call(some_node(ctx.edges[f - 1].value)) { later = true; } f = ctx.edges[f - 1].next.past; }
        if !flow_push_argument(arg, expected, later, false) { return -1; }
        e = next; p = ctx.edges[p - 1].next.past;
    }
    if e > 0 || p > 0 { return -1; }
    var gpr = if hidden { 1 } else { 0 };
    var stack = 0;
    var k = mark;
    p = ctx.nodes[spec.parameters].first.past;
    while p > 0 {
        let ty = symbol_type(the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol));
        let kind = mem_kind(ty);
        if kind == MEM_REF && mem_fat_ref(ty) {
            ctx.flow_call_args.push(flow_pulled(ctx.flow_carries[k])); k++;
            ctx.flow_call_args.push(flow_pulled(ctx.flow_carries[k])); k++;
            if gpr + 2 <= 6 { ctx.flow_call_slots.push(gpr); ctx.flow_call_slots.push(gpr + 1); gpr += 2; }
            else { ctx.flow_call_slots.push(6 + stack); ctx.flow_call_slots.push(6 + stack + 1); stack += 2; now.flow_stack_args = true; }
        } else if kind == MEM_STRUCT {
            // Its fields packed into eightbytes, as its bytes lie.
            // A non-flat struct's eightbytes were pushed whole.
            let words = mem_eightbytes(ty);
            let w0 = ctx.flow_call_args.len;
            if now.flow_all && !mem_flat(ty) {
                for w in words { ctx.flow_call_args.push(flow_pulled(ctx.flow_carries[k])); k++; ctx.flow_call_slots.push(0); }
            } else {
                for w in words { ctx.flow_call_args.push(mem_constant64(0)); ctx.flow_call_slots.push(0); }
                var off = 0;
                var g = ctx.types[ty].first.past;
                while g > 0 {
                    let ft = ctx.fielddefs[g - 1].ty;
                    mem_pack_field(w0, off, ft, flow_pulled(ctx.flow_carries[k])); k++;
                    off += ctx.types[ft].bytes;
                    g = ctx.fielddefs[g - 1].next.past;
                }
            }
            let memory = !mem_in_registers(ty);
            for w in words {
                if !memory && gpr + words <= 6 { ctx.flow_call_slots[w0 + w] = gpr + w; }
                else { ctx.flow_call_slots[w0 + w] = 6 + stack + w; }
            }
            if !memory && gpr + words <= 6 { gpr += words; } else { stack += words; }
        } else {
            let words = if kind == MEM_SLICE { 2 } else { 1 };
            for w in words {
                ctx.flow_call_args.push(flow_pulled(ctx.flow_carries[k])); k++;
                ctx.flow_call_slots.push(if gpr + words <= 6 { gpr + w } else { 6 + stack + w });
            }
            if gpr + words <= 6 { gpr += words; } else { stack += words; }
        }
        p = ctx.edges[p - 1].next.past;
    }
    // B3: a nested callee's parent pointer, as the C passes it after the
    // declared arguments; 0 where it captures nothing.
    if symbol_function(spec.symbol).past > 0 {
        ctx.flow_call_args.push(if now.flow_all && nested_captures(id) { capture_base() } else { flow_constant(64, false, 0) });
        if gpr < 6 { ctx.flow_call_slots.push(gpr); gpr++; }
        else { ctx.flow_call_slots.push(6 + stack); stack++; now.flow_stack_args = true; }
    }
    ctx.flow_carries.resize(mark);
    return if gpr < 6 { gpr } else { 6 + stack };
}
// The arguments of a stacked-result call: the declared ones, the parent
// pointer, then the hidden gg_reference (header and stack).
recursive fn flow_call_stacked_arguments(n: NodeId, id: SpecId, header: ValueId, stack: ValueId) -> i64 {
    let base = flow_call_arguments(n, id, false);
    if base < 0 { return -1; }
    // flow_call_arguments already placed the declared arguments and the
    // parent; the result's two words take the next slots, then the base.
    var gpr = 0; var stack_n = 0;
    for i in 0..ctx.flow_call_slots.len {
        let slot = ctx.flow_call_slots[i];
        if slot < 6 { if slot + 1 > gpr { gpr = slot + 1; } }
        else { if slot - 5 > stack_n { stack_n = slot - 5; } }
    }
    // The parent pointer, if any, is already among those slots: recount
    // from the callee.
    gpr = 0; stack_n = 0;
    let spec = ctx.specializations[id];
    var p = ctx.nodes[spec.parameters].first.past;
    while p > 0 {
        let ty = symbol_type(the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol));
        let kind = mem_kind(ty);
        let words = if kind == MEM_SLICE || (kind == MEM_REF && mem_fat_ref(ty)) { 2 } else if kind == MEM_STRUCT { mem_eightbytes(ty) } else { 1 };
        let memory = kind == MEM_STRUCT && !mem_in_registers(ty);
        if !memory && gpr + words <= 6 { gpr += words; } else { stack_n += words; }
        p = ctx.edges[p - 1].next.past;
    }
    if symbol_function(spec.symbol).past > 0 {
        if gpr < 6 { gpr++; } else { stack_n++; }
    }
    var slot = 0;
    if gpr + 2 <= 6 { slot = gpr; gpr += 2; } else { slot = 6 + stack_n; stack_n += 2; now.flow_stack_args = true; }
    ctx.flow_call_args.push(header); ctx.flow_call_slots.push(slot);
    ctx.flow_call_args.push(stack); ctx.flow_call_slots.push(slot + 1);
    return if gpr < 6 { gpr } else { 6 + stack_n };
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
    let slots = ctx.flow_call_slots.len;
    ctx.flow_call_args.push(ir_convert_to(a, 64, true)); ctx.flow_call_slots.push(0);
    ctx.flow_call_args.push(ir_convert_to(b, 64, true)); ctx.flow_call_slots.push(1);
    now.flow_helpers |= 1 << (if op == "/" { HELPER_DIV } else { HELPER_MOD });
    let r = flow_emit_call(-1 - (if op == "/" { HELPER_DIV } else { HELPER_MOD }), mark, 64, true, false, -1);
    ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
    return some_value(ir_convert_to(the_value(r), bits, signed));
}
// B2.4: `return f(...)` in f itself (no inlined body's, a call of every
// scalar argument): the arguments evaluated as the call would evaluate them,
// written into the parameters, and a jump to the start of the body, a loop
// as clang makes of tail recursion.
recursive fn flow_self_tail(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return flow_self_tail(the_node(x.a)); }
    if x.tag != N_CALL || x.builtin != 0 || x.callee.past == 0 || ctx.flow_inlines.len > 0 || now.flow_tail_block < 0 { return false; }
    return some_spec(the_spec(x.callee)).past == now.flow_spec.past;
}
fn flow_tail_self(n: NodeId) {
    var c = n;
    while ctx.nodes[c].tag == N_UNARY && ctx.tokens[ctx.nodes[c].token].text == "(" { c = the_node(ctx.nodes[c].a); }
    let x = ctx.nodes[c];
    let spec = ctx.specializations[the_spec(x.callee)];
    let mark = ctx.flow_carries.len;
    var e = x.first.past; var p = ctx.nodes[spec.parameters].first.past;
    while e > 0 && p > 0 {
        let expected = symbol_type(the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol));
        let arg = ctx.edges[e - 1].value;
        let next = ctx.edges[e - 1].next.past;
        var later = false;
        var f = next;
        while f > 0 { if flow_has_call(some_node(ctx.edges[f - 1].value)) { later = true; } f = ctx.edges[f - 1].next.past; }
        if !flow_push_argument(arg, expected, later, false) { flow_fail(); return; }
        e = next; p = ctx.edges[p - 1].next.past;
    }
    if e > 0 || p > 0 || !flow_open() { flow_fail(); return; }
    // Each parameter's variables: a scalar's, a reference's pointer, a
    // slice's pointer and length, a struct's fields.
    var k = mark;
    p = ctx.nodes[spec.parameters].first.past;
    while p > 0 {
        let ps = the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol);
        let ty = symbol_type(ps);
        let kind = mem_kind(ty);
        let view = flow_view_of(ps);
        if kind == MEM_NONE {
            let v = flow_variable_of(ps);
            if v < 0 { flow_fail(); return; }
            flow_write(v, flow_pulled(ctx.flow_carries[k])); k++;
        } else if kind == MEM_REF {
            if view.kind != MEM_REF || view.variable < 0 || ctx.flow_carries[k].variable == -3 { flow_fail(); return; }
            flow_write(view.variable, flow_pulled(ctx.flow_carries[k])); k++;
        } else if kind == MEM_SLICE {
            flow_write(view.variable, flow_pulled(ctx.flow_carries[k])); flow_write(view.len_var, flow_pulled(ctx.flow_carries[k + 1])); k += 2;
        } else {
            var off = 0;
            var g = ctx.types[ty].first.past;
            while g > 0 {
                let fv = mem_field_variable(ps, off);
                if fv < 0 { flow_fail(); return; }
                flow_write(fv, flow_pulled(ctx.flow_carries[k])); k++;
                off += ctx.types[ctx.fielddefs[g - 1].ty].bytes;
                g = ctx.fielddefs[g - 1].next.past;
            }
        }
        p = ctx.edges[p - 1].next.past;
    }
    ctx.flow_carries.resize(mark);
    flow_jump(now.flow_tail_block);
}
// Whether a function's body returns a call of itself, by `return f(...)` or
// as its value, every parameter a scalar: it gets a block to jump back to.
recursive fn flow_has_self_tail(part: MaybeNode, id: SpecId) -> bool {
    if part.past == 0 { return false; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_FUNCTION { return false; }
    if x.tag == N_RETURN && child_count(the_node(part)) == 1 {
        var r = the_node(first_child(the_node(part)));
        while ctx.nodes[r].tag == N_UNARY && ctx.nodes[r].a.past > 0 && ctx.tokens[ctx.nodes[r].token].text == "(" { r = the_node(ctx.nodes[r].a); }
        let y = ctx.nodes[r];
        if y.tag == N_CALL && y.builtin == 0 && y.callee.past > 0 && the_spec(y.callee) == id { return true; }
    }
    if flow_has_self_tail(x.a, id) || flow_has_self_tail(x.b, id) || flow_has_self_tail(x.c, id) { return true; }
    var e = x.first.past;
    while e > 0 { if flow_has_self_tail(some_node(ctx.edges[e - 1].value), id) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
fn flow_scalar_parameters(id: SpecId) -> bool {
    var e = ctx.nodes[ctx.specializations[id].parameters].first.past;
    while e > 0 {
        let sym = ctx.nodes[ctx.edges[e - 1].value].symbol;
        if sym.past == 0 { return false; }
        let ty = symbol_type(the_symbol(sym));
        if flow_bits(ty) == 0 && mem_kind(ty) == MEM_NONE { return false; }
        e = ctx.edges[e - 1].next.past;
    }
    return true;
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
    var ty = the_type(x.ty);
    // B3, --all: a reference used as a value is the element it refers to.
    if now.flow_all && ctx.types[ty].kind == T_REFERENCE && ctx.types[ty].element.past > 0 {
        let e = the_type(ctx.types[ty].element);
        if mem_bits(e) > 0 { ty = e; }
    }
    if flow_bits(ty) == 0 || !flow_open() { return MaybeValue {}; }
    var h = ctx.flow_hoists.len;
    while h > 0 { h--; if ctx.flow_hoists[h].node == n { return some_value(flow_read(ctx.flow_hoists[h].variable)); } }
    if x.tag == N_INT { return some_value(flow_constant(ir_bits(ty), ir_signed(ty), x.bits)); }
    if x.tag == N_BOOL { return some_value(flow_bool(ctx.tokens[x.token].text == "true")); }
    // B2.3: an element, a field, a length (memory.goose).
    if x.tag == N_MEMBER || x.tag == N_INDEX { return mem_expression(n); }
    if x.tag == N_NAME {
        if x.symbol.past == 0 { return MaybeValue {}; }
        // A name of a constant (B2.4: an inlined parameter, an unrolled
        // loop's binding).
        let named = flow_view_of(the_symbol(x.symbol));
        if named.kind == FLOW_CONSTANT {
            if symbol_type(the_symbol(x.symbol)) != ty { return MaybeValue {}; }
            if flow_boolean(ty) { return some_value(flow_bool(named.constant != 0)); }
            return some_value(flow_constant(flow_bits(ty), flow_signed(ty), named.constant));
        }
        // A global `let` of a value the checker knows (B2.4): that constant,
        // as the C's gg_globals holds it from the program's start.
        let gs = ctx.symbols[the_symbol(x.symbol)];
        if gs.scope == 0 && gs.kind == 2 && gs.known && symbol_type(the_symbol(x.symbol)) == ty {
            if flow_boolean(ty) { return some_value(flow_bool(gs.bits != 0)); }
            return some_value(flow_constant(flow_bits(ty), flow_signed(ty), gs.bits));
        }
        let v = flow_variable_of(the_symbol(x.symbol));
        // B3, --all: a reference's name is the pointer's variable; the value
        // is loaded through it. (flow_variable_of is that pointer, so this
        // comes before the plain-variable read.)
        if now.flow_all {
            let refv = flow_view_of(the_symbol(x.symbol));
            if refv.kind == MEM_REF && refv.variable >= 0 && mem_bits(ty) > 0 {
                let et = the_type(ctx.types[symbol_type(the_symbol(x.symbol))].element);
                if et != ty { return MaybeValue {}; }
                return some_value(mem_load(FlowPlace { ok: true, base: some_value(flow_read(refv.variable)), ty: some_type(ty) }));
            }
        }
        // A global variable (B3, --all): loaded where gg_globals has it.
        if v < 0 && gs.scope == 0 {
            if !now.flow_all { flow_fail_why(global_why()); return MaybeValue {}; }
            if !global_variable(the_symbol(x.symbol)) || mem_bits(ty) == 0 || symbol_type(the_symbol(x.symbol)) != ty { flow_fail_why("a global variable of a type or at an offset the lowering does not take"); return MaybeValue {}; }
            return some_value(mem_load(mem_global_place(the_symbol(x.symbol))));
        }
        if v < 0 {
            // B3, --all: a reference to an integer or a boolean, loaded through its pointer.
            let view = flow_view_of(the_symbol(x.symbol));
            if now.flow_all && view.kind == MEM_REF && view.variable >= 0 && mem_bits(ty) > 0 {
                let et = the_type(ctx.types[symbol_type(the_symbol(x.symbol))].element);
                if et != ty { return MaybeValue {}; }
                return some_value(mem_load(FlowPlace { ok: true, base: some_value(flow_read(view.variable)), ty: some_type(ty) }));
            }
            // A scalar local in the frame (its address taken).
            if now.flow_all && view.kind == MEM_LOCAL && view.frame >= 0 && mem_bits(ty) > 0 {
                return some_value(mem_load(FlowPlace { ok: true, base: some_value(mem_frame(view.frame)), ty: some_type(ty) }));
            }
            // B3, --all: a local of the parent, loaded from the capture frame.
            if outer_captured(the_symbol(x.symbol)) && mem_bits(ty) > 0 { return capture_load_value(the_symbol(x.symbol)); }
            return MaybeValue {};
        }
        if symbol_type(the_symbol(x.symbol)) != ty { return MaybeValue {}; }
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
        // B3, --all: == and != of slices (and of arrays that decay to them),
        // as the C's gg_equal.
        if compare > 0 && now.flow_all && (compare == IR_EQ || compare == IR_NE) {
            let at = decay(value_of(the_node(x.a))).ty;
            let bt = decay(value_of(the_node(x.b))).ty;
            if (ctx.types[at].kind == T_SLICE || stacked(at) || (ctx.types[at].kind == T_ARRAY && ctx.types[at].flags == 0)) && (ctx.types[bt].kind == T_SLICE || stacked(bt) || (ctx.types[bt].kind == T_ARRAY && ctx.types[bt].flags == 0)) {
                return mem_slice_equal(n, compare == IR_NE);
            }
            // B3, --all: == and != of flat structs, field by field.
            if ctx.types[at].kind == T_STRUCT && mem_flat(at) && at == bt {
                return mem_struct_equal(n, at, compare == IR_NE);
            }
        }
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
    if x.tag == N_CAST && x.a.past > 0 && (!is_index(ty) || now.flow_all) && !flow_boolean(ty) {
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
    // B3, --all: an `if` value whose arms are not a select, as branches.
    if now.flow_all && x.tag == N_IF && x.a.past > 0 && x.b.past > 0 && x.c.past > 0 { return flow_if_value(n, ty); }
    return MaybeValue {};
}
// An `if` value: the condition, then one arm, the result in a hidden variable.
recursive fn flow_if_value(n: NodeId, ty: TypeId) -> MaybeValue {
    let x = ctx.nodes[n];
    let c = flow_expression(the_node(x.a));
    if c.past == 0 || !ctx.ir_values[the_value(c)].boolean || !flow_open() { return MaybeValue {}; }
    let h = flow_hidden(flow_bits(ty), flow_signed(ty));
    if flow_boolean(ty) { ctx.ir_vars[h].boolean = true; }
    let then_block = flow_new_block(); let else_block = flow_new_block(); let join = flow_new_block();
    flow_end(IR_BRANCH, c, then_block, else_block);
    flow_start(then_block);
    let a = flow_if_arm(the_node(x.b), ty);
    if a.past == 0 || now.flow_failed || !flow_open() { flow_fail(); return MaybeValue {}; }
    flow_write(h, ir_convert_to(the_value(a), flow_bits(ty), flow_signed(ty)));
    flow_jump(join);
    flow_start(else_block);
    let b = flow_if_arm(the_node(x.c), ty);
    if b.past == 0 || now.flow_failed || !flow_open() { flow_fail(); return MaybeValue {}; }
    flow_write(h, ir_convert_to(the_value(b), flow_bits(ty), flow_signed(ty)));
    flow_jump(join);
    flow_start(join);
    return some_value(flow_read(h));
}
recursive fn flow_if_arm(n: NodeId, ty: TypeId) -> MaybeValue {
    let arm = flow_arm(some_node(n));
    if arm.past > 0 { return flow_expression(the_node(arm)); }
    if ctx.nodes[n].tag == N_IF { return flow_expression(n); }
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

// B2.5: the trips of a loop from constant lo to constant hi (0 where hi is
// not above lo), at most 2^62.
fn flow_trips(lo: u64, hi: u64, signed: bool) -> i64 {
    let up = if signed { (hi as! i64) > (lo as! i64) } else { hi > lo };
    if !up { return 0; }
    let n = hi - lo;
    return if n > (1 as u64) << 62 { 1 << 62 } else { n as! i64 };
}

// ---- Islands (B2.5) ------------------------------------------------------------

// The locals an island's statement reads, pushed on ctx.island_reads once
// each in order: integer and boolean variables of the function being
// lowered, and (B3) a local array, a slice or a struct; false where it
// reads another of its locals, assigns anything, or holds a function.
recursive fn island_reads_of(part: MaybeNode, mark: i64) -> bool {
    if part.past == 0 { return true; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_ASSIGN || x.tag == N_FUNCTION || x.tag == N_FUNVAL || x.tag == N_BIND { return false; }
    if x.tag == N_NAME && x.symbol.past > 0 {
        let s = the_symbol(x.symbol);
        let sym = ctx.symbols[s];
        if sym.scope != 0 && ctx.scopes[sym.scope].function == now.flow_spec {
            let ty = symbol_type(s);
            if flow_bits(ty) > 0 {
                if flow_variable_of(s) < 0 { return false; }
            } else if mem_kind(ty) != MEM_SLICE && !mem_local_array(ty) && !mem_laid_struct(ty) { return false; }
            var seen = false;
            for k in mark..ctx.island_reads.len { if ctx.island_reads[k] == s { seen = true; } }
            if !seen { ctx.island_reads.push(s); }
        } else if sym.scope != 0 { return false; }
    }
    if !island_reads_of(x.a, mark) || !island_reads_of(x.b, mark) || !island_reads_of(x.c, mark) { return false; }
    var e = x.first.past;
    while e > 0 { if !island_reads_of(some_node(ctx.edges[e - 1].value), mark) { return false; } e = ctx.edges[e - 1].next.past; }
    return true;
}
// Statement n as a call of its island, on the current values of the
// locals it reads, the stack base after them. A statement inside an
// inlined callee is not taken.
fn flow_island(n: NodeId) {
    if ctx.flow_inlines.len > 0 { flow_fail_why("a print in an inlined callee"); return; }
    let mark = ctx.island_reads.len;
    if !island_reads_of(some_node(n), mark) { ctx.island_reads.resize(mark); flow_fail_why("a print of something but integer and boolean locals"); return; }
    // The lowering runs again on retries: one island for each statement.
    var k = -1;
    for j in 0..ctx.islands.len { if ctx.islands[j].node == n { k = j; } }
    if k < 0 { ctx.islands.push(Island { node: n, spec: the_spec(now.flow_spec), first: mark, count: ctx.island_reads.len - mark }); k = ctx.islands.len - 1; }
    else { ctx.island_reads.resize(mark); }
    let isl = ctx.islands[k];
    let args = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
    var slot = 0;
    for j in 0..isl.count {
        let s = ctx.island_reads[isl.first + j];
        let ty = symbol_type(s);
        if flow_bits(ty) > 0 {
            ctx.flow_call_args.push(flow_read(flow_variable_of(s)));
            ctx.flow_call_slots.push(slot); slot++;
        } else if mem_kind(ty) == MEM_SLICE {
            let view = flow_view_of(s);
            if view.kind != MEM_SLICE || view.variable < 0 { flow_fail(); return; }
            ctx.flow_call_args.push(flow_read(view.variable));
            ctx.flow_call_slots.push(slot); slot++;
            ctx.flow_call_args.push(flow_read(view.len_var));
            ctx.flow_call_slots.push(slot); slot++;
        } else {
            let view = flow_view_of(s);
            if view.kind == MEM_ELEMS { flow_sroa_fail(view.root); return; }
            if mem_field_variable(s, 0) >= 0 { flow_sroa_fail(some_symbol(s)); return; }
            if view.kind != MEM_LOCAL { flow_fail(); return; }
            ctx.flow_call_args.push(mem_frame(view.frame));
            ctx.flow_call_slots.push(slot); slot++;
        }
    }
    ctx.flow_islands.push(k);
    flow_emit_call(ISLAND_CALLEE - k, args, 0, false, false, slot);
    ctx.flow_call_args.resize(args); ctx.flow_call_slots.resize(slots);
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
        // In an inlined body (B2.4): the callee's result.
        if ctx.flow_inlines.len > 0 { flow_inline_return(some_value(r)); return; }
        // The stacks close by a call: the result kept across it.
        var kept = FlowCarry {};
        let closing = now.flow_data_slots > 0;
        if closing { kept = flow_carry(r); }
        mem_close_stacks();
        if closing { r = flow_uncarry(kept); }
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
    // A call of the function itself as its result (B2.4): a jump back.
    if dest == FLOW_RETURN && flow_self_tail(n) { flow_tail_self(n); return; }
    // A struct result (memory.goose).
    if dest == FLOW_RETURN && now.flow_result_struct.past > 0 { mem_return_struct(n); return; }
    if dest == FLOW_RETURN && now.flow_result_slice { mem_return_slice(n); return; }
    if dest == FLOW_RETURN && now.flow_result_stacked { mem_return_stacked(n); return; }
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
    let fv = now.flow_vars;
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
    // assigns is its value after the arm. A split after an assignment
    // would clear those values, so the arms stay in this block.
    let split = now.flow_split; let split_asg = now.flow_split_assignments; let split_inl = now.flow_split_inline;
    now.flow_split = false; now.flow_split_assignments = false; now.flow_split_inline = false;
    let count = ctx.ir_vars.len;
    let before = ctx.flow_arm.len;
    for v in fv..count { ctx.flow_arm.push(FlowArm { current: ctx.ir_vars[v].current, dirty: ctx.ir_vars[v].dirty }); ctx.ir_vars[v].written = false; }
    let ran = flow_arm_run(x.b);
    if !ran { now.flow_split = split; now.flow_split_assignments = split_asg; now.flow_split_inline = split_inl; flow_fail(); return true; }
    // What the then arm assigned, and the variables as they were for the
    // else arm (what an arm only read stays read).
    let then_mark = ctx.flow_arm.len;
    for v in fv..count { ctx.flow_arm.push(FlowArm { current: ctx.ir_vars[v].current, dirty: ctx.ir_vars[v].written }); }
    for v in fv..count {
        if ctx.ir_vars[v].written {
            ctx.ir_vars[v].current = ctx.flow_arm[before + v - fv].current;
            ctx.ir_vars[v].dirty = ctx.flow_arm[before + v - fv].dirty;
        }
        ctx.ir_vars[v].written = false;
    }
    if x.c.past > 0 {
        let ran_else = flow_arm_run(x.c);
        if !ran_else { now.flow_split = split; now.flow_split_assignments = split_asg; now.flow_split_inline = split_inl; flow_fail(); return true; }
    }
    for v in fv..count {
        let k = v - fv;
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
    now.flow_split = split; now.flow_split_assignments = split_asg; now.flow_split_inline = split_inl;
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
    flow_wide_open(n);
    let vmark = ctx.flow_variant.len;
    flow_variants(some_node(n));
    var room = 4;
    room = flow_hoist_in(a, vmark, room);
    room = flow_hoist_in(b, vmark, room);
    ctx.flow_variant.resize(vmark);
    return mark;
}
fn flow_unhoist(mark: i64) { ctx.flow_hoists.resize(mark); }

// ---- B2.6: 64-bit constants in registers across a loop ------------------------

// A 64-bit constant no immediate holds, which an outermost loop's optimized
// code reads as an operand (the factor of an imul, an addend, a mask), is
// loaded at each turn (`mov r, imm64`) unless a register holds it for the
// whole loop. The lowering notes each outermost loop (FlowLoop: its node,
// and its blocks, from..to but its exit), and flow_wide_scan counts the
// constants its optimized blocks load (wide_operand) before the registers
// are chosen; a constant not hoisted yet (FlowWide, at most FLOW_WIDES a
// loop, the most loaded first) sends the function to be lowered again
// (flow_sroa_retry), now with each hoisted constant written into a
// variable of its own before its loop. Such a variable is live where a
// block loads its constant, takes a register after every other variable,
// or none (flow_color: then the constant stays where it is), and those
// blocks read it in place of the constant (optimize_block's
// wide_substitute). A function whose loops load no such constant is
// lowered as before. fnv's and mix's main loaded their inlined leaves'
// constants on every turn: the lowering hoisted only the loop's own
// expressions (flow_hoist_in), and flow_constants made its 64-bit
// constants constants again.
struct FlowLoop { node: NodeId, from: i64, to: i64 = -1, exit: i64 = -1 }
struct FlowWide { node: NodeId, constant: u64, variable: i64 = -1, from: i64 = -1, to: i64 = -1, exit: i64 = -1, used: bool = false }
// A constant a loop's block loads, as flow_wide_scan counts them.
struct WideRead { at: BlockId, constant: u64 }
const FLOW_WIDES = 6;
// The outermost loop n starting now: noted, and the constants hoisted for
// it written in the open block, before it.
fn flow_wide_open(n: NodeId) {
    if now.flow_depth != 0 || !flow_open() || now.flow_failed { return; }
    ctx.flow_loops.push(FlowLoop { node: n, from: ctx.ir_blocks.len });
    var w = 0;
    while w < ctx.flow_wides.len {
        if ctx.flow_wides[w].node == n {
            let c = ctx.flow_wides[w].constant;
            let v = flow_hidden(64, false);
            if v >= 0 && v < ctx.ir_vars.len { ctx.ir_vars[v].hoisted = true; ctx.ir_vars[v].hoist_value = c; }
            flow_write(v, flow_constant(64, false, c));
            if w < ctx.flow_wides.len { ctx.flow_wides[w].variable = v; ctx.flow_wides[w].from = ctx.ir_blocks.len; }
        }
        w++;
    }
}
// The end of the outermost loop being lowered: its blocks are those made
// since it started, but its exit.
fn flow_wide_close(exit: i64) {
    if now.flow_depth != 0 || ctx.flow_loops.len == 0 { return; }
    let k = ctx.flow_loops.len - 1;
    if ctx.flow_loops[k].to >= 0 { return; }
    ctx.flow_loops[k].to = ctx.ir_blocks.len; ctx.flow_loops[k].exit = exit;
    let n = ctx.flow_loops[k].node;
    for w in 0..ctx.flow_wides.len {
        if ctx.flow_wides[w].node == n && ctx.flow_wides[w].variable >= 0 { ctx.flow_wides[w].to = ctx.ir_blocks.len; ctx.flow_wides[w].exit = exit; }
    }
}
// A lowering starts: no loop noted, no hoisted constant written yet (the
// constants to hoist, ctx.flow_wides, are the function's, kept from one
// lowering to the next).
fn flow_wide_reset() {
    ctx.flow_loops.resize(0);
    for w in 0..ctx.flow_wides.len { ctx.flow_wides[w].variable = -1; ctx.flow_wides[w].used = false; ctx.flow_wides[w].to = -1; }
}
// Whether operand o of value x of an optimized block is a constant the
// backend loads into a register for it: + - * & | ^ of 64 bits, of a
// constant no immediate holds and (a product) none decomposed into shifts
// and leas (optimize.goose's decomposed).
fn wide_operand(x: IrValue, o: MaybeValue) -> bool {
    if o.past == 0 || x.bits != 64 { return false; }
    if !(x.op == IR_ADD || x.op == IR_SUB || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR) { return false; }
    let y = ctx.ir_values[the_value(o)];
    if y.op != IR_CONST || immediate_fits(y.constant, 64) { return false; }
    return !(x.op == IR_MUL && product_decomposes(y.constant));
}
// Whether a 64-bit product by c is decomposed (decomposed's forms of a
// constant no immediate holds): m * 2^k for m of 3, 5 or 9, 2^k - 1,
// 2^k + 1, or 1 - 2^k; or a power of two, a shift.
fn product_decomposes(c: u64) -> bool {
    let v = c as! i64;
    if v == -9223372036854775807 - 1 { return true; }
    let a = if v < 0 { 0 - v } else { v };
    if power_of_two(a) { return true; }
    if v < 0 { return a >= 7 && power_of_two(a + 1); }
    if a % 3 == 0 && power_of_two(a / 3) && a / 3 >= 2 { return true; }
    if a % 5 == 0 && power_of_two(a / 5) && a / 5 >= 2 { return true; }
    if a % 9 == 0 && power_of_two(a / 9) && a / 9 >= 2 { return true; }
    return power_of_two(a + 1) || power_of_two(a - 1);
}
// Each outermost loop's optimized blocks, before the registers are chosen:
// the constants they load (wide_operand). One the loop does not hoist yet,
// of the FLOW_WIDES it loads most, is hoisted from the next lowering on
// (flow_sroa_retry); each block that loads a hoisted one reads its
// variable (its `uses`), so that the liveness makes it live through the
// loop from its write before the loop. False where no block reads one.
fn flow_wide_scan() -> bool {
    if ctx.flow_loops.len == 0 { return false; }
    // (No block's own places yet: flow_residency makes them later.)
    ctx.flow_loc.resize(0);
    var any = false;
    for lp in ctx.flow_loops {
        ctx.wide_reads.resize(0);
        if lp.to > lp.from && lp.from >= 0 {
            for b in lp.from..lp.to {
                if b < 0 || b >= ctx.ir_blocks.len || b == lp.exit || !ctx.ir_blocks[b].reached || ctx.ir_blocks[b].first < 0 { continue; }
                now.cur_block = b;
                let t = optimize_block(b);
                // The values the block's roots read (the optimizer leaves
                // some it replaced: next_byte's 64-bit product, narrowed).
                let base = now.opt_first;
                if base < 0 || b < 0 || b >= ctx.ir_blocks.len { continue; }
                let at = b as BlockId;
                var live: bool[>..<] = [];
                let top = t as i64;
                for v0 in base..(top + 1) { live.push(false); }
                var k = live.len - 1;
                while k >= 0 {
                    let vi = base + k;
                    if vi < 0 || vi >= ctx.ir_values.len { break; }
                    let x = ctx.ir_values[vi as ValueId];
                    if x.op == IR_KEEP || x.op == IR_ARG || x.op == IR_EFFECT || k == live.len - 1 { live[k] = true; }
                    if live[k] {
                        for o in [x.a, x.b, x.c] { if o.past > 0 { let r = the_value(o) - base; if r >= 0 && r < live.len { live[r] = true; } } }
                        for o in [x.a, x.b] { if wide_operand(x, o) { ctx.wide_reads.push(WideRead { at: at, constant: ctx.ir_values[the_value(o)].constant }); } }
                    }
                    k--;
                }
            }
            now.cur_block = -1;
        }
        // The constants it loads most, each hoisted from the next lowering
        // on, as many as FLOW_WIDES.
        var hoisted = 0;
        for w in ctx.flow_wides { if w.node == lp.node { hoisted++; } }
        while hoisted < FLOW_WIDES {
            var best = -1; var most = 0;
            for r in 0..ctx.wide_reads.len {
                let c = ctx.wide_reads[r].constant;
                var taken = false;
                for w in ctx.flow_wides { if w.node == lp.node && w.constant == c { taken = true; } }
                if taken { continue; }
                var count = 0;
                for r2 in ctx.wide_reads { if r2.constant == c { count++; } }
                if count > most { most = count; best = r; }
            }
            if best < 0 || best >= ctx.wide_reads.len { break; }
            ctx.flow_wides.push(FlowWide { node: lp.node, constant: ctx.wide_reads[best].constant });
            now.flow_sroa_retry = true;
            hoisted++;
        }
        // The blocks that load a constant hoisted in this lowering read its
        // variable.
        for w in ctx.flow_wides {
            if w.node != lp.node || w.variable < 0 { continue; }
            for r in ctx.wide_reads { if r.constant == w.constant { ctx.ir_blocks[r.at].uses = vs_with(ctx.ir_blocks[r.at].uses, w.variable); any = true; } }
        }
    }
    return any;
}
// The hoisted constants that found a register, which the blocks read.
fn flow_wide_used() {
    for w in 0..ctx.flow_wides.len {
        let v = ctx.flow_wides[w].variable;
        ctx.flow_wides[w].used = v >= 0 && v < ctx.ir_vars.len && ctx.ir_vars[v].register >= 0;
    }
}
// A hoisted constant that found no register: live nowhere, so that its
// constant stays a constant in each block (wide_variable finds it unused).
fn flow_wide_drop(v: i64) {
    let fb = now.flow_blocks;
    for b in fb..ctx.ir_blocks.len {
        ctx.ir_blocks[b].live_in = vs_without(ctx.ir_blocks[b].live_in, v);
        ctx.ir_blocks[b].live_out = vs_without(ctx.ir_blocks[b].live_out, v);
        ctx.ir_blocks[b].uses = vs_without(ctx.ir_blocks[b].uses, v);
    }
}
// Whether block b reads hoisted constant c from its register (flow_color
// gave it one): its variable, else -1.
fn wide_variable(b: i64, c: u64) -> i64 {
    for w in ctx.flow_wides {
        if !w.used || b < w.from || b >= w.to || b == w.exit { continue; }
        if w.constant == c { return w.variable; }
    }
    return -1;
}
// The optimized values of block b from `first` on, each operand a hoisted
// constant (wide_operand) read from its placeholder's register instead.
fn wide_substitute(b: i64, first: i64) {
    if ctx.flow_wides.len == 0 || first < 0 { return; }
    let end = ctx.ir_values.len;
    var i = first;
    while i < end {
        let x = ctx.ir_values[i];
        var na = x.a; var nb = x.b;
        if wide_operand(x, x.a) {
            let v = wide_variable(b, ctx.ir_values[the_value(x.a)].constant);
            if v >= 0 { na = some_value(block_leaf(v - now.flow_vars)); }
        }
        if wide_operand(x, x.b) {
            let v = wide_variable(b, ctx.ir_values[the_value(x.b)].constant);
            if v >= 0 { nb = some_value(block_leaf(v - now.flow_vars)); }
        }
        if i < ctx.ir_values.len { ctx.ir_values[i].a = na; ctx.ir_values[i].b = nb; }
        i++;
    }
}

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

// A statement, its values at its line (`--lines`), and what follows it in
// the enclosing statement at that one's again (a loop's latch at the loop's).
recursive fn flow_statement(n: NodeId) {
    let outer = now.ir_pos;
    now.ir_pos = src_pos(ctx.nodes[n].token);
    flow_statement_at(n);
    now.ir_pos = outer;
}
recursive fn flow_statement_at(n: NodeId) {
    if !flow_open() || now.flow_failed { return; }
    let x = ctx.nodes[n];
    if x.tag == N_BIND {
        if (x.flags != 0 && x.flags != 1) || child_count(n) != 1 { flow_fail(); return; }
        let name = ctx.nodes[the_node(first_child(n))];
        if name.symbol.past == 0 { flow_fail(); return; }
        let s = the_symbol(name.symbol);
        // A slice or a struct value (memory.goose).
        if flow_bits(symbol_type(s)) == 0 && mem_bind(n, s) { if now.flow_all { capture_sync_symbol(s); } return; }
        if flow_bits(symbol_type(s)) == 0 { flow_fail(); return; }
        // B3, --all: a scalar whose address is taken lives in the frame.
        if now.flow_all && flow_in_memory(s) {
            now.flow_new = true;
            let ty = symbol_type(s);
            var bytes = ctx.types[ty].bytes;
            if bytes <= 0 { bytes = 8; }
            let frame = flow_frame_area(bytes);
            ctx.flow_names.push(FlowName { symbol: s, variable: -1, kind: MEM_LOCAL, frame: frame });
            if x.b.past == 0 { return; }
            if child_count(the_node(x.b)) != 1 { flow_fail(); return; }
            let init = the_node(first_child(the_node(x.b)));
            let value = flow_expression(init);
            if value.past == 0 || ctx.ir_values[the_value(value)].boolean != flow_boolean(ty) { flow_fail(); return; }
            mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), ty: some_type(ty) }, if flow_boolean(ty) { the_value(value) } else { ir_convert(the_value(value), ty) });
            if now.flow_all { capture_sync_symbol(s); }
            return;
        }
        let v = flow_new_variable(name.symbol, symbol_type(s));
        if flow_is_assigned(s) { ctx.ir_vars[v].assigned = true; }
        flow_name(s, v);
        if now.flow_all { capture_sync_symbol(s); }
        if x.b.past == 0 { return; }
        if child_count(the_node(x.b)) != 1 { flow_fail(); return; }
        let init = the_node(first_child(the_node(x.b)));
        let t = ctx.nodes[init].tag;
        if (t == N_IF && !flow_selectable(init)) || t == N_BLOCK { flow_into(init, v); if now.flow_all { capture_sync_symbol(s); } return; }
        let value = flow_expression(init);
        if value.past == 0 || ctx.ir_values[the_value(value)].boolean != ctx.ir_vars[v].boolean { flow_fail(); return; }
        flow_write(v, the_value(value));
        if now.flow_all { capture_sync_symbol(s); }
        // Lowered again for registers: a block after each binding.
        if now.flow_split && flow_open() && ctx.ir_values[the_value(value)].op != IR_CONST && ctx.flow_inlines.len == 0 {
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
        if v < 0 && ctx.symbols[the_symbol(ctx.nodes[the_node(x.a)].symbol)].scope == 0 { flow_fail_why(if now.flow_all { "an assignment to a global variable the lowering does not take" } else { global_why() }); return; }
        if v < 0 && outer_captured(the_symbol(ctx.nodes[the_node(x.a)].symbol)) {
            let s = the_symbol(ctx.nodes[the_node(x.a)].symbol);
            let ty = symbol_type(s);
            if mem_bits(ty) == 0 { flow_fail(); return; }
            let dummy = flow_new_variable(MaybeSymbol {}, ty);
            let loaded = capture_load_value(s);
            if loaded.past == 0 { flow_fail(); return; }
            flow_write(dummy, the_value(loaded));
            let value = flow_assigned_value(n, dummy);
            if value.past == 0 { flow_fail(); return; }
            capture_store_value(s, if flow_boolean(ty) { the_value(value) } else { ir_convert(the_value(value), ty) });
            return;
        }
        if v < 0 { flow_fail(); return; }
        let op = ctx.tokens[x.token].text;
        if op == "=" && x.b.past > 0 {
            let t = ctx.nodes[the_node(x.b)].tag;
            if (t == N_IF && !flow_selectable(the_node(x.b))) || t == N_BLOCK { flow_into(the_node(x.b), v); return; }
        }
        let value = flow_assigned_value(n, v);
        if value.past == 0 { flow_fail(); return; }
        flow_write(v, the_value(value));
        if now.flow_all { capture_sync_symbol(the_symbol(ctx.nodes[the_node(x.a)].symbol)); }
        // Lowered again for registers: a block after each assignment too,
        // where values of many variables are live at once (tests/b4's
        // double_round: sixteen words of state and the pointer).
        if now.flow_split && flow_open() && ctx.ir_values[the_value(value)].op != IR_CONST && now.flow_split_assignments && ctx.flow_inlines.len == 0 {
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
        // A call for what it does, its value unused. Lowered again for
        // registers (B2.4): a block after each call of the function's own
        // statements that is inlined, so that each inlined body's values
        // are in a block of their own and its results in variables
        // (ChaCha20's block: a quarter round a block).
        if t == N_CALL && ctx.nodes[inner].builtin == 20 {
            // B3, --all: print lowered, so an inlined callee may print too.
            if now.flow_all { if !mem_print(inner) { flow_fail(); } return; }
            flow_island(n); return;
        }
        if t == N_CALL && now.flow_all && ctx.nodes[inner].builtin >= 10 && ctx.nodes[inner].builtin <= 14 {
            if !mem_array_builtin(inner) { flow_fail(); }
            return;
        }
        if t == N_CALL && now.flow_all && (ctx.nodes[inner].builtin == 22 || ctx.nodes[inner].builtin == 23 || ctx.nodes[inner].builtin == 24 || ctx.nodes[inner].builtin == 25) {
            flow_call(inner, true);
            return;
        }
        if t == N_CALL {
            let before = now.flow_block;
            flow_call(inner, true);
            if now.flow_split_inline && ctx.flow_inlines.len == 0 && flow_open() && now.flow_block == before {
                let next = flow_new_block();
                flow_jump(next);
                flow_start(next);
            }
            return;
        }
        // A pure expression's value, unused: nothing to compute (but a
        // division, which may panic, as a root of its own).
        if flow_expression(inner).past == 0 { flow_fail(); }
        return;
    }
    if x.tag == N_RETURN {
        // `return;` of a function of no result.
        if now.flow_result_void && x.a.past == 0 && child_count(n) == 0 {
            if ctx.flow_inlines.len > 0 { flow_inline_return(MaybeValue {}); return; }
            mem_close_stacks();
            flow_end(IR_RETURN, MaybeValue {}, -1, -1); return;
        }
        if x.a.past > 0 || child_count(n) != 1 { flow_fail(); return; }
        let r = the_node(first_child(n));
        let t = ctx.nodes[r].tag;
        if flow_self_tail(r) { flow_tail_self(r); return; }
        if (t == N_IF && !flow_selectable(r)) || t == N_BLOCK { flow_into(r, FLOW_RETURN); return; }
        if now.flow_result_struct.past > 0 { mem_return_struct(r); return; }
        if now.flow_result_slice { mem_return_slice(r); return; }
        if now.flow_result_stacked { mem_return_stacked(r); return; }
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
        let hmark = ctx.flow_hoists.len;
        flow_hoist(n, x.a, x.b);
        let body = flow_new_block(); let latch = flow_new_block(); let exit = flow_new_block();
        ctx.ir_blocks[body].header = true;
        ctx.ir_blocks[body].depth = now.flow_depth + 1; ctx.ir_blocks[latch].depth = now.flow_depth + 1;
        flow_condition(the_node(x.a), body, exit);
        let cmark = ctx.flow_controls.len;
        ctx.flow_controls.push(FlowControl { again: latch, done: exit });
        now.flow_depth++;
        flow_enter(body);
        flow_into(the_node(x.b), FLOW_DISCARD);
        ctx.flow_controls.resize(cmark);
        flow_enter(latch);
        flow_condition(the_node(x.a), body, exit);
        now.flow_depth--;
        ctx.flow_hoists.resize(hmark);
        flow_wide_close(exit);
        flow_enter(exit);
        return;
    }
    if x.tag == N_LOOP {
        let hmark = ctx.flow_hoists.len;
        flow_hoist(n, x.a, MaybeNode {});
        let body = flow_new_block(); let exit = flow_new_block();
        ctx.ir_blocks[body].header = true;
        ctx.ir_blocks[body].depth = now.flow_depth + 1;
        let cmark = ctx.flow_controls.len;
        ctx.flow_controls.push(FlowControl { again: body, done: exit });
        now.flow_depth++;
        flow_enter(body);
        flow_into(the_node(x.a), FLOW_DISCARD);
        ctx.flow_controls.resize(cmark);
        if flow_open() { flow_jump(body); }
        now.flow_depth--;
        ctx.flow_hoists.resize(hmark);
        flow_wide_close(exit);
        flow_enter(exit);
        return;
    }
    if x.tag == N_EARLY {
        let exit = flow_new_block();
        let cmark = ctx.flow_controls.len;
        ctx.flow_controls.push(FlowControl { again: -1, done: exit });
        flow_into(the_node(x.a), FLOW_DISCARD);
        ctx.flow_controls.resize(cmark);
        flow_enter(exit);
        return;
    }
    if x.tag == N_FOR { flow_for(n); return; }
    // B3: a nested function's declaration is no statement of this body.
    if x.tag == N_FUNCTION { return; }
    flow_fail();
}
// Whether a part names a symbol.
recursive fn flow_refers(part: MaybeNode, s: SymbolId) -> bool {
    if part.past == 0 { return false; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_NAME && x.symbol.past > 0 && the_symbol(x.symbol) == s { return true; }
    if flow_refers(x.a, s) || flow_refers(x.b, s) || flow_refers(x.c, s) { return true; }
    var e = x.first.past;
    while e > 0 { if flow_refers(some_node(ctx.edges[e - 1].value), s) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// Whether a part breaks or continues a loop of its own enclosing (one in a
// loop inside it is that loop's).
recursive fn flow_has_jump(part: MaybeNode) -> bool {
    if part.past == 0 { return false; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_BREAK || x.tag == N_CONTINUE || x.tag == N_RETURN { return true; }
    if x.tag == N_FUNCTION { return false; }
    if flow_has_jump(x.a) || flow_has_jump(x.b) || flow_has_jump(x.c) { return true; }
    var e = x.first.past;
    while e > 0 { if flow_has_jump(some_node(ctx.edges[e - 1].value)) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// Whether variable v is one the loop whose variants start at `mark` may
// change: the variable of a local it assigns, or of a slice it assigns.
fn flow_var_variant(v: i64, mark: i64) -> bool {
    for k in now.flow_names..ctx.flow_names.len {
        let f = ctx.flow_names[k];
        if (f.variable == v || f.len_var == v) && flow_is_variant(f.symbol, mark) { return true; }
    }
    return false;
}
// B2.4: a loop of a constant trip count of at most 16, whose body neither
// breaks, continues nor returns nor holds a loop, and is at most 512 nodes
// in all (counting the callees it inlines), is unrolled whole: the body
// once for each value, its binding that constant. What it indexes with the
// binding then has constant indices (a local array stays in variables).
const UNROLL_TRIPS = 16;
const UNROLL_NODES = 512;
fn flow_unrollable(body: MaybeNode, trips: u64) -> bool {
    if trips == 0 || trips > 16 { return false; }
    if flow_has_jump(body) || flow_has_loop(body) { return false; }
    return estimate_nodes(body) * (trips as! i64) <= UNROLL_NODES;
}
// ---- B2.6: short loops unrolled ----------------------------------------------

// A counted loop of a short straight body (no break, continue or return,
// no loop, call or memory in it, and few nodes) is unrolled, as clang
// unrolls one, where its trips are not few and known (then it is unrolled
// whole, flow_unrollable) nor many and known (2^16 or more: the loop rule
// takes it as it is): the turns' overhead (the count's decrement and test)
// is paid once for u copies, the copies' moves of variables that rotate
// go, and the optimizer folds an affine step's copies into one (countdown's
// range_u32, h * K + 1 eight times: one imul and one add, as clang's). The
// factor u, 8 or 4, or 0 for none.
fn flow_unroll_factor(body: MaybeNode, lo: ValueId, hi: ValueId, signed: bool) -> i64 {
    if now.asm_x & 1024 != 0 { return 0; }
    if flow_has_jump(body) || flow_has_loop(body) || !flow_unroll_shape(body) { return 0; }
    let l = ctx.ir_values[lo]; let h = ctx.ir_values[hi];
    if l.op == IR_CONST && h.op == IR_CONST && flow_trips(l.constant, h.constant, signed) >= 65536 { return 0; }
    let size = estimate_nodes(body);
    var u = 0;
    if size <= 16 { u = 8; } else if size <= 40 { u = 4; }
    // Not where its trips are known to be at most u (rcx_loop's b & 7, a
    // remainder alone; for_i32's 4 - ((a & 7) - 4)), where clang unrolls it
    // whole with an exit after each copy, which this lowering does not.
    let most = trips_at_most(lo, hi, signed);
    if most >= 0 && most <= u { return 0; }
    return u;
}
// The most trips a loop from lo to hi can make, where the bounds' forms
// tell it (a constant, a value masked with a constant, plus a constant, a
// logical right shift), or -1.
fn trips_at_most(lo: ValueId, hi: ValueId, signed: bool) -> i64 {
    let a = value_range(lo, signed, 0); let b = value_range(hi, signed, 0);
    if !a.known || !b.known { return -1; }
    if b.most <= a.least { return 0; }
    let d = b.most - a.least;
    return if d < 0 { -1 } else { d };
}
struct ValueRange { known: bool = false, least: i64 = 0, most: i64 = 0 }
recursive fn value_range(v: ValueId, signed: bool, depth: i64) -> ValueRange {
    let x = ctx.ir_values[v];
    if depth > 6 || x.bits > 32 && x.op != IR_CONST { return ValueRange {}; }
    if x.op == IR_CONST {
        let c = if signed { wrapped(x.constant, x.bits, true) as! i64 } else { (x.constant & width_mask(x.bits)) as! i64 };
        if c < -2147483648 || c > 4294967295 { return ValueRange {}; }
        return ValueRange { known: true, least: c, most: c };
    }
    if x.op == IR_CONVERT && x.a.past > 0 && ctx.ir_values[the_value(x.a)].bits <= x.bits { return value_range(the_value(x.a), signed, depth + 1); }
    if x.op == IR_AND && x.b.past > 0 && ctx.ir_values[the_value(x.b)].op == IR_CONST {
        let m = ctx.ir_values[the_value(x.b)].constant & width_mask(x.bits);
        if m <= 65535 { return ValueRange { known: true, least: 0, most: m as! i64 }; }
    }
    if (x.op == IR_ADD || x.op == IR_SUB) && x.b.past > 0 && ctx.ir_values[the_value(x.b)].op == IR_CONST {
        let r = value_range(the_value(x.a), signed, depth + 1);
        let c = wrapped(ctx.ir_values[the_value(x.b)].constant, x.bits, true) as! i64;
        if !r.known || c < -65536 || c > 65536 { return ValueRange {}; }
        let k = if x.op == IR_ADD { c } else { 0 - c };
        // Within the type, so that nothing wraps.
        let lo = r.least + k; let hi = r.most + k;
        let min = if signed { 0 - ((1 as i64) << (x.bits - 1)) } else { 0 };
        let max = if signed { ((1 as i64) << (x.bits - 1)) - 1 } else { ((1 as i64) << x.bits) - 1 };
        if lo < min || hi > max { return ValueRange {}; }
        return ValueRange { known: true, least: lo, most: hi };
    }
    return ValueRange {};
}
// Whether part holds no call the lowering would not inline straight (a
// call ends a block), no element or field (memory: the loop rule keeps
// such loops in C, where the C compilers vectorize them), no `match` and
// no nested function.
recursive fn flow_unroll_shape(part: MaybeNode) -> bool {
    if part.past == 0 { return true; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_FUNCTION || x.tag == N_INDEX || x.tag == N_MEMBER || x.tag == N_MATCH { return false; }
    if x.tag == N_CALL {
        if x.builtin != 0 || x.callee.past == 0 { return false; }
        let id = the_spec(x.callee);
        if !flow_inlinable(id) || !inline_straight(id) { return false; }
    }
    if !flow_unroll_shape(x.a) || !flow_unroll_shape(x.b) || !flow_unroll_shape(x.c) { return false; }
    var e = x.first.past;
    while e > 0 { if !flow_unroll_shape(some_node(ctx.edges[e - 1].value)) { return false; } e = ctx.edges[e - 1].next.past; }
    return true;
}
// The loop of `body` from lo to hi (bits of the binding's type, signed or
// not) unrolled u times (a power of two): `count` (a hidden 64-bit
// variable) holds hi - lo, the turns where lo < hi; `index` (-1 for none) is
// the binding's variable, which each copy adds 1 to. As clang lays it out:
// the remainder of the count by u first, a turn at a time, then u turns at
// a time; each a counted loop of its own, which counts down. Where the
// count is known, the remainder's turns are copies, and a loop of no turns
// is none.
fn flow_unrolled(body: NodeId, count: i64, index: i64, lo: ValueId, hi: ValueId, signed: bool, u: i64) {
    now.flow_new = true;
    let narrow = ctx.ir_values[lo].bits < 32 || ctx.ir_values[hi].bits < 32;
    let lc = ctx.ir_values[lo]; let hc = ctx.ir_values[hi];
    let known = lc.op == IR_CONST && hc.op == IR_CONST;
    let trips = if known { flow_trips(lc.constant, hc.constant, signed) } else { -1 };
    var shift = 0 as u64;
    while ((1 as i64) << shift) < u { shift++; }
    let exit = flow_new_block();
    if known && trips == 0 { flow_jump(exit); flow_enter(exit); return; }
    let rem = flow_hidden(64, false);
    let big = flow_hidden(64, false);
    // The remainder: its turns' count and the big turns'. (A test that goes
    // to it is the loop's own, as one to a counted loop's header.)
    let pre = flow_new_block();
    if pre >= 0 && pre < ctx.ir_blocks.len { ctx.ir_blocks[pre].counted = true; }
    if !known {
        let runs = flow_compare(IR_LT, lo, hi);
        if ctx.ir_values[runs].op == IR_CONST { flow_jump(if ctx.ir_values[runs].constant != 0 { pre } else { exit }); }
        else { flow_end(IR_BRANCH, some_value(runs), pre, exit); }
    } else { flow_jump(pre); }
    flow_enter(pre);
    if !flow_open() { flow_enter(exit); return; }
    if known { flow_write(big, mem_constant64((trips / u) as! u64)); }
    else {
        flow_write(rem, ir_value(IrValue { op: IR_AND, bits: 64, signed: false, a: some_value(flow_read(count)), b: some_value(mem_constant64((u - 1) as! u64)) }));
        flow_write(big, ir_value(IrValue { op: IR_SHR, bits: 64, signed: false, a: some_value(flow_read(count)), b: some_value(mem_constant64(shift)) }));
    }
    let mguard = flow_new_block();
    if known {
        // A known remainder: its copies, straight.
        for k in (trips % u) {
            if !flow_open() || now.flow_failed { break; }
            flow_into(body, FLOW_DISCARD);
            if index >= 0 && flow_open() { flow_unroll_step(index); }
        }
        flow_jump(mguard);
    } else {
        let rbody = flow_new_block(); let rlatch = flow_new_block();
        unrolled_loop(rbody, rlatch, 1);
        flow_end(IR_BRANCH, some_value(flow_compare(IR_NE, flow_read(rem), mem_constant64(0))), rbody, mguard);
        now.flow_depth++;
        let rmark = ctx.ir_blocks.len;
        flow_enter(rbody);
        flow_into(body, FLOW_DISCARD);
        if index >= 0 && flow_open() { flow_unroll_step(index); }
        flow_enter(rlatch);
        if flow_open() {
            let left = ir_value(IrValue { op: IR_SUB, bits: 64, signed: false, a: some_value(flow_read(rem)), b: some_value(mem_constant64(1)) });
            flow_write(rem, left);
            flow_end(IR_BRANCH, some_value(flow_compare(IR_NE, left, mem_constant64(0))), rbody, mguard);
        }
        now.flow_depth--;
        for q in rmark..ctx.ir_blocks.len { ctx.ir_blocks[q].unrolled = 1; }
    }
    // u turns at a time.
    flow_enter(mguard);
    if !flow_open() { flow_enter(exit); return; }
    if known && trips / u == 0 { flow_jump(exit); flow_enter(exit); return; }
    let mbody = flow_new_block(); let mlatch = flow_new_block();
    unrolled_loop(mbody, mlatch, 2);
    if mbody >= 0 && mbody < ctx.ir_blocks.len {
        if known { ctx.ir_blocks[mbody].trips = trips / u; }
        ctx.ir_blocks[mbody].factor = u; ctx.ir_blocks[mbody].narrow = narrow;
    }
    if known { flow_jump(mbody); }
    else { flow_end(IR_BRANCH, some_value(flow_compare(IR_NE, flow_read(big), mem_constant64(0))), mbody, exit); }
    now.flow_depth++;
    let mmark = ctx.ir_blocks.len;
    flow_enter(mbody);
    for k in u {
        if !flow_open() || now.flow_failed { break; }
        flow_into(body, FLOW_DISCARD);
        if index >= 0 && flow_open() { flow_unroll_step(index); }
    }
    flow_enter(mlatch);
    if flow_open() {
        let left = ir_value(IrValue { op: IR_SUB, bits: 64, signed: false, a: some_value(flow_read(big)), b: some_value(mem_constant64(1)) });
        flow_write(big, left);
        flow_end(IR_BRANCH, some_value(flow_compare(IR_NE, left, mem_constant64(0))), mbody, exit);
    }
    now.flow_depth--;
    for q in mmark..ctx.ir_blocks.len { ctx.ir_blocks[q].unrolled = 2; }
    flow_wide_close(exit);
    flow_enter(exit);
}
// An unrolled loop's header and latch: a counted loop's, one deeper, of
// `tag` (1 the remainder's, 2 the unrolled turns').
fn unrolled_loop(header: i64, latch: i64, tag: i64) {
    if header >= 0 && header < ctx.ir_blocks.len {
        ctx.ir_blocks[header].header = true; ctx.ir_blocks[header].counted = true;
        ctx.ir_blocks[header].depth = now.flow_depth + 1; ctx.ir_blocks[header].unrolled = tag;
    }
    if latch >= 0 && latch < ctx.ir_blocks.len { ctx.ir_blocks[latch].depth = now.flow_depth + 1; ctx.ir_blocks[latch].unrolled = tag; }
}
// The binding's index one more, after a copy of an unrolled body.
fn flow_unroll_step(index: i64) {
    if index < 0 || index >= ctx.ir_vars.len { return; }
    let x = ctx.ir_vars[index];
    flow_write(index, ir_value(IrValue { op: IR_ADD, bits: x.bits, signed: x.signed, a: some_value(flow_read(index)), b: some_value(flow_constant(x.bits, x.signed, 1)) }));
}
// `for i in lo..hi` and `for i in n` (lo 0): the index a hidden variable of
// the binding's type T, which holds every value from lo to hi and so stays
// exact in T, where goose-goose's C counts in int64 and compares with hi's
// type; the bound hi computed once, before the loop; rotated as `while`.
// Since B2.4 also `for x in s` and `for x, i in s` over a slice or a fixed
// array of scalars (flow_for_each), and loops unrolled whole.
recursive fn flow_for(n: NodeId) {
    let x = ctx.nodes[n];
    if x.flags != 0 || x.a.past == 0 || x.b.past == 0 || x.c.past == 0 { flow_fail(); return; }
    let over_node = ctx.nodes[the_node(x.b)];
    if over_node.tag != N_RANGE && over_node.ty.past > 0 {
        let ot = ctx.types[decay(value_of(the_node(x.b))).ty];
        if ot.kind == T_SLICE || ot.kind == T_ARRAY { flow_for_each(n); return; }
    }
    if x.first.past > 0 { flow_fail(); return; }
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
    // Unrolled whole (B2.4): the bounds constants, the trips few.
    let lcv = ir_convert_to(the_value(lo), bits, signed);
    let hcv = ir_convert_to(the_value(hi), bits, signed);
    let lc = ctx.ir_values[lcv];
    let hc = ctx.ir_values[hcv];
    if lc.op == IR_CONST && hc.op == IR_CONST {
        let l = lc.constant; let h0 = hc.constant;
        let trips = if compared(IR_LT, bits, signed, l, h0) { h0 - l } else { 0 as u64 };
        if trips == 0 { return; }
        if flow_unrollable(x.c, trips) {
            now.flow_new = true; now.flow_unrolled = true;
            for k in 0..(trips as! i64) {
                if !flow_open() || now.flow_failed { break; }
                ctx.flow_names.push(FlowName { symbol: the_symbol(name.symbol), variable: -1, kind: FLOW_CONSTANT, constant: wrapped(l + (k as! u64), bits, signed) });
                flow_into(the_node(x.c), FLOW_DISCARD);
            }
            return;
        }
    }
    // B2.4: a loop whose body never reads its binding counts its trips
    // down to 0 instead (hi - lo in 64 bits, exact for every width: a 64-bit
    // range's count is hi - lo modulo 2^64, and hi > lo where it runs), the
    // test of each turn the flags its decrement leaves (ChaCha20's ten
    // double rounds: sub, jne, where add, cmp and jl counted up).
    if !flow_refers(x.c, the_symbol(name.symbol)) {
        let l0 = ir_convert_to(the_value(lo), bits, signed);
        let h0 = ir_convert_to(the_value(hi), bits, signed);
        let hmark = ctx.flow_hoists.len;
        flow_hoist(n, x.c, MaybeNode {});
        let count = flow_hidden(64, false);
        flow_write(count, ir_value(IrValue { op: IR_SUB, bits: 64, signed: false, a: some_value(ir_convert_to(h0, 64, signed)), b: some_value(ir_convert_to(l0, 64, signed)) }));
        // B2.6: a short straight body, unrolled (flow_unrolled).
        let u = flow_unroll_factor(x.c, l0, h0, signed);
        if u > 1 {
            flow_unrolled(the_node(x.c), count, -1, l0, h0, signed, u);
            if hmark >= 0 && hmark <= ctx.flow_hoists.len { ctx.flow_hoists.resize(hmark); }
            return;
        }
        let body = flow_new_block(); let latch = flow_new_block(); let exit = flow_new_block();
        ctx.ir_blocks[body].header = true; ctx.ir_blocks[body].counted = true;
        ctx.ir_blocks[body].depth = now.flow_depth + 1; ctx.ir_blocks[latch].depth = now.flow_depth + 1;
        if ctx.ir_values[l0].op == IR_CONST && ctx.ir_values[h0].op == IR_CONST { ctx.ir_blocks[body].trips = flow_trips(ctx.ir_values[l0].constant, ctx.ir_values[h0].constant, signed); }
        let runs = flow_compare(IR_LT, l0, h0);
        if ctx.ir_values[runs].op == IR_CONST { flow_jump(if ctx.ir_values[runs].constant != 0 { body } else { exit }); }
        else { flow_end(IR_BRANCH, some_value(runs), body, exit); }
        let cmark = ctx.flow_controls.len;
        ctx.flow_controls.push(FlowControl { again: latch, done: exit });
        now.flow_depth++;
        flow_enter(body);
        flow_into(the_node(x.c), FLOW_DISCARD);
        ctx.flow_controls.resize(cmark);
        flow_enter(latch);
        if flow_open() {
            let left = ir_value(IrValue { op: IR_SUB, bits: 64, signed: false, a: some_value(flow_read(count)), b: some_value(mem_constant64(1)) });
            flow_write(count, left);
            flow_end(IR_BRANCH, some_value(flow_compare(IR_NE, left, mem_constant64(0))), body, exit);
        }
        now.flow_depth--;
        ctx.flow_hoists.resize(hmark);
        flow_wide_close(exit);
        flow_enter(exit);
        return;
    }
    // An 8- or 16-bit index is kept in 32 bits, extended as its type is:
    // every value it takes, lo to hi, is one of the type, so the 32-bit
    // comparison and sum are the type's, and its binding is the index
    // narrowed exactly.
    let wbits = if bits < 32 { 32 } else { bits };
    let index = flow_hidden(wbits, signed);
    // What the binding is known to be (B2.4): at least 0 for a constant lo
    // of 0 or more, below a constant hi, or below a slice's length that the
    // loop does not change (`for i in 0..s.len`).
    var named = FlowName { symbol: the_symbol(name.symbol), variable: index };
    if wbits != bits { named.view_bits = bits; named.view_signed = signed; }
    if lc.op == IR_CONST && (!signed || (lc.constant as! i64) >= 0) {
        named.ranged = true;
        if hc.op == IR_CONST && (!signed || (hc.constant as! i64) >= 0) && hc.constant < 2147483648 { named.hi_const = hc.constant as! i64; }
        let hn = ctx.nodes[the_node(if over.tag == N_RANGE { over.b } else { x.b })];
        if hn.tag == N_MEMBER && hn.a.past > 0 && hn.field.past == 0 && ctx.tokens[hn.token].text == "len" && ctx.nodes[the_node(hn.a)].tag == N_NAME && ctx.nodes[the_node(hn.a)].symbol.past > 0 {
            let sv = the_symbol(ctx.nodes[the_node(hn.a)].symbol);
            let vmark0 = ctx.flow_variant.len;
            flow_variants(some_node(n));
            if !flow_is_variant(sv, vmark0) && flow_view_of(sv).kind == MEM_SLICE { named.hi_slice = some_symbol(sv); }
            ctx.flow_variant.resize(vmark0);
        }
    }
    ctx.flow_names.push(named);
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
        steady = w.bits == wbits && w.signed == signed && (w.symbol.past == 0 || !flow_is_variant(the_symbol(w.symbol), vmark)) && !flow_var_variant(now.flow_vars + hv.index, vmark);
    }
    ctx.flow_variant.resize(vmark);
    if hv.op == IR_CONST { bound_is_constant = true; bound_constant = hv.constant; }
    else if steady { bound_variable = now.flow_vars + hv.index; }
    else { bound_variable = flow_hidden(wbits, signed); flow_write(bound_variable, h); }
    let hmark = ctx.flow_hoists.len;
        flow_hoist(n, x.c, MaybeNode {});
    // B2.6: a short straight body, unrolled (flow_unrolled), the binding's
    // index added to after each copy.
    let l1 = ir_convert_to(the_value(lo), bits, signed); let h1 = ir_convert_to(the_value(hi), bits, signed);
    let u = flow_unroll_factor(x.c, l1, h1, signed);
    if u > 1 {
        let count = flow_hidden(64, false);
        flow_write(count, ir_value(IrValue { op: IR_SUB, bits: 64, signed: false, a: some_value(ir_convert_to(h1, 64, signed)), b: some_value(ir_convert_to(l1, 64, signed)) }));
        flow_unrolled(the_node(x.c), count, index, l1, h1, signed, u);
        if hmark >= 0 && hmark <= ctx.flow_hoists.len { ctx.flow_hoists.resize(hmark); }
        return;
    }
    let body = flow_new_block(); let latch = flow_new_block(); let exit = flow_new_block();
    ctx.ir_blocks[body].header = true; ctx.ir_blocks[body].counted = true;
    ctx.ir_blocks[body].depth = now.flow_depth + 1; ctx.ir_blocks[latch].depth = now.flow_depth + 1;
    if lc.op == IR_CONST && bound_is_constant { ctx.ir_blocks[body].trips = flow_trips(lc.constant, bound_constant, signed); }
    flow_range_test(index, bound_variable, bound_is_constant, bound_constant, body, exit);
    let cmark = ctx.flow_controls.len;
    ctx.flow_controls.push(FlowControl { again: latch, done: exit });
    now.flow_depth++;
    flow_enter(body);
    flow_into(the_node(x.c), FLOW_DISCARD);
    ctx.flow_controls.resize(cmark);
    flow_enter(latch);
    if flow_open() {
        flow_write(index, ir_value(IrValue { op: IR_ADD, bits: wbits, signed: signed, a: some_value(flow_read(index)), b: some_value(flow_constant(wbits, signed, 1)) }));
        flow_range_test(index, bound_variable, bound_is_constant, bound_constant, body, exit);
    }
    now.flow_depth--;
    ctx.flow_hoists.resize(hmark);
    flow_wide_close(exit);
    flow_enter(exit);
}
// B2.4: `for x in s` and `for x, i in s` over a slice (a slice variable) or
// a fixed array of scalars (a reference's, a local's, an element's or a
// field's), as goose-goose's C runs it: an int64 index from 0, tested
// against the length at each turn (a slice's read again each time, as the C
// takes its view again), x the element at the index, unchecked (the test
// holds the index below the length), i the index; unrolled whole where an
// array's count is few trips (flow_unrollable).
recursive fn flow_for_each(n: NodeId) {
    let x = ctx.nodes[n];
    now.flow_new = true;
    // A nested for-each overwrites the held data and length; the outer
    // loop's latch still needs them.
    let saved_data = now.flow_each_data; let saved_len = now.flow_each_len;
    let name = ctx.nodes[the_node(x.a)];
    if name.symbol.past == 0 { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
    let xs = the_symbol(name.symbol);
    var over = the_node(x.b);
    while ctx.nodes[over].tag == N_UNARY && ctx.nodes[over].a.past > 0 && ctx.tokens[ctx.nodes[over].token].text == "(" { over = the_node(ctx.nodes[over].a); }
    let ot = decay(value_of(over)).ty;
    let t = ctx.types[ot];
    let elem = the_type(t.element);
    let wide = now.flow_all && (ctx.types[elem].kind == T_SLICE || mem_laid_struct(elem) || mem_local_array(elem));
    if (mem_bits(elem) == 0 && !wide) || symbol_type(xs) != elem || flow_has_call(some_node(over)) { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
    let array = t.kind == T_ARRAY && t.flags == 0;
    if t.kind == T_ARRAY && t.flags != 0 && !(now.flow_all && stacked(ot)) { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
    if t.kind == T_ARRAY && t.flags == 0 && t.count <= 0 { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
    var held = false;
    if now.flow_all && array && ctx.nodes[over].tag == N_ARRAY {
        let size = mem_elem_bytes(elem);
        if size <= 0 { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
        let frame = flow_frame_area(t.count * size);
        var e = ctx.nodes[over].first.past;
        var k = 0;
        while e > 0 && k < t.count {
            if !mem_store_init(ctx.edges[e - 1].value, elem, frame, k * size) { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
            k++; e = ctx.edges[e - 1].next.past;
        }
        if k != t.count || e > 0 { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
        let d = flow_hidden(64, false); let l = flow_hidden(64, true);
        flow_write(d, mem_frame(frame)); flow_write(l, mem_constant64(t.count as! u64));
        now.flow_each_data = d; now.flow_each_len = l; held = true;
    } else if stacked(ot) || (!array && (ctx.nodes[over].tag != N_NAME || ctx.nodes[over].symbol.past == 0 || flow_view_of(the_symbol(ctx.nodes[over].symbol)).kind != MEM_SLICE)) {
        if !now.flow_all { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
        let s = if stacked(ot) { mem_stacked_slice(over) } else { mem_slice_value(over) };
        if !s.ok || now.flow_failed || !flow_open() { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
        let d = flow_hidden(64, false); let l = flow_hidden(64, true);
        flow_write(d, the_value(s.data)); flow_write(l, the_value(s.len));
        now.flow_each_data = d; now.flow_each_len = l; held = true;
    } else { now.flow_each_data = -1; now.flow_each_len = -1; }
    let counter = first_child(n);
    var cs = MaybeSymbol {};
    if counter.past > 0 {
        cs = ctx.nodes[the_node(counter)].symbol;
        if cs.past == 0 || ir_bits(symbol_type(the_symbol(cs))) == 0 { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
    }
    if array && flow_unrollable(x.c, t.count as! u64) {
        now.flow_unrolled = true;
        for k in t.count {
            if !flow_open() || now.flow_failed { break; }
            if wide {
                if !mem_bind_each(xs, over, mem_constant64(k as! u64), elem) { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
            } else {
            let v = mem_iterated(over, mem_constant64(k as! u64), elem);
            if v.past == 0 || now.flow_failed { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
            let xv = flow_new_variable(name.symbol, elem);
            flow_name(xs, xv); flow_write(xv, the_value(v));
            }
            if cs.past > 0 {
                let ct = symbol_type(the_symbol(cs));
                ctx.flow_names.push(FlowName { symbol: the_symbol(cs), variable: -1, kind: FLOW_CONSTANT, constant: wrapped(k as! u64, ir_bits(ct), ir_signed(ct)) });
            }
            flow_into(the_node(x.c), FLOW_DISCARD);
        }
        now.flow_each_data = saved_data; now.flow_each_len = saved_len;
        return;
    }
    let index = flow_hidden(64, true);
    flow_write(index, mem_constant64(0));
    let vmark = ctx.flow_variant.len;
    flow_variants(some_node(n));
    var steady = array || held;
    if !steady && ctx.nodes[over].tag == N_NAME && ctx.nodes[over].symbol.past > 0 { steady = !flow_is_variant(the_symbol(ctx.nodes[over].symbol), vmark); }
    ctx.flow_variant.resize(vmark);
    flow_wide_open(n);
    let body = flow_new_block(); let latch = flow_new_block(); let exit = flow_new_block();
    ctx.ir_blocks[body].header = true;
    ctx.ir_blocks[body].depth = now.flow_depth + 1; ctx.ir_blocks[latch].depth = now.flow_depth + 1;
    flow_each_test(over, array, t.count, index, body, exit);
    let cmark = ctx.flow_controls.len;
    ctx.flow_controls.push(FlowControl { again: latch, done: exit });
    now.flow_depth++;
    flow_enter(body);
    if wide {
        if !mem_bind_each(xs, over, flow_read(index), elem) { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
    } else {
    let v = mem_iterated(over, flow_read(index), elem);
    if v.past == 0 || now.flow_failed { flow_fail(); now.flow_each_data = saved_data; now.flow_each_len = saved_len; return; }
    let xv = flow_new_variable(name.symbol, elem);
    flow_name(xs, xv); flow_write(xv, the_value(v));
    }
    if cs.past > 0 {
        let ct = symbol_type(the_symbol(cs));
        let cv = flow_new_variable(cs, ct);
        var named = FlowName { symbol: the_symbol(cs), variable: cv, ranged: steady };
        if array { named.hi_const = t.count; } else if steady && !held { named.hi_slice = ctx.nodes[over].symbol; }
        ctx.flow_names.push(named);
        flow_write(cv, ir_convert_to(flow_read(index), ir_bits(ct), ir_signed(ct)));
    }
    flow_into(the_node(x.c), FLOW_DISCARD);
    ctx.flow_controls.resize(cmark);
    flow_enter(latch);
    if flow_open() {
        flow_write(index, ir_value(IrValue { op: IR_ADD, bits: 64, signed: true, a: some_value(flow_read(index)), b: some_value(mem_constant64(1)) }));
        flow_each_test(over, array, t.count, index, body, exit);
    }
    now.flow_depth--;
    flow_wide_close(exit);
    flow_enter(exit);
    now.flow_each_data = saved_data; now.flow_each_len = saved_len;
}
// The test of a for-each loop: the index below the iterable's length, a
// slice's read now.
fn flow_each_test(over: NodeId, array: bool, count: i64, index: i64, body: i64, exit: i64) {
    var len = mem_constant64(count as! u64);
    if now.flow_each_len >= 0 { len = flow_read(now.flow_each_len); }
    else if !array {
        if ctx.nodes[over].tag != N_NAME || ctx.nodes[over].symbol.past == 0 { flow_fail(); return; }
        let view = flow_view_of(the_symbol(ctx.nodes[over].symbol));
        len = flow_read(view.len_var);
    }
    let c = flow_compare(IR_LT, flow_read(index), len);
    if ctx.ir_values[c].op == IR_CONST { flow_jump(if ctx.ir_values[c].constant != 0 { body } else { exit }); return; }
    flow_end(IR_BRANCH, some_value(c), body, exit);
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

// Whether nested function id reads a local or a parameter of its parent.
recursive fn nested_reads_outer(part: MaybeNode, outer: SpecId) -> bool {
    if part.past == 0 { return false; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_NAME && x.symbol.past > 0 {
        let s = ctx.symbols[the_symbol(x.symbol)];
        if s.scope != 0 && ctx.scopes[s.scope].function == some_spec(outer) { return true; }
    }
    if nested_reads_outer(x.a, outer) || nested_reads_outer(x.b, outer) || nested_reads_outer(x.c, outer) { return true; }
    var e = x.first.past;
    while e > 0 { if nested_reads_outer(some_node(ctx.edges[e - 1].value), outer) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
fn nested_captures(id: SpecId) -> bool {
    let spec = ctx.specializations[id];
    let parent = symbol_function(spec.symbol);
    if parent.past == 0 { return false; }
    return nested_reads_outer(spec.body, the_spec(parent));
}
// B3, --all: whether any nested function of `id` reads its locals.
fn spec_has_capturing_nested(id: SpecId) -> bool {
    for spec, i in ctx.specializations {
        if symbol_function(spec.symbol) == some_spec(id) && nested_captures(i as SpecId) { return true; }
    }
    return false;
}
// Whether nested function `id` or a sibling reads symbol `s` of the parent.
fn symbol_captured(parent: SpecId, s: SymbolId) -> bool {
    for spec, i in ctx.specializations {
        if symbol_function(spec.symbol) != some_spec(parent) { continue; }
        if nested_reads_outer_symbol(spec.body, s) { return true; }
    }
    return false;
}
recursive fn nested_reads_outer_symbol(part: MaybeNode, s: SymbolId) -> bool {
    if part.past == 0 { return false; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_NAME && x.symbol.past > 0 && the_symbol(x.symbol) == s { return true; }
    if nested_reads_outer_symbol(x.a, s) || nested_reads_outer_symbol(x.b, s) || nested_reads_outer_symbol(x.c, s) { return true; }
    var e = x.first.past;
    while e > 0 { if nested_reads_outer_symbol(some_node(ctx.edges[e - 1].value), s) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
fn c_frame_align(off: i64, align: i64) -> i64 {
    if align < 1 { return off; }
    return (off + align - 1) / align * align;
}
// Byte offset of symbol s in its function's C frame (emitter.goose's
// c_frames): base, then parent, result, ret, then each local.
fn capture_offset(s: SymbolId) -> i64 {
    let parent = capture_layout_parent();
    if parent.past == 0 { return -1; }
    let spec = ctx.specializations[the_spec(parent)];
    var off = 8;
    if symbol_function(spec.symbol).past > 0 { off = c_frame_align(off, 8) + 8; }
    if spec.result.past > 0 && ctx.types[the_type(spec.result)].size_class > 0 { off = c_frame_align(off, 8) + 16; }
    if spec.result.past > 0 {
        let r = the_type(spec.result);
        if spec.unwind_target && ctx.types[r].size_class == 0 {
            let size = c_layout_size(r, 0); let align = c_layout_align(r);
            if size < 0 || align < 1 { return -1; }
            off = c_frame_align(off, align) + size;
        }
    }
    for sym, i in ctx.symbols {
        if sym.kind != 2 || sym.scope == 0 || ctx.scopes[sym.scope].function != parent { continue; }
        if spec.returned == some_symbol(i as SymbolId) { continue; }
        if sym.ty.past == 0 { return -1; }
        let ty = the_type(sym.ty);
        let size = c_layout_size(ty, 0); let align = c_layout_align(ty);
        if size < 0 || align < 1 { return -1; }
        off = c_frame_align(off, align);
        if i as SymbolId == s { return off; }
        off += size;
        if stack_parameter(i as SymbolId) { off = c_frame_align(off, 8) + 8; }
    }
    return -1;
}
fn capture_frame_bytes(parent: SpecId) -> i64 {
    let spec = ctx.specializations[parent];
    var off = 8;
    if symbol_function(spec.symbol).past > 0 { off = c_frame_align(off, 8) + 8; }
    if spec.result.past > 0 && ctx.types[the_type(spec.result)].size_class > 0 { off = c_frame_align(off, 8) + 16; }
    if spec.result.past > 0 {
        let r = the_type(spec.result);
        if spec.unwind_target && ctx.types[r].size_class == 0 {
            let size = c_layout_size(r, 0); let align = c_layout_align(r);
            if size < 0 || align < 1 { return 0; }
            off = c_frame_align(off, align) + size;
        }
    }
    for sym, i in ctx.symbols {
        if sym.kind != 2 || sym.scope == 0 || ctx.scopes[sym.scope].function != some_spec(parent) { continue; }
        if spec.returned == some_symbol(i as SymbolId) { continue; }
        if sym.ty.past == 0 { return 0; }
        let ty = the_type(sym.ty);
        let size = c_layout_size(ty, 0); let align = c_layout_align(ty);
        if size < 0 || align < 1 { return 0; }
        off = c_frame_align(off, align) + size;
        if stack_parameter(i as SymbolId) { off = c_frame_align(off, 8) + 8; }
    }
    return c_frame_align(off, 8);
}
fn capture_parent_of_now() -> MaybeSpec {
    if now.flow_spec.past == 0 { return MaybeSpec {}; }
    return symbol_function(ctx.specializations[the_spec(now.flow_spec)].symbol);
}
fn capture_layout_parent() -> MaybeSpec {
    let parent = capture_parent_of_now();
    if parent.past > 0 { return parent; }
    return now.flow_spec;
}
fn outer_captured(s: SymbolId) -> bool {
    if !now.flow_all { return false; }
    let parent = capture_parent_of_now();
    if parent.past == 0 { return false; }
    let gs = ctx.symbols[s];
    return gs.scope != 0 && ctx.scopes[gs.scope].function == parent && capture_offset(s) >= 0;
}
fn capture_base() -> ValueId {
    if now.flow_parent_var >= 0 { return flow_read(now.flow_parent_var); }
    if now.flow_capture_frame >= 0 { return mem_frame(now.flow_capture_frame); }
    return flow_constant(64, false, 0);
}
fn capture_place(s: SymbolId) -> FlowPlace {
    let off = capture_offset(s);
    if off < 0 { return FlowPlace {}; }
    return FlowPlace { ok: true, base: some_value(capture_base()), disp: off, ty: some_type(symbol_type(s)) };
}
fn capture_store_value(s: SymbolId, v: ValueId) {
    if capture_offset(s) < 0 { return; }
    if now.flow_parent_var < 0 && now.flow_capture_frame < 0 { return; }
    let ty = symbol_type(s);
    if mem_kind(ty) == MEM_SLICE { return; }
    if mem_bits(ty) == 0 { return; }
    mem_store(capture_place(s), v);
}
fn capture_store_slice(s: SymbolId, data: ValueId, len: ValueId) {
    if capture_offset(s) < 0 { return; }
    if now.flow_parent_var < 0 && now.flow_capture_frame < 0 { return; }
    let p = capture_place(s);
    mem_store(FlowPlace { ok: true, base: p.base, disp: p.disp, ty: some_type(integer_type(8, true)) }, data);
    mem_store(FlowPlace { ok: true, base: p.base, disp: p.disp + 8, ty: some_type(integer_type(8, false)) }, ir_convert_to(len, 64, true));
}
fn capture_load_value(s: SymbolId) -> MaybeValue {
    let ty = symbol_type(s);
    if mem_bits(ty) == 0 { return MaybeValue {}; }
    return some_value(mem_load(capture_place(s)));
}
fn capture_sync_symbol(s: SymbolId) {
    if !now.flow_all || now.flow_capture_frame < 0 { return; }
    let parent = now.flow_spec;
    if parent.past == 0 || !symbol_captured(the_spec(parent), s) { return; }
    let ty = symbol_type(s);
    let view = flow_view_of(s);
    if mem_kind(ty) == MEM_SLICE && view.kind == MEM_SLICE && view.variable >= 0 {
        capture_store_slice(s, flow_read(view.variable), flow_read(view.len_var));
        return;
    }
    if (view.kind == MEM_LOCAL || view.kind == MEM_STACKED) && view.frame >= 0 {
        let p = capture_place(s);
        if !p.ok { return; }
        if stacked(ty) || mem_kind(ty) == MEM_SLICE {
            capture_store_slice(s, mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(view.frame)), ty: some_type(integer_type(8, true)) }, false), mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(view.frame)), disp: 8, ty: some_type(integer_type(8, false)) }, true));
            return;
        }
        if mem_bits(ty) > 0 {
            capture_store_value(s, mem_load(FlowPlace { ok: true, base: some_value(mem_frame(view.frame)), ty: some_type(ty) }));
        }
        return;
    }
    let v = flow_variable_of(s);
    if v >= 0 { capture_store_value(s, flow_read(v)); }
}
fn capture_flush() {
    if !now.flow_all || now.flow_capture_frame < 0 || now.flow_spec.past == 0 { return; }
    let parent = the_spec(now.flow_spec);
    for sym, i in ctx.symbols {
        if sym.scope == 0 || ctx.scopes[sym.scope].function != now.flow_spec { continue; }
        if symbol_captured(parent, i as SymbolId) { capture_sync_symbol(i as SymbolId); }
    }
}
fn capture_reload() {
    if !now.flow_all || now.flow_capture_frame < 0 || now.flow_spec.past == 0 { return; }
    let parent = the_spec(now.flow_spec);
    for sym, i in ctx.symbols {
        if sym.scope == 0 || ctx.scopes[sym.scope].function != now.flow_spec { continue; }
        let s = i as SymbolId;
        if !symbol_captured(parent, s) { continue; }
        let ty = symbol_type(s);
        let view = flow_view_of(s);
        if mem_bits(ty) > 0 && view.variable >= 0 {
            flow_write(view.variable, mem_load(capture_place(s)));
        } else if mem_bits(ty) > 0 && view.kind == MEM_LOCAL && view.frame >= 0 {
            mem_store(FlowPlace { ok: true, base: some_value(mem_frame(view.frame)), ty: some_type(ty) }, mem_load(capture_place(s)));
        } else if mem_kind(ty) == MEM_SLICE && view.kind == MEM_SLICE && view.variable >= 0 {
            let p = capture_place(s);
            flow_write(view.variable, mem_load64(FlowPlace { ok: true, base: p.base, disp: p.disp, ty: some_type(integer_type(8, true)) }, false));
            flow_write(view.len_var, mem_load64(FlowPlace { ok: true, base: p.base, disp: p.disp + 8, ty: some_type(integer_type(8, false)) }, true));
        }
    }
}
// The blocks of a function the lowering takes, from now.flow_blocks on, the
// first its entry; false where it does not take it. Its variables are from
// now.flow_vars on, the parameters first.
fn flow_function(id: SpecId) -> bool {
    let spec = ctx.specializations[id];
    now.ir_pos = src_pos(ctx.symbols[spec.symbol].token);
    let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    if decl.flags & 6 != 0 || spec.result.past == 0 || spec.body.past == 0 { flow_why("foreign, nested or no body"); return false; }
    // B3: a nested function that reads nothing of its parent; one that
    // captures stays in C, unless --all takes it through the parent pointer.
    if symbol_function(spec.symbol).past > 0 && nested_captures(id) && !now.flow_all { flow_why("foreign, nested or no body"); return false; }
    let result = the_type(spec.result);
    // An integer or a boolean, or (B2.3) a struct of them, or none.
    let struct_result = mem_kind(result) == MEM_STRUCT;
    let slice_result = now.flow_all && mem_kind(result) == MEM_SLICE;
    let stacked_result = now.flow_all && stacked(result);
    let void_result = ctx.types[result].kind == T_VOID;
    if (flow_bits(result) == 0 && !struct_result && !slice_result && !stacked_result && !void_result) || (ctx.types[result].size_class != 0 && !stacked_result) { flow_why("its result's type"); return false; }
    // Every name the body declares is an integer or boolean local, or a
    // reference, a slice or a struct value (memory.goose); a struct
    // literal's temporary is nothing the lowering keeps.
    for s in ctx.symbols {
        if s.scope == 0 || ctx.scopes[s.scope].function != some_spec(id) { continue; }
        if s.kind == 3 { continue; }
        if s.ty.past == 0 { flow_why("a local of no type"); return false; }
        let st = the_type(s.ty);
        if s.kind == 4 && (ctx.types[st].kind == T_STRUCT || ctx.types[st].kind == T_ARRAY) { continue; }
        if s.kind != 2 || (flow_bits(st) == 0 && mem_kind(st) == MEM_NONE && !mem_local_array(st) && !mem_laid_struct(st) && !(now.flow_all && mem_local_stacked(st))) { flow_why("a local's type"); return false; }
    }
    now.flow_blocks = ctx.ir_blocks.len as BlockEnd; now.flow_vars = ctx.ir_vars.len as VarEnd; now.flow_names = ctx.flow_names.len;
    now.flow_controls = ctx.flow_controls.len; now.flow_failed = false; now.flow_block = -1; now.flow_assigned = ctx.flow_assigned.len;
    ctx.flow_hoists.resize(0); ctx.flow_variant.resize(0); flow_wide_reset();
    ctx.flow_callees.resize(0); ctx.flow_carries.resize(0); ctx.flow_call_args.resize(0); ctx.flow_call_slots.resize(0); ctx.flow_islands.resize(0);
    now.flow_base_var = -1; now.flow_calls = 0; now.flow_divides = false; now.flow_helpers = 0; now.flow_max_args = 0;
    now.flow_fields = ctx.flow_fields.len; ctx.flow_struct_values.resize(0);
    now.mem_seq = 0; now.mem_epoch = 0; now.flow_memory = false; now.flow_stack_args = false; now.flow_rodata = false; now.flow_unrolled = false; now.flow_narrow_inline = false; now.flow_globals = false;
    now.flow_result_struct = MaybeType {}; now.flow_result_hidden = -1; now.flow_result_slice = false; now.flow_result_stacked = false; now.flow_result_header = -1; now.flow_result_stack = -1; now.flow_lits = false; now.flow_data_slots = 0;
    now.flow_spec = some_spec(id); ctx.flow_inlines.resize(0); now.flow_area = 0; now.flow_depth = 0; now.flow_new = false;
    now.flow_parent_var = -1; now.flow_capture_frame = -1;
    if now.flow_all && spec_has_capturing_nested(id) {
        let bytes = capture_frame_bytes(id);
        if bytes > 0 { now.flow_capture_frame = flow_frame_area(bytes); }
    }
    now.flow_result_bits = flow_bits(result); now.flow_result_signed = flow_signed(result); now.flow_result_boolean = flow_boolean(result);
    now.flow_result_void = void_result; now.flow_result_slice = slice_result; now.flow_result_stacked = stacked_result;
    if slice_result { now.flow_result_bits = 64; now.flow_result_signed = false; now.flow_result_boolean = false; }
    if stacked_result { now.flow_result_bits = 0; now.flow_result_signed = false; now.flow_result_boolean = false; now.flow_result_void = true; }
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
        if symbol.past == 0 { flow_why("a parameter of no name"); return false; }
        let s = the_symbol(symbol);
        let ty = symbol_type(s);
        let kind = mem_kind(ty);
        if flow_bits(ty) == 0 && kind == MEM_NONE { flow_why("a parameter's type"); return false; }
        // A struct of the MEMORY class (B2.4) arrives on the stack, its
        // bytes in order, whatever registers are left.
        let memory = kind == MEM_STRUCT && !mem_in_registers(ty);
        let words = if kind == MEM_SLICE || (kind == MEM_REF && mem_fat_ref(ty)) { 2 } else if kind == MEM_STRUCT { mem_eightbytes(ty) } else { 1 };
        var slot = 0;
        if gpr + words <= 6 && !memory { slot = gpr; gpr += words; } else { slot = 6 + stack; stack += words; now.flow_stack_args = true; }
        if kind == MEM_NONE {
            let v = flow_new_variable(symbol, ty);
            ctx.ir_vars[v].parameter = slot;
            if slot >= 6 { ctx.ir_vars[v].stack_param = slot - 6; }
            if flow_is_assigned(s) { ctx.ir_vars[v].assigned = true; }
            // B3, --all: a scalar parameter whose address is taken lives in the frame.
            if now.flow_all && flow_in_memory(s) {
                var bytes = ctx.types[ty].bytes;
                if bytes <= 0 { bytes = 8; }
                let frame = flow_frame_area(bytes);
                ctx.flow_names.push(FlowName { symbol: s, variable: -1, kind: MEM_LOCAL, frame: frame });
                mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), ty: some_type(ty) }, flow_read(v));
            } else { flow_name(s, v); }
            if now.flow_all { capture_sync_symbol(s); }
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
            if kind == MEM_REF { ctx.flow_names.push(FlowName { symbol: s, variable: parts[0], len_var: if parts.len == 2 { parts[1] } else { -1 }, kind: MEM_REF }); }
            if kind == MEM_SLICE {
                if flow_is_assigned(s) { ctx.ir_vars[parts[0]].assigned = true; ctx.ir_vars[parts[1]].assigned = true; }
                ctx.flow_names.push(FlowName { symbol: s, variable: parts[0], len_var: parts[1], kind: MEM_SLICE });
                if now.flow_all { capture_sync_symbol(s); }
            }
            if kind == MEM_STRUCT && !mem_flat(ty) {
                // Non-flat: the eightbytes copied into the frame, read as a place.
                let frame = flow_frame_area(words * 8);
                for k in words { mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: k * 8, ty: some_type(integer_type(8, false)) }, flow_read(parts[k])); }
                ctx.flow_names.push(FlowName { symbol: s, variable: -1, kind: MEM_LOCAL, frame: frame });
            } else if kind == MEM_STRUCT { ctx.flow_names.push(FlowName { symbol: s, variable: parts[0], len_var: if words == 2 { parts[1] } else { -1 }, kind: MEM_STRUCT, words: words }); }
        }
        index++; e = ctx.edges[e - 1].next.past;
    }
    now.flow_params = index;
    // B3: a nested function's parent pointer, as the C takes it after the
    // declared parameters; unread where it captures nothing.
    if symbol_function(spec.symbol).past > 0 {
        var slot = 0;
        if gpr < 6 { slot = gpr; gpr++; } else { slot = 6 + stack; stack++; now.flow_stack_args = true; }
        let v = flow_hidden(64, false);
        ctx.ir_vars[v].parameter = slot;
        if slot >= 6 { ctx.ir_vars[v].stack_param = slot - 6; }
        ctx.ir_vars[v].assigned = false;
        now.flow_parent_var = v;
    }
    // B3, --all: a stacked result's gg_reference, header then stack, as the C takes it.
    if stacked_result {
        var slot = 0;
        if gpr + 2 <= 6 { slot = gpr; gpr += 2; } else { slot = 6 + stack; stack += 2; now.flow_stack_args = true; }
        let h = flow_hidden(64, false); let s = flow_hidden(64, false);
        ctx.ir_vars[h].parameter = slot; ctx.ir_vars[s].parameter = slot + 1;
        if slot >= 6 { ctx.ir_vars[h].stack_param = slot - 6; }
        if slot + 1 >= 6 { ctx.ir_vars[s].stack_param = slot + 1 - 6; }
        ctx.ir_vars[h].assigned = false; ctx.ir_vars[s].assigned = false;
        now.flow_result_header = h; now.flow_result_stack = s;
    }
    now.flow_base_slot = if gpr < 6 { gpr } else { 6 + stack };
    let body = ctx.nodes[the_node(spec.body)];
    if body.tag != N_BLOCK { return false; }
    // The eligibility rule's first part, since B2.4 after the lowering (a
    // loop of few trips is unrolled): x86.goose's flow_loop_free.
    let entry = flow_new_block();
    flow_start(entry);
    // A struct argument's fields, each a variable, taken from its
    // eightbytes: its bits at its offset (memory.goose).
    if !mem_unpack_struct_parameters(spec) { return false; }
    // The block a self tail call jumps back to (B2.4).
    now.flow_tail_block = -1;
    if flow_scalar_parameters(id) && !struct_result && flow_has_self_tail(spec.body, id) {
        let start = flow_new_block();
        ctx.ir_blocks[start].header = true;
        flow_jump(start);
        flow_start(start);
        now.flow_tail_block = start;
    }
    // The body's value, or a return on each path.
    if body.a.past > 0 && ctx.nodes[the_node(body.a)].tag == N_RETURN { return false; }
    // The body's value is the result, but of a function of no result (whose
    // body may end in a loop, a statement with no semicolon).
    flow_into(the_node(spec.body), if body.a.past > 0 && (!void_result || stacked_result) { FLOW_RETURN } else { FLOW_DISCARD });
    ctx.flow_controls.resize(now.flow_controls);
    // A function of no result returns at its end.
    if void_result && !now.flow_failed && flow_open() { mem_close_stacks(); flow_end(IR_RETURN, MaybeValue {}, -1, -1); }
    if now.flow_failed || flow_open() {
        if now.flow_why.len == 0 { flow_why(if flow_open() { "block still open" } else { "a construct the lowering does not take" }); }
        now.flow_block = -1; return false;
    }
    return true;
}

// ---- The CFG: empty blocks, the layout, liveness ------------------------------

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
    now.flow_order = ctx.flow_order.len as OrderEnd;
    let fo = now.flow_order;
    for b in first..limit { if ctx.ir_blocks[b].reached { ctx.flow_order.push(b as BlockId); } }
    var p = fo + 1;
    while p < ctx.flow_order.len {
        var q = p;
        while q > fo && ctx.ir_blocks[ctx.flow_order[q - 1]].first > ctx.ir_blocks[ctx.flow_order[q]].first {
            let t = ctx.flow_order[q]; ctx.flow_order[q] = ctx.flow_order[q - 1]; ctx.flow_order[q - 1] = t;
            q--;
        }
        p++;
    }
    for k in fo..ctx.flow_order.len { ctx.ir_blocks[ctx.flow_order[k]].place = k - fo; }
    for b in first..limit {
        if !ctx.ir_blocks[b].reached { continue; }
        var uses = VarSet {}; var defs = VarSet {};
        var i = ctx.ir_blocks[b].first;
        while i <= ctx.ir_blocks[b].last {
            let x = ctx.ir_values[i];
            if x.op == IR_GET { uses = vs_with(uses, now.flow_vars + x.index); }
            if x.op == IR_KEEP { defs = vs_with(defs, now.flow_vars + x.index); }
            if x.op == IR_RETURN && x.a.past > 0 {
                var r = ctx.ir_values[the_value(x.a)];
                if r.op == IR_CONVERT { r = ctx.ir_values[the_value(r.a)]; }
                if r.op == IR_GET { ctx.ir_vars[now.flow_vars + r.index].returned = true; }
            }
            i++;
        }
        ctx.ir_blocks[b].uses = uses; ctx.ir_blocks[b].defs = defs;
    }
    flow_live();
}
// The variables live into and out of each block reached, from what each
// reads before it assigns and what it assigns (B2.6: run again once the
// hoisted constants' readers are known, flow_wide_fill).
fn flow_live() {
    let first = now.flow_blocks; let limit = ctx.ir_blocks.len;
    var changed = true;
    while changed {
        changed = false;
        var b = limit;
        while b > first {
            b--;
            let k = ctx.ir_blocks[b];
            if !k.reached { continue; }
            var out = VarSet {};
            if k.target >= 0 { out = vs_union(out, ctx.ir_blocks[k.target].live_in); }
            if k.other >= 0 { out = vs_union(out, ctx.ir_blocks[k.other].live_in); }
            let into = vs_union(k.uses, vs_minus(out, k.defs));
            if !vs_equal(into, k.live_in) || !vs_equal(out, k.live_out) { changed = true; ctx.ir_blocks[b].live_in = into; ctx.ir_blocks[b].live_out = out; }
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
    now.flow_order = ctx.flow_order.len as OrderEnd;
    let fo = now.flow_order;
    for k in old..end { if ctx.ir_blocks[ctx.flow_order[k]].reached { ctx.flow_order.push(ctx.flow_order[k]); } }
    for k in fo..ctx.flow_order.len { ctx.ir_blocks[ctx.flow_order[k]].place = k - fo; }
}
// A variable every definition of which is the same constant, and which no
// argument defines, is that constant wherever it is read: its reads become
// the constant.
fn flow_constants() {
    let fb = now.flow_blocks;
    let count = ctx.ir_vars.len - now.flow_vars;
    for k in 0..count {
        let v = now.flow_vars + k;
        if ctx.ir_vars[v].parameter >= 0 || ctx.ir_vars[v].hoisted { continue; }
        var seen = false; var same = true; var c = 0 as u64;
        for b in fb..ctx.ir_blocks.len {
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
        for b in fb..ctx.ir_blocks.len {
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
// the counts', and no variable lives in rcx. B2.6: a count the optimizer
// folds to a constant takes none (an inlined rotr's 32 - n of a constant n,
// which kept rcx from tests/b5/crowded's crowd, its seventeen words in the
// other fourteen registers and slots).
fn flow_needs_cl() -> bool {
    let fb = now.flow_blocks;
    for b in fb..ctx.ir_blocks.len {
        if !ctx.ir_blocks[b].reached { continue; }
        var i = ctx.ir_blocks[b].first;
        while i <= ctx.ir_blocks[b].last {
            let x = ctx.ir_values[i];
            if (x.op == IR_SHL || x.op == IR_SHR || x.op == IR_ROTL || x.op == IR_ROTR) && !folds_constant(the_value(x.b), 0) { return true; }
            i++;
        }
    }
    return false;
}
// Whether value v is an operation of constants alone, which the optimizer
// folds to one.
recursive fn folds_constant(v: ValueId, depth: i64) -> bool {
    let x = ctx.ir_values[v];
    if x.op == IR_CONST { return true; }
    if depth > 8 { return false; }
    if x.op == IR_CONVERT || x.op == IR_NEG || x.op == IR_NOT { return x.a.past > 0 && folds_constant(the_value(x.a), depth + 1); }
    let binary = x.op == IR_ADD || x.op == IR_SUB || x.op == IR_MUL || x.op == IR_AND || x.op == IR_OR || x.op == IR_XOR || x.op == IR_SHL || x.op == IR_SHR;
    return binary && x.a.past > 0 && x.b.past > 0 && folds_constant(the_value(x.a), depth + 1) && folds_constant(the_value(x.b), depth + 1);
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
    let fb = now.flow_blocks;
    let count = ctx.ir_vars.len - now.flow_vars;
    // The variables live across a call, and (B2.5) those live across a
    // division, which writes rax and rdx: live out of a block that divides,
    // or read in it after its first division. One read only before (the
    // dividend, last read there) may live in rax or rdx: tests/b5/
    // inline_panic's index_first moved its dividend twice, out of rdx into
    // another register and then into eax, where clang moves it once.
    var across = VarSet {};
    var divided = VarSet {};
    for b in fb..ctx.ir_blocks.len {
        let blk = ctx.ir_blocks[b];
        if !blk.reached { continue; }
        if ctx.ir_values[blk.last].op == IR_CALL && blk.target >= 0 { across = vs_union(across, ctx.ir_blocks[blk.target].live_in); }
        var first_div = -1;
        var i = blk.first;
        while i <= blk.last { let op = ctx.ir_values[i].op; if (op == IR_UDIV || op == IR_UMOD) && first_div < 0 { first_div = i; } i++; }
        if first_div < 0 { continue; }
        divided = vs_union(divided, blk.live_out);
        i = first_div;
        while i <= blk.last {
            let x = ctx.ir_values[i];
            // A result no later block reads is no read (an inlined callee's
            // parameters kept at the block's end).
            if x.op == IR_KEEP && i < blk.last && !live_out_of(b, now.flow_vars + x.index) { i++; continue; }
            for o in [x.a, x.b, x.c] {
                if o.past == 0 { continue; }
                let g = ctx.ir_values[the_value(o)];
                if g.op == IR_GET && (i > first_div || the_value(o) > first_div) { divided = vs_with(divided, now.flow_vars + g.index); }
            }
            i++;
        }
    }
    now.flow_slots = 0;
    // The order the variables take registers in: their own, unless more of
    // them are live at once than there are registers (B2.4: ChaCha20's
    // block, sixteen words of state, a counter, two pointers); then the
    // most used first, a block's uses (its reads at the start, its result)
    // counted eight times for each loop around it, so that what lives
    // through a loop unread (the block's pointers) takes a slot first.
    var order: i64[>..<] = [];
    for q in 0..count { order.push(q); }
    // B2.6: a hoisted constant (flow_wide_fill) is no variable the crowding
    // counts: it takes a register after all of them, or none.
    var hoisted = VarSet {};
    let fv0 = now.flow_vars;
    for v in fv0..ctx.ir_vars.len { if ctx.ir_vars[v].hoisted { hoisted = vs_with(hoisted, v); } }
    var crowded = false;
    for b in fb..ctx.ir_blocks.len {
        if !ctx.ir_blocks[b].reached { continue; }
        var live = 0;
        for w in 32 { live += popcount((ctx.ir_blocks[b].live_in.w[w] | ctx.ir_blocks[b].live_out.w[w]) & ~hoisted.w[w]); }
        if live > 14 { crowded = true; }
    }
    now.flow_rbp = crowded;
    if crowded {
        var weight: i64[>..<] = [];
        var late: i64[>..<] = [];
        var seen: bool[>..<] = [];
        for q in 0..count { weight.push(0); late.push(0); seen.push(false); }
        for b in fb..ctx.ir_blocks.len {
            let blk = ctx.ir_blocks[b];
            if !blk.reached { continue; }
            var scale = 1;
            for d in blk.depth { if d < 3 { scale = scale * 8; } }
            for q in 0..count { seen[q] = false; }
            var i = blk.first;
            while i <= blk.last {
                let x = ctx.ir_values[i];
                if x.op == IR_GET || x.op == IR_KEEP { weight[x.index] += scale; }
                // How far into the block the first operation that reads a
                // variable's value at the start comes.
                if x.op != IR_KEEP && x.op != IR_GET {
                    for o in [x.a, x.b, x.c] {
                        if o.past == 0 { continue; }
                        let g = ctx.ir_values[the_value(o)];
                        if g.op == IR_GET && the_value(o) >= blk.first && !seen[g.index] { seen[g.index] = true; late[g.index] += (i - blk.first) * scale; }
                    }
                }
                i++;
            }
        }
        // Insertion sort, heaviest first; of variables alike, the one whose
        // value each block reads soonest first, so that one read later in
        // its blocks takes a slot, its load issued before it is needed
        // (ChaCha20's block: a quarter round's c, read after d is computed,
        // as clang spills x8 and x10, where x15, its d, read by the quarter
        // round just after the one that stores it, put the store and the
        // load on the round's longest path).
        var p = 1;
        while p < count {
            var q = p;
            while q > 0 && (weight[order[q - 1]] < weight[order[q]] || (weight[order[q - 1]] == weight[order[q]] && late[order[q - 1]] > late[order[q]])) { let t = order[q]; order[q] = order[q - 1]; order[q - 1] = t; q--; }
            p++;
        }
    }
    // The hoisted constants last, in order: every other variable's register
    // is the one it had without them.
    var moved: i64[>..<] = [];
    for pass in 2 {
        for o in order {
            let v = fv0 + o;
            if v >= 0 && v < ctx.ir_vars.len && ctx.ir_vars[v].hoisted == (pass == 1) { moved.push(o); }
        }
    }
    for q in 0..order.len { if q < moved.len { order[q] = moved[q]; } }
    // B2.5: where in each block each variable's kept value is computed
    // (def_at, -1 where the block keeps none), and where the block last reads
    // its value at the start (read_at), by the lowering's order of values; a
    // variable whose kept value is another's value at the start (a copy)
    // shares that one's register freely (copy_of).
    let nblocks = ctx.ir_blocks.len - fb;
    var def_at: i64[>..<] = [];
    var read_at: i64[>..<] = [];
    var copy_of: i64[>..<] = [];
    for z in 0..(nblocks * count) { def_at.push(-1); read_at.push(-1); copy_of.push(-1); }
    if now.asm_x & 2 == 0 {
        for b in fb..ctx.ir_blocks.len {
            let blk = ctx.ir_blocks[b];
            if !blk.reached || blk.first < 0 { continue; }
            let row = (b - fb) * count;
            var i = blk.first;
            while i <= blk.last {
                let x = ctx.ir_values[i];
                if x.op == IR_KEEP && i < blk.last {
                    var y = ctx.ir_values[the_value(x.a)];
                    def_at[row + x.index] = the_value(x.a);
                    // A conversion keeps the low bits both read; so does a
                    // sum with 0, which the optimizer folds (a count, n - 0).
                    var steps = 0;
                    while steps < 4 && (y.op == IR_CONVERT || ((y.op == IR_ADD || y.op == IR_SUB || y.op == IR_OR || y.op == IR_XOR) && y.b.past > 0 && ctx.ir_values[the_value(y.b)].op == IR_CONST && ctx.ir_values[the_value(y.b)].constant == 0)) { y = ctx.ir_values[the_value(y.a)]; steps++; }
                    if y.op == IR_GET { copy_of[row + x.index] = y.index; }
                }
                for o in [x.a, x.b, x.c] {
                    if o.past == 0 { continue; }
                    let g = ctx.ir_values[the_value(o)];
                    // A copy's read is its own: the register holds both.
                    if g.op == IR_GET && !(x.op == IR_KEEP && i < blk.last) { read_at[row + g.index] = i; }
                    if g.op == IR_GET && x.op == IR_KEEP && i < blk.last { if read_at[row + g.index] < blk.last { read_at[row + g.index] = blk.last; } }
                }
                i++;
            }
        }
    }
    for q in 0..count {
        let k = order[q];
        let v = now.flow_vars + k;
        var taken = 0;
        var soft = 0;
        var live = false;
        var prefer = 0;
        for b in fb..ctx.ir_blocks.len {
            if !ctx.ir_blocks[b].reached { continue; }
            let vin = live_into(b, v); let vout = live_out_of(b, v);
            if !vin && !vout { continue; }
            live = true;
            let row = (b - fb) * count;
            var j = 0;
            while j < count {
                let w = now.flow_vars + j;
                // A register argument whose variable lives in a slot is read
                // from its register in the entry block all the same (x86's
                // slot_held).
                let wx = ctx.ir_vars[w];
                if j != k && wx.register < 0 && wx.parameter >= 0 && wx.parameter < 6 && wx.stack_param < 0 && b == fb {
                    let vw = def_at[row + k] >= 0 && read_at[row + j] > def_at[row + k] && copy_of[row + k] != j;
                    if vw { soft |= 1 << argument_register(wx.parameter); }
                }
                if j != k && ctx.ir_vars[w].register >= 0 {
                    let both = (vin && live_into(b, w)) || (vout && live_out_of(b, w));
                    if both { taken |= 1 << ctx.ir_vars[w].register; }
                    // B2.5: one kept here while the other is still read here,
                    // after the kept value is computed: sharing a register,
                    // the kept value would be computed in another and moved
                    // at the block's end (tests/b5/crowded's roomy: its words
                    // loaded while s and n, in rdi and rsi, are still read).
                    let vw = def_at[row + k] >= 0 && read_at[row + j] > def_at[row + k] && copy_of[row + k] != j;
                    let wv = def_at[row + j] >= 0 && read_at[row + k] > def_at[row + j] && copy_of[row + j] != k;
                    if !both && (vw || wv) { soft |= 1 << ctx.ir_vars[w].register; }
                }
                j++;
            }
            let blk = ctx.ir_blocks[b];
            if vout && vs_has(blk.defs, v) {
                var i = blk.first;
                while i < blk.last {
                    let x = ctx.ir_values[i];
                    if x.op == IR_KEEP && now.flow_vars + x.index == v {
                        var y = ctx.ir_values[the_value(x.a)];
                        var depth = 0;
                        while y.op != IR_GET && y.a.past > 0 && depth < 4 { y = ctx.ir_values[the_value(y.a)]; depth++; }
                        if y.op == IR_GET && !live_out_of(b, now.flow_vars + y.index) && ctx.ir_vars[now.flow_vars + y.index].register >= 0 { prefer |= 1 << ctx.ir_vars[now.flow_vars + y.index].register; }
                    }
                    i++;
                }
            }
        }
        // An argument on the stack stays in its slot of the caller's frame,
        // read where it is read, as clang reads one: loaded on entry, the ten
        // arguments of calls' ten took two registers the callee saves more
        // than clang's code, which was 12% faster.
        if live && ctx.ir_vars[v].stack_param >= 0 { continue; }
        if live {
            let x = ctx.ir_vars[v];
            // The registers it may not take: rcx where a shift needs cl, those
            // the caller saves where it lives across a call, rax and rdx
            // where the function divides.
            var barred = 0;
            if cl { barred |= 1 << RCX; }
            if vs_has(across, v) { barred |= (1 << RAX) | (1 << RCX) | (1 << RDX) | (1 << RSI) | (1 << RDI) | (1 << R8) | (1 << R9) | (1 << R10) | (1 << R11); }
            if vs_has(divided, v) { barred |= (1 << RAX) | (1 << RDX); }
            var pick = -1;
            // The registers soft conflicts leave first, then any.
            for pass in 2 {
                if pick >= 0 { break; }
                let blocked = taken | barred | (if pass == 0 && x.parameter < 0 { soft } else { 0 });
                if pass == 1 && (soft == 0 || x.parameter >= 0) { break; }
                if x.parameter >= 0 && x.parameter < 6 {
                    let r = argument_register(x.parameter);
                    if blocked & (1 << r) == 0 { pick = r; }
                }
                if pick < 0 && x.returned && blocked & (1 << RAX) == 0 { pick = RAX; }
                if pick < 0 {
                    for r in [RAX, RCX, RDX, RSI, RDI, R8, R9, R10, R11, RBX, R12, R13, R14, R15, RBP] {
                        if (r != RBP || crowded) && prefer & (1 << r) != 0 && blocked & (1 << r) == 0 && pick < 0 { pick = r; }
                    }
                }
                if pick < 0 {
                    for r in [RDX, RSI, RDI, R8, R9, R10, R11, RCX, RAX, RBX, R12, R13, R14, R15, RBP] {
                        if (r != RBP || crowded) && blocked & (1 << r) == 0 { pick = r; break; }
                    }
                }
            }
            // Fewer registers for the variables where a block's values did not
            // fit beside them (flow_assemble's retries): a variable that would
            // take more than `flow_budget` registers among those live with it
            // goes to memory.
            if pick >= 0 && now.flow_budget < 14 + (if crowded { 1 } else { 0 }) {
                var n = 0;
                for r in 16 { if taken & (1 << r) != 0 { n++; } }
                if n >= now.flow_budget { pick = -1; }
            }
            if pick >= 0 { ctx.ir_vars[v].register = pick; }
            else if x.hoisted { flow_wide_drop(v); }
            else if x.stack_param < 0 {
                // A stack slot of its own (none is shared).
                ctx.ir_vars[v].slot = now.flow_slots;
                now.flow_slots++;
            }
        }
    }
    return true;
}
fn popcount(x: u64) -> i64 {
    var n = 0; var v = x;
    while v != 0 { v = v & (v - 1); n++; }
    return n;
}
// ---- B2.5: where each variable is at each block's edges ------------------------

// Where variable k (counted from now.flow_vars) is at the entry of block b:
// a register, or -1 for memory (its stack slot, or its argument's slot of
// the caller's frame). By default the variable's own register, or memory
// where it has none; ctx.flow_loc holds a block's own (LOC_DEFAULT where
// it has none), which flow_residency gives only to a block one other block
// alone reaches.
const LOC_DEFAULT = -3;
fn loc_default(k: i64) -> i64 { let r = ctx.ir_vars[now.flow_vars + k].register; return if r >= 0 { r } else { -1 }; }
fn loc_in(b: i64, k: i64) -> i64 {
    if ctx.flow_loc.len == 0 || b < now.flow_blocks { return loc_default(k); }
    let o = ctx.flow_loc[(b - now.flow_blocks) * (ctx.ir_vars.len - now.flow_vars) + k];
    return if o == LOC_DEFAULT { loc_default(k) } else { o };
}
// Where variable k is at the exit of block b, before its terminator: its
// one successor's entry where b alone reaches that successor (the moves at
// b's end make it so); else its own (a block a branch alone reaches makes
// its own entry at its start: loc_fixups).
fn loc_out(b: i64, k: i64) -> i64 {
    if ctx.flow_loc.len == 0 || b < now.flow_blocks { return loc_default(k); }
    let blk = ctx.ir_blocks[b];
    if blk.other >= 0 || blk.target < 0 || ctx.ir_blocks[blk.target].preds != 1 { return loc_default(k); }
    return loc_in(blk.target, k);
}
// Whether a variable at such a place is in memory: it has a slot (or an
// argument's slot) and no register there.
fn loc_memory(k: i64, loc: i64) -> bool {
    let x = ctx.ir_vars[now.flow_vars + k];
    return loc < 0 && (x.slot >= 0 || x.stack_param >= 0);
}
// The same for the block being worked on (now.cur_block), at its entry and
// at its exit: by default the variable's own.
fn entry_reg(k: i64) -> i64 { return if now.cur_block >= 0 { loc_in(now.cur_block, k) } else { loc_default(k) }; }
fn exit_reg(k: i64) -> i64 { return if now.cur_block >= 0 { loc_out(now.cur_block, k) } else { loc_default(k) }; }
fn entry_mem(k: i64) -> bool { return loc_memory(k, entry_reg(k)); }
fn exit_mem(k: i64) -> bool { return loc_memory(k, exit_reg(k)); }

// B2.5: where a crowded loop's variables are at its blocks' edges, as
// clang places them (ChaCha20's block): more of them live in the loop than
// the registers hold, the loop body is a chain of blocks (a quarter round
// each), and a variable in a stack slot is loaded and stored in each block
// that reads it (eight times a turn for two words). Instead:
//   - a register no variable has (rbp, which a slot's loads used) becomes
//     the register of the slot variable the loop reads most;
//   - each other slot variable the loop reads takes, over the run of the
//     loop's blocks from its first reader to its last, the register of a
//     variable no block of that run reads, which goes to a slot of its own
//     there (x10 takes x9's register from the third quarter round to the
//     fifth: one store and one load at each end, four a turn);
//   - a block a branch alone reaches where every register holds a
//     variable (the loop's exit, which loads the state's pointers) stores
//     one at its start, the one it reads last.
// A block's own places go in ctx.flow_loc (loc_in), at the entry of a block
// one other block alone reaches. False where the function is not one of
// those, or nothing changes; flow_assemble then lowers it again without.
fn flow_residency() -> bool {
    ctx.flow_loc.resize(0);
    if !now.flow_rbp || now.flow_slots == 0 || now.flow_calls > 0 || now.asm_x & 128 != 0 || now.flow_no_residency { return false; }
    // The function's marks as locals of their upto types: the indices from
    // them below need no check. A chosen variable or block is one past it,
    // 0 for none, as a Maybe's `past` (context.goose).
    let fo = now.flow_order; let fv = now.flow_vars; let fb = now.flow_blocks;
    // How many of the layout's blocks go to each block, and the loop's
    // header: one loop alone.
    for b in fb..ctx.ir_blocks.len { ctx.ir_blocks[b].preds = 0; }
    var header = -1;
    for q in fo..ctx.flow_order.len {
        let blk = ctx.ir_blocks[ctx.flow_order[q]];
        if blk.target >= 0 { ctx.ir_blocks[blk.target].preds += 1; }
        if blk.other >= 0 { ctx.ir_blocks[blk.other].preds += 1; }
        if blk.header { if header >= 0 { return false; } header = ctx.flow_order[q]; }
    }
    if header < 0 { return false; }
    let n = ctx.ir_vars.len - fv;
    let nb = ctx.ir_blocks.len - fb;
    for z in 0..(nb * n) { ctx.flow_loc.push(LOC_DEFAULT); }
    // How many of the loop's blocks read or keep each variable: a word the
    // rounds read (two blocks or more), not the count of turns (one).
    for v in fv..ctx.ir_vars.len {
        var reads = 0;
        for q in fo..ctx.flow_order.len {
            let b = ctx.flow_order[q];
            if ctx.ir_blocks[b].depth != 0 && block_touches(b, v - fv) { reads++; }
        }
        ctx.ir_vars[v].reads = if reads < 2 { 0 } else { reads };
    }
    // The free registers.
    var used = 0;
    for v in fv..ctx.ir_vars.len { let r = ctx.ir_vars[v].register; if r >= 0 { used |= 1 << r; } }
    var changed = false;
    for r in [RBP, RBX, R12, R13, R14, R15, R11, R10, R9, R8, RDI, RSI, RDX, RCX, RAX] {
        if used & (1 << r) != 0 || (r == RCX && now.asm_cl) { continue; }
        // The slot variable of a local the loop reads most.
        var best = 0 as VarEnd;
        for v in fv..ctx.ir_vars.len {
            let x = ctx.ir_vars[v];
            if x.register >= 0 || x.slot < 0 || x.parameter >= 0 || x.reads == 0 { continue; }
            if best == 0 || x.reads > ctx.ir_vars[best - 1].reads { best = (v + 1) as VarEnd; }
        }
        if best == 0 { break; }
        ctx.ir_vars[best - 1].register = r;
        used |= 1 << r;
        changed = true;
    }
    // Each other slot variable of a local the loop reads: a partner's
    // register over the run of blocks from its first reader to its last.
    var partnered = 0 as u64;
    for v in fv..ctx.ir_vars.len {
        let x = ctx.ir_vars[v];
        if x.register >= 0 || x.slot < 0 || x.parameter >= 0 || x.reads == 0 { continue; }
        let k = v - fv;
        // The run, in the layout's order: from the first block of the loop
        // that reads or keeps it, w0, to the last, before w_end.
        var w0 = 0; var w_end = 0 as OrderEnd;
        for q in fo..ctx.flow_order.len {
            let b = ctx.flow_order[q];
            if ctx.ir_blocks[b].depth == 0 { continue; }
            if block_touches(b, k) { if w_end == 0 { w0 = q; } w_end = (q + 1) as OrderEnd; }
        }
        // The entry, before the loop, is none of the run.
        if w_end == 0 || w0 <= fo { continue; }
        // A straight run: each block of it one other block alone reaches,
        // that block going on to it alone, and none outside the loop; so
        // not the loop's header, which its latch reaches too.
        var straight = true;
        for q in w0..w_end {
            let b = ctx.flow_order[q];
            let pb = ctx.ir_blocks[ctx.flow_order[q - 1]];
            if b == header || ctx.ir_blocks[b].depth == 0 || ctx.ir_blocks[b].preds != 1 || pb.target != b || pb.other >= 0 { straight = false; }
        }
        if !straight { continue; }
        // The partner: a variable in a register, live into every block of the
        // run, which no block of it reads, not partnered yet.
        var partner = 0 as VarEnd;
        for u in fv..ctx.ir_vars.len {
            let y = ctx.ir_vars[u];
            let j = u - fv;
            if u == v || y.register < 0 || y.parameter >= 0 || (j < 64 && (partnered >> j) & 1 != 0) { continue; }
            var ok = true;
            for q in w0..w_end {
                let b = ctx.flow_order[q];
                if !live_into(b, u) || block_touches(b, j) { ok = false; }
            }
            if ok { partner = (u + 1) as VarEnd; break; }
        }
        if partner == 0 { continue; }
        let p = partner - 1;
        let j = p - fv;
        let pr = ctx.ir_vars[p].register;
        if ctx.ir_vars[p].slot < 0 { ctx.ir_vars[p].slot = now.flow_slots; now.flow_slots++; }
        if j < 64 { partnered |= (1 as u64) << j; }
        for q in w0..w_end {
            let row = ((ctx.flow_order[q] as i64) - fb) * n;
            ctx.flow_loc[row + k] = pr;
            ctx.flow_loc[row + j] = -1;
        }
        changed = true;
    }
    // A block a branch alone reaches, outside the loop, where every register
    // holds a variable live into it: the one it reads last stores at its
    // start.
    var all = 0;
    for r in [RAX, RCX, RDX, RBX, RBP, RSI, RDI, R8, R9, R10, R11, R12, R13, R14, R15] { if !(r == RCX && now.asm_cl) { all |= 1 << r; } }
    for q in fo..ctx.flow_order.len {
        let b = ctx.flow_order[q];
        let blk = ctx.ir_blocks[b];
        if blk.depth > 0 || blk.preds != 1 { continue; }
        // Its one predecessor, which must branch: its place in the layout,
        // one past it.
        var pred = 0 as OrderEnd;
        for q2 in fo..ctx.flow_order.len { let c = ctx.ir_blocks[ctx.flow_order[q2]]; if c.target == b || c.other == b { pred = (q2 + 1) as OrderEnd; } }
        if pred == 0 || ctx.ir_blocks[ctx.flow_order[pred - 1]].other < 0 { continue; }
        var held = 0;
        for v in fv..ctx.ir_vars.len { let at = loc_in(b, v - fv); if live_into(b, v) && at >= 0 { held |= 1 << at; } }
        if held & all != all { continue; }
        // The variable whose first reader comes last.
        var victim = 0 as VarEnd; var latest = -1;
        for v in fv..ctx.ir_vars.len {
            let k = v - fv;
            if !live_into(b, v) || loc_in(b, k) < 0 { continue; }
            var first = blk.last + 1;
            var i = blk.first;
            while i <= blk.last {
                let x = ctx.ir_values[i];
                for o in [x.a, x.b, x.c] { if o.past > 0 && ctx.ir_values[the_value(o)].op == IR_GET && ctx.ir_values[the_value(o)].index == k && i < first { first = i; } }
                i++;
            }
            if first > latest { latest = first; victim = (v + 1) as VarEnd; }
        }
        if victim == 0 { continue; }
        let w = victim - 1;
        if ctx.ir_vars[w].slot < 0 { ctx.ir_vars[w].slot = now.flow_slots; now.flow_slots++; }
        ctx.flow_loc[((b as i64) - fb) * n + (w - fv)] = -1;
        changed = true;
    }
    if !changed { ctx.flow_loc.resize(0); }
    return changed;
}
// Whether block b reads variable k at its start or keeps a value of it.
fn block_touches(b: i64, k: i64) -> bool {
    let blk = ctx.ir_blocks[b];
    var i = blk.first;
    while i <= blk.last {
        let x = ctx.ir_values[i];
        if x.op == IR_KEEP && x.index == k { let y = ctx.ir_values[the_value(x.a)]; if !(y.op == IR_GET && y.index == k) { return true; } }
        if x.op != IR_KEEP {
            for o in [x.a, x.b, x.c] { if o.past > 0 && ctx.ir_values[the_value(o)].op == IR_GET && ctx.ir_values[the_value(o)].index == k { return true; } }
        }
        i++;
    }
    return false;
}

// Whether variable v lives in memory: in a slot of its own, or in its
// argument's slot of the caller's frame.
fn in_memory(v: i64) -> bool {
    let x = ctx.ir_vars[v];
    return x.register < 0 && (x.slot >= 0 || x.stack_param >= 0);
}

// ---- Development: the blocks and the variables' registers (--x=4) --------------

fn ir_op_name(op: i64) -> const u8[:] {
    let names = ["?", "param", "const", "add", "sub", "mul", "and", "or", "xor", "shl", "shr", "neg", "not", "convert", "return", "rotl", "rotr", "get", "keep", "eq", "ne", "lt", "le", "gt", "ge", "select", "branch", "jump", "call", "arg", "result", "udiv", "umod", "effect", "load", "mload", "mstore", "check", "frame"];
    if op >= 0 && op < names.len { return names[op]; }
    return "?";
}
fn flow_dump(stage: const u8[:]) {
    write_stderr(str("== ", stage, ": ", ctx.ir_vars.len - now.flow_vars, " variables, slots ", now.flow_slots, "\n"));
    let fv = now.flow_vars; let fo = now.flow_order;
    for v in fv..ctx.ir_vars.len {
        let x = ctx.ir_vars[v];
        write_stderr(str("  v", v - fv, ": bits ", x.bits, " param ", x.parameter, " reg ", x.register, " slot ", x.slot, "\n"));
    }
    for k in fo..ctx.flow_order.len {
        let b = ctx.flow_order[k];
        let blk = ctx.ir_blocks[b];
        write_stderr(str(" block ", b - now.flow_blocks, " -> ", if blk.target >= 0 { blk.target - now.flow_blocks } else { -1 }, " / ", if blk.other >= 0 { blk.other - now.flow_blocks } else { -1 }, if blk.header { " header" } else { "" }, " depth ", blk.depth, "\n"));
        var i = blk.first;
        while i <= blk.last {
            let x = ctx.ir_values[i];
            var line: u8[>..] = [];
            format(line, "   ", i, ": ", ir_op_name(x.op), " ", x.bits);
            if x.a.past > 0 { format(line, " a=", the_value(x.a)); }
            if x.b.past > 0 { format(line, " b=", the_value(x.b)); }
            if x.c.past > 0 { format(line, " c=", the_value(x.c)); }
            if x.op == IR_CONST { format(line, " #", x.constant); }
            if x.op == IR_GET || x.op == IR_KEEP || x.op == IR_LOAD || x.op == IR_ARG || x.op == IR_CALL { format(line, " v", x.index); }
            format(line, "\n");
            write_stderr(line);
            i++;
        }
    }
}
