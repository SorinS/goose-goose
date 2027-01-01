// B2.3: memory. A function flow.goose lowers may now take references to
// fixed arrays and to structs (a pointer), slices (a pointer and a length,
// as goose-goose's C passes a gg_slice), and structs of integers and
// booleans by value; read and write the elements of arrays and slices and
// the fields of structs, of every width; slice; and return a struct. Every
// layout is goose's C's: an array is its elements one after another, a
// struct its fields in order with no padding (#pragma pack(1)), a slice
// { void *data; int64_t len; }.
//
// An element or field is a place: a base pointer, a constant displacement,
// and an index scaled by the element's size. Reading one is IR_MLOAD, a
// value; writing one IR_MSTORE, and a bounds check IR_CHECK, each the
// operand of an IR_EFFECT root, as a division is. A load's `epoch` counts
// the stores of its block before it, so that the optimizer numbers alike
// only loads of one place between the same stores; every memory operation
// (and every division, which may panic too) has a `seq`, its place in the
// block's order, which the scheduler keeps (optimize.goose's
// scheduled_block): loads after the stores before them and before the ones
// after them, checks before the accesses they guard, and the panics in the
// order the C reaches them. An index is checked as the C's gg_index checks
// it: converted to int64_t as its type converts, compared with the length
// as unsigned 64-bit values, a panic with gg_fail's "array index out of
// bounds" where it is not below; a slice's bounds as gg_sub's ("slice out of
// bounds"). A struct value is a variable for each field (its scalars, in
// order); a struct argument of 16 bytes or fewer whose fields fall at their
// own alignment arrives in one or two registers, and such a result leaves in
// rax and rdx, its bytes in order; a larger struct result, or one with a
// field off its alignment, is written where the hidden pointer in rdi points
// (SysV's MEMORY class, as both C compilers pass goose's packed structs).

// A place's load, a store, a bounds check. A load or store: `a` the base
// pointer, `b` the index (none for a constant place), `constant` the
// displacement, `index` the scale; a store's value in `c`, its width in
// `bits`. A check: `a` the index, `b` the length, both 64-bit; `constant` 0
// where it panics on a >= b (an index), 1 on a > b (a slice's bound);
// `index` the runtime helper of its panic.
const IR_MLOAD = 35;
const IR_MSTORE = 36;
const IR_CHECK = 37;
// B2.4: the address of an area of the function's frame (a local array, a
// struct result's buffer): rsp plus its offset, `constant` the area's
// offset among the areas, which x86.goose places after the stack slots.
const IR_FRAME = 38;
// B3: the address of the C's gg_globals plus `constant` bytes (global_offset):
// a global variable's place is gg_globals at 0, its offset the
// displacement, so that every global of a block has one base (disjoint
// places, forwarding); its address, where a callee or a slice takes it,
// gg_globals at its offset. x86.goose addresses it `[rel gg_globals+n]`.
const IR_GLOBAL = 39;

// The kinds of a parameter's or local's type beyond integers and booleans.
const MEM_NONE = 0;
const MEM_REF = 1;
const MEM_SLICE = 2;
const MEM_STRUCT = 3;
// B2.4: a local array in the frame, a local array in variables (one for
// each element), and a name of a constant (FlowName kinds; no type's).
const MEM_LOCAL = 4;
const MEM_ELEMS = 5;
const FLOW_CONSTANT = 6;

// A place in memory: the base pointer's value, a displacement, an index
// value and its scale, and the type of what is there.
struct FlowPlace { ok: bool = false, base: MaybeValue = MaybeValue {}, disp: i64 = 0, index: MaybeValue = MaybeValue {}, scale: i64 = 1, ty: MaybeType = MaybeType {} }
// A slice's value: its data pointer and its length, 64-bit values.
struct FlowSlice { ok: bool = false, data: MaybeValue = MaybeValue {}, len: MaybeValue = MaybeValue {} }
// A struct value's scalar fields, flattened: each one's offset, type and
// variable (a local's or a parameter's).
struct FlowField { symbol: SymbolId, offset: i64, ty: TypeId, variable: i64 }

// The width of an element or field type a load or store reads: an integer
// of 1, 2, 4 or 8 bytes, or a boolean (a byte); 0 for any other.
fn mem_bits(ty: TypeId) -> i64 {
    if ctx.types[ty].kind == T_BOOL { return 8; }
    return ir_bits(ty);
}
// Whether goose's C lays a type out in exactly its `bytes`, so that the
// offsets added up from them are the C's: integers and booleans, a fixed
// array of such elements with at least one (goose's C gives an empty array
// one element), a struct (no root struct) of such fields with at least one,
// and as fields, references to them and slices.
recursive fn mem_laid_out(ty: TypeId, depth: i64) -> bool {
    if depth > 8 { return false; }
    let t = ctx.types[ty];
    if mem_bits(ty) > 0 { return true; }
    if t.kind == T_ARRAY { return t.flags == 0 && t.count > 0 && t.size_class == 0 && mem_laid_out(the_type(t.element), depth + 1); }
    if t.kind == T_STRUCT {
        if t.size_class != 0 || t.first.past == 0 { return false; }
        var f = t.first.past;
        while f > 0 {
            let ft = ctx.fielddefs[f - 1].ty;
            let k = ctx.types[ft].kind;
            if !(k == T_REFERENCE && ctx.types[the_type(ctx.types[ft].element)].size_class == 0) && k != T_SLICE && !mem_laid_out(ft, depth + 1) { return false; }
            f = ctx.fielddefs[f - 1].next.past;
        }
        return true;
    }
    return false;
}
// Whether a struct's fields are all integers and booleans: one the backend
// keeps as a variable for each field.
fn mem_flat(ty: TypeId) -> bool {
    let t = ctx.types[ty];
    if t.kind != T_STRUCT || t.size_class != 0 || t.first.past == 0 { return false; }
    var f = t.first.past;
    while f > 0 {
        if mem_bits(ctx.fielddefs[f - 1].ty) == 0 { return false; }
        f = ctx.fielddefs[f - 1].next.past;
    }
    return true;
}
// The kind of a type a parameter or local may have.
fn mem_kind(ty: TypeId) -> i64 {
    let t = ctx.types[ty];
    if t.kind == T_REFERENCE {
        let e = the_type(t.element);
        let k = ctx.types[e].kind;
        if (k == T_ARRAY || k == T_STRUCT) && mem_laid_out(e, 0) { return MEM_REF; }
        return MEM_NONE;
    }
    if t.kind == T_SLICE && mem_bits(the_type(t.element)) > 0 { return MEM_SLICE; }
    if t.kind == T_STRUCT && mem_flat(ty) && mem_laid_out(ty, 0) { return MEM_STRUCT; }
    return MEM_NONE;
}
// B3: a struct goose's C lays out, flat or with an array field (arrays'
// Box): a local of one the lowering keeps in the frame.
fn mem_laid_struct(ty: TypeId) -> bool {
    return ctx.types[ty].kind == T_STRUCT && mem_laid_out(ty, 0);
}
// The byte offset of field f in its struct, as #pragma pack(1) lays it out.
fn mem_field_offset(owner: TypeId, f: FieldId) -> i64 {
    var off = 0;
    var g = ctx.types[owner].first.past;
    while g > 0 {
        if (g - 1) as FieldId == f { return off; }
        off += ctx.types[ctx.fielddefs[g - 1].ty].bytes;
        g = ctx.fielddefs[g - 1].next.past;
    }
    return -1;
}
// Whether a flat struct goes in registers (SysV's INTEGER class): 16 bytes
// or fewer, each field at a multiple of its own size.
fn mem_in_registers(ty: TypeId) -> bool {
    if ctx.types[ty].bytes > 16 { return false; }
    var off = 0;
    var f = ctx.types[ty].first.past;
    while f > 0 {
        let b = ctx.types[ctx.fielddefs[f - 1].ty].bytes;
        if off % b != 0 { return false; }
        off += b;
        f = ctx.fielddefs[f - 1].next.past;
    }
    return true;
}
// The eightbytes a flat struct in registers takes: 1 or 2. (Any struct's:
// its bytes rounded up to a multiple of 8.)
fn mem_eightbytes(ty: TypeId) -> i64 { return (ctx.types[ty].bytes + 7) / 8; }
// B2.4: whether a local of this type is an array the lowering keeps: fixed,
// of at least one element, each an integer or a boolean.
fn mem_local_array(ty: TypeId) -> bool {
    let t = ctx.types[ty];
    return t.kind == T_ARRAY && t.flags == 0 && t.count > 0 && t.size_class == 0 && mem_bits(the_type(t.element)) > 0;
}
// An area of `bytes` in the frame, 8-byte aligned: its offset among the
// areas.
fn flow_frame_area(bytes: i64) -> i64 {
    let off = now.flow_area;
    now.flow_area += (bytes + 7) / 8 * 8;
    return off;
}
fn mem_frame(off: i64) -> ValueId { return ir_value(IrValue { op: IR_FRAME, bits: 64, signed: false, constant: off as! u64 }); }

// ---- Global variables (B3) ----------------------------------------------------
//
// goose-goose's C keeps every global variable in one struct, gg_globals
// (emitter.goose's c_frames): an `unsigned char dummy`, then each global of
// the program in the order of its symbols, of its C type (c_type), as a C
// struct lays its members out: each at the next multiple of its type's
// alignment, as SysV's psABI has it and both C compilers do on Linux and
// macOS. The initializers run in the C, in gg_program before main, in the
// order goose gives them (spec 11.1: a file's in declaration order, the
// files it imports first: checker.goose's initialization_order); the
// assembly reads and writes the globals where gg_globals has them, and the
// C, which then gives gg_globals external linkage, asserts each offset
// (c_frames), so that a layout this got wrong does not compile.
//
// Only with --all: no form Graken's NASM code reader takes reaches
// gg_globals yet (it reads `[rel L]` of a table of the file alone), so no
// proof can be about such a function; without --all the lowering fails at
// a global's first use as it did before B3 (flow.goose's global_why), and
// the files as shipped are what they were.

