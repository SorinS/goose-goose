// B2.4: goose-goose's own inlining. A call of a goose function that the C
// compilers inline into its caller, a static function called from one
// place or a small one, is lowered in place in an assembly caller, so that
// a call tree moving to assembly makes no call its C does not: the
// callee's parameters and locals become variables of the caller, its
// arguments are evaluated in order and converted to its parameters' types
// as c_call evaluates them, and each of its returns writes a variable of
// its result and goes on after the call. A callee whose body can end no
// block (no branch that is not a select, no loop, no call that is not such
// a callee in turn, no signed division) is "straight": it stays in its
// caller's block, which a call ends, so that the values around it need no
// variable to cross it.
//
// Whether the C compilers inline a callee (c_inlines) is estimated, not
// asked of them: no recursion, and one call site in the program (both
// inline a static function called once) or a body of at most
// C_INLINE_LIMIT nodes, counting each callee they inline in turn. The same
// estimate keeps in C a function whose caller in C would inline it
// (x86.goose's assemble_program): assembly cannot be inlined into C.

const C_INLINE_LIMIT = 320;
const INLINE_DEPTH = 8;

// An inlined call being lowered: the callee; its result's variable (-1 for
// none) and the block after the call, where its returns go; the block its
// last return left open (-1 for none), which goes on into the code after
// the call where no other return jumps there; and the caller's own result,
// restored after it.
struct FlowInline {
    spec: SpecId,
    result: i64 = -1,
    join: i64 = -1,
    pending: i64 = -1,
    bits: i64 = 0,
    signed: bool = false,
    boolean: bool = false,
    void: bool = false,
    result_struct: MaybeType = MaybeType {},
    hidden: i64 = -1,
    slice: bool = false,
    stacked: bool = false,
    result_header: i64 = -1,
    result_stack: i64 = -1,
    result_len: i64 = -1,
}

// ---- What the C compilers inline ------------------------------------------