// The size of a type's C representation in goose-goose's C (emitter.goose's
// c_type and emit_type), in bytes, and its alignment; -1 where this does not
// know it. Goose's structs and arrays are `#pragma pack(1)` structs, of
// alignment 1; the runtime's gg_slice, gg_header and gg_reference two
// 8-byte words.
recursive fn c_layout_size(ty: TypeId, depth: i64) -> i64 {
    if depth > 16 { return -1; }
    let t = ctx.types[ty];
    if t.kind == T_BOOL { return 1; }
    if t.kind == T_INTEGER || t.kind == T_FLOAT { return if t.bytes == 1 || t.bytes == 2 || t.bytes == 4 || t.bytes == 8 { t.bytes } else { -1 }; }
    if t.kind == T_SLICE { return 16; }
    if t.kind == T_FUNCTION { return 8; }
    if t.kind == T_ARRAY && stacked(ty) { return 16; }
    if t.kind == T_REFERENCE { return if stacked(the_type(t.element)) { 16 } else { 8 }; }
    if t.kind == T_STRUCT {
        if t.first.past == 0 { return 1; }
        var n = 0;
        var f = t.first.past;
        while f > 0 {
            let ft = ctx.fielddefs[f - 1].ty;
            let s = if is_tuple(ty) && stacked(ft) { 16 } else { c_layout_size(ft, depth + 1) };
            if s < 0 { return -1; }
            n += s;
            f = ctx.fielddefs[f - 1].next.past;
        }
        return n;
    }
    if t.kind == T_ARRAY && (t.flags == 0 || limited(ty)) && t.element.past > 0 {
        let e = c_layout_size(the_type(t.element), depth + 1);
        if e < 0 || t.count < 0 { return -1; }
        let elements = e * (if t.count > 0 { t.count } else { 1 });
        if t.flags == 0 { return elements; }
        let len = if t.count <= 255 { 1 } else if t.count <= 65535 { 2 } else if t.count <= 4294967295 { 4 } else { 8 };
        return len + elements;
    }
    return -1;
}
fn c_layout_align(ty: TypeId) -> i64 {
    let t = ctx.types[ty];
    if t.kind == T_BOOL { return 1; }
    if t.kind == T_INTEGER || t.kind == T_FLOAT { return t.bytes; }
    if t.kind == T_SLICE || t.kind == T_FUNCTION || t.kind == T_REFERENCE { return 8; }
    if t.kind == T_ARRAY && stacked(ty) { return 8; }
    if t.kind == T_STRUCT || (t.kind == T_ARRAY && (t.flags == 0 || limited(ty))) { return 1; }
    return -1;
}
// Each symbol's byte offset in gg_globals, -1 for one that is not a global
// variable or comes at or after a global whose layout is not known;
// computed once.
fn global_layout() {
    if ctx.global_offsets.len == ctx.symbols.len { return; }
    // Filled once, growing: no table an id names shrinks, so a read of an
    // offset may sit in a larger expression (goose-goose's own check).
    var off = 1;
    for g in ctx.symbols {
        if g.kind != 2 || g.scope != 0 || off < 0 { ctx.global_offsets.push(-1); continue; }
        if g.ty.past == 0 { off = -1; ctx.global_offsets.push(-1); continue; }
        let ty = the_type(g.ty);
        let size = c_layout_size(ty, 0); let align = c_layout_align(ty);
        if size < 0 || align < 1 { off = -1; ctx.global_offsets.push(-1); continue; }
        off = (off + align - 1) / align * align;
        ctx.global_offsets.push(off);
        off += size;
    }
}
fn global_offset(s: SymbolId) -> i64 {
    global_layout();
    let k = s as i64;
    if k < 0 || k >= ctx.global_offsets.len { return -1; }
    return ctx.global_offsets[k];
}
// Whether symbol s is a global variable the lowering reads and writes in
// gg_globals as a place: of a type a load or store reads (an integer or a
// boolean), or one memory.goose lays out (a struct of such fields, a fixed
// array of such elements, as goose's C lays them out); not a `let` whose
// value the checker knows (B2.4: that constant); at an offset known and
// within a 32-bit displacement.
fn global_variable(s: SymbolId) -> bool {
    let g = ctx.symbols[s];
    if g.kind != 2 || g.scope != 0 || g.ty.past == 0 { return false; }
    let ty = the_type(g.ty);
    if g.known && (ctx.types[ty].kind == T_INTEGER || ctx.types[ty].kind == T_BOOL) { return false; }
    let k = ctx.types[ty].kind;
    if mem_bits(ty) == 0 && !((k == T_STRUCT || k == T_ARRAY) && mem_laid_out(ty, 0)) { return false; }
    return global_in_reach(s);
}
fn global_in_reach(s: SymbolId) -> bool {
    let off = global_offset(s);
    return off >= 0 && off + c_layout_size(symbol_type(s), 0) < 2147483648;
}
// Whether s is a global slice of elements a load reads: its gg_slice, data
// and length, read from gg_globals (mem_slice_value); never a place.
fn global_slice(s: SymbolId) -> bool {
    let g = ctx.symbols[s];
    if g.kind != 2 || g.scope != 0 || g.ty.past == 0 { return false; }
    let ty = the_type(g.ty);
    return ctx.types[ty].kind == T_SLICE && mem_bits(the_type(ctx.types[ty].element)) > 0 && global_in_reach(s);
}
// A 64-bit load of gg_globals at `off`: a global slice's data or length.
fn mem_global_word(off: i64, signed: bool) -> ValueId {
    let v = ir_value(IrValue { op: IR_MLOAD, bits: 64, signed: signed, a: some_value(mem_global(0)), constant: off as! u64, index: 1, epoch: now.mem_epoch });
    ctx.ir_values[v].seq = mem_next_seq();
    now.flow_memory = true;
    return v;
}
// gg_globals plus `off` bytes; and a global's place, gg_globals at 0 and
// its offset. Either makes the function one that names gg_globals: its file
// declares it extern, and the C gives it external linkage (HELPER_GLOBALS).
fn mem_global(off: i64) -> ValueId {
    now.flow_globals = true;
    now.flow_helpers |= 1 << HELPER_GLOBALS;
    return ir_value(IrValue { op: IR_GLOBAL, bits: 64, signed: false, constant: off as! u64 });
}
fn mem_global_place(s: SymbolId) -> FlowPlace {
    return FlowPlace { ok: true, base: some_value(mem_global(0)), disp: global_offset(s), ty: some_type(symbol_type(s)) };
}
// A local array kept in variables met a use that needs its memory (an
// index not constant here, its address): it goes to the frame, and the
// function is lowered again.
fn flow_sroa_fail(root: MaybeSymbol) {
    if root.past > 0 {
        var seen = false;
        for s in ctx.flow_memory_syms { if s == the_symbol(root) { seen = true; } }
        if !seen { ctx.flow_memory_syms.push(the_symbol(root)); now.flow_sroa_retry = true; }
    }
    flow_fail();
}
fn flow_in_memory(s: SymbolId) -> bool {
    for m in ctx.flow_memory_syms { if m == s { return true; } }
    return false;
}

// ---- Values -----------------------------------------------------------------

fn mem_next_seq() -> i64 { now.mem_seq++; return now.mem_seq; }
// An effect root for value v, in the block's order.
fn mem_effect(v: ValueId) {
    ctx.ir_values[v].seq = mem_next_seq();
    ir_value(IrValue { op: IR_EFFECT, bits: ctx.ir_values[v].bits, signed: false, a: some_value(v), seq: ctx.ir_values[v].seq });
    now.flow_memory = true;
}
fn mem_constant64(c: u64) -> ValueId { return flow_constant(64, true, c); }
// The bounds check of a 64-bit index against a 64-bit length: a panic
// where index >= length (or index > length, `above`), unsigned.
fn mem_check(index: ValueId, length: ValueId, above: bool) {
    let x = ctx.ir_values[index]; let y = ctx.ir_values[length];
    // Both constants: decided now; one that fails stays in C.
    if x.op == IR_CONST && y.op == IR_CONST {
        let fails = if above { x.constant > y.constant } else { x.constant >= y.constant };
        if fails { flow_fail(); }
        return;
    }
    let helper = if above { HELPER_SLICE } else { HELPER_INDEX };
    let c = ir_value(IrValue { op: IR_CHECK, bits: 64, signed: false, a: some_value(index), b: some_value(length), constant: bit_of(above), index: helper });
    mem_effect(c);
}
// A load of a scalar at place p.
fn mem_load(p: FlowPlace) -> ValueId {
    let ty = the_type(p.ty);
    let v = ir_value(IrValue { op: IR_MLOAD, bits: mem_bits(ty), signed: flow_signed(ty), a: p.base, b: p.index, boolean: flow_boolean(ty), constant: p.disp as! u64, index: p.scale, epoch: now.mem_epoch });
    ctx.ir_values[v].seq = mem_next_seq();
    now.flow_memory = true;
    return v;
}
// A store of value v (of the place's type) at place p.
fn mem_store(p: FlowPlace, v: ValueId) {
    let ty = the_type(p.ty);
    let s = ir_value(IrValue { op: IR_MSTORE, bits: mem_bits(ty), signed: false, a: p.base, b: p.index, c: some_value(v), boolean: flow_boolean(ty), exact: now.mem_result_store, constant: p.disp as! u64, index: p.scale, epoch: now.mem_epoch });
    mem_effect(s);
    now.mem_epoch++;
}
// An index expression as gg_index takes it: converted to int64_t as its
// type converts (sign- or zero-extended).
recursive fn mem_index(n: NodeId) -> MaybeValue {
    let v = flow_expression(n);
    if v.past == 0 { return MaybeValue {}; }
    let x = ctx.ir_values[the_value(v)];
    if x.boolean { return MaybeValue {}; }
    return some_value(ir_convert_to(ir_convert_to(the_value(v), x.bits, x.signed), 64, x.signed));
}

// ---- Places -------------------------------------------------------------------

// The variable that holds a symbol's pointer (a reference parameter), or
// -1.
fn mem_pointer_of(n: NodeId) -> i64 {
    let x = ctx.nodes[n];
    if x.tag != N_NAME || x.symbol.past == 0 { return -1; }
    let view = flow_view_of(the_symbol(x.symbol));
    if view.variable < 0 || view.kind != MEM_REF { return -1; }
    return view.variable;
}
// The place an expression names, its bounds checked on the way, in the
// order the C checks them: the object first, then the index. A reference
// parameter (its pointer), a field of a struct at a place, an element of a
// fixed array at a place or of a slice. Not ok where it is none of these.
recursive fn mem_place(n: NodeId) -> FlowPlace {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_place(the_node(x.a)); }
    if x.tag == N_NAME {
        // A local array (B2.4): in the frame, its area; in variables, it has
        // no place, and goes to the frame.
        if x.symbol.past > 0 {
            let view = flow_view_of(the_symbol(x.symbol));
            if view.kind == MEM_LOCAL { return FlowPlace { ok: true, base: some_value(mem_frame(view.frame)), ty: some_type(symbol_type(the_symbol(x.symbol))) }; }
            if view.kind == MEM_ELEMS {
                flow_sroa_fail(view.root);
                return FlowPlace {};
            }
            // A global variable (B3, --all): where gg_globals has it.
            if now.flow_all && view.variable < 0 && global_variable(the_symbol(x.symbol)) { return mem_global_place(the_symbol(x.symbol)); }
        }
        let v = mem_pointer_of(n);
        if v < 0 { return FlowPlace {}; }
        let ty = ctx.types[symbol_type(the_symbol(x.symbol))];
        return FlowPlace { ok: true, base: some_value(flow_read(v)), ty: ty.element };
    }
    if x.tag == N_MEMBER && x.a.past > 0 && x.field.past > 0 {
        var p = mem_place(the_node(x.a));
        if !p.ok { return FlowPlace {}; }
        let owner = the_type(p.ty);
        if ctx.types[owner].kind != T_STRUCT { return FlowPlace {}; }
        let off = mem_field_offset(owner, the_field(x.field));
        if off < 0 { return FlowPlace {}; }
        p.disp += off;
        p.ty = some_type(ctx.fielddefs[the_field(x.field)].ty);
        return p;
    }
    if x.tag == N_INDEX && x.a.past > 0 && x.b.past > 0 && x.flags == 0 {
        let a = the_node(x.a);
        let at = decay(value_of(a)).ty;
        // The object first (a slice's own bounds checked), then the index,
        // as the C evaluates them. B3: a signed / or % in the index is a
        // call; the object's values are kept across it.
        let calling = flow_has_call(x.b);
        if ctx.types[at].kind == T_SLICE {
            let s = mem_slice_value(a);
            if !s.ok || now.flow_failed { return FlowPlace {}; }
            var data_c = FlowCarry {}; var len_c = FlowCarry {};
            if calling { data_c = flow_carry(the_value(s.data)); len_c = flow_carry(the_value(s.len)); }
            let i = mem_index(the_node(x.b));
            if i.past == 0 || now.flow_failed || !flow_open() { return FlowPlace {}; }
            var data = s.data; var len = s.len;
            if calling { data = some_value(flow_uncarry(data_c)); len = some_value(flow_uncarry(len_c)); }
            // A loop's binding below the slice's length: no check (B2.4).
            var sym = MaybeSymbol {};
            let an = ctx.nodes[a];
            if an.tag == N_NAME { sym = an.symbol; }
            if !mem_index_covered(the_node(x.b), 0, sym) { mem_check(the_value(i), the_value(len), false); }
            let elem = the_type(ctx.types[at].element);
            return FlowPlace { ok: true, base: data, index: i, scale: ctx.types[elem].bytes, ty: some_type(elem) };
        }
        if ctx.types[at].kind == T_ARRAY && ctx.types[at].flags == 0 {
            var p = mem_place(a);
            if !p.ok || p.index.past > 0 { return FlowPlace {}; }
            let elem = the_type(ctx.types[at].element);
            let size = ctx.types[elem].bytes;
            if size != 1 && size != 2 && size != 4 && size != 8 { return FlowPlace {}; }
            var base_c = FlowCarry {}; var index_c = FlowCarry {};
            if calling {
                if p.base.past > 0 { base_c = flow_carry(the_value(p.base)); }
                if p.index.past > 0 { index_c = flow_carry(the_value(p.index)); }
            }
            let i = mem_index(the_node(x.b));
            if i.past == 0 || now.flow_failed || !flow_open() { return FlowPlace {}; }
            if calling {
                if p.base.past > 0 { p.base = some_value(flow_uncarry(base_c)); }
                if p.index.past > 0 { p.index = some_value(flow_uncarry(index_c)); }
            }
            if !mem_index_covered(the_node(x.b), ctx.types[at].count, MaybeSymbol {}) { mem_check(the_value(i), mem_constant64(ctx.types[at].count as! u64), false); }
            if now.flow_failed { return FlowPlace {}; }
            p.index = i; p.scale = size; p.ty = some_type(elem);
            return p;
        }
    }
    return FlowPlace {};
}
// Whether node n names a place of a scalar type: a load reads it.
fn mem_reads_scalar(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag != N_INDEX && x.tag != N_MEMBER { return false; }
    if x.ty.past == 0 { return false; }
    return mem_bits(the_type(x.ty)) > 0;
}

// ---- Slices -------------------------------------------------------------------

// The value of an expression of slice type: a slice variable, a slice of a
// slice, of a fixed array at a place, or of a slice variable (gg_sub).
recursive fn mem_slice_value(n: NodeId) -> FlowSlice {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_slice_value(the_node(x.a)); }
    if x.tag == N_NAME && x.symbol.past > 0 {
        let view = flow_view_of(the_symbol(x.symbol));
        // A global slice (B3, --all): its gg_slice's data and length.
        if now.flow_all && view.variable < 0 && global_slice(the_symbol(x.symbol)) {
            let off = global_offset(the_symbol(x.symbol));
            let data = mem_global_word(off, false);
            return FlowSlice { ok: true, data: some_value(data), len: some_value(mem_global_word(off + 8, true)) };
        }
        if view.variable < 0 || view.kind != MEM_SLICE { return FlowSlice {}; }
        return FlowSlice { ok: true, data: some_value(flow_read(view.variable)), len: some_value(flow_read(view.len_var)) };
    }
    if x.tag == N_SLICE && x.a.past > 0 {
        let a = the_node(x.a);
        let at = decay(value_of(a)).ty;
        // The object, then lo, then hi, as the C evaluates them (c_view, then
        // the bounds). B3: a signed / or % in a bound is a call; the
        // object's values, and lo, are kept across it.
        var data = MaybeValue {}; var len = MaybeValue {}; var size = 0;
        if ctx.types[at].kind == T_SLICE {
            let s = mem_slice_value(a);
            if !s.ok { return FlowSlice {}; }
            data = s.data; len = s.len; size = ctx.types[the_type(ctx.types[at].element)].bytes;
        } else if ctx.types[at].kind == T_ARRAY && ctx.types[at].flags == 0 {
            let p = mem_place(a);
            if !p.ok || p.index.past > 0 { return FlowSlice {}; }
            data = some_value(mem_address(p));
            len = some_value(mem_constant64(ctx.types[at].count as! u64));
            size = ctx.types[the_type(ctx.types[at].element)].bytes;
        } else { return FlowSlice {}; }
        var lo = some_value(mem_constant64(0));
        if x.b.past > 0 {
            var data_c = FlowCarry {}; var len_c = FlowCarry {};
            let calling = flow_has_call(x.b);
            if calling { data_c = flow_carry(the_value(data)); len_c = flow_carry(the_value(len)); }
            lo = mem_index(the_node(x.b));
            if calling { data = some_value(flow_uncarry(data_c)); len = some_value(flow_uncarry(len_c)); }
        }
        if lo.past == 0 || now.flow_failed || !flow_open() { return FlowSlice {}; }
        var hi = MaybeValue {};
        if x.c.past > 0 {
            var data_c = FlowCarry {}; var len_c = FlowCarry {}; var lo_c = FlowCarry {};
            let calling = flow_has_call(x.c);
            if calling { data_c = flow_carry(the_value(data)); len_c = flow_carry(the_value(len)); lo_c = flow_carry(the_value(lo)); }
            hi = mem_index(the_node(x.c));
            if calling { data = some_value(flow_uncarry(data_c)); len = some_value(flow_uncarry(len_c)); lo = some_value(flow_uncarry(lo_c)); }
            if hi.past == 0 || now.flow_failed || !flow_open() { return FlowSlice {}; }
        }
        if hi.past == 0 { hi = len; }
        // `^` counts from the end: len - lo, len - hi.
        let lo_count = lo;
        if x.flags & 1 != 0 { lo = some_value(ir_value(IrValue { op: IR_SUB, bits: 64, signed: true, a: len, b: lo })); }
        if x.flags & 2 != 0 && x.c.past > 0 { hi = some_value(ir_value(IrValue { op: IR_SUB, bits: 64, signed: true, a: len, b: hi })); }
        // gg_sub: lo < 0, hi < lo or hi > len panic; as unsigned, hi > len
        // or lo > hi.
        mem_check(the_value(hi), the_value(len), true);
        mem_check(the_value(lo), the_value(hi), true);
        if now.flow_failed { return FlowSlice {}; }
        let offset = if size == 1 { the_value(lo) } else { ir_value(IrValue { op: IR_MUL, bits: 64, signed: true, a: lo, b: some_value(mem_constant64(size as! u64)) }) };
        let d = ir_value(IrValue { op: IR_ADD, bits: 64, signed: false, a: data, b: some_value(ir_convert_to(offset, 64, false)) });
        // The length: hi - lo, or k for `^k..` to the end (len - (len - k)).
        var l = ir_value(IrValue { op: IR_SUB, bits: 64, signed: true, a: hi, b: lo });
        if x.flags & 1 != 0 && x.c.past == 0 && lo_count.past > 0 { l = ir_convert_to(the_value(lo_count), 64, true); }
        return FlowSlice { ok: true, data: some_value(d), len: some_value(l) };
    }
    return FlowSlice {};
}
// A place's address as a value: base + index * scale + disp.
fn mem_address(p: FlowPlace) -> ValueId {
    var v = the_value(p.base);
    // A global's (B3): gg_globals at its offset, one lea.
    if ctx.ir_values[v].op == IR_GLOBAL && p.disp != 0 { v = mem_global((ctx.ir_values[v].constant as! i64) + p.disp); }
    else if p.disp != 0 { v = ir_value(IrValue { op: IR_ADD, bits: 64, signed: false, a: some_value(v), b: some_value(flow_constant(64, false, p.disp as! u64)) }); }
    if p.index.past > 0 {
        let scaled = ir_value(IrValue { op: IR_MUL, bits: 64, signed: false, a: some_value(ir_convert_to(the_value(p.index), 64, false)), b: some_value(flow_constant(64, false, p.scale as! u64)) });
        v = ir_value(IrValue { op: IR_ADD, bits: 64, signed: false, a: some_value(v), b: some_value(scaled) });
    }
    return v;
}