// The call sites of each specialization in the program: in the functions'
// bodies and in the globals' initializers (counted once, when first asked).
recursive fn count_sites(part: MaybeNode) {
    if part.past == 0 { return; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_FUNCTION { return; }
    if x.tag == N_CALL && x.builtin == 0 && x.callee.past > 0 { ctx.spec_sites[the_spec(x.callee)] += 1; }
    count_sites(x.a); count_sites(x.b); count_sites(x.c);
    var e = x.first.past;
    while e > 0 { count_sites(some_node(ctx.edges[e - 1].value)); e = ctx.edges[e - 1].next.past; }
}
// The tables of every specialization, filled once before any is lowered
// (assemble_program; its searches shrink the reach tables, so it is a
// statement of its own, and what reads the tables shrinks nothing): its call
// sites, whether it can call itself, and the memos below.
fn spec_prepare() {
    ctx.spec_sites.resize(0); ctx.spec_est.resize(0); ctx.spec_recursive.resize(0); ctx.spec_shape.resize(0); ctx.spec_straight.resize(0);
    for spec in ctx.specializations {
        ctx.spec_sites.push(0); ctx.spec_est.push(-1); ctx.spec_recursive.push(0); ctx.spec_shape.push(-1); ctx.spec_straight.push(-1);
    }
    for spec in ctx.specializations { count_sites(spec.body); }
    for n in ctx.global_order { count_sites(some_node(n)); }
    for spec, i in ctx.specializations {
        let id = i as SpecId;
        ctx.reach_seen.resize(0);
        ctx.reach_seen.resize(ctx.specializations.len, false);
        ctx.reach_work.resize(0);
        ctx.reach_calls.resize(0);
        calls_of(spec.body);
        for c in ctx.reach_calls { if !ctx.reach_seen[c] { ctx.reach_seen[c] = true; ctx.reach_work.push(c); } }
        var found = false;
        while ctx.reach_work.len > 0 && !found {
            let w = ctx.reach_work.pop();
            if w == id { found = true; break; }
            ctx.reach_calls.resize(0);
            calls_of(ctx.specializations[w].body);
            for c in ctx.reach_calls { if !ctx.reach_seen[c] { ctx.reach_seen[c] = true; ctx.reach_work.push(c); } }
        }
        if found { ctx.spec_recursive[id] = 1; }
    }
}
fn call_sites(id: SpecId) -> i64 { return ctx.spec_sites[id]; }
// Whether a function can call itself, directly or through others.
fn recursive_spec(id: SpecId) -> bool { return ctx.spec_recursive[id] == 1; }
// A body's size as the C compilers would see it after their inlining: its
// nodes, and for each call the callee's size where they inline it, four
// where they do not.
recursive fn estimate_nodes(part: MaybeNode) -> i64 {
    if part.past == 0 { return 0; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_FUNCTION { return 0; }
    var n = 1;
    if x.tag == N_CALL && x.builtin == 0 && x.callee.past > 0 {
        let h = the_spec(x.callee);
        n += if c_inlines(h) { estimate(h) } else { 4 };
    }
    n += estimate_nodes(x.a) + estimate_nodes(x.b) + estimate_nodes(x.c);
    var e = x.first.past;
    while e > 0 { n += estimate_nodes(some_node(ctx.edges[e - 1].value)); e = ctx.edges[e - 1].next.past; }
    return n;
}
recursive fn estimate(id: SpecId) -> i64 {
    let known = ctx.spec_est[id];
    if known >= 0 { return known; }
    // A cycle the recursion test has not ruled out: as big as can be.
    if known == -2 { return 1000000; }
    ctx.spec_est[id] = -2;
    let n = estimate_nodes(ctx.specializations[id].body);
    ctx.spec_est[id] = n;
    return n;
}
// Whether the C compilers inline a call of function id (a goose function
// with a body, not nested, not foreign, not recursive): called once, or
// small after their own inlining.
recursive fn c_inlines(id: SpecId) -> bool {
    let spec = ctx.specializations[id];
    let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    if decl.flags & 6 != 0 || spec.body.past == 0 { return false; }
    if symbol_function(spec.symbol).past > 0 && !now.flow_all { return false; }
    if recursive_spec(id) && tre_body(spec.body, id) <= 0 { return false; }
    if call_sites(id) <= 1 { return true; }
    return estimate(id) <= C_INLINE_LIMIT;
}
// B2.4: a recursive function whose recursive calls are where the C
// compilers' tail-recursion elimination makes them a loop (`return f(...)`,
// or `return f(...) op e` with op one of + * & | ^, an accumulator, the
// other operand what it may be; a function of no result's last statement),
// a call of another recursive function in such a place too (they inline
// the one into the other first: mutual recursion), is one they inline as
// any other once it is a loop. Timed with the recursion a call in the
// assembly: tests/b5/memcalls' sums 2.2 times clang's code, fills 1.5
// times clang's and 1.17 times GCC's; tests/b5/tails' via, wide32 and ten
// 1.27 to 2.06 times clang's and GCC's, flag_of 1.07 and 1.34 times,
// parity (is_even and is_odd) 1.07 times GCC's; tests/b5/inline's fibs
// (fib(n - 1) + fib(n - 2)) 1.12 times GCC's. The number of such calls in
// part, or -1 where a call of a recursive function is anywhere else.
recursive fn tre_calls(part: MaybeNode, id: SpecId) -> i64 {
    if part.past == 0 { return 0; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_FUNCTION { return 0; }
    if x.tag == N_RETURN && child_count(the_node(part)) == 1 {
        let r = tre_strip(the_node(first_child(the_node(part))));
        if tre_self(r, id) { return tre_join(1, tre_arguments(r, id)); }
        let y = ctx.nodes[r];
        if y.tag == N_BINARY && y.a.past > 0 && y.b.past > 0 {
            let op = ctx.tokens[y.token].text;
            if op == "+" || op == "*" || op == "&" || op == "|" || op == "^" {
                let a = tre_strip(the_node(y.a)); let b = tre_strip(the_node(y.b));
                if tre_self(b, id) { return tre_join(tre_join(1, tre_arguments(b, id)), tre_other(y.a, id)); }
                if tre_self(a, id) { return tre_join(tre_join(1, tre_arguments(a, id)), tre_other(y.b, id)); }
            }
        }
    }
    if x.tag == N_CALL && x.builtin == 0 && x.callee.past > 0 {
        let c = the_spec(x.callee);
        if c == id || recursive_spec(c) { return -1; }
    }
    var n = tre_join(tre_join(tre_calls(x.a, id), tre_calls(x.b, id)), tre_calls(x.c, id));
    var e = x.first.past;
    while e > 0 { n = tre_join(n, tre_calls(some_node(ctx.edges[e - 1].value), id)); e = ctx.edges[e - 1].next.past; }
    return n;
}
// A body's calls as tre_calls counts them, its last statement a call of
// the function (a function of no result) one more such call.
fn tre_body(body: MaybeNode, id: SpecId) -> i64 {
    if body.past == 0 { return 0; }
    let x = ctx.nodes[the_node(body)];
    if x.tag != N_BLOCK { return tre_calls(body, id); }
    var n = 0;
    var e = x.first.past;
    while e > 0 {
        let st = ctx.edges[e - 1].value;
        let next = ctx.edges[e - 1].next.past;
        let y = ctx.nodes[st];
        if next == 0 && y.tag == N_EXPR_STMT && y.a.past > 0 && tre_self(tre_strip(the_node(y.a)), id) {
            n = tre_join(n, tre_join(1, tre_arguments(tre_strip(the_node(y.a)), id)));
        } else { n = tre_join(n, tre_calls(some_node(st), id)); }
        e = next;
    }
    return n;
}
fn tre_join(a: i64, b: i64) -> i64 { if a < 0 || b < 0 { return -1; } return a + b; }
fn tre_strip(n: NodeId) -> NodeId {
    var r = n;
    while ctx.nodes[r].tag == N_UNARY && ctx.nodes[r].a.past > 0 && ctx.tokens[ctx.nodes[r].token].text == "(" { r = the_node(ctx.nodes[r].a); }
    return r;
}
// A call of the function, or of another recursive one.
fn tre_self(n: NodeId, id: SpecId) -> bool {
    let y = ctx.nodes[n];
    if y.tag != N_CALL || y.builtin != 0 || y.callee.past == 0 { return false; }
    let c = the_spec(y.callee);
    return c == id || recursive_spec(c);
}
// An accumulator's other operand: its recursive calls are calls (fib's
// first), the rest as anywhere.
recursive fn tre_other(part: MaybeNode, id: SpecId) -> i64 {
    let k = tre_calls(part, id);
    return if k < 0 { 0 } else { k };
}
// The calls in a call's arguments.
recursive fn tre_arguments(n: NodeId, id: SpecId) -> i64 {
    var k = 0;
    var e = ctx.nodes[n].first.past;
    while e > 0 { k = tre_join(k, tre_calls(some_node(ctx.edges[e - 1].value), id)); e = ctx.edges[e - 1].next.past; }
    return k;
}

// ---- What goose-goose inlines ---------------------------------------------

// Whether function id's parameters, result and locals are of the kinds an
// inlined body takes: integers, booleans, references to laid-out arrays and
// structs, slices of scalars, flat structs; a scalar result or none.
fn inline_shape(id: SpecId) -> bool {
    if ctx.spec_shape[id] >= 0 { return ctx.spec_shape[id] == 1; }
    ctx.spec_shape[id] = 0;
    let spec = ctx.specializations[id];
    let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    if decl.flags & 6 != 0 || spec.body.past == 0 || spec.result.past == 0 { return false; }
    if symbol_function(spec.symbol).past > 0 && !now.flow_all { return false; }
    let result = the_type(spec.result);
    // B3, --all: a slice result, so a capturing nested function that
    // returns one can be inlined into its parent.
    let slice_result = now.flow_all && mem_kind(result) == MEM_SLICE;
    if (flow_bits(result) == 0 && ctx.types[result].kind != T_VOID && !slice_result) || ctx.types[result].size_class != 0 { return false; }
    let body = ctx.nodes[the_node(spec.body)];
    if body.tag != N_BLOCK || (body.a.past > 0 && ctx.nodes[the_node(body.a)].tag == N_RETURN) { return false; }
    var e = ctx.nodes[spec.parameters].first.past;
    while e > 0 {
        let symbol = ctx.nodes[ctx.edges[e - 1].value].symbol;
        if symbol.past == 0 { return false; }
        let ty = symbol_type(the_symbol(symbol));
        if flow_bits(ty) == 0 && mem_kind(ty) == MEM_NONE { return false; }
        e = ctx.edges[e - 1].next.past;
    }
    for s in ctx.symbols {
        if s.scope == 0 || ctx.scopes[s.scope].function != some_spec(id) { continue; }
        if s.kind == 3 { continue; }
        if s.ty.past == 0 { return false; }
        let st = the_type(s.ty);
        if s.kind == 4 && (ctx.types[st].kind == T_STRUCT || ctx.types[st].kind == T_ARRAY) { continue; }
        if s.kind != 2 || (flow_bits(st) == 0 && mem_kind(st) == MEM_NONE && !mem_local_array(st) && !mem_laid_struct(st) && !(now.flow_all && mem_local_stacked(st))) { return false; }
    }
    ctx.spec_shape[id] = 1;
    return true;
}
// Whether an expression ends no block when it is lowered: a select is no
// branch, a straight callee's call stays in the block; a branch, a loop, a
// call of anything else, a signed division (the runtime's helper) and a
// short-circuit operand that may call or panic each end it.
recursive fn straight_expression(part: MaybeNode) -> bool {
    if part.past == 0 { return true; }
    let n = the_node(part);
    let x = ctx.nodes[n];
    if x.tag == N_FUNCTION { return true; }
    if x.tag == N_BLOCK || x.tag == N_WHILE || x.tag == N_LOOP || x.tag == N_FOR || x.tag == N_EARLY || x.tag == N_RETURN || x.tag == N_BREAK || x.tag == N_CONTINUE || x.tag == N_MATCH { return false; }
    if x.tag == N_IF && !flow_selectable(n) { return false; }
    if x.tag == N_CALL {
        if x.builtin != 0 || x.callee.past == 0 || !inline_straight(the_spec(x.callee)) { return false; }
    }
    // B3, --all: a float value is made by the runtime's helpers, which end the block.
    if now.flow_all && x.ty.past > 0 && ctx.types[the_type(x.ty)].kind == T_FLOAT { return false; }
    if x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 {
        let op = ctx.tokens[x.token].text;
        if (op == "&&" || op == "||") && flow_effects(x.b) { return false; }
        if x.ty.past > 0 && flow_signed_division(n) { return false; }
        if flow_slice_compare(n) { return false; }
    }
    if !straight_expression(x.a) || !straight_expression(x.b) || !straight_expression(x.c) { return false; }
    var e = x.first.past;
    while e > 0 { if !straight_expression(some_node(ctx.edges[e - 1].value)) { return false; } e = ctx.edges[e - 1].next.past; }
    return true;
}
// Whether a body's statements end no block: bindings, assignments and
// expressions that do not, and a return only as its last statement.
fn straight_body(body: NodeId) -> bool {
    let x = ctx.nodes[body];
    if x.tag != N_BLOCK { return false; }
    var e = x.first.past;
    while e > 0 {
        let s = ctx.edges[e - 1].value;
        let last = ctx.edges[e - 1].next.past == 0 && x.a.past == 0;
        let y = ctx.nodes[s];
        if y.tag == N_BIND {
            if y.b.past == 0 || child_count(the_node(y.b)) != 1 { return false; }
            if !straight_expression(first_child(the_node(y.b))) { return false; }
        } else if y.tag == N_ASSIGN {
            if !straight_expression(y.a) || !straight_expression(y.b) { return false; }
        } else if y.tag == N_EXPR_STMT {
            if y.a.past == 0 { e = ctx.edges[e - 1].next.past; continue; }
            let inner = ctx.nodes[the_node(y.a)];
            if inner.tag == N_RETURN {
                if !last { return false; }
                if inner.a.past > 0 { return false; }
                var c = inner.first.past;
                while c > 0 { if !straight_expression(some_node(ctx.edges[c - 1].value)) { return false; } c = ctx.edges[c - 1].next.past; }
            } else if !straight_expression(y.a) { return false; }
        } else { return false; }
        e = ctx.edges[e - 1].next.past;
    }
    return straight_expression(x.a);
}
recursive fn inline_straight(id: SpecId) -> bool {
    if now.flow_split { return false; }
    if ctx.spec_straight[id] >= 0 { return ctx.spec_straight[id] == 1; }
    // In progress (a cycle): not straight.
    ctx.spec_straight[id] = 0;
    let ok = !recursive_spec(id) && c_inlines(id) && inline_shape(id) && straight_body(the_node(ctx.specializations[id].body));
    ctx.spec_straight[id] = if ok { 1 } else { 0 };
    return ok;
}
// Whether the call of function id being lowered is inlined: the C inlines
// it, its kinds are taken, and the inlining is not too deep or round.
fn flow_inlinable(id: SpecId) -> bool {
    if ctx.flow_inlines.len >= INLINE_DEPTH || some_spec(id).past == now.flow_spec.past { return false; }
    for f in ctx.flow_inlines { if f.spec == id { return false; } }
    // B3, --all: a capturing nested function cannot be called, so it is
    // inlined even where the C compilers would leave the call.
    if now.flow_all && symbol_function(ctx.specializations[id].symbol).past > 0 && nested_captures(id) {
        return !recursive_spec(id) && inline_shape(id);
    }
    // B3, --all: after a lowering that took more variables than the
    // function may have, a callee with branches is called, not inlined.
    // A straight callee stays inlined: a call of one is not made.
    if now.flow_all && now.flow_call_branchy && !inline_straight(id) { return false; }
    return !recursive_spec(id) && c_inlines(id) && inline_shape(id);
}

// ---- The arguments ----------------------------------------------------------

// The address an argument for a reference parameter gives: a reference's
// pointer, a local array's frame address, a place's address. A local array
// kept in variables (MEM_ELEMS) has none: pushed as such, for an inlined
// callee to read its variables; for a call it goes to memory (the lowering
// starts again).
recursive fn flow_address_of(n: NodeId, inline: bool) -> FlowCarry {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return flow_address_of(the_node(x.a), inline); }
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "&" { return flow_address_of(the_node(x.a), inline); }
    if x.tag == N_NAME && x.symbol.past > 0 {
        let view = flow_view_of(the_symbol(x.symbol));
        if view.kind == MEM_REF && view.variable >= 0 { return FlowCarry { variable: -2, value: flow_read(view.variable) }; }
        if view.kind == MEM_LOCAL { return FlowCarry { variable: -2, value: mem_frame(view.frame) }; }
        if view.kind == MEM_ELEMS {
            if inline { return FlowCarry { variable: -3, value: flow_name_index(the_symbol(x.symbol)) }; }
            flow_sroa_fail(view.root); return FlowCarry { variable: -4 };
        }
        // B3: a flat struct local kept as a variable for each field has no
        // address; it goes to the frame, as a local array in variables does.
        if mem_field_variable(the_symbol(x.symbol), 0) >= 0 {
            flow_sroa_fail(some_symbol(the_symbol(x.symbol)));
            return FlowCarry { variable: -4 };
        }
        // A global variable (B3, --all): gg_globals at its offset.
        if now.flow_all && view.variable < 0 && global_variable(the_symbol(x.symbol)) { return FlowCarry { variable: -2, value: mem_global(global_offset(the_symbol(x.symbol))) }; }
        // B3, --all: a scalar local or parameter kept in a register has no
        // address; it goes to the frame, and the function is lowered again.
        if now.flow_all && flow_variable_of(the_symbol(x.symbol)) >= 0 && mem_bits(symbol_type(the_symbol(x.symbol))) > 0 {
            flow_sroa_fail(some_symbol(the_symbol(x.symbol)));
            return FlowCarry { variable: -4 };
        }
        return FlowCarry { variable: -4 };
    }
    if x.tag == N_MEMBER || x.tag == N_INDEX {
        let p = mem_place(n);
        if !p.ok || now.flow_failed { return FlowCarry { variable: -4 }; }
        return FlowCarry { variable: -2, value: mem_address(p) };
    }
    return FlowCarry { variable: -4 };
}
// The index of a symbol's FlowName, the latest.
fn flow_name_index(symbol: SymbolId) -> i64 {
    var i = ctx.flow_names.len;
    while i > now.flow_names { i--; if ctx.flow_names[i].symbol == symbol { return i; } }
    return -1;
}
// A value pushed as an argument: kept in a hidden variable across the block
// ends of the arguments after it (`later`), else as it is.
fn flow_push_value(v: ValueId, later: bool) {
    if later { ctx.flow_carries.push(flow_carry(v)); }
    else { ctx.flow_carries.push(FlowCarry { variable: -2, value: v }); }
}
// The argument n for a parameter of type `expected`, as c_call converts it,
// pushed on ctx.flow_carries: a scalar's value; a reference's address; a
// slice's data and length (an array's, viewed); a struct's fields. False
// where it is not one the lowering takes.
recursive fn flow_push_argument(n: NodeId, expected: TypeId, later: bool, inline: bool) -> bool {
    let kind = mem_kind(expected);
    if kind == MEM_NONE {
        if flow_bits(expected) == 0 { return false; }
        let v = flow_expression(n);
        if v.past == 0 || now.flow_failed || !flow_open() { return false; }
        var w = the_value(v);
        if flow_boolean(expected) { if !ctx.ir_values[w].boolean { return false; } }
        else {
            if ctx.ir_values[w].boolean { return false; }
            w = ir_convert(w, expected);
        }
        flow_push_value(w, later);
        return true;
    }
    if kind == MEM_REF {
        if now.flow_all && mem_fat_ref(expected) {
            let held = mem_stacked_of(n);
            if !held.ok || now.flow_failed || !flow_open() { return false; }
            flow_push_value(the_value(held.header), later);
            flow_push_value(mem_stack_word(held), later);
            return true;
        }
        let a = flow_address_of(n, inline);
        if a.variable == -4 || now.flow_failed || !flow_open() { return false; }
        if a.variable == -3 { ctx.flow_carries.push(a); return true; }
        flow_push_value(a.value as ValueId, later);
        return true;
    }
    if kind == MEM_SLICE {
        let s = mem_slice_of(n);
        if !s.ok || now.flow_failed || !flow_open() { return false; }
        flow_push_value(the_value(s.data), later);
        flow_push_value(the_value(s.len), later);
        return true;
    }
    if kind == MEM_STRUCT {
        if now.flow_all && !mem_flat(expected) {
            let words = mem_eightbytes(expected);
            let tmp = flow_frame_area(words * 8);
            if !mem_store_init(n, expected, tmp, 0) || now.flow_failed || !flow_open() { return false; }
            for w in words {
                let v = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(tmp)), disp: w * 8, ty: some_type(integer_type(8, false)) }, false);
                flow_push_value(v, later);
            }
            return true;
        }
        let mark = ctx.flow_struct_values.len;
        if !mem_struct_fields(n, expected) || now.flow_failed || !flow_open() { return false; }
        // The fields kept apart, then pushed in order.
        let count = ctx.flow_struct_values.len - mark;
        for k in 0..count { flow_push_value(ctx.flow_struct_values[mark + k], later); }
        ctx.flow_struct_values.resize(mark);
        return true;
    }
    return false;
}
// The value of a pushed argument, in the block that goes on now.
fn flow_pulled(c: FlowCarry) -> ValueId {
    if c.variable == -2 { return c.value as ValueId; }
    return flow_uncarry(c);
}