// ---- Struct values ------------------------------------------------------------

// The variable of a struct value's field at byte offset `off`, or -1.
fn mem_field_variable(symbol: SymbolId, off: i64) -> i64 {
    var i = ctx.flow_fields.len;
    while i > now.flow_fields { i--; if ctx.flow_fields[i].symbol == symbol && ctx.flow_fields[i].offset == off { return ctx.flow_fields[i].variable; } }
    return -1;
}
// A variable for each field of a flat struct symbol.
fn mem_struct_variables(symbol: SymbolId, ty: TypeId) {
    var off = 0;
    var f = ctx.types[ty].first.past;
    while f > 0 {
        let ft = ctx.fielddefs[f - 1].ty;
        let v = flow_new_variable(MaybeSymbol {}, ft);
        ctx.ir_vars[v].assigned = true;
        ctx.flow_fields.push(FlowField { symbol: symbol, offset: off, ty: ft, variable: v });
        off += ctx.types[ft].bytes;
        f = ctx.fielddefs[f - 1].next.past;
    }
}
// The values of a struct expression's fields, in order, pushed on
// ctx.flow_struct_values (the caller drops them after): a literal's, a
// struct variable's, or loaded from a place. False where it is none.
recursive fn mem_struct_fields(n: NodeId, ty: TypeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_struct_fields(the_node(x.a), ty); }
    if x.tag == N_CALL { return mem_call_struct(n, ty); }
    if x.tag == N_CONSTRUCT {
        var e = x.first.past;
        var f = ctx.types[ty].first.past;
        while e > 0 && f > 0 {
            let init = ctx.nodes[ctx.edges[e - 1].value];
            if init.a.past == 0 { return false; }
            let ft = ctx.fielddefs[f - 1].ty;
            let v = flow_expression(the_node(init.a));
            if v.past == 0 || now.flow_failed || !flow_open() { return false; }
            var w = the_value(v);
            if flow_boolean(ft) { if !ctx.ir_values[w].boolean { return false; } }
            else { if ctx.ir_values[w].boolean { return false; } w = ir_convert(w, ft); }
            ctx.flow_struct_values.push(w);
            e = ctx.edges[e - 1].next.past; f = ctx.fielddefs[f - 1].next.past;
        }
        return e == 0 && f == 0;
    }
    if x.tag == N_NAME && x.symbol.past > 0 && !(now.flow_all && flow_variable_of(the_symbol(x.symbol)) < 0 && global_variable(the_symbol(x.symbol))) {
        let s = the_symbol(x.symbol);
        if mem_field_variable(s, 0) >= 0 {
            var off = 0;
            var f = ctx.types[ty].first.past;
            while f > 0 {
                let v = mem_field_variable(s, off);
                if v < 0 { return false; }
                ctx.flow_struct_values.push(flow_read(v));
                off += ctx.types[ctx.fielddefs[f - 1].ty].bytes;
                f = ctx.fielddefs[f - 1].next.past;
            }
            return true;
        }
    }
    // An element, a field or (B3) a global, loaded field by field.
    if x.tag == N_INDEX || x.tag == N_MEMBER || x.tag == N_NAME {
        let p = mem_place(n);
        if !p.ok || now.flow_failed { return false; }
        var off = 0;
        var f = ctx.types[ty].first.past;
        while f > 0 {
            let ft = ctx.fielddefs[f - 1].ty;
            ctx.flow_struct_values.push(mem_load(FlowPlace { ok: true, base: p.base, disp: p.disp + off, index: p.index, scale: p.scale, ty: some_type(ft) }));
            off += ctx.types[ft].bytes;
            f = ctx.fielddefs[f - 1].next.past;
        }
        return true;
    }
    return false;
}
// B2.4: field value v of type ft at byte offset `off`, ORed into the
// eightbytes in ctx.flow_call_args from w0: its bits zero-extended and
// shifted to their place, the part past an eightbyte's end in the next (a
// field of a packed struct of the MEMORY class may straddle two).
fn mem_pack_field(w0: i64, off: i64, ft: TypeId, v: ValueId) {
    let bits = mem_bits(ft);
    var z = v;
    if ctx.ir_values[v].boolean { z = ir_value(IrValue { op: IR_CONVERT, bits: 64, signed: false, a: some_value(v) }); }
    else { z = ir_convert_to(ir_convert_to(v, bits, false), 64, false); }
    let w = off / 8; let shift = (off % 8) * 8;
    var lo = z;
    if shift > 0 { lo = ir_value(IrValue { op: IR_SHL, bits: 64, signed: false, a: some_value(z), b: some_value(flow_constant(64, true, shift as! u64)) }); }
    ctx.flow_call_args[w0 + w] = ir_value(IrValue { op: IR_OR, bits: 64, signed: false, a: some_value(ctx.flow_call_args[w0 + w]), b: some_value(lo) });
    if shift + bits > 64 {
        let hi = ir_value(IrValue { op: IR_SHR, bits: 64, signed: false, a: some_value(z), b: some_value(flow_constant(64, true, (64 - shift) as! u64)) });
        ctx.flow_call_args[w0 + w + 1] = ir_value(IrValue { op: IR_OR, bits: 64, signed: false, a: some_value(ctx.flow_call_args[w0 + w + 1]), b: some_value(hi) });
    }
}
// B2.4: a call of a function of a struct result, its fields pushed on
// ctx.flow_struct_values: of the INTEGER class, from rax and rdx (each
// field's bits shifted down and narrowed); of the MEMORY class, loaded from
// an area of the frame whose address it took in rdi. False where the call is
// not one the lowering takes.
fn mem_call_struct(n: NodeId, ty: TypeId) -> bool {
    let x = ctx.nodes[n];
    if x.builtin != 0 || x.callee.past == 0 { return false; }
    let id = the_spec(x.callee);
    let spec = ctx.specializations[id];
    let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    if decl.flags & 6 != 0 || symbol_function(spec.symbol).past > 0 || spec.body.past == 0 || spec.result.past == 0 || the_type(spec.result) != ty { return false; }
    let memory = !mem_in_registers(ty);
    let args = ctx.flow_call_args.len;
    let slots = ctx.flow_call_slots.len;
    let base_slot = flow_call_arguments(n, id, memory);
    if base_slot < 0 || now.flow_failed || !flow_open() { return false; }
    var area = -1;
    if memory {
        area = flow_frame_area(ctx.types[ty].bytes);
        ctx.flow_call_args.push(mem_frame(area)); ctx.flow_call_slots.push(0);
    }
    ctx.flow_callees.push(id);
    let r = flow_emit_call(id, args, if memory { 0 } else { 64 }, false, false, base_slot);
    ctx.flow_call_args.resize(args); ctx.flow_call_slots.resize(slots);
    var w1 = MaybeValue {};
    if !memory && mem_eightbytes(ty) == 2 { w1 = some_value(ir_value(IrValue { op: IR_RESULT, bits: 64, signed: false, index: 1 })); }
    var off = 0;
    var f = ctx.types[ty].first.past;
    while f > 0 {
        let ft = ctx.fielddefs[f - 1].ty;
        if memory {
            ctx.flow_struct_values.push(mem_load(FlowPlace { ok: true, base: some_value(mem_frame(area)), disp: off, ty: some_type(ft) }));
        } else {
            var v = if off >= 8 { the_value(w1) } else { the_value(r) };
            if off % 8 != 0 { v = ir_value(IrValue { op: IR_SHR, bits: 64, signed: false, a: some_value(v), b: some_value(flow_constant(64, true, ((off % 8) * 8) as! u64)) }); }
            var w = ir_convert_to(v, mem_bits(ft), flow_signed(ft));
            if flow_boolean(ft) { w = ir_value(IrValue { op: IR_CONVERT, bits: 8, signed: false, a: some_value(v), boolean: true }); }
            ctx.flow_struct_values.push(w);
        }
        off += ctx.types[ft].bytes;
        f = ctx.fielddefs[f - 1].next.past;
    }
    return true;
}
// Whether node n, its parentheses aside, is a call (a struct value it
// gives is taken whole: nothing of the block before it is held across it).
recursive fn mem_is_call(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_is_call(the_node(x.a)); }
    return x.tag == N_CALL;
}
// The struct field node n reads, of a struct variable: its variable, or -1.
fn mem_member_variable(n: NodeId) -> i64 {
    let x = ctx.nodes[n];
    if x.tag != N_MEMBER || x.a.past == 0 || x.field.past == 0 { return -1; }
    let a = ctx.nodes[the_node(x.a)];
    if a.tag != N_NAME || a.symbol.past == 0 { return -1; }
    let ty = symbol_type(the_symbol(a.symbol));
    if ctx.types[ty].kind != T_STRUCT { return -1; }
    let off = mem_field_offset(ty, the_field(x.field));
    if off < 0 { return -1; }
    return mem_field_variable(the_symbol(a.symbol), off);
}

// ---- Local arrays (B2.4) ----------------------------------------------------------

// The variable of the element a node names of a local array kept in
// variables, at an index constant here; -1 where it names no element of such
// an array; -2 where it names one at an index not constant here (the array
// then goes to the frame, flow_sroa_fail) or the lowering failed.
fn mem_element_variable(n: NodeId) -> i64 {
    let x = ctx.nodes[n];
    if x.tag != N_INDEX || x.a.past == 0 || x.b.past == 0 || x.flags != 0 { return -1; }
    var a = the_node(x.a);
    while ctx.nodes[a].tag == N_UNARY && ctx.nodes[a].a.past > 0 && ctx.tokens[ctx.nodes[a].token].text == "(" { a = the_node(ctx.nodes[a].a); }
    let y = ctx.nodes[a];
    if y.tag != N_NAME || y.symbol.past == 0 { return -1; }
    let view = flow_view_of(the_symbol(y.symbol));
    if view.kind != MEM_ELEMS { return -1; }
    if flow_has_call(x.b) { flow_sroa_fail(view.root); return -2; }
    let i = mem_index(the_node(x.b));
    if i.past == 0 || now.flow_failed || !flow_open() { flow_fail(); return -2; }
    let c = ctx.ir_values[the_value(i)];
    if c.op != IR_CONST { flow_sroa_fail(view.root); return -2; }
    // A constant index out of bounds panics in the C: that stays in C.
    if c.constant >= view.count as! u64 { flow_fail(); return -2; }
    return view.variable + (c.constant as! i64);
}
// The elements of an array value of type `ty`, each converted to the element
// type, pushed on ctx.flow_struct_values (the caller drops them after): an
// array literal's, a fill's, a local's in variables, or loaded from a place
// (a reference, a local in the frame, an element or field). False where it
// is none of these.
recursive fn mem_array_values(n: NodeId, ty: TypeId) -> bool {
    let x = ctx.nodes[n];
    let t = ctx.types[ty];
    let elem = the_type(t.element);
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_array_values(the_node(x.a), ty); }
    if flow_has_call(some_node(n)) { return false; }
    if x.tag == N_ARRAY || x.tag == N_FILL {
        var k = 0;
        var e = x.first.past;
        while (x.tag == N_ARRAY && e > 0) || (x.tag == N_FILL && k == 0) {
            let part = if x.tag == N_ARRAY { ctx.edges[e - 1].value } else { the_node(x.a) };
            let v = flow_expression(part);
            if v.past == 0 || now.flow_failed || !flow_open() { return false; }
            var w = the_value(v);
            if flow_boolean(elem) { if !ctx.ir_values[w].boolean { return false; } }
            else { if ctx.ir_values[w].boolean { return false; } w = ir_convert(w, elem); }
            if x.tag == N_FILL { for j in t.count { ctx.flow_struct_values.push(w); } k = t.count; }
            else { ctx.flow_struct_values.push(w); k++; e = ctx.edges[e - 1].next.past; }
        }
        return k == t.count;
    }
    if decay(value_of(n)).ty != ty { return false; }
    if x.tag == N_NAME && x.symbol.past > 0 {
        let view = flow_view_of(the_symbol(x.symbol));
        if view.kind == MEM_ELEMS { for k in t.count { ctx.flow_struct_values.push(flow_read(view.variable + k)); } return true; }
    }
    let p = mem_place(n);
    if !p.ok || now.flow_failed || !flow_open() { return false; }
    let size = ctx.types[elem].bytes;
    for k in t.count { ctx.flow_struct_values.push(mem_load(FlowPlace { ok: true, base: p.base, disp: p.disp + k * size, index: p.index, scale: p.scale, ty: some_type(elem) })); }
    return true;
}
// Writes the elements on ctx.flow_struct_values from `mark` into local array
// `s` (its view `view`): its variables, or its area's stores.
fn mem_write_array(view: FlowName, ty: TypeId, mark: i64) {
    let t = ctx.types[ty];
    let elem = the_type(t.element);
    if view.kind == MEM_ELEMS {
        for k in t.count { flow_write(view.variable + k, ctx.flow_struct_values[mark + k]); }
        return;
    }
    let size = ctx.types[elem].bytes;
    for k in t.count { mem_store(FlowPlace { ok: true, base: some_value(mem_frame(view.frame)), disp: k * size, ty: some_type(elem) }, ctx.flow_struct_values[mark + k]); }
}
// Whether node n is an array value in memory (a place, not a literal, a fill
// or a local in variables): copied into the frame element by element, each
// load just before its store, so that no more than one value is live.
recursive fn mem_array_in_memory(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_array_in_memory(the_node(x.a)); }
    if x.tag == N_ARRAY || x.tag == N_FILL { return false; }
    if x.tag == N_NAME && x.symbol.past > 0 && flow_view_of(the_symbol(x.symbol)).kind == MEM_ELEMS { return false; }
    return true;
}
// Copies an array value in memory, of type `ty`, into a frame area.
fn mem_copy_array(n: NodeId, ty: TypeId, frame: i64) -> bool {
    if decay(value_of(n)).ty != ty || flow_has_call(some_node(n)) { return false; }
    let p = mem_place(n);
    if !p.ok || now.flow_failed || !flow_open() { return false; }
    let elem = the_type(ctx.types[ty].element);
    let size = ctx.types[elem].bytes;
    for k in ctx.types[ty].count {
        let v = mem_load(FlowPlace { ok: true, base: p.base, disp: p.disp + k * size, index: p.index, scale: p.scale, ty: some_type(elem) });
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: k * size, ty: some_type(elem) }, v);
    }
    return true;
}
// A local array's binding: kept in variables, one for each element, unless
// a use sent it to the frame before (flow_sroa_fail) or it has more than 32
// elements; in the frame, an area of its own. Written from its initializer.
fn mem_bind_array(n: NodeId, s: SymbolId) -> bool {
    let x = ctx.nodes[n];
    now.flow_new = true;
    let ty = symbol_type(s);
    let t = ctx.types[ty];
    if x.b.past == 0 || child_count(the_node(x.b)) != 1 || t.count > 256 { flow_fail(); return true; }
    let init = the_node(first_child(the_node(x.b)));
    let elems = t.count <= 32 && !flow_in_memory(s);
    if !elems && mem_array_in_memory(init) {
        let frame = flow_frame_area(t.bytes);
        if !mem_copy_array(init, ty, frame) { flow_fail(); return true; }
        ctx.flow_names.push(FlowName { symbol: s, variable: -1, kind: MEM_LOCAL, frame: frame });
        return true;
    }
    let mark = ctx.flow_struct_values.len;
    if !mem_array_values(init, ty) { flow_fail(); return true; }
    var view = FlowName { symbol: s, variable: -1, kind: MEM_LOCAL };
    if elems {
        let first = ctx.ir_vars.len;
        for k in t.count { let v = flow_new_variable(MaybeSymbol {}, the_type(t.element)); ctx.ir_vars[v].assigned = true; }
        if now.flow_failed { return true; }
        view = FlowName { symbol: s, variable: first, kind: MEM_ELEMS, count: t.count, root: some_symbol(s) };
    } else {
        view.frame = flow_frame_area(t.bytes);
        // B2.4: a `let` or `const` array of constants indexed where no
        // constant is (in the frame, then), which the C compilers read from
        // .rodata, built here in the frame at each call: the eligibility rule
        // keeps its function in C (tests/b5/locals' lookup timed 1.54 times
        // clang's code and 1.31 times GCC's).
        if x.flags & 1 == 0 {
            var constant = true;
            for k in mark..ctx.flow_struct_values.len { if ctx.ir_values[ctx.flow_struct_values[k]].op != IR_CONST { constant = false; } }
            if constant { now.flow_rodata = true; }
        }
    }
    ctx.flow_names.push(view);
    mem_write_array(view, ty, mark);
    ctx.flow_struct_values.resize(mark);
    return true;
}
// The element at 64-bit index value `i` of the iterable of a for-each loop
// (flow_for_each), unchecked: a local's variable in variables (at an index
// constant here), loaded from an array's place or a slice's data.
fn mem_iterated(over: NodeId, i: ValueId, elem: TypeId) -> MaybeValue {
    let x = ctx.nodes[over];
    let size = ctx.types[elem].bytes;
    if x.tag == N_NAME && x.symbol.past > 0 {
        let view = flow_view_of(the_symbol(x.symbol));
        if view.kind == MEM_ELEMS {
            let c = ctx.ir_values[i];
            if c.op != IR_CONST { flow_sroa_fail(view.root); return MaybeValue {}; }
            return some_value(flow_read(view.variable + (c.constant as! i64)));
        }
        if view.kind == MEM_SLICE {
            return some_value(mem_load(FlowPlace { ok: true, base: some_value(flow_read(view.variable)), index: some_value(i), scale: size, ty: some_type(elem) }));
        }
    }
    let p = mem_place(over);
    if !p.ok || now.flow_failed || p.index.past > 0 { return MaybeValue {}; }
    let c = ctx.ir_values[i];
    if c.op == IR_CONST { return some_value(mem_load(FlowPlace { ok: true, base: p.base, disp: p.disp + (c.constant as! i64) * size, ty: some_type(elem) })); }
    return some_value(mem_load(FlowPlace { ok: true, base: p.base, disp: p.disp, index: some_value(i), scale: size, ty: some_type(elem) }));
}
// Whether index node `idx` of a place needs no check: a range's binding of
// 0 or more, below a constant at most the array's count (`count` > 0), or
// below slice `slice`'s length, which its loop does not change.
fn mem_index_covered(idx: NodeId, count: i64, slice: MaybeSymbol) -> bool {
    var i = idx;
    while ctx.nodes[i].tag == N_UNARY && ctx.nodes[i].a.past > 0 && ctx.tokens[ctx.nodes[i].token].text == "(" { i = the_node(ctx.nodes[i].a); }
    let x = ctx.nodes[i];
    if x.tag != N_NAME || x.symbol.past == 0 { return false; }
    let view = flow_view_of(the_symbol(x.symbol));
    if !view.ranged { return false; }
    if count > 0 && view.hi_const >= 0 && view.hi_const <= count { return true; }
    return slice.past > 0 && view.hi_slice.past == slice.past;
}
// The slice an argument for a slice parameter gives: a slice's value, or a
// fixed array viewed whole (its address and its count), as c_adapt views it.
fn mem_slice_of(n: NodeId) -> FlowSlice {
    let t = decay(value_of(n)).ty;
    if ctx.types[t].kind == T_SLICE { return mem_slice_value(n); }
    if ctx.types[t].kind == T_ARRAY && ctx.types[t].flags == 0 && ctx.types[t].count > 0 {
        let a = flow_address_of(n, false);
        if a.variable != -2 { return FlowSlice {}; }
        return FlowSlice { ok: true, data: some_value(a.value as ValueId), len: some_value(mem_constant64(ctx.types[t].count as! u64)) };
    }
    return FlowSlice {};
}