// ---- The inlined body ---------------------------------------------------------

// The call n of function id, lowered in place: its arguments, its
// parameters written from them, its body, its result. Its value, or none
// for one of no result.
recursive fn flow_inline(n: NodeId, id: SpecId, statement: bool) -> MaybeValue {
    let x = ctx.nodes[n];
    let spec = ctx.specializations[id];
    let rt = the_type(spec.result);
    let void = ctx.types[rt].kind == T_VOID;
    let slice = now.flow_all && mem_kind(rt) == MEM_SLICE;
    if void && !statement { flow_fail(); return MaybeValue {}; }
    let straight = inline_straight(id);
    now.flow_new = true;
    // A parameter or result of 8 or 16 bits (the eligibility rule's).
    if ir_bits(rt) == 8 || ir_bits(rt) == 16 { now.flow_narrow_inline = true; }
    var q = ctx.nodes[spec.parameters].first.past;
    while q > 0 {
        let b = ir_bits(symbol_type(the_symbol(ctx.nodes[ctx.edges[q - 1].value].symbol)));
        if b == 8 || b == 16 { now.flow_narrow_inline = true; }
        q = ctx.edges[q - 1].next.past;
    }
    let mark = ctx.flow_carries.len;
    var e = x.first.past; var p = ctx.nodes[spec.parameters].first.past;
    while e > 0 && p > 0 {
        let expected = symbol_type(the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol));
        let arg = ctx.edges[e - 1].value;
        let next = ctx.edges[e - 1].next.past;
        var later = false;
        var f = next;
        while f > 0 { if flow_has_call(some_node(ctx.edges[f - 1].value)) { later = true; } f = ctx.edges[f - 1].next.past; }
        if !flow_push_argument(arg, expected, later, true) { flow_fail(); return MaybeValue {}; }
        e = next; p = ctx.edges[p - 1].next.past;
    }
    if e > 0 || p > 0 { flow_fail(); return MaybeValue {}; }
    let before = now.flow_block;
    flow_mark_assigned(spec.body);
    // The parameters, in order, from the arguments.
    var k = mark;
    p = ctx.nodes[spec.parameters].first.past;
    while p > 0 {
        let psym = the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol);
        let ty = symbol_type(psym);
        let kind = mem_kind(ty);
        if kind == MEM_NONE {
            let w = flow_pulled(ctx.flow_carries[k]); k++;
            // A parameter nothing assigns, of a constant argument: that
            // constant wherever it is read (the loads of the callee's
            // places then have constant indices).
            if !flow_is_assigned(psym) && ctx.ir_values[w].op == IR_CONST {
                ctx.flow_names.push(FlowName { symbol: psym, variable: -1, kind: FLOW_CONSTANT, constant: ctx.ir_values[w].constant });
            } else {
                let v = flow_new_variable(some_symbol(psym), ty);
                if flow_is_assigned(psym) { ctx.ir_vars[v].assigned = true; }
                flow_name(psym, v);
                flow_write(v, w);
            }
        } else if kind == MEM_REF {
            let c = ctx.flow_carries[k]; k++;
            if c.variable == -3 {
                // A local array kept in variables: the callee's name for it.
                var alias = ctx.flow_names[c.value];
                alias.symbol = psym;
                ctx.flow_names.push(alias);
            } else if now.flow_all && mem_fat_ref(ty) {
                let h = flow_hidden(64, false); let s = flow_hidden(64, false);
                flow_write(h, flow_pulled(c));
                flow_write(s, flow_pulled(ctx.flow_carries[k])); k++;
                ctx.flow_names.push(FlowName { symbol: psym, variable: h, len_var: s, kind: MEM_REF });
            } else {
                let h = flow_hidden(64, false);
                flow_write(h, flow_pulled(c));
                ctx.flow_names.push(FlowName { symbol: psym, variable: h, kind: MEM_REF });
            }
        } else if kind == MEM_SLICE {
            let d = flow_hidden(64, false); let l = flow_hidden(64, true);
            flow_write(d, flow_pulled(ctx.flow_carries[k])); flow_write(l, flow_pulled(ctx.flow_carries[k + 1])); k += 2;
            ctx.flow_names.push(FlowName { symbol: psym, variable: d, len_var: l, kind: MEM_SLICE });
        } else if now.flow_all && kind == MEM_STRUCT && !mem_flat(ty) {
            let words = mem_eightbytes(ty);
            let tmp = flow_frame_area(words * 8);
            for w in words {
                mem_store(FlowPlace { ok: true, base: some_value(mem_frame(tmp)), disp: w * 8, ty: some_type(integer_type(8, false)) }, flow_pulled(ctx.flow_carries[k]));
                k++;
            }
            ctx.flow_names.push(FlowName { symbol: psym, variable: -1, kind: MEM_LOCAL, frame: tmp });
        } else {
            mem_struct_variables(psym, ty);
            var off = 0;
            var g = ctx.types[ty].first.past;
            while g > 0 {
                flow_write(mem_field_variable(psym, off), flow_pulled(ctx.flow_carries[k])); k++;
                off += ctx.types[ctx.fielddefs[g - 1].ty].bytes;
                g = ctx.fielddefs[g - 1].next.past;
            }
        }
        p = ctx.edges[p - 1].next.past;
    }
    ctx.flow_carries.resize(mark);
    if now.flow_failed || !flow_open() { return MaybeValue {}; }
    var result = -1;
    var result_len = -1;
    if slice {
        result = flow_hidden(64, false);
        result_len = flow_hidden(64, true);
    } else if !void {
        result = flow_hidden(flow_bits(rt), flow_signed(rt));
        ctx.ir_vars[result].boolean = flow_boolean(rt);
    }
    let depth = ctx.flow_inlines.len;
    ctx.flow_inlines.push(FlowInline { spec: id, result: result, join: flow_new_block(), bits: now.flow_result_bits, signed: now.flow_result_signed, boolean: now.flow_result_boolean, void: now.flow_result_void, result_struct: now.flow_result_struct, hidden: now.flow_result_hidden, slice: now.flow_result_slice, stacked: now.flow_result_stacked, result_header: now.flow_result_header, result_stack: now.flow_result_stack, result_len: result_len });
    now.flow_result_bits = flow_bits(rt); now.flow_result_signed = flow_signed(rt); now.flow_result_boolean = flow_boolean(rt);
    now.flow_result_void = void; now.flow_result_struct = MaybeType {}; now.flow_result_hidden = -1;
    // The callee's result, not the caller's: a slice caller would otherwise
    // lower a scalar callee's `return` as a slice, and a slice callee's
    // `return` is the callee's own.
    now.flow_result_slice = slice; now.flow_result_stacked = false; now.flow_result_header = -1; now.flow_result_stack = -1;
    let body = ctx.nodes[the_node(spec.body)];
    flow_into(the_node(spec.body), if body.a.past > 0 && !void { FLOW_RETURN } else { FLOW_DISCARD });
    let top = ctx.flow_inlines.len - 1;
    let frame = ctx.flow_inlines[top];
    let join = frame.join;
    if frame.pending >= 0 {
        // The last return's block goes on, into the join where another
        // return jumps there.
        now.flow_block = frame.pending;
        ctx.flow_inlines[top].pending = -1;
        if ctx.ir_blocks[join].refs > 0 { flow_jump(join); flow_start(join); }
    } else if flow_open() {
        if ctx.ir_blocks[join].refs > 0 { flow_jump(join); flow_start(join); }
    } else if ctx.ir_blocks[join].refs > 0 { flow_start(join); }
    ctx.flow_inlines.resize(depth);
    now.flow_result_bits = frame.bits; now.flow_result_signed = frame.signed; now.flow_result_boolean = frame.boolean;
    now.flow_result_void = frame.void; now.flow_result_struct = frame.result_struct; now.flow_result_hidden = frame.hidden;
    now.flow_result_slice = frame.slice; now.flow_result_stacked = frame.stacked; now.flow_result_header = frame.result_header; now.flow_result_stack = frame.result_stack;
    // A straight callee stayed in the block (flow_has_call counted on it).
    if straight && now.flow_block != before { flow_fail(); }
    if now.flow_failed || !flow_open() || void || (slice && statement) { return MaybeValue {}; }
    if slice { now.flow_inline_len = result_len; }
    return some_value(flow_read(result));
}
// A return in an inlined body: its value into the result's variable, and
// the block closed; it goes on into the join (flow_start, or the inlining's
// end), or is the code after the call itself where nothing else returns.
fn flow_inline_return(r: MaybeValue) {
    let k = ctx.flow_inlines.len - 1;
    let f = ctx.flow_inlines[k];
    if r.past > 0 && f.result >= 0 { flow_write(f.result, the_value(r)); }
    ctx.flow_inlines[k].pending = now.flow_block;
    now.flow_block = -1;
}