// ---- Expressions and statements -------------------------------------------------

// What flow_expression makes of a memory expression of scalar type: a
// struct variable's field, `len` of a slice or a fixed array, an element or
// a field at a place, loaded. None where it is not one.
recursive fn mem_expression(n: NodeId) -> MaybeValue {
    let x = ctx.nodes[n];
    if x.tag == N_MEMBER && x.a.past > 0 {
        let fv = mem_member_variable(n);
        if fv >= 0 { return some_value(flow_read(fv)); }
        if ctx.tokens[x.token].text == "len" && x.field.past == 0 {
            let a = the_node(x.a);
            let at = decay(value_of(a)).ty;
            var len = MaybeValue {};
            if ctx.types[at].kind == T_SLICE {
                let s = mem_slice_value(a);
                if !s.ok { return MaybeValue {}; }
                len = s.len;
            } else if ctx.types[at].kind == T_ARRAY && ctx.types[at].flags == 0 {
                len = some_value(mem_constant64(ctx.types[at].count as! u64));
            } else { return MaybeValue {}; }
            // `len` is an i64 (the default integer).
            return some_value(ir_convert(the_value(len), the_type(x.ty)));
        }
    }
    if mem_reads_scalar(n) {
        // An element of a local array in variables (B2.4).
        let ev = mem_element_variable(n);
        if ev >= 0 { return some_value(flow_read(ev)); }
        if ev == -2 { return MaybeValue {}; }
        let p = mem_place(n);
        if !p.ok || now.flow_failed || !flow_open() { return MaybeValue {}; }
        return some_value(mem_load(p));
    }
    return MaybeValue {};
}
// An assignment to a place, a struct variable's field or a whole struct or
// slice variable, as c_statement makes it: the target first (its checks),
// then the value; for `op=`, the old value loaded before the right side.
// True where it took it (or failed the lowering).
fn mem_assign(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.a.past == 0 { return false; }
    let target = the_node(x.a);
    let t = ctx.nodes[target];
    let op = ctx.tokens[x.token].text;
    // A field of a struct variable: that field's variable.
    let fv = mem_member_variable(target);
    if fv >= 0 {
        let value = flow_assigned_to(n, fv, t.ty);
        if value.past == 0 { flow_fail(); return true; }
        flow_write(fv, the_value(value));
        return true;
    }
    // An element of a local array in variables (B2.4).
    let ev = mem_element_variable(target);
    if ev == -2 { return true; }
    if ev >= 0 {
        let value = flow_assigned_to(n, ev, t.ty);
        if value.past == 0 { flow_fail(); return true; }
        flow_write(ev, the_value(value));
        return true;
    }
    // A global variable (B3): a whole struct, array or slice stored where
    // gg_globals has it, a scalar at its place (below).
    var scalar_global = false;
    if now.flow_all && t.tag == N_NAME && t.symbol.past > 0 && flow_variable_of(the_symbol(t.symbol)) < 0 && ctx.symbols[the_symbol(t.symbol)].scope == 0 {
        let s = the_symbol(t.symbol);
        let ty = symbol_type(s);
        if global_variable(s) && mem_bits(ty) > 0 { scalar_global = true; }
        else if op == "=" && x.b.past > 0 && (global_variable(s) || global_slice(s)) {
            if !mem_assign_global(the_node(x.b), s) { flow_fail(); }
            return true;
        }
    }
    if t.tag == N_NAME && t.symbol.past > 0 && op == "=" && x.b.past > 0 && !scalar_global {
        let s = the_symbol(t.symbol);
        let view = flow_view_of(s);
        let ty = symbol_type(s);
        // A whole local array (B2.4): every element.
        if mem_local_array(ty) && view.kind == MEM_LOCAL && mem_array_in_memory(the_node(x.b)) {
            if !mem_copy_array(the_node(x.b), ty, view.frame) { flow_fail(); }
            return true;
        }
        if mem_local_array(ty) && (view.kind == MEM_ELEMS || view.kind == MEM_LOCAL) {
            let mark = ctx.flow_struct_values.len;
            if !mem_array_values(the_node(x.b), ty) { flow_fail(); return true; }
            mem_write_array(view, ty, mark);
            ctx.flow_struct_values.resize(mark);
            return true;
        }
        // A whole slice variable.
        if view.variable >= 0 && view.kind == MEM_SLICE {
            if flow_has_call(x.b) { flow_fail(); return true; }
            let v = mem_slice_value(the_node(x.b));
            if !v.ok { flow_fail(); return true; }
            flow_write(view.variable, the_value(v.data)); flow_write(view.len_var, the_value(v.len));
            return true;
        }
        // A whole struct in the frame (B3).
        if view.kind == MEM_LOCAL && mem_laid_struct(ty) {
            if !mem_store_init(the_node(x.b), ty, view.frame, 0) { flow_fail(); }
            return true;
        }
        // A whole struct variable.
        if ctx.types[ty].kind == T_STRUCT && mem_field_variable(s, 0) >= 0 {
            if flow_has_call(x.b) && !mem_is_call(the_node(x.b)) { flow_fail(); return true; }
            let mark = ctx.flow_struct_values.len;
            if !mem_struct_fields(the_node(x.b), ty) { flow_fail(); return true; }
            var off = 0; var k = mark;
            var f = ctx.types[ty].first.past;
            while f > 0 {
                flow_write(mem_field_variable(s, off), ctx.flow_struct_values[k]);
                off += ctx.types[ctx.fielddefs[f - 1].ty].bytes; k++;
                f = ctx.fielddefs[f - 1].next.past;
            }
            ctx.flow_struct_values.resize(mark);
            return true;
        }
        return false;
    }
    if t.tag != N_INDEX && t.tag != N_MEMBER && !scalar_global { return false; }
    if t.ty.past == 0 || mem_bits(the_type(t.ty)) == 0 { flow_fail(); return true; }
    // A global's scalar, or a field of a global struct (B3), given a value
    // that calls: the value first, then the place, which checks nothing
    // and keeps nothing across the call (the C's target first is the same).
    if op == "=" && x.b.past > 0 && flow_has_call(x.b) && mem_global_rooted(target) {
        let ty = the_type(t.ty);
        let r = flow_expression(the_node(x.b));
        if r.past == 0 || now.flow_failed || !flow_open() { flow_fail(); return true; }
        if flow_boolean(ty) != ctx.ir_values[the_value(r)].boolean { flow_fail(); return true; }
        let value = if flow_boolean(ty) { the_value(r) } else { ir_convert(the_value(r), ty) };
        let p = mem_place(target);
        if !p.ok || now.flow_failed || !flow_open() { flow_fail(); return true; }
        mem_store(p, value);
        return true;
    }
    // A call on the right would end the block the place's values are in.
    if x.b.past > 0 && flow_has_call(x.b) { flow_fail(); return true; }
    let p = mem_place(target);
    if !p.ok || now.flow_failed || !flow_open() { flow_fail(); return true; }
    let ty = the_type(p.ty);
    var value = MaybeValue {};
    if op == "=" {
        let r = flow_expression(the_node(x.b));
        if r.past == 0 { flow_fail(); return true; }
        if flow_boolean(ty) { if !ctx.ir_values[the_value(r)].boolean { flow_fail(); return true; } value = r; }
        else { if ctx.ir_values[the_value(r)].boolean { flow_fail(); return true; } value = some_value(ir_convert(the_value(r), ty)); }
    } else {
        if flow_boolean(ty) { flow_fail(); return true; }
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
        if kind == 0 && !divide { flow_fail(); return true; }
        let old = mem_load(p);
        var right = some_value(flow_constant(mem_bits(ty), flow_signed(ty), 1));
        if x.b.past > 0 {
            let r = flow_expression(the_node(x.b));
            if r.past == 0 || ctx.ir_values[the_value(r)].boolean || now.flow_failed || !flow_open() { flow_fail(); return true; }
            right = some_value(ir_convert(the_value(r), ty));
        }
        if divide { value = flow_divide(op[..1], ty, old, the_value(right)); }
        else { value = some_value(ir_operation(kind, ty, old, right)); }
        if value.past == 0 || now.flow_failed || !flow_open() { flow_fail(); return true; }
    }
    mem_store(p, the_value(value));
    return true;
}
// Whether node n names a global variable (B3), or a field of one: a place of
// gg_globals at a constant offset, no index in it.
recursive fn mem_global_rooted(n: NodeId) -> bool {
    if !now.flow_all { return false; }
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_global_rooted(the_node(x.a)); }
    if x.tag == N_NAME { return x.symbol.past > 0 && flow_variable_of(the_symbol(x.symbol)) < 0 && global_variable(the_symbol(x.symbol)); }
    if x.tag == N_MEMBER && x.a.past > 0 && x.field.past > 0 { return mem_global_rooted(the_node(x.a)); }
    return false;
}
// A 64-bit store of value v in gg_globals at `off` (a global slice's data or
// length).
fn mem_global_store_word(off: i64, v: ValueId) {
    let s = ir_value(IrValue { op: IR_MSTORE, bits: 64, signed: false, a: some_value(mem_global(0)), c: some_value(v), constant: off as! u64, index: 1, epoch: now.mem_epoch });
    mem_effect(s);
    now.mem_epoch++;
}
// Global s (B3) assigned the value of node rhs as a whole: a flat struct's
// fields, a fixed array's elements (64 at most, as the C copies them; more
// stays in C), each stored where gg_globals has it once every one is
// computed; a slice's data and length. False where it is none of these.
fn mem_assign_global(rhs: NodeId, s: SymbolId) -> bool {
    let ty = symbol_type(s);
    let t = ctx.types[ty];
    let off = global_offset(s);
    if t.kind == T_SLICE {
        if flow_has_call(some_node(rhs)) { return false; }
        let v = mem_slice_value(rhs);
        if !v.ok || now.flow_failed || !flow_open() { return false; }
        mem_global_store_word(off, the_value(v.data));
        mem_global_store_word(off + 8, the_value(v.len));
        return true;
    }
    if t.kind == T_STRUCT {
        if !mem_flat(ty) || (flow_has_call(some_node(rhs)) && !mem_is_call(rhs)) { return false; }
        let mark = ctx.flow_struct_values.len;
        if !mem_struct_fields(rhs, ty) || now.flow_failed || !flow_open() { ctx.flow_struct_values.resize(mark); return false; }
        var o = 0; var k = mark;
        var f = t.first.past;
        while f > 0 {
            let ft = ctx.fielddefs[f - 1].ty;
            mem_store(FlowPlace { ok: true, base: some_value(mem_global(0)), disp: off + o, ty: some_type(ft) }, ctx.flow_struct_values[k]);
            o += ctx.types[ft].bytes; k++;
            f = ctx.fielddefs[f - 1].next.past;
        }
        ctx.flow_struct_values.resize(mark);
        return true;
    }
    if mem_local_array(ty) && t.count <= 64 {
        let mark = ctx.flow_struct_values.len;
        if !mem_array_values(rhs, ty) || now.flow_failed || !flow_open() { ctx.flow_struct_values.resize(mark); return false; }
        let elem = the_type(t.element);
        let size = ctx.types[elem].bytes;
        for k in t.count { mem_store(FlowPlace { ok: true, base: some_value(mem_global(0)), disp: off + k * size, ty: some_type(elem) }, ctx.flow_struct_values[mark + k]); }
        ctx.flow_struct_values.resize(mark);
        return true;
    }
    return false;
}
// The value assignment n gives a variable v of type `ty` (a struct field's
// variable), as flow_assigned_value computes it for a local.
fn flow_assigned_to(n: NodeId, v: i64, ty: MaybeType) -> MaybeValue {
    let x = ctx.nodes[n];
    let op = ctx.tokens[x.token].text;
    let t = the_type(ty);
    let target = ctx.ir_vars[v];
    if op == "=" {
        let r = flow_expression(the_node(x.b));
        if r.past == 0 { return MaybeValue {}; }
        if target.boolean { return if ctx.ir_values[the_value(r)].boolean { r } else { MaybeValue {} }; }
        if ctx.ir_values[the_value(r)].boolean { return MaybeValue {}; }
        return some_value(ir_convert(the_value(r), t));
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
    if kind == 0 || (x.b.past > 0 && flow_has_call(x.b)) { return MaybeValue {}; }
    let old = flow_read(v);
    var right = some_value(flow_constant(target.bits, target.signed, 1));
    if x.b.past > 0 {
        let r = flow_expression(the_node(x.b));
        if r.past == 0 || ctx.ir_values[the_value(r)].boolean { return MaybeValue {}; }
        right = some_value(ir_convert(the_value(r), t));
    }
    return some_value(ir_operation(kind, t, old, right));
}
// Copies a laid-out value of type `ty` from place p into the frame at
// `frame` plus `disp`: a scalar's store, an array's elements, a struct's
// fields.
recursive fn mem_copy_laid(p: FlowPlace, ty: TypeId, frame: i64, disp: i64) -> bool {
    if mem_bits(ty) > 0 {
        let v = mem_load(FlowPlace { ok: true, base: p.base, disp: p.disp, index: p.index, scale: p.scale, ty: some_type(ty) });
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp, ty: some_type(ty) }, v);
        return true;
    }
    let t = ctx.types[ty];
    if t.kind == T_ARRAY && mem_local_array(ty) {
        let elem = the_type(t.element);
        let size = ctx.types[elem].bytes;
        for k in t.count {
            let v = mem_load(FlowPlace { ok: true, base: p.base, disp: p.disp + k * size, index: p.index, scale: p.scale, ty: some_type(elem) });
            mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp + k * size, ty: some_type(elem) }, v);
        }
        return true;
    }
    if t.kind == T_STRUCT && mem_laid_struct(ty) {
        var off = 0;
        var f = t.first.past;
        while f > 0 {
            let ft = ctx.fielddefs[f - 1].ty;
            if !mem_copy_laid(FlowPlace { ok: true, base: p.base, disp: p.disp + off, index: p.index, scale: p.scale, ty: some_type(ft) }, ft, frame, disp + off) { return false; }
            off += ctx.types[ft].bytes;
            f = ctx.fielddefs[f - 1].next.past;
        }
        return true;
    }
    return false;
}
// Writes the value of node n, of laid-out type `ty`, into the frame at
// `frame` plus `disp`: a scalar, an array, a struct literal's fields, a
// call's flat struct result, or a value in memory. False where it is none
// of these.
recursive fn mem_store_init(n: NodeId, ty: TypeId, frame: i64, disp: i64) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_store_init(the_node(x.a), ty, frame, disp); }
    if flow_has_call(some_node(n)) && !mem_is_call(n) { return false; }
    if mem_bits(ty) > 0 {
        let v = flow_expression(n);
        if v.past == 0 || now.flow_failed || !flow_open() { return false; }
        var w = the_value(v);
        if flow_boolean(ty) { if !ctx.ir_values[w].boolean { return false; } }
        else { if ctx.ir_values[w].boolean { return false; } w = ir_convert(w, ty); }
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp, ty: some_type(ty) }, w);
        return true;
    }
    if mem_local_array(ty) {
        if mem_array_in_memory(n) {
            if decay(value_of(n)).ty != ty { return false; }
            let p = mem_place(n);
            if !p.ok || now.flow_failed || !flow_open() { return false; }
            return mem_copy_laid(p, ty, frame, disp);
        }
        let mark = ctx.flow_struct_values.len;
        if !mem_array_values(n, ty) { ctx.flow_struct_values.resize(mark); return false; }
        let elem = the_type(ctx.types[ty].element);
        let size = ctx.types[elem].bytes;
        var k = 0;
        while k < ctx.types[ty].count {
            mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp + k * size, ty: some_type(elem) }, ctx.flow_struct_values[mark + k]);
            k++;
        }
        ctx.flow_struct_values.resize(mark);
        return true;
    }
    if mem_laid_struct(ty) {
        if x.tag == N_CONSTRUCT {
            var e = x.first.past;
            var f = ctx.types[ty].first.past;
            var off = 0;
            while e > 0 && f > 0 {
                let init = ctx.nodes[ctx.edges[e - 1].value];
                if init.a.past == 0 { return false; }
                let ft = ctx.fielddefs[f - 1].ty;
                if !mem_store_init(the_node(init.a), ft, frame, disp + off) { return false; }
                off += ctx.types[ft].bytes;
                e = ctx.edges[e - 1].next.past; f = ctx.fielddefs[f - 1].next.past;
            }
            return e == 0 && f == 0;
        }
        if mem_is_call(n) && mem_flat(ty) {
            let mark = ctx.flow_struct_values.len;
            if !mem_struct_fields(n, ty) { ctx.flow_struct_values.resize(mark); return false; }
            var off = 0; var k = mark;
            var f = ctx.types[ty].first.past;
            while f > 0 {
                let ft = ctx.fielddefs[f - 1].ty;
                mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp + off, ty: some_type(ft) }, ctx.flow_struct_values[k]);
                off += ctx.types[ft].bytes; k++;
                f = ctx.fielddefs[f - 1].next.past;
            }
            ctx.flow_struct_values.resize(mark);
            return true;
        }
        if x.tag == N_NAME && x.symbol.past > 0 && mem_field_variable(the_symbol(x.symbol), 0) >= 0 && mem_flat(ty) {
            var off = 0;
            var f = ctx.types[ty].first.past;
            while f > 0 {
                let ft = ctx.fielddefs[f - 1].ty;
                let v = mem_field_variable(the_symbol(x.symbol), off);
                if v < 0 { return false; }
                mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp + off, ty: some_type(ft) }, flow_read(v));
                off += ctx.types[ft].bytes;
                f = ctx.fielddefs[f - 1].next.past;
            }
            return true;
        }
        let p = mem_place(n);
        if !p.ok || now.flow_failed || !flow_open() { return false; }
        return mem_copy_laid(p, ty, frame, disp);
    }
    return false;
}
// B3: a struct local in the frame, written from its initializer.
fn mem_bind_frame_struct(n: NodeId, s: SymbolId) -> bool {
    let x = ctx.nodes[n];
    now.flow_new = true;
    let ty = symbol_type(s);
    if x.b.past == 0 || child_count(the_node(x.b)) != 1 { flow_fail(); return true; }
    let init = the_node(first_child(the_node(x.b)));
    let frame = flow_frame_area(ctx.types[ty].bytes);
    if !mem_store_init(init, ty, frame, 0) { flow_fail(); return true; }
    ctx.flow_names.push(FlowName { symbol: s, variable: -1, kind: MEM_LOCAL, frame: frame });
    return true;
}
// A `let` or `var` binding of a slice or a struct value: its variables,
// written from the initializer. True where it took it (or failed).
fn mem_bind(n: NodeId, s: SymbolId) -> bool {
    let x = ctx.nodes[n];
    let ty = symbol_type(s);
    if mem_local_array(ty) { return mem_bind_array(n, s); }
    // B3: a struct with an array field, or a flat struct a use sent to the
    // frame (its address taken), lives in the frame.
    if mem_laid_struct(ty) && (!mem_flat(ty) || flow_in_memory(s)) { return mem_bind_frame_struct(n, s); }
    let kind = mem_kind(ty);
    if kind != MEM_SLICE && kind != MEM_STRUCT { return false; }
    if x.b.past == 0 || child_count(the_node(x.b)) != 1 { flow_fail(); return true; }
    let init = the_node(first_child(the_node(x.b)));
    if flow_has_call(some_node(init)) && !(kind == MEM_STRUCT && mem_is_call(init)) { flow_fail(); return true; }
    if kind == MEM_SLICE {
        let v = mem_slice_value(init);
        if !v.ok || now.flow_failed { flow_fail(); return true; }
        let d = flow_hidden(64, false); let l = flow_hidden(64, true);
        ctx.flow_names.push(FlowName { symbol: s, variable: d, len_var: l, kind: MEM_SLICE });
        flow_write(d, the_value(v.data)); flow_write(l, the_value(v.len));
        return true;
    }
    let mark = ctx.flow_struct_values.len;
    if !mem_struct_fields(init, ty) { flow_fail(); return true; }
    mem_struct_variables(s, ty);
    var off = 0; var k = mark;
    var f = ctx.types[ty].first.past;
    while f > 0 {
        flow_write(mem_field_variable(s, off), ctx.flow_struct_values[k]);
        off += ctx.types[ctx.fielddefs[f - 1].ty].bytes; k++;
        f = ctx.fielddefs[f - 1].next.past;
    }
    ctx.flow_struct_values.resize(mark);
    return true;
}
// Returns the struct value node n gives, as the function's result: in rax
// and rdx, its bytes in order (each field zero-extended and shifted to its
// offset), or stored where the hidden pointer points, which then leaves in
// rax.
fn mem_return_struct(n: NodeId) {
    let ty = now.flow_result_struct;
    if flow_has_call(some_node(n)) && !mem_is_call(n) { flow_fail(); return; }
    let mark = ctx.flow_struct_values.len;
    if !mem_struct_fields(n, the_type(ty)) { flow_fail(); return; }
    let st = the_type(ty);
    if now.flow_result_hidden >= 0 {
        let ptr = flow_read(now.flow_result_hidden);
        var off = 0; var k = mark;
        var f = ctx.types[st].first.past;
        // The result's stores (`exact`): what the caller reads back.
        now.mem_result_store = true;
        while f > 0 {
            let ft = ctx.fielddefs[f - 1].ty;
            mem_store(FlowPlace { ok: true, base: some_value(ptr), disp: off, ty: some_type(ft) }, ctx.flow_struct_values[k]);
            off += ctx.types[ft].bytes; k++;
            f = ctx.fielddefs[f - 1].next.past;
        }
        now.mem_result_store = false;
        ctx.flow_struct_values.resize(mark);
        flow_end(IR_RETURN, some_value(flow_read(now.flow_result_hidden)), -1, -1);
        return;
    }
    // Its two eightbytes (no local array: this function is in the lowering's
    // recursive cycle since B2.4's inlining).
    var word0 = mem_constant64(0); var word1 = mem_constant64(0);
    var off = 0; var k = mark;
    var f = ctx.types[st].first.past;
    while f > 0 {
        let ft = ctx.fielddefs[f - 1].ty;
        let bits = mem_bits(ft);
        var v = ctx.flow_struct_values[k];
        // A field's bits, zero-extended to 64.
        if ctx.ir_values[v].boolean { v = ir_value(IrValue { op: IR_CONVERT, bits: 64, signed: false, a: some_value(v) }); }
        else { v = ir_convert_to(ir_convert_to(v, bits, false), 64, false); }
        if off % 8 != 0 { v = ir_value(IrValue { op: IR_SHL, bits: 64, signed: false, a: some_value(v), b: some_value(flow_constant(64, true, ((off % 8) * 8) as! u64)) }); }
        if off / 8 == 0 { word0 = ir_value(IrValue { op: IR_OR, bits: 64, signed: false, a: some_value(word0), b: some_value(v) }); }
        else { word1 = ir_value(IrValue { op: IR_OR, bits: 64, signed: false, a: some_value(word1), b: some_value(v) }); }
        off += ctx.types[ft].bytes; k++;
        f = ctx.fielddefs[f - 1].next.past;
    }
    ctx.flow_struct_values.resize(mark);
    flow_end(IR_RETURN, some_value(word0), -1, -1);
    if mem_eightbytes(st) == 2 { ctx.ir_values[ctx.ir_values.len - 1].b = some_value(word1); }
}
// Each struct argument's fields, a variable each, taken from the
// eightbytes it arrived in: the field's bits at its offset, shifted down and
// narrowed to its type. False where one is not taken.
fn mem_unpack_struct_parameters(spec: Specialization) -> bool {
    var e = ctx.nodes[spec.parameters].first.past;
    while e > 0 {
        let symbol = ctx.nodes[ctx.edges[e - 1].value].symbol;
        let s = the_symbol(symbol);
        let view = flow_view_of(s);
        if view.variable >= 0 && view.kind == MEM_STRUCT {
            let ty = symbol_type(s);
            mem_struct_variables(s, ty);
            var off = 0;
            var f = ctx.types[ty].first.past;
            while f > 0 {
                let ft = ctx.fielddefs[f - 1].ty;
                // Eightbyte off / 8 (consecutive variables); a field that
                // straddles two (MEMORY class, B2.4) takes its high part
                // from the next.
                if off / 8 >= view.words { return false; }
                let word = view.variable + off / 8;
                var v = flow_read(word);
                let shift = (off % 8) * 8;
                if shift != 0 { v = ir_value(IrValue { op: IR_SHR, bits: 64, signed: false, a: some_value(v), b: some_value(flow_constant(64, true, shift as! u64)) }); }
                if shift + mem_bits(ft) > 64 {
                    if off / 8 + 1 >= view.words { return false; }
                    let hi = ir_value(IrValue { op: IR_SHL, bits: 64, signed: false, a: some_value(flow_read(word + 1)), b: some_value(flow_constant(64, true, (64 - shift) as! u64)) });
                    v = ir_value(IrValue { op: IR_OR, bits: 64, signed: false, a: some_value(v), b: some_value(hi) });
                }
                var w = ir_convert_to(v, mem_bits(ft), flow_signed(ft));
                if flow_boolean(ft) { w = ir_value(IrValue { op: IR_CONVERT, bits: 8, signed: false, a: some_value(v), boolean: true }); }
                flow_write(mem_field_variable(s, off), w);
                off += ctx.types[ft].bytes;
                f = ctx.fielddefs[f - 1].next.past;
            }
        }
        e = ctx.edges[e - 1].next.past;
    }
    return true;
}
