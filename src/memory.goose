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
// B3, --all: the address of the C's gg_asm_lits plus `constant` bytes, a
// string literal's. x86.goose addresses it `[rel gg_asm_lits+n]`.
const IR_LIT = 40;
// B2.4/B3: a local resizable array: its header in the frame (`frame`) and
// its stack at the function's base plus `count`.
const MEM_STACKED = 7;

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
    if t.kind == T_ARRAY && stacked(ty) { return t.element.past > 0 && (mem_bits(the_type(t.element)) > 0 || mem_laid_out(the_type(t.element), depth + 1) || ctx.types[the_type(t.element)].kind == T_SLICE); }
    if t.kind == T_ARRAY { return t.flags == 0 && t.count > 0 && t.size_class == 0 && mem_laid_out(the_type(t.element), depth + 1); }
    if t.kind == T_STRUCT {
        if (t.size_class != 0 && t.size_class != SIZE_ROOT) || t.first.past == 0 { return false; }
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
        // B3, --all: a reference to an integer, a boolean or a slice.
        if now.flow_all && (mem_bits(e) > 0 || ctx.types[e].kind == T_SLICE) { return MEM_REF; }
        return MEM_NONE;
    }
    if t.kind == T_SLICE && t.element.past > 0 {
        let e = the_type(t.element);
        if mem_bits(e) > 0 { return MEM_SLICE; }
        // B3, --all: a slice of structs, of slices, or of resizable arrays.
        if now.flow_all && (mem_laid_out(e, 0) || ctx.types[e].kind == T_SLICE || stacked(e)) { return MEM_SLICE; }
    }
    if t.kind == T_STRUCT && mem_flat(ty) && mem_laid_out(ty, 0) { return MEM_STRUCT; }
    // B3, --all: a laid-out struct that is not flat, kept in the frame.
    if now.flow_all && t.kind == T_STRUCT && mem_laid_out(ty, 0) { return MEM_STRUCT; }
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
        let ft = ctx.fielddefs[g - 1].ty;
        var size = ctx.types[ft].bytes;
        if size < 0 { size = c_layout_size(ft, 0); }
        if size < 0 { return -1; }
        off += size;
        g = ctx.fielddefs[g - 1].next.past;
    }
    return -1;
}
// Whether a flat struct goes in registers (SysV's INTEGER class): 16 bytes
// or fewer, each field at a multiple of its own size.
fn mem_in_registers(ty: TypeId) -> bool {
    if !mem_flat(ty) || ctx.types[ty].bytes > 16 { return false; }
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
    if t.kind != T_ARRAY || t.flags != 0 || t.count <= 0 || t.size_class != 0 || t.element.past == 0 { return false; }
    if mem_bits(the_type(t.element)) > 0 { return true; }
    // B3, --all: a local array of slices, kept in the frame.
    return now.flow_all && ctx.types[the_type(t.element)].kind == T_SLICE;
}
// B3, --all: a local resizable array of elements a load reads, or of slices.
fn mem_local_stacked(ty: TypeId) -> bool {
    let t = ctx.types[ty];
    return t.kind == T_ARRAY && stacked(ty) && t.element.past > 0 && (mem_bits(the_type(t.element)) > 0 || ctx.types[the_type(t.element)].kind == T_SLICE || mem_laid_out(the_type(t.element), 0));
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
    if mem_bits(ty) == 0 && !((k == T_STRUCT || k == T_ARRAY) && mem_laid_out(ty, 0)) && !(now.flow_all && stacked(ty)) { return false; }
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
    // Both constants: decided now. One that fails stays in C, unless --all
    // asks for the check the C makes, which panics.
    if x.op == IR_CONST && y.op == IR_CONST {
        let fails = if above { x.constant > y.constant } else { x.constant >= y.constant };
        if fails && !now.flow_all { flow_fail(); return; }
        if !fails { return; }
    }
    let helper = if above { HELPER_SLICE } else { HELPER_INDEX };
    let c = ir_value(IrValue { op: IR_CHECK, bits: 64, signed: false, a: some_value(index), b: some_value(length), constant: bit_of(above), index: helper });
    mem_effect(c);
}
// The byte size of an element or field: its C layout where `bytes` is not
// yet that (a struct, a slice).
fn mem_elem_bytes(ty: TypeId) -> i64 {
    let b = ctx.types[ty].bytes;
    if b > 0 { return b; }
    return c_layout_size(ty, 0);
}
// A place whose index scale x86 addressing takes (1, 2, 4 or 8): any other
// scale is multiplied into the base, so a load of a field of a 164-byte
// IrValue is `[base+disp]` after `base + index*164`.
fn mem_legal_place(p: FlowPlace) -> FlowPlace {
    if !p.ok || p.index.past == 0 { return p; }
    if p.scale == 1 || p.scale == 2 || p.scale == 4 || p.scale == 8 { return p; }
    var size = p.scale;
    if size <= 0 { size = mem_elem_bytes(the_type(p.ty)); }
    if size <= 0 { return FlowPlace {}; }
    let base = mem_address(FlowPlace { ok: true, base: p.base, disp: 0, index: p.index, scale: size, ty: p.ty });
    return FlowPlace { ok: true, base: some_value(base), disp: p.disp, ty: p.ty };
}
// A load of a scalar at place p.
fn mem_load(p0: FlowPlace) -> ValueId {
    let p = mem_legal_place(p0);
    let ty = the_type(p.ty);
    let v = ir_value(IrValue { op: IR_MLOAD, bits: mem_bits(ty), signed: flow_signed(ty), a: p.base, b: p.index, boolean: flow_boolean(ty), constant: p.disp as! u64, index: p.scale, epoch: now.mem_epoch });
    ctx.ir_values[v].seq = mem_next_seq();
    now.flow_memory = true;
    return v;
}
// A store of value v (of the place's type) at place p.
fn mem_store(p0: FlowPlace, v: ValueId) {
    let p = mem_legal_place(p0);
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
    // B3, --all: a struct literal, written to the frame, so a field of it
    // can be read (`Value { ty: t }.ty`).
    if now.flow_all && x.tag == N_CONSTRUCT && x.ty.past > 0 && mem_laid_struct(the_type(x.ty)) {
        let ty = the_type(x.ty);
        var bytes = ctx.types[ty].bytes;
        if bytes <= 0 { bytes = c_layout_size(ty, 0); }
        if bytes <= 0 { return FlowPlace {}; }
        let tmp = flow_frame_area(bytes);
        if !mem_store_init(n, ty, tmp, 0) || now.flow_failed || !flow_open() { return FlowPlace {}; }
        return FlowPlace { ok: true, base: some_value(mem_frame(tmp)), ty: some_type(ty) };
    }
    // B3, --all: a call of a struct result, written to the frame.
    if now.flow_all && x.tag == N_CALL && x.ty.past > 0 && ctx.types[the_type(x.ty)].kind == T_STRUCT && mem_laid_struct(the_type(x.ty)) {
        let ty = the_type(x.ty);
        if !mem_flat(ty) {
            if !mem_call_struct(n, ty) || now.flow_failed || !flow_open() || now.mem_struct_area < 0 { return FlowPlace {}; }
            return FlowPlace { ok: true, base: some_value(mem_frame(now.mem_struct_area)), ty: some_type(ty) };
        }
        let mark = ctx.flow_struct_values.len;
        if !mem_call_struct(n, ty) || now.flow_failed || !flow_open() { ctx.flow_struct_values.resize(mark); return FlowPlace {}; }
        let tmp = flow_frame_area(ctx.types[ty].bytes);
        var off = 0; var k = mark;
        var f = ctx.types[ty].first.past;
        while f > 0 {
            let ft = ctx.fielddefs[f - 1].ty;
            mem_store(FlowPlace { ok: true, base: some_value(mem_frame(tmp)), disp: off, ty: some_type(ft) }, ctx.flow_struct_values[k]);
            off += ctx.types[ft].bytes; k++;
            f = ctx.fielddefs[f - 1].next.past;
        }
        ctx.flow_struct_values.resize(mark);
        return FlowPlace { ok: true, base: some_value(mem_frame(tmp)), ty: some_type(ty) };
    }
    if x.tag == N_NAME {
        // A local array (B2.4): in the frame, its area; in variables, it has
        // no place, and goes to the frame.
        if x.symbol.past > 0 {
            let view = flow_view_of(the_symbol(x.symbol));
            if view.kind == MEM_LOCAL { return FlowPlace { ok: true, base: some_value(mem_frame(view.frame)), ty: some_type(symbol_type(the_symbol(x.symbol))) }; }
            if view.kind == MEM_STACKED { return FlowPlace { ok: true, base: some_value(mem_frame(view.frame)), ty: some_type(symbol_type(the_symbol(x.symbol))) }; }
            // B3, --all: a captured local of the parent, in the C frame.
            if outer_captured(the_symbol(x.symbol)) { return capture_place(the_symbol(x.symbol)); }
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
        if ctx.types[at].kind == T_SLICE || (now.flow_all && stacked(at)) {
            let s = if stacked(at) { mem_stacked_slice(a) } else { mem_slice_value(a) };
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
            return FlowPlace { ok: true, base: data, index: i, scale: mem_elem_bytes(elem), ty: some_type(elem) };
        }
        if ctx.types[at].kind == T_ARRAY && ctx.types[at].flags == 0 {
            var p = mem_place(a);
            if !p.ok { return FlowPlace {}; }
            if p.index.past > 0 {
                if !now.flow_all { return FlowPlace {}; }
                p.base = some_value(mem_address(p));
                p.disp = 0; p.index = MaybeValue {}; p.scale = 1;
            }
            let elem = the_type(ctx.types[at].element);
            let size = mem_elem_bytes(elem);
            if size <= 0 { return FlowPlace {}; }
            if !now.flow_all && size != 1 && size != 2 && size != 4 && size != 8 { return FlowPlace {}; }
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
        if outer_captured(the_symbol(x.symbol)) && mem_kind(symbol_type(the_symbol(x.symbol))) == MEM_SLICE {
            let p = capture_place(the_symbol(x.symbol));
            if !p.ok { return FlowSlice {}; }
            let data = mem_load64(FlowPlace { ok: true, base: p.base, disp: p.disp, ty: some_type(integer_type(8, true)) }, false);
            let len = mem_load64(FlowPlace { ok: true, base: p.base, disp: p.disp + 8, ty: some_type(integer_type(8, false)) }, true);
            return FlowSlice { ok: true, data: some_value(data), len: some_value(len) };
        }
        if view.kind == MEM_REF && view.variable >= 0 && now.flow_all && ctx.types[symbol_type(the_symbol(x.symbol))].kind == T_REFERENCE && ctx.types[the_type(ctx.types[symbol_type(the_symbol(x.symbol))].element)].kind == T_SLICE {
            let p = FlowPlace { ok: true, base: some_value(flow_read(view.variable)), ty: ctx.types[symbol_type(the_symbol(x.symbol))].element };
            let data = mem_load64(p, false);
            let len = mem_load64(FlowPlace { ok: true, base: p.base, disp: 8, ty: p.ty }, true);
            return FlowSlice { ok: true, data: some_value(data), len: some_value(len) };
        }
        if view.variable < 0 || view.kind != MEM_SLICE { return FlowSlice {}; }
        return FlowSlice { ok: true, data: some_value(flow_read(view.variable)), len: some_value(flow_read(view.len_var)) };
    }
    // B3, --all: an element of an array or slice of slices.
    if now.flow_all && x.tag == N_INDEX && x.ty.past > 0 && ctx.types[the_type(x.ty)].kind == T_SLICE {
        let p = mem_place(n);
        if !p.ok || now.flow_failed || !flow_open() { return FlowSlice {}; }
        let data = mem_load64(FlowPlace { ok: true, base: p.base, disp: p.disp, index: p.index, scale: p.scale, ty: p.ty }, false);
        let len = mem_load64(FlowPlace { ok: true, base: p.base, disp: p.disp + 8, index: p.index, scale: p.scale, ty: p.ty }, true);
        return FlowSlice { ok: true, data: some_value(data), len: some_value(len) };
    }
    // B3, --all: a string literal, a slice field, a call of a slice result,
    // `str(...)`, or a resizable array viewed as a slice.
    if now.flow_all && x.tag == N_STRING {
        let s = ctx.tokens[x.token].text;
        let off = mem_intern_lit(s);
        return FlowSlice { ok: true, data: some_value(mem_lit(off)), len: some_value(mem_constant64(s.len as! u64)) };
    }
    if now.flow_all && x.tag == N_MEMBER && x.a.past > 0 && x.ty.past > 0 && ctx.types[the_type(x.ty)].kind == T_SLICE {
        let p0 = mem_place(n);
        let p = mem_legal_place(p0);
        if !p.ok || now.flow_failed || !flow_open() { return FlowSlice {}; }
        let data = mem_load64(p, false);
        let len = mem_load64(FlowPlace { ok: true, base: p.base, disp: p.disp + 8, index: p.index, scale: p.scale, ty: p.ty }, true);
        return FlowSlice { ok: true, data: some_value(data), len: some_value(len) };
    }
    if now.flow_all && x.tag == N_CALL && x.builtin == 21 { return mem_str_slice(n); }
    if now.flow_all && x.tag == N_CALL && x.builtin == 0 { return mem_call_slice(n); }
    if now.flow_all && x.ty.past > 0 && stacked(decay(value_of(n)).ty) { return mem_stacked_slice(n); }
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
        } else if now.flow_all && stacked(at) {
            let s = mem_stacked_slice(a);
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
    // B3, --all: an `if` of slice values, each arm written into hidden
    // data and length variables.
    if now.flow_all && x.tag == N_IF && x.a.past > 0 && x.b.past > 0 && x.c.past > 0 {
        let c = flow_expression(the_node(x.a));
        if c.past == 0 || !ctx.ir_values[the_value(c)].boolean || !flow_open() { return FlowSlice {}; }
        let d = flow_hidden(64, false); let l = flow_hidden(64, true);
        let then_block = flow_new_block(); let else_block = flow_new_block(); let join = flow_new_block();
        flow_end(IR_BRANCH, c, then_block, else_block);
        flow_start(then_block);
        let a = mem_slice_if_arm(the_node(x.b));
        if !a.ok || now.flow_failed || !flow_open() { return FlowSlice {}; }
        flow_write(d, the_value(a.data)); flow_write(l, the_value(a.len));
        flow_jump(join);
        flow_start(else_block);
        let b = mem_slice_if_arm(the_node(x.c));
        if !b.ok || now.flow_failed || !flow_open() { return FlowSlice {}; }
        flow_write(d, the_value(b.data)); flow_write(l, the_value(b.len));
        flow_jump(join);
        flow_start(join);
        return FlowSlice { ok: true, data: some_value(flow_read(d)), len: some_value(flow_read(l)) };
    }
    return FlowSlice {};
}
recursive fn mem_slice_if_arm(n: NodeId) -> FlowSlice {
    let arm = flow_arm(some_node(n));
    if arm.past > 0 { return mem_slice_value(the_node(arm)); }
    if ctx.nodes[n].tag == N_IF { return mem_slice_value(n); }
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
    // B3, --all: an `if` of struct values, stored to a temporary, then its fields.
    if now.flow_all && x.tag == N_IF && x.a.past > 0 && x.b.past > 0 && x.c.past > 0 {
        var bytes = ctx.types[ty].bytes;
        if bytes <= 0 { bytes = c_layout_size(ty, 0); }
        if bytes <= 0 { return false; }
        let tmp = flow_frame_area(bytes);
        if !mem_store_init(n, ty, tmp, 0) || now.flow_failed || !flow_open() { return false; }
        var off = 0;
        var f = ctx.types[ty].first.past;
        while f > 0 {
            let ft = ctx.fielddefs[f - 1].ty;
            ctx.flow_struct_values.push(mem_load(FlowPlace { ok: true, base: some_value(mem_frame(tmp)), disp: off, ty: some_type(ft) }));
            off += ctx.types[ft].bytes;
            f = ctx.fielddefs[f - 1].next.past;
        }
        return true;
    }
    if x.tag == N_CALL {
        if now.flow_all && !mem_flat(ty) {
            if !mem_call_struct(n, ty) || now.flow_failed || !flow_open() || now.mem_struct_area < 0 { return false; }
            var off = 0;
            var f = ctx.types[ty].first.past;
            while f > 0 {
                let ft = ctx.fielddefs[f - 1].ty;
                ctx.flow_struct_values.push(mem_load(FlowPlace { ok: true, base: some_value(mem_frame(now.mem_struct_area)), disp: off, ty: some_type(ft) }));
                off += ctx.types[ft].bytes;
                f = ctx.fielddefs[f - 1].next.past;
            }
            return true;
        }
        return mem_call_struct(n, ty);
    }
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
recursive fn mem_call_struct(n: NodeId, ty: TypeId) -> bool {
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
        now.mem_struct_area = area;
    }
    ctx.flow_callees.push(id);
    let r = flow_emit_call(id, args, if memory { 0 } else { 64 }, false, false, base_slot);
    ctx.flow_call_args.resize(args); ctx.flow_call_slots.resize(slots);
    var w1 = MaybeValue {};
    if !memory && mem_eightbytes(ty) == 2 { w1 = some_value(ir_value(IrValue { op: IR_RESULT, bits: 64, signed: false, index: 1 })); }
    if now.flow_all && !mem_flat(ty) { return memory; }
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
    // A constant index out of bounds panics in the C: that stays in C,
    // unless --all sends the array to the frame, where the check panics.
    if c.constant >= view.count as! u64 {
        if now.flow_all { flow_sroa_fail(view.root); return -2; }
        flow_fail(); return -2;
    }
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
    if now.flow_all && ctx.types[the_type(t.element)].kind == T_SLICE { return mem_bind_slice_array(n, s); }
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
    let size = mem_elem_bytes(elem);
    if now.flow_each_data >= 0 {
        return some_value(mem_load(FlowPlace { ok: true, base: some_value(flow_read(now.flow_each_data)), index: some_value(i), scale: size, ty: some_type(elem) }));
    }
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
recursive fn mem_slice_of(n: NodeId) -> FlowSlice {
    let t = decay(value_of(n)).ty;
    if ctx.types[t].kind == T_SLICE { return mem_slice_value(n); }
    if now.flow_all && stacked(t) { return mem_stacked_slice(n); }
    if now.flow_all && ctx.nodes[n].tag == N_STRING { return mem_slice_value(n); }
    if ctx.types[t].kind == T_ARRAY && ctx.types[t].flags == 0 && ctx.types[t].count > 0 {
        let a = flow_address_of(n, false);
        if a.variable != -2 { return FlowSlice {}; }
        return FlowSlice { ok: true, data: some_value(a.value as ValueId), len: some_value(mem_constant64(ctx.types[t].count as! u64)) };
    }
    if now.flow_all && ctx.nodes[n].tag == N_ARRAY && child_count(n) == 0 {
        return FlowSlice { ok: true, data: some_value(flow_constant(64, false, 0)), len: some_value(mem_constant64(0)) };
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
            } else if now.flow_all && stacked(at) {
                let s = mem_stacked_slice(a);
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
        if p.ok && !now.flow_failed && flow_open() { return some_value(mem_load(p)); }
        // B3, --all: a scalar field of a struct value that has no place,
        // such as `decay(Value { ty: t }).ty`.
        if now.flow_all && x.tag == N_MEMBER && x.a.past > 0 && x.field.past > 0 && !now.flow_failed && flow_open() {
            let owner = decay(value_of(the_node(x.a))).ty;
            if ctx.types[owner].kind == T_STRUCT {
                let mark = ctx.flow_struct_values.len;
                if mem_struct_fields(the_node(x.a), owner) && !now.flow_failed && flow_open() {
                    var off = 0; var k = mark;
                    var f = ctx.types[owner].first.past;
                    let want = mem_field_offset(owner, the_field(x.field));
                    while f > 0 && k < ctx.flow_struct_values.len {
                        if off == want {
                            let v = ctx.flow_struct_values[k];
                            ctx.flow_struct_values.resize(mark);
                            return some_value(v);
                        }
                        off += ctx.types[ctx.fielddefs[f - 1].ty].bytes; k++;
                        f = ctx.fielddefs[f - 1].next.past;
                    }
                }
                ctx.flow_struct_values.resize(mark);
            }
        }
        return MaybeValue {};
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
            if flow_has_call(x.b) && !now.flow_all { flow_fail(); return true; }
            let v = mem_slice_value(the_node(x.b));
            if !v.ok { flow_fail(); return true; }
            flow_write(view.variable, the_value(v.data)); flow_write(view.len_var, the_value(v.len));
            if now.flow_all { capture_sync_symbol(s); }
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
    var scalar_ref = false;
    if now.flow_all && t.tag == N_NAME && t.symbol.past > 0 {
        let view = flow_view_of(the_symbol(t.symbol));
        if view.kind == MEM_REF && view.variable >= 0 && t.ty.past > 0 && mem_bits(the_type(t.ty)) > 0 { scalar_ref = true; }
        // A scalar local whose address was taken lives in the frame.
        if view.kind == MEM_LOCAL && view.frame >= 0 && t.ty.past > 0 && mem_bits(the_type(t.ty)) > 0 { scalar_ref = true; }
    }
    if t.tag != N_INDEX && t.tag != N_MEMBER && !scalar_global && !scalar_ref { return false; }
    // B3, --all: a slice field or element, stored as its data and length.
    if now.flow_all && op == "=" && x.b.past > 0 && t.ty.past > 0 && ctx.types[the_type(t.ty)].kind == T_SLICE {
        // The value first, then the place: a call on the right keeps nothing
        // of a global field across it.
        let v = mem_slice_value(the_node(x.b));
        if !v.ok || now.flow_failed || !flow_open() { flow_fail(); return true; }
        let p0 = mem_place(target);
        let p = mem_legal_place(p0);
        if !p.ok || now.flow_failed || !flow_open() { flow_fail(); return true; }
        mem_store(FlowPlace { ok: true, base: p.base, disp: p.disp, index: p.index, scale: p.scale, ty: some_type(integer_type(8, true)) }, the_value(v.data));
        mem_store(FlowPlace { ok: true, base: p.base, disp: p.disp + 8, index: p.index, scale: p.scale, ty: some_type(integer_type(8, false)) }, ir_convert_to(the_value(v.len), 64, true));
        return true;
    }
    // B3, --all: a whole struct at a place, stored from a temporary.
    if now.flow_all && op == "=" && x.b.past > 0 && t.ty.past > 0 && mem_laid_struct(the_type(t.ty)) {
        let ty = the_type(t.ty);
        let tmp = flow_frame_area(ctx.types[ty].bytes);
        if !mem_store_init(the_node(x.b), ty, tmp, 0) || now.flow_failed || !flow_open() { flow_fail(); return true; }
        let p0 = mem_place(target);
        let p = mem_legal_place(p0);
        if !p.ok || now.flow_failed || !flow_open() { flow_fail(); return true; }
        if !mem_copy_from_frame(tmp, 0, p, ty) { flow_fail(); }
        return true;
    }
    var tty = if t.ty.past > 0 { the_type(t.ty) } else { 0 as TypeId };
    if now.flow_all && t.ty.past > 0 && ctx.types[tty].kind == T_REFERENCE && ctx.types[tty].element.past > 0 { tty = the_type(ctx.types[tty].element); }
    if t.ty.past == 0 || mem_bits(tty) == 0 { flow_fail(); return true; }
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
    // A call or an `if` value on the right ends the block: --all evaluates
    // the right side first where the place is a global (no index to keep),
    // then the place; without --all it stays in C.
    let splits = x.b.past > 0 && flow_has_call(x.b);
    if splits && !now.flow_all { flow_fail(); return true; }
    if splits && (mem_global_rooted(target) || now.flow_all) {
        let ty = the_type(t.ty);
        var right = MaybeValue {};
        if op == "=" {
            right = flow_expression(the_node(x.b));
        } else if x.b.past > 0 {
            right = flow_expression(the_node(x.b));
        }
        if op != "++" && op != "--" && (right.past == 0 || now.flow_failed || !flow_open()) { flow_fail(); return true; }
        let p = mem_place(target);
        if !p.ok || now.flow_failed || !flow_open() { flow_fail(); return true; }
        var value = MaybeValue {};
        if op == "=" {
            if flow_boolean(ty) { if !ctx.ir_values[the_value(right)].boolean { flow_fail(); return true; } value = right; }
            else { if ctx.ir_values[the_value(right)].boolean { flow_fail(); return true; } value = some_value(ir_convert(the_value(right), ty)); }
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
            var r = some_value(flow_constant(mem_bits(ty), flow_signed(ty), 1));
            if right.past > 0 { r = some_value(ir_convert(the_value(right), ty)); }
            if divide { value = flow_divide(op[..1], ty, old, the_value(r)); }
            else { value = some_value(ir_operation(kind, ty, old, r)); }
            if value.past == 0 || now.flow_failed || !flow_open() { flow_fail(); return true; }
        }
        mem_store(p, the_value(value));
        return true;
    }
    if splits { flow_fail(); return true; }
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
        if flow_has_call(some_node(rhs)) && !now.flow_all { return false; }
        let v = mem_slice_value(rhs);
        if !v.ok || now.flow_failed || !flow_open() { return false; }
        mem_global_store_word(off, the_value(v.data));
        mem_global_store_word(off + 8, the_value(v.len));
        return true;
    }
    if t.kind == T_STRUCT {
        if now.flow_all && !mem_flat(ty) && mem_laid_struct(ty) {
            let tmp = flow_frame_area(t.bytes);
            if !mem_store_init(rhs, ty, tmp, 0) || now.flow_failed || !flow_open() { return false; }
            var o = 0;
            while o + 8 <= t.bytes {
                let v = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(tmp)), disp: o, ty: some_type(integer_type(8, false)) }, false);
                mem_global_store_word(off + o, v);
                o += 8;
            }
            while o < t.bytes {
                let v = mem_load(FlowPlace { ok: true, base: some_value(mem_frame(tmp)), disp: o, ty: some_type(integer_type(1, true)) });
                mem_store(FlowPlace { ok: true, base: some_value(mem_global(0)), disp: off + o, ty: some_type(integer_type(1, true)) }, v);
                o++;
            }
            return true;
        }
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
        var size = mem_elem_bytes(elem);
        if size <= 0 { return false; }
        for k in t.count {
            if !mem_copy_laid(FlowPlace { ok: true, base: p.base, disp: p.disp + k * size, index: p.index, scale: p.scale, ty: some_type(elem) }, elem, frame, disp + k * size) { return false; }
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
    if t.kind == T_SLICE || t.kind == T_REFERENCE {
        let data = mem_load64(FlowPlace { ok: true, base: p.base, disp: p.disp, index: p.index, scale: p.scale, ty: some_type(integer_type(8, true)) }, false);
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp, ty: some_type(integer_type(8, true)) }, data);
        if t.kind == T_SLICE || stacked(the_type(t.element)) {
            let len = mem_load64(FlowPlace { ok: true, base: p.base, disp: p.disp + 8, index: p.index, scale: p.scale, ty: some_type(integer_type(8, false)) }, true);
            mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp + 8, ty: some_type(integer_type(8, false)) }, len);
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
    if mem_bits(ty) > 0 {
        let v = flow_expression(n);
        if v.past == 0 || now.flow_failed || !flow_open() { return false; }
        var w = the_value(v);
        if flow_boolean(ty) { if !ctx.ir_values[w].boolean { return false; } }
        else { if ctx.ir_values[w].boolean { return false; } w = ir_convert(w, ty); }
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp, ty: some_type(ty) }, w);
        return true;
    }
    if flow_has_call(some_node(n)) && !mem_is_call(n) && !(now.flow_all && (x.tag == N_IF || x.tag == N_CONSTRUCT || x.tag == N_INIT || x.tag == N_INDEX || x.tag == N_MEMBER)) { return false; }
    if now.flow_all && ctx.types[ty].kind == T_SLICE {
        let s = mem_slice_of(n);
        if !s.ok || now.flow_failed || !flow_open() { return false; }
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp, ty: some_type(integer_type(8, true)) }, the_value(s.data));
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp + 8, ty: some_type(integer_type(8, false)) }, ir_convert_to(the_value(s.len), 64, true));
        return true;
    }
    if mem_local_array(ty) {
        if mem_array_in_memory(n) {
            if decay(value_of(n)).ty != ty { return false; }
            let p = mem_place(n);
            if !p.ok || now.flow_failed || !flow_open() { return false; }
            return mem_copy_laid(p, ty, frame, disp);
        }
        let elem = the_type(ctx.types[ty].element);
        var size = mem_elem_bytes(elem);
        if size <= 0 { return false; }
        // B3, --all: an array of slices, each element stored as its two words.
        if now.flow_all && ctx.types[elem].kind == T_SLICE {
            if x.tag != N_ARRAY { return false; }
            var e = x.first.past; var k = 0;
            while e > 0 && k < ctx.types[ty].count {
                if !mem_store_init(ctx.edges[e - 1].value, elem, frame, disp + k * size) { return false; }
                k++; e = ctx.edges[e - 1].next.past;
            }
            return k == ctx.types[ty].count && e == 0;
        }
        let mark = ctx.flow_struct_values.len;
        if !mem_array_values(n, ty) { ctx.flow_struct_values.resize(mark); return false; }
        var k = 0;
        while k < ctx.types[ty].count {
            mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp + k * size, ty: some_type(elem) }, ctx.flow_struct_values[mark + k]);
            k++;
        }
        ctx.flow_struct_values.resize(mark);
        return true;
    }
    if mem_laid_struct(ty) {
        // B3, --all: an `if` of struct values, each arm stored here.
        if now.flow_all && x.tag == N_IF && x.a.past > 0 && x.b.past > 0 && x.c.past > 0 {
            let c = flow_expression(the_node(x.a));
            if c.past == 0 || !ctx.ir_values[the_value(c)].boolean || !flow_open() { return false; }
            let then_block = flow_new_block(); let else_block = flow_new_block(); let join = flow_new_block();
            flow_end(IR_BRANCH, c, then_block, else_block);
            flow_start(then_block);
            if !mem_store_init_arm(the_node(x.b), ty, frame, disp) { return false; }
            if flow_open() { flow_jump(join); }
            flow_start(else_block);
            if !mem_store_init_arm(the_node(x.c), ty, frame, disp) { return false; }
            if flow_open() { flow_jump(join); }
            flow_start(join);
            return !now.flow_failed;
        }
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
        if mem_is_call(n) && now.flow_all && !mem_flat(ty) {
            if !mem_call_struct(n, ty) || now.flow_failed || !flow_open() || now.mem_struct_area < 0 { return false; }
            return mem_copy_laid(FlowPlace { ok: true, base: some_value(mem_frame(now.mem_struct_area)), ty: some_type(ty) }, ty, frame, disp);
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
recursive fn mem_store_init_arm(n: NodeId, ty: TypeId, frame: i64, disp: i64) -> bool {
    let arm = flow_arm(some_node(n));
    if arm.past > 0 { return mem_store_init(the_node(arm), ty, frame, disp); }
    if ctx.nodes[n].tag == N_IF { return mem_store_init(n, ty, frame, disp); }
    return false;
}
// Copies a laid-out value from the frame at `frame` plus `disp` to place p.
recursive fn mem_copy_from_frame(frame: i64, disp: i64, p: FlowPlace, ty: TypeId) -> bool {
    if mem_bits(ty) > 0 {
        let v = mem_load(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp, ty: some_type(ty) });
        mem_store(FlowPlace { ok: true, base: p.base, disp: p.disp, index: p.index, scale: p.scale, ty: some_type(ty) }, v);
        return true;
    }
    let t = ctx.types[ty];
    if t.kind == T_ARRAY && mem_local_array(ty) {
        let elem = the_type(t.element);
        var size = mem_elem_bytes(elem);
        if size <= 0 { return false; }
        for k in t.count {
            if !mem_copy_from_frame(frame, disp + k * size, FlowPlace { ok: true, base: p.base, disp: p.disp + k * size, index: p.index, scale: p.scale, ty: some_type(elem) }, elem) { return false; }
        }
        return true;
    }
    if t.kind == T_STRUCT && mem_laid_struct(ty) {
        var off = 0;
        var f = t.first.past;
        while f > 0 {
            let ft = ctx.fielddefs[f - 1].ty;
            if !mem_copy_from_frame(frame, disp + off, FlowPlace { ok: true, base: p.base, disp: p.disp + off, index: p.index, scale: p.scale, ty: some_type(ft) }, ft) { return false; }
            off += ctx.types[ft].bytes;
            f = ctx.fielddefs[f - 1].next.past;
        }
        return true;
    }
    if t.kind == T_SLICE || t.kind == T_REFERENCE {
        let data = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp, ty: some_type(integer_type(8, true)) }, false);
        mem_store(FlowPlace { ok: true, base: p.base, disp: p.disp, index: p.index, scale: p.scale, ty: some_type(integer_type(8, true)) }, data);
        if t.kind == T_SLICE || stacked(the_type(t.element)) {
            let len = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: disp + 8, ty: some_type(integer_type(8, false)) }, true);
            mem_store(FlowPlace { ok: true, base: p.base, disp: p.disp + 8, index: p.index, scale: p.scale, ty: some_type(integer_type(8, false)) }, len);
        }
        return true;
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
recursive fn mem_bind(n: NodeId, s: SymbolId) -> bool {
    let x = ctx.nodes[n];
    let ty = symbol_type(s);
    if mem_local_array(ty) { return mem_bind_array(n, s); }
    if now.flow_all && mem_local_stacked(ty) { return mem_bind_stacked(n, s); }
    // B3: a struct with an array field, or a flat struct a use sent to the
    // frame (its address taken), lives in the frame.
    if mem_laid_struct(ty) && (!mem_flat(ty) || flow_in_memory(s)) { return mem_bind_frame_struct(n, s); }
    let kind = mem_kind(ty);
    // B3, --all: `let r = array` of a resizable array is a reference to it.
    if now.flow_all && kind == MEM_REF { return mem_bind_ref(n, s); }
    if kind != MEM_SLICE && kind != MEM_STRUCT { return false; }
    if x.b.past == 0 || child_count(the_node(x.b)) != 1 { flow_fail(); return true; }
    let init = the_node(first_child(the_node(x.b)));
    if flow_has_call(some_node(init)) && !(kind == MEM_STRUCT && mem_is_call(init)) && !(now.flow_all && kind == MEM_SLICE) && !(now.flow_all && kind == MEM_STRUCT) { flow_fail(); return true; }
    if kind == MEM_SLICE {
        let v = mem_slice_value(init);
        if !v.ok || now.flow_failed { flow_fail(); return true; }
        let d = flow_hidden(64, false); let l = flow_hidden(64, true);
        ctx.flow_names.push(FlowName { symbol: s, variable: d, len_var: l, kind: MEM_SLICE });
        flow_write(d, the_value(v.data)); flow_write(l, the_value(v.len));
        if now.flow_all { capture_sync_symbol(s); }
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
// A `let` of a reference: a fat reference to a resizable array (header and
// stack), or a thin pointer.
recursive fn mem_bind_ref(n: NodeId, s: SymbolId) -> bool {
    let x = ctx.nodes[n];
    now.flow_new = true;
    let ty = symbol_type(s);
    if x.b.past == 0 || child_count(the_node(x.b)) != 1 { flow_fail(); return true; }
    let init = the_node(first_child(the_node(x.b)));
    if mem_fat_ref(ty) {
        let held = mem_stacked_of(init);
        if !held.ok || now.flow_failed || !flow_open() { flow_fail(); return true; }
        let h = flow_hidden(64, false); let st = flow_hidden(64, false);
        ctx.flow_names.push(FlowName { symbol: s, variable: h, len_var: st, kind: MEM_REF });
        flow_write(h, the_value(held.header)); flow_write(st, mem_stack_word(held));
        return true;
    }
    let addr = flow_address_of(init, false);
    if addr.variable != -2 || now.flow_failed || !flow_open() { flow_fail(); return true; }
    let h = flow_hidden(64, false);
    ctx.flow_names.push(FlowName { symbol: s, variable: h, kind: MEM_REF });
    flow_write(h, addr.value as ValueId);
    return true;
}
// Returns the struct value node n gives, as the function's result: in rax
// and rdx, its bytes in order (each field zero-extended and shifted to its
// offset), or stored where the hidden pointer points, which then leaves in
// rax.
recursive fn mem_return_struct(n: NodeId) {
    let ty = now.flow_result_struct;
    // A construct whose field is a call is stored field by field below.
    // B3, --all: a field that calls, or an `if` that is no select (a
    // comparison of struct fields), is taken too.
    if flow_has_call(some_node(n)) && !mem_is_call(n) && !now.flow_all { flow_fail(); return; }
    if now.flow_all && !mem_flat(the_type(ty)) {
        if now.flow_result_hidden < 0 { flow_fail(); return; }
        let bytes = ctx.types[the_type(ty)].bytes;
        let tmp = flow_frame_area(bytes);
        if !mem_store_init(n, the_type(ty), tmp, 0) || now.flow_failed || !flow_open() { flow_fail(); return; }
        let ptr = flow_read(now.flow_result_hidden);
        now.mem_result_store = true;
        var off = 0;
        while off + 8 <= bytes {
            let v = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(tmp)), disp: off, ty: some_type(integer_type(8, false)) }, false);
            mem_store(FlowPlace { ok: true, base: some_value(ptr), disp: off, ty: some_type(integer_type(8, false)) }, v);
            off += 8;
        }
        while off < bytes {
            let v = mem_load(FlowPlace { ok: true, base: some_value(mem_frame(tmp)), disp: off, ty: some_type(integer_type(1, true)) });
            mem_store(FlowPlace { ok: true, base: some_value(ptr), disp: off, ty: some_type(integer_type(1, true)) }, v);
            off++;
        }
        now.mem_result_store = false;
        mem_close_stacks();
        flow_end(IR_RETURN, some_value(flow_read(now.flow_result_hidden)), -1, -1);
        return;
    }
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
    mem_close_stacks();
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
            if !mem_flat(ty) { e = ctx.edges[e - 1].next.past; continue; }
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

// ---- B3, --all: slices as results, string literals, resizable arrays ----------

// A 64-bit load at a place of no index.
fn mem_load64(p0: FlowPlace, signed: bool) -> ValueId {
    let p = mem_legal_place(p0);
    let v = ir_value(IrValue { op: IR_MLOAD, bits: 64, signed: signed, a: p.base, b: p.index, constant: p.disp as! u64, index: if p.index.past > 0 { p.scale } else { 1 }, epoch: now.mem_epoch });
    ctx.ir_values[v].seq = mem_next_seq();
    now.flow_memory = true;
    return v;
}
// Interns string s in gg_asm_lits and returns its offset.
fn mem_intern_lit(s: const u8[:]) -> i64 {
    now.flow_lits = true;
    now.flow_helpers |= 1 << HELPER_LITS;
    if ctx.asm_lit_bytes.len == 0 { ctx.asm_lit_bytes.push(0); }
    var i = 0;
    while i + s.len <= ctx.asm_lit_bytes.len {
        var same = true;
        for k in s.len { if ctx.asm_lit_bytes[i + k] != s[k] { same = false; } }
        if same { return i; }
        i++;
    }
    let off = ctx.asm_lit_bytes.len;
    for c in s { ctx.asm_lit_bytes.push(c); }
    return off;
}
fn mem_lit(off: i64) -> ValueId {
    now.flow_lits = true;
    now.flow_helpers |= 1 << HELPER_LITS;
    return ir_value(IrValue { op: IR_LIT, bits: 64, signed: false, constant: off as! u64 });
}
// The stack slot of global s, as prepare_emission numbers them: 0 on.
fn global_stack_slot(s: SymbolId) -> i64 {
    var slot = 0;
    for g, i in ctx.symbols {
        if g.kind != 2 || g.scope != 0 || g.ty.past == 0 { continue; }
        let ty = the_type(g.ty);
        let slots = if stacked(ty) { 1 } else { ctx.types[ty].slots };
        if (i as SymbolId) == s { return slot; }
        slot += slots;
    }
    return -1;
}
// The stack id of a resizable array node, or -1.
recursive fn mem_stacked_stack(n: NodeId) -> i64 {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_stacked_stack(the_node(x.a)); }
    if x.tag == N_NAME && x.symbol.past > 0 {
        let s = the_symbol(x.symbol);
        let view = flow_view_of(s);
        if view.kind == MEM_STACKED { return view.count; }
        if view.kind == MEM_REF && view.len_var >= 0 { return -2; }
        if view.variable < 0 && ctx.symbols[s].scope == 0 && stacked(symbol_type(s)) { return global_stack_slot(s); }
        return -1;
    }
    if x.tag == N_MEMBER && x.a.past > 0 && x.field.past > 0 {
        let owner = mem_stacked_stack_owner(the_node(x.a));
        if owner < 0 { return -1; }
        return owner + ctx.fielddefs[the_field(x.field)].slot;
    }
    return -1;
}
// The first stack of a root struct that owns resizable fields, or -1.
recursive fn mem_stacked_stack_owner(n: NodeId) -> i64 {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_stacked_stack_owner(the_node(x.a)); }
    if x.tag == N_NAME && x.symbol.past > 0 {
        let s = the_symbol(x.symbol);
        if ctx.symbols[s].scope == 0 { return global_stack_slot(s); }
    }
    return -1;
}
// A resizable array viewed as a slice: its header's base and length.
recursive fn mem_stacked_slice(n: NodeId) -> FlowSlice {
    if ctx.nodes[n].tag == N_UNARY && ctx.nodes[n].a.past > 0 && ctx.tokens[ctx.nodes[n].token].text == "(" { return mem_stacked_slice(the_node(ctx.nodes[n].a)); }
    if ctx.nodes[n].tag == N_CALL && ctx.nodes[n].builtin == 21 { return mem_str_slice(n); }
    if now.flow_all && ctx.nodes[n].tag == N_CALL && ctx.nodes[n].builtin == 0 { return mem_stacked_temp(n); }
    // B3, --all: an `if` of resizable arrays, built into a temporary.
    if now.flow_all && ctx.nodes[n].tag == N_IF { return mem_stacked_temp(n); }
    let p = mem_place(n);
    if !p.ok || now.flow_failed || !flow_open() || p.index.past > 0 { return FlowSlice {}; }
    if !stacked(the_type(p.ty)) { return FlowSlice {}; }
    let data = mem_load64(p, false);
    let len = mem_load64(FlowPlace { ok: true, base: p.base, disp: p.disp + 8, ty: p.ty }, true);
    return FlowSlice { ok: true, data: some_value(data), len: some_value(len) };
}
// A call of a function of a slice result: rax the data, rdx the length.
recursive fn mem_call_slice(n: NodeId) -> FlowSlice {
    let x = ctx.nodes[n];
    if x.builtin != 0 || x.callee.past == 0 { return FlowSlice {}; }
    let id = the_spec(x.callee);
    let spec = ctx.specializations[id];
    let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    if decl.flags & 6 != 0 || spec.body.past == 0 || spec.result.past == 0 { return FlowSlice {}; }
    if mem_kind(the_type(spec.result)) != MEM_SLICE { return FlowSlice {}; }
    // B3, --all: a capturing nested function of a slice result, inlined.
    if now.flow_all && symbol_function(spec.symbol).past > 0 && nested_captures(id) {
        if flow_inlinable(id) {
            let data = flow_inline(n, id, false);
            if data.past == 0 || now.flow_inline_len < 0 || now.flow_failed || !flow_open() { return FlowSlice {}; }
            return FlowSlice { ok: true, data: data, len: some_value(flow_read(now.flow_inline_len)) };
        }
    } else if symbol_function(spec.symbol).past > 0 && nested_captures(id) { return FlowSlice {}; }
    let args = ctx.flow_call_args.len;
    let slots = ctx.flow_call_slots.len;
    let base_slot = flow_call_arguments(n, id, false);
    if base_slot < 0 || now.flow_failed || !flow_open() { return FlowSlice {}; }
    ctx.flow_callees.push(id);
    if now.flow_all && nested_captures(id) { capture_flush(); }
    let r = flow_emit_call(id, args, 64, false, false, base_slot);
    if now.flow_all && nested_captures(id) { capture_reload(); }
    ctx.flow_call_args.resize(args); ctx.flow_call_slots.resize(slots);
    if r.past == 0 { return FlowSlice {}; }
    let len = ir_value(IrValue { op: IR_RESULT, bits: 64, signed: true, index: 1 });
    return FlowSlice { ok: true, data: r, len: some_value(len) };
}
// A call of a function of a stacked result: the caller's header and stack,
// then the arguments and the base, as the C calls it.
recursive fn mem_call_stacked(n: NodeId, header: ValueId, stack: ValueId) -> bool {
    let x = ctx.nodes[n];
    if x.builtin != 0 || x.callee.past == 0 { return false; }
    let id = the_spec(x.callee);
    let spec = ctx.specializations[id];
    let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    if decl.flags & 6 != 0 || spec.body.past == 0 || spec.result.past == 0 { return false; }
    if symbol_function(spec.symbol).past > 0 && nested_captures(id) { return false; }
    if !stacked(the_type(spec.result)) { return false; }
    let args = ctx.flow_call_args.len;
    let slots = ctx.flow_call_slots.len;
    let base_slot = flow_call_stacked_arguments(n, id, header, stack);
    if base_slot < 0 || now.flow_failed || !flow_open() { return false; }
    ctx.flow_callees.push(id);
    flow_emit_call(id, args, 0, false, false, base_slot);
    ctx.flow_call_args.resize(args); ctx.flow_call_slots.resize(slots);
    return !now.flow_failed;
}
// Opens a temporary stacked array, builds node n into it, and views it.
recursive fn mem_stacked_temp(n: NodeId) -> FlowSlice {
    let ty = decay(value_of(n)).ty;
    if !stacked(ty) { return FlowSlice {}; }
    let frame = flow_frame_area(16);
    let slot = now.flow_data_slots; now.flow_data_slots++;
    mem_open_stacked(frame, slot);
    if ctx.nodes[n].tag == N_CALL && ctx.nodes[n].builtin == 0 {
        if !mem_call_stacked(n, mem_frame(frame), mem_stack_ptr(slot)) { return FlowSlice {}; }
    } else if !mem_append_into(n, frame, slot, the_type(ctx.types[ty].element)) { return FlowSlice {}; }
    let data = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: 0, ty: some_type(ty) }, false);
    let len = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: 8, ty: some_type(ty) }, true);
    return FlowSlice { ok: true, data: some_value(data), len: some_value(len) };
}
// Returns the stacked value node n gives, appended into the hidden result.
recursive fn mem_return_stacked(n: NodeId) {
    if now.flow_result_header < 0 || now.flow_result_stack < 0 { flow_fail(); return; }
    let header = flow_read(now.flow_result_header);
    let stack = flow_read(now.flow_result_stack);
    // The caller opened the result empty.
    if ctx.nodes[n].tag == N_CALL && ctx.nodes[n].builtin == 0 && ctx.nodes[n].callee.past > 0 && stacked(the_type(ctx.specializations[the_spec(ctx.nodes[n].callee)].result)) {
        if !mem_call_stacked(n, header, stack) { flow_fail(); return; }
    } else {
        let ty = the_type(ctx.specializations[the_spec(now.flow_spec)].result);
        let elem = the_type(ctx.types[ty].element);
        var size = ctx.types[elem].bytes;
        if size <= 0 { size = c_layout_size(elem, 0); }
        if size <= 0 { flow_fail(); return; }
        if ctx.nodes[n].tag == N_ARRAY {
            let count = child_count(n);
            if count > 0 {
                let tmp = flow_frame_area(count * size);
                var e = ctx.nodes[n].first.past;
                var k = 0;
                while e > 0 && k < count {
                    if !mem_store_init(ctx.edges[e - 1].value, elem, tmp, k * size) { flow_fail(); return; }
                    k++; e = ctx.edges[e - 1].next.past;
                }
                mem_append_call(header, stack, mem_frame(tmp), mem_constant64(count as! u64), size);
            }
        } else {
            let s = mem_slice_of(n);
            if !s.ok || now.flow_failed || !flow_open() { flow_fail(); return; }
            mem_append_call(header, stack, the_value(s.data), the_value(s.len), size);
        }
    }
    if now.flow_failed || !flow_open() { flow_fail(); return; }
    mem_close_stacks();
    flow_end(IR_RETURN, MaybeValue {}, -1, -1);
}
// Returns the slice node n gives, in rax and rdx.
recursive fn mem_return_slice(n: NodeId) {
    let s = mem_slice_value(n);
    if !s.ok || now.flow_failed || !flow_open() { flow_fail(); return; }
    var data = the_value(s.data); var len = the_value(s.len);
    // An inlined callee writes its slice into the call's variables and
    // leaves the parent's stacks open: the slice may view them.
    if ctx.flow_inlines.len > 0 {
        let f = ctx.flow_inlines[ctx.flow_inlines.len - 1];
        if f.result >= 0 { flow_write(f.result, data); }
        if f.result_len >= 0 { flow_write(f.result_len, len); }
        flow_inline_return(MaybeValue {});
        return;
    }
    var data_c = FlowCarry {}; var len_c = FlowCarry {};
    let closing = now.flow_data_slots > 0;
    if closing { data_c = flow_carry(data); len_c = flow_carry(len); }
    mem_close_stacks();
    if closing { data = flow_uncarry(data_c); len = flow_uncarry(len_c); }
    flow_end(IR_RETURN, some_value(data), -1, -1);
    ctx.ir_values[ctx.ir_values.len - 1].b = some_value(len);
}
// B3, --all: `print(...)` as a temporary array rendered, a newline, then
// stdout, as the C does.
recursive fn mem_print(n: NodeId) -> bool {
    let frame = flow_frame_area(16);
    let slot = now.flow_data_slots; now.flow_data_slots++;
    mem_open_stacked(frame, slot);
    if !mem_render_into(n, frame, slot) { return false; }
    let nl = mem_intern_lit("\n");
    mem_append_call(mem_frame(frame), mem_stack_ptr(slot), mem_lit(nl), mem_constant64(1), 1);
    if now.flow_failed || !flow_open() { return false; }
    let data = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: 0, ty: some_type(text_type()) }, false);
    let len = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: 8, ty: some_type(text_type()) }, true);
    let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
    ctx.flow_call_args.push(data); ctx.flow_call_slots.push(0);
    ctx.flow_call_args.push(len); ctx.flow_call_slots.push(1);
    now.flow_helpers |= 1 << HELPER_WRITE;
    flow_emit_call(-1 - HELPER_WRITE, mark, 0, false, false, -1);
    ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
    return !now.flow_failed;
}
// B3, --all: == or != of two flat structs, each field compared.
recursive fn mem_struct_equal(n: NodeId, ty: TypeId, negate: bool) -> MaybeValue {
    let x = ctx.nodes[n];
    let mark = ctx.flow_struct_values.len;
    if !mem_struct_fields(the_node(x.a), ty) || now.flow_failed || !flow_open() { ctx.flow_struct_values.resize(mark); return MaybeValue {}; }
    let mid = ctx.flow_struct_values.len;
    if !mem_struct_fields(the_node(x.b), ty) || now.flow_failed || !flow_open() { ctx.flow_struct_values.resize(mark); return MaybeValue {}; }
    let count = mid - mark;
    if ctx.flow_struct_values.len - mid != count { ctx.flow_struct_values.resize(mark); return MaybeValue {}; }
    var acc = flow_bool(true);
    var f = ctx.types[ty].first.past;
    var k = 0;
    while f > 0 && k < count {
        let ft = ctx.fielddefs[f - 1].ty;
        let a = ctx.flow_struct_values[mark + k]; let b = ctx.flow_struct_values[mid + k];
        var eq = flow_compare(IR_EQ, a, b);
        if !flow_boolean(ft) { eq = flow_compare(IR_EQ, ir_convert(a, ft), ir_convert(b, ft)); }
        acc = ir_value(IrValue { op: IR_AND, bits: 8, signed: false, a: some_value(acc), b: some_value(eq), boolean: true });
        k++; f = ctx.fielddefs[f - 1].next.past;
    }
    ctx.flow_struct_values.resize(mark);
    if negate { return some_value(flow_not(acc)); }
    return some_value(acc);
}
// == or != of two slice-like values, as gg_equal.
recursive fn mem_slice_equal(n: NodeId, negate: bool) -> MaybeValue {
    let x = ctx.nodes[n];
    let a0 = mem_slice_of(the_node(x.a));
    if !a0.ok || now.flow_failed || !flow_open() { return MaybeValue {}; }
    var data_c = FlowCarry {}; var len_c = FlowCarry {};
    let calling = flow_has_call(x.b);
    if calling { data_c = flow_carry(the_value(a0.data)); len_c = flow_carry(the_value(a0.len)); }
    let b = mem_slice_of(the_node(x.b));
    if !b.ok || now.flow_failed || !flow_open() { return MaybeValue {}; }
    var a = a0;
    if calling { a.data = some_value(flow_uncarry(data_c)); a.len = some_value(flow_uncarry(len_c)); }
    let elem = the_type(element_type(decay(value_of(the_node(x.a))).ty));
    let size = ctx.types[elem].bytes;
    if size <= 0 { return MaybeValue {}; }
    let mark = ctx.flow_call_args.len;
    let slots = ctx.flow_call_slots.len;
    ctx.flow_call_args.push(the_value(a.data)); ctx.flow_call_slots.push(0);
    ctx.flow_call_args.push(the_value(a.len)); ctx.flow_call_slots.push(1);
    ctx.flow_call_args.push(the_value(b.data)); ctx.flow_call_slots.push(2);
    ctx.flow_call_args.push(the_value(b.len)); ctx.flow_call_slots.push(3);
    ctx.flow_call_args.push(flow_constant(64, true, size as! u64)); ctx.flow_call_slots.push(4);
    now.flow_helpers |= 1 << HELPER_EQUAL;
    let r = flow_emit_call(-1 - HELPER_EQUAL, mark, 32, true, false, -1);
    ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
    if r.past == 0 { return MaybeValue {}; }
    let bit = ir_value(IrValue { op: IR_CONVERT, bits: 8, signed: false, a: r, boolean: true });
    if negate { return some_value(flow_not(bit)); }
    return some_value(bit);
}
// B3, --all: a local array of slices, in the frame, each element a gg_slice.
recursive fn mem_bind_slice_array(n: NodeId, s: SymbolId) -> bool {
    let x = ctx.nodes[n];
    now.flow_new = true;
    let ty = symbol_type(s);
    let t = ctx.types[ty];
    let init = the_node(first_child(the_node(x.b)));
    let frame = flow_frame_area(t.count * 16);
    ctx.flow_names.push(FlowName { symbol: s, variable: -1, kind: MEM_LOCAL, frame: frame });
    if ctx.nodes[init].tag != N_ARRAY { flow_fail(); return true; }
    var e = ctx.nodes[init].first.past;
    var k = 0;
    while e > 0 && k < t.count {
        let part = mem_slice_of(ctx.edges[e - 1].value);
        if !part.ok || now.flow_failed || !flow_open() { flow_fail(); return true; }
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: k * 16, ty: some_type(integer_type(8, true)) }, the_value(part.data));
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: k * 16 + 8, ty: some_type(integer_type(8, false)) }, ir_convert_to(the_value(part.len), 64, true));
        k++; e = ctx.edges[e - 1].next.past;
    }
    if k != t.count || e > 0 { flow_fail(); }
    return true;
}
// A local resizable array, opened empty (or from `str` / a slice / another
// array).
recursive fn mem_bind_stacked(n: NodeId, s: SymbolId) -> bool {
    let x = ctx.nodes[n];
    now.flow_new = true;
    let ty = symbol_type(s);
    let frame = flow_frame_area(16);
    let slot = now.flow_data_slots; now.flow_data_slots++;
    ctx.flow_names.push(FlowName { symbol: s, variable: -1, kind: MEM_STACKED, frame: frame, count: slot });
    mem_open_stacked(frame, slot);
    if x.b.past == 0 { return true; }
    if child_count(the_node(x.b)) != 1 { flow_fail(); return true; }
    let init = the_node(first_child(the_node(x.b)));
    if ctx.nodes[init].tag == N_CALL && ctx.nodes[init].builtin == 21 {
        if !mem_render_into(init, frame, slot) { flow_fail(); }
        return true;
    }
    if now.flow_all && ctx.nodes[init].tag == N_CALL && ctx.nodes[init].builtin == 0 && ctx.nodes[init].callee.past > 0 && stacked(the_type(ctx.specializations[the_spec(ctx.nodes[init].callee)].result)) {
        if !mem_call_stacked(init, mem_frame(frame), mem_stack_ptr(slot)) { flow_fail(); }
        return true;
    }
    if !mem_append_into(init, frame, slot, the_type(ctx.types[ty].element)) { flow_fail(); }
    return true;
}
fn mem_open_stacked(frame: i64, slot: i64) {
    let mark = ctx.flow_call_args.len;
    let slots = ctx.flow_call_slots.len;
    ctx.flow_call_args.push(mem_frame(frame)); ctx.flow_call_slots.push(0);
    ctx.flow_call_args.push(mem_stack_ptr(slot)); ctx.flow_call_slots.push(1);
    now.flow_helpers |= 1 << HELPER_OPEN;
    flow_emit_call(-1 - HELPER_OPEN, mark, 0, false, false, -1);
    ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
}
fn mem_stack_id(slot: i64) -> ValueId {
    var base = flow_read(flow_base());
    if slot != 0 { base = ir_value(IrValue { op: IR_ADD, bits: 64, signed: true, a: some_value(base), b: some_value(flow_constant(64, true, slot as! u64)) }); }
    return base;
}
// The gg_stack pointer of a data-stack id, as a gg_reference holds it.
fn mem_stack_of_id(id: ValueId) -> ValueId {
    let mark = ctx.flow_call_args.len;
    let slots = ctx.flow_call_slots.len;
    ctx.flow_call_args.push(id); ctx.flow_call_slots.push(0);
    now.flow_helpers |= 1 << HELPER_STACK;
    let r = flow_emit_call(-1 - HELPER_STACK, mark, 64, false, false, -1);
    ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
    if r.past == 0 { return id; }
    return the_value(r);
}
fn mem_stack_ptr(slot: i64) -> ValueId { return mem_stack_of_id(mem_stack_id(slot)); }
// The header address and stack id of a resizable array, or not ok.
struct FlowStacked { ok: bool = false, header: MaybeValue = MaybeValue {}, stack: MaybeValue = MaybeValue {}, ptr: bool = false }
recursive fn mem_stacked_of(n: NodeId) -> FlowStacked {
    let p = mem_place(n);
    if !p.ok || now.flow_failed || !flow_open() || p.index.past > 0 { return FlowStacked {}; }
    if !stacked(the_type(p.ty)) { return FlowStacked {}; }
    let stack = mem_stacked_stack(n);
    let view = if ctx.nodes[n].tag == N_NAME && ctx.nodes[n].symbol.past > 0 { flow_view_of(the_symbol(ctx.nodes[n].symbol)) } else { FlowName { symbol: 0 as SymbolId, variable: -1 } };
    if view.kind == MEM_REF && view.len_var >= 0 {
        return FlowStacked { ok: true, header: some_value(flow_read(view.variable)), stack: some_value(flow_read(view.len_var)), ptr: true };
    }
    if stack < 0 {
        // A local's slot is relative to the function's base; a global's is
        // absolute. mem_stacked_stack of a local returns the relative slot.
        return FlowStacked {};
    }
    var sid = flow_constant(64, true, stack as! u64);
    if view.kind == MEM_STACKED { sid = mem_stack_id(stack); }
    return FlowStacked { ok: true, header: some_value(mem_address(p)), stack: some_value(sid) };
}
// The gg_stack pointer of a held array: a fat reference's already, else of its id.
fn mem_stack_word(held: FlowStacked) -> ValueId {
    if held.ptr { return the_value(held.stack); }
    return mem_stack_of_id(the_value(held.stack));
}
fn mem_append_call(header: ValueId, stack: ValueId, data: ValueId, len: ValueId, size: i64) {
    let mark = ctx.flow_call_args.len;
    let slots = ctx.flow_call_slots.len;
    ctx.flow_call_args.push(header); ctx.flow_call_slots.push(0);
    ctx.flow_call_args.push(stack); ctx.flow_call_slots.push(1);
    ctx.flow_call_args.push(data); ctx.flow_call_slots.push(2);
    ctx.flow_call_args.push(len); ctx.flow_call_slots.push(3);
    ctx.flow_call_args.push(flow_constant(64, true, size as! u64)); ctx.flow_call_slots.push(4);
    now.flow_helpers |= 1 << HELPER_APPEND;
    flow_emit_call(-1 - HELPER_APPEND, mark, 0, false, false, -1);
    ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
}
recursive fn mem_append_into(n: NodeId, frame: i64, slot: i64, elem: TypeId) -> bool {
    var size = ctx.types[elem].bytes;
    if size <= 0 { size = c_layout_size(elem, 0); }
    if size <= 0 { return false; }
    if ctx.nodes[n].tag == N_UNARY && ctx.nodes[n].a.past > 0 && ctx.tokens[ctx.nodes[n].token].text == "(" { return mem_append_into(the_node(ctx.nodes[n].a), frame, slot, elem); }
    // B3, --all: an `if` of resizable arrays, each arm appended here.
    if now.flow_all && ctx.nodes[n].tag == N_IF { return mem_stacked_if_into(n, frame, slot, elem); }
    let t = decay(value_of(n)).ty;
    // An array literal, empty or not: its elements in the frame, then appended.
    if ctx.nodes[n].tag == N_ARRAY {
        let count = child_count(n);
        if count == 0 { return true; }
        let tmp = flow_frame_area(count * (if size < 1 { 1 } else { size }));
        var e = ctx.nodes[n].first.past;
        var k = 0;
        while e > 0 && k < count {
            if !mem_store_init(ctx.edges[e - 1].value, elem, tmp, k * size) { return false; }
            k++; e = ctx.edges[e - 1].next.past;
        }
        if k != count || e > 0 { return false; }
        mem_append_call(mem_frame(frame), mem_stack_ptr(slot), mem_frame(tmp), mem_constant64(count as! u64), size);
        return !now.flow_failed;
    }
    if ctx.types[t].kind == T_SLICE || stacked(t) || ctx.nodes[n].tag == N_STRING || (ctx.types[t].kind == T_ARRAY && ctx.types[t].flags == 0) {
        let s = mem_slice_of(n);
        if !s.ok { return false; }
        mem_append_call(mem_frame(frame), mem_stack_ptr(slot), the_value(s.data), the_value(s.len), size);
        return !now.flow_failed;
    }
    if mem_bits(t) > 0 {
        let v = flow_expression(n);
        if v.past == 0 { return false; }
        let frame_slot = flow_frame_area(if size < 8 { 8 } else { size });
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(frame_slot)), ty: some_type(t) }, ir_convert(the_value(v), t));
        mem_append_call(mem_frame(frame), mem_stack_ptr(slot), mem_frame(frame_slot), mem_constant64(1), size);
        return !now.flow_failed;
    }
    return false;
}
// B3, --all: an `if` of stacked values, each arm appended into the same array.
recursive fn mem_stacked_if_into(n: NodeId, frame: i64, slot: i64, elem: TypeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag != N_IF || x.a.past == 0 || x.b.past == 0 || x.c.past == 0 { return false; }
    let c = flow_expression(the_node(x.a));
    if c.past == 0 || !ctx.ir_values[the_value(c)].boolean || !flow_open() { return false; }
    let then_block = flow_new_block(); let else_block = flow_new_block(); let join = flow_new_block();
    flow_end(IR_BRANCH, c, then_block, else_block);
    flow_start(then_block);
    if !mem_stacked_arm_into(the_node(x.b), frame, slot, elem) { return false; }
    if flow_open() { flow_jump(join); }
    flow_start(else_block);
    if !mem_stacked_arm_into(the_node(x.c), frame, slot, elem) { return false; }
    if flow_open() { flow_jump(join); }
    flow_start(join);
    return !now.flow_failed;
}
recursive fn mem_stacked_arm_into(n: NodeId, frame: i64, slot: i64, elem: TypeId) -> bool {
    let arm = flow_arm(some_node(n));
    if arm.past > 0 { return mem_append_into(the_node(arm), frame, slot, elem); }
    if ctx.nodes[n].tag == N_BLOCK {
        if !flow_arm_run(some_node(n)) { return false; }
        if ctx.nodes[n].a.past == 0 { return false; }
        return mem_stacked_arm_into(the_node(ctx.nodes[n].a), frame, slot, elem);
    }
    if ctx.nodes[n].tag == N_IF { return mem_stacked_if_into(n, frame, slot, elem); }
    return false;
}
// `.push` `.append` `.resize` `.clear` `.pop` of a resizable array.
recursive fn mem_array_builtin(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    let callee = ctx.nodes[the_node(x.a)];
    if callee.a.past == 0 { return false; }
    let recv = the_node(callee.a);
    let rt = decay(value_of(recv)).ty;
    if !stacked(rt) { return false; }
    let held = mem_stacked_of(recv);
    if !held.ok { return false; }
    let elem = the_type(ctx.types[rt].element);
    var size = ctx.types[elem].bytes;
    if size <= 0 { size = c_layout_size(elem, 0); }
    if size <= 0 { return false; }
    if x.builtin == 13 {
        let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
        ctx.flow_call_args.push(the_value(held.header)); ctx.flow_call_slots.push(0);
        ctx.flow_call_args.push(mem_stack_word(held)); ctx.flow_call_slots.push(1);
        ctx.flow_call_args.push(flow_constant(64, true, size as! u64)); ctx.flow_call_slots.push(2);
        now.flow_helpers |= 1 << HELPER_CLEAR;
        flow_emit_call(-1 - HELPER_CLEAR, mark, 0, false, false, -1);
        ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
        return !now.flow_failed;
    }
    if x.builtin == 11 {
        if child_count(n) != 1 { return false; }
        let arg = the_node(first_child(n));
        let s = mem_slice_of(arg);
        if !s.ok { return false; }
        mem_append_call(the_value(held.header), mem_stack_word(held), the_value(s.data), the_value(s.len), size);
        return !now.flow_failed;
    }
    if x.builtin == 10 {
        if child_count(n) != 1 { return false; }
        let arg = the_node(first_child(n));
        if mem_bits(elem) == 0 {
            if !now.flow_all { return false; }
            if !(ctx.types[elem].kind == T_SLICE || mem_laid_out(elem, 0) || stacked(elem)) { return false; }
            let tmp = flow_frame_area(if size < 8 { 8 } else { size });
            if !mem_store_init(arg, elem, tmp, 0) { return false; }
            mem_append_call(the_value(held.header), mem_stack_word(held), mem_frame(tmp), mem_constant64(1), size);
            return !now.flow_failed;
        }
        let v = flow_expression(arg);
        if v.past == 0 { return false; }
        let tmp = flow_frame_area(if size < 8 { 8 } else { size });
        mem_store(FlowPlace { ok: true, base: some_value(mem_frame(tmp)), ty: some_type(elem) }, ir_convert(the_value(v), elem));
        mem_append_call(the_value(held.header), mem_stack_word(held), mem_frame(tmp), mem_constant64(1), size);
        return !now.flow_failed;
    }
    if x.builtin == 14 {
        if !now.flow_all { return false; }
        return mem_pop(n, held, elem, size).ok;
    }
    if x.builtin == 12 {
        if child_count(n) < 1 { return false; }
        let count = mem_index(the_node(first_child(n)));
        if count.past == 0 { return false; }
        var fill_ptr = flow_constant(64, false, 0);
        var fill_tmp = -1;
        if child_count(n) == 2 {
            let fill = flow_expression(second_child(n));
            if fill.past == 0 { return false; }
            fill_tmp = flow_frame_area(if size < 8 { 8 } else { size });
            mem_store(FlowPlace { ok: true, base: some_value(mem_frame(fill_tmp)), ty: some_type(elem) }, ir_convert(the_value(fill), elem));
            fill_ptr = mem_frame(fill_tmp);
        }
        let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
        ctx.flow_call_args.push(the_value(held.header)); ctx.flow_call_slots.push(0);
        ctx.flow_call_args.push(mem_stack_word(held)); ctx.flow_call_slots.push(1);
        ctx.flow_call_args.push(the_value(count)); ctx.flow_call_slots.push(2);
        ctx.flow_call_args.push(flow_constant(64, true, size as! u64)); ctx.flow_call_slots.push(3);
        ctx.flow_call_args.push(fill_ptr); ctx.flow_call_slots.push(4);
        now.flow_helpers |= 1 << HELPER_RESIZE;
        flow_emit_call(-1 - HELPER_RESIZE, mark, 0, false, false, -1);
        ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
        return !now.flow_failed;
    }
    return false;
}
// B3, --all: `.pop` of a resizable array. The last element, then the length
// one less; a panic where the length is 0, as the C's gg_index of len-1.
struct FlowPop { ok: bool = false, value: MaybeValue = MaybeValue {} }
recursive fn mem_pop(n: NodeId, held: FlowStacked, elem: TypeId, size: i64) -> FlowPop {
    let header = the_value(held.header);
    let len = mem_load64(FlowPlace { ok: true, base: some_value(header), disp: 8, ty: some_type(integer_type(8, false)) }, true);
    mem_check(mem_constant64(0), len, false);
    let last = ir_value(IrValue { op: IR_SUB, bits: 64, signed: true, a: some_value(len), b: some_value(mem_constant64(1)) });
    mem_store(FlowPlace { ok: true, base: some_value(header), disp: 8, ty: some_type(integer_type(8, false)) }, last);
    if mem_bits(elem) > 0 {
        let data = mem_load64(FlowPlace { ok: true, base: some_value(header), disp: 0, ty: some_type(integer_type(8, true)) }, false);
        let v = mem_load(FlowPlace { ok: true, base: some_value(data), index: some_value(last), scale: size, ty: some_type(elem) });
        return FlowPop { ok: !now.flow_failed, value: some_value(v) };
    }
    if ctx.types[elem].kind == T_SLICE || mem_laid_out(elem, 0) {
        let data = mem_load64(FlowPlace { ok: true, base: some_value(header), disp: 0, ty: some_type(integer_type(8, true)) }, false);
        let frame = flow_frame_area(if size < 8 { 8 } else { size });
        if !mem_copy_laid(FlowPlace { ok: true, base: some_value(data), index: some_value(last), scale: size, ty: some_type(elem) }, elem, frame, 0) { return FlowPop {}; }
        if ctx.nodes[n].ty.past > 0 && mem_bits(the_type(ctx.nodes[n].ty)) > 0 { return FlowPop {}; }
        return FlowPop { ok: !now.flow_failed };
    }
    return FlowPop {};
}
fn mem_pop_value(n: NodeId) -> FlowPop {
    let x = ctx.nodes[n];
    let callee = ctx.nodes[the_node(x.a)];
    if callee.a.past == 0 { return FlowPop {}; }
    let recv = the_node(callee.a);
    let rt = decay(value_of(recv)).ty;
    if !stacked(rt) { return FlowPop {}; }
    let held = mem_stacked_of(recv);
    if !held.ok { return FlowPop {}; }
    let elem = the_type(ctx.types[rt].element);
    var size = ctx.types[elem].bytes;
    if size <= 0 { size = c_layout_size(elem, 0); }
    if size <= 0 { return FlowPop {}; }
    return mem_pop(n, held, elem, size);
}
// The place of element `i` of a for-each iterable.
fn mem_each_place(over: NodeId, i: ValueId, elem: TypeId) -> FlowPlace {
    let size = mem_elem_bytes(elem);
    if now.flow_each_data >= 0 {
        return FlowPlace { ok: true, base: some_value(flow_read(now.flow_each_data)), index: some_value(i), scale: size, ty: some_type(elem) };
    }
    let x = ctx.nodes[over];
    if x.tag == N_NAME && x.symbol.past > 0 {
        let view = flow_view_of(the_symbol(x.symbol));
        if view.kind == MEM_SLICE {
            return FlowPlace { ok: true, base: some_value(flow_read(view.variable)), index: some_value(i), scale: size, ty: some_type(elem) };
        }
        if view.kind == MEM_LOCAL {
            return FlowPlace { ok: true, base: some_value(mem_frame(view.frame)), index: some_value(i), scale: size, ty: some_type(elem) };
        }
    }
    let p = mem_place(over);
    if !p.ok || p.index.past > 0 { return FlowPlace {}; }
    return FlowPlace { ok: true, base: some_value(mem_address(p)), index: some_value(i), scale: size, ty: some_type(elem) };
}
// B3, --all: bind for-each name `s` to element `i` of a slice or a laid-out struct.
fn mem_bind_each(s: SymbolId, over: NodeId, i: ValueId, elem: TypeId) -> bool {
    let p = mem_each_place(over, i, elem);
    if !p.ok || now.flow_failed || !flow_open() { return false; }
    if ctx.types[elem].kind == T_SLICE {
        let q = mem_legal_place(p);
        if !q.ok { return false; }
        let data = mem_load64(q, false);
        let len = mem_load64(FlowPlace { ok: true, base: q.base, disp: q.disp + 8, index: q.index, scale: q.scale, ty: q.ty }, true);
        let d = flow_hidden(64, false); let l = flow_hidden(64, true);
        ctx.flow_names.push(FlowName { symbol: s, variable: d, len_var: l, kind: MEM_SLICE });
        flow_write(d, data); flow_write(l, len);
        return true;
    }
    var size = ctx.types[elem].bytes;
    if size <= 0 { size = c_layout_size(elem, 0); }
    if size <= 0 { return false; }
    let frame = flow_frame_area(size);
    if !mem_copy_laid(p, elem, frame, 0) { return false; }
    ctx.flow_names.push(FlowName { symbol: s, variable: -1, kind: MEM_LOCAL, frame: frame });
    return true;
}
// `str(...)` as a slice: a temporary array rendered, then viewed.
recursive fn mem_str_slice(n: NodeId) -> FlowSlice {
    let frame = flow_frame_area(16);
    let slot = now.flow_data_slots; now.flow_data_slots++;
    mem_open_stacked(frame, slot);
    if !mem_render_into(n, frame, slot) { return FlowSlice {}; }
    let data = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: 0, ty: some_type(text_type()) }, false);
    let len = mem_load64(FlowPlace { ok: true, base: some_value(mem_frame(frame)), disp: 8, ty: some_type(text_type()) }, true);
    return FlowSlice { ok: true, data: some_value(data), len: some_value(len) };
}
recursive fn mem_render_into(n: NodeId, frame: i64, slot: i64) -> bool {
    return mem_render_into_held(n, mem_frame(frame), mem_stack_ptr(slot), false);
}
// `format(out, ...)`: each argument rendered into the destination array.
recursive fn mem_format(n: NodeId) -> bool {
    if child_count(n) < 1 { return false; }
    let dest = the_node(first_child(n));
    let dt = decay(value_of(dest)).ty;
    if !stacked(dt) { return false; }
    let held = mem_stacked_of(dest);
    if !held.ok || now.flow_failed || !flow_open() { return false; }
    return mem_render_into_held(n, the_value(held.header), mem_stack_word(held), true);
}
recursive fn mem_render_into_held(n: NodeId, header: ValueId, stack: ValueId, skip_first: bool) -> bool {
    // The header and the stack pointer live across each argument's calls.
    let hv = flow_hidden(64, false); let sv = flow_hidden(64, false);
    flow_write(hv, header); flow_write(sv, stack);
    var e = ctx.nodes[n].first.past;
    if skip_first && e > 0 { e = ctx.edges[e - 1].next.past; }
    while e > 0 {
        let arg = ctx.edges[e - 1].value;
        if !mem_render_one_held(arg, hv, sv) { return false; }
        e = ctx.edges[e - 1].next.past;
    }
    return true;
}
recursive fn mem_render_one(n: NodeId, frame: i64, slot: i64) -> bool {
    let hv = flow_hidden(64, false); let sv = flow_hidden(64, false);
    flow_write(hv, mem_frame(frame)); flow_write(sv, mem_stack_ptr(slot));
    return mem_render_one_held(n, hv, sv);
}
recursive fn mem_render_one_held(n: NodeId, hv: i64, sv: i64) -> bool {
    let t = decay(value_of(n)).ty;
    let k = ctx.types[t].kind;
    if k == T_SLICE || stacked(t) || ctx.nodes[n].tag == N_STRING || (k == T_ARRAY && ctx.types[t].flags == 0 && element_type(t) == some_type(byte_type())) {
        let s = mem_slice_of(n);
        if !s.ok { return false; }
        mem_append_call(flow_read(hv), flow_read(sv), the_value(s.data), the_value(s.len), 1);
        return !now.flow_failed;
    }
    if k == T_INTEGER {
        let v = flow_expression(n);
        if v.past == 0 { return false; }
        let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
        ctx.flow_call_args.push(flow_read(hv)); ctx.flow_call_slots.push(0);
        ctx.flow_call_args.push(flow_read(sv)); ctx.flow_call_slots.push(1);
        let wide = ir_convert_to(the_value(v), 64, flow_signed(t));
        ctx.flow_call_args.push(wide); ctx.flow_call_slots.push(2);
        let helper = if ctx.types[t].flags & INT_UNSIGNED != 0 || is_index(t) { HELPER_UNSIGNED } else { HELPER_INTEGER };
        now.flow_helpers |= 1 << helper;
        flow_emit_call(-1 - helper, mark, 0, false, false, -1);
        ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
        return !now.flow_failed;
    }
    if k == T_BOOL {
        let v = flow_expression(n);
        if v.past == 0 { return false; }
        let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
        ctx.flow_call_args.push(flow_read(hv)); ctx.flow_call_slots.push(0);
        ctx.flow_call_args.push(flow_read(sv)); ctx.flow_call_slots.push(1);
        ctx.flow_call_args.push(ir_convert_to(the_value(v), 32, false)); ctx.flow_call_slots.push(2);
        now.flow_helpers |= 1 << HELPER_BOOL;
        flow_emit_call(-1 - HELPER_BOOL, mark, 0, false, false, -1);
        ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
        return !now.flow_failed;
    }
    // B3, --all: an f32 or an f64, as bits, rendered as the C's gg_float.
    if now.flow_all && k == T_FLOAT {
        let v = mem_float_bits(n);
        if v.past == 0 || now.flow_failed || !flow_open() { return false; }
        let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
        ctx.flow_call_args.push(flow_read(hv)); ctx.flow_call_slots.push(0);
        ctx.flow_call_args.push(flow_read(sv)); ctx.flow_call_slots.push(1);
        ctx.flow_call_args.push(the_value(v)); ctx.flow_call_slots.push(2);
        let helper = if ctx.types[t].bytes == 4 { HELPER_FLOAT32 } else { HELPER_FLOAT };
        now.flow_helpers |= 1 << helper;
        flow_emit_call(-1 - helper, mark, 0, false, false, -1);
        ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
        return !now.flow_failed;
    }
    return false;
}
// A helper of one bits argument, the result bits of `bits` bits.
fn mem_bits_call1(helper: i64, a: ValueId, bits: i64) -> MaybeValue {
    let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
    ctx.flow_call_args.push(a); ctx.flow_call_slots.push(0);
    now.flow_helpers |= 1 << helper;
    let r = flow_emit_call(-1 - helper, mark, bits, false, false, -1);
    ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
    return r;
}
// A helper of two bits arguments.
fn mem_bits_call2(helper: i64, a: ValueId, b: ValueId, bits: i64) -> MaybeValue {
    let mark = ctx.flow_call_args.len; let slots = ctx.flow_call_slots.len;
    ctx.flow_call_args.push(a); ctx.flow_call_slots.push(0);
    ctx.flow_call_args.push(b); ctx.flow_call_slots.push(1);
    now.flow_helpers |= 1 << helper;
    let r = flow_emit_call(-1 - helper, mark, bits, false, false, -1);
    ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
    return r;
}
// B3, --all: a float expression as its IEEE bits, 32 or 64, in a general
// register. Literals, integer conversions, unary `-`, and `+ - * /`.
recursive fn mem_float_bits(n: NodeId) -> MaybeValue {
    if !now.flow_all || !flow_open() || now.flow_failed { return MaybeValue {}; }
    let x = ctx.nodes[n];
    if x.ty.past == 0 { return MaybeValue {}; }
    let ty = the_type(x.ty);
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return mem_float_bits(the_node(x.a)); }
    if ctx.types[ty].kind != T_FLOAT {
        if ctx.types[ty].kind != T_INTEGER { return MaybeValue {}; }
        let v = flow_expression(n);
        if v.past == 0 { return MaybeValue {}; }
        let unsigned = ctx.types[ty].flags & INT_UNSIGNED != 0 || is_index(ty);
        let wide = ir_convert_to(the_value(v), 64, !unsigned);
        return mem_bits_call1(if unsigned { HELPER_U_TO_F64 } else { HELPER_I_TO_F64 }, wide, 64);
    }
    let single = ctx.types[ty].bytes == 4;
    let bits = if single { 32 } else { 64 };
    if x.tag == N_FLOAT {
        let s = ctx.tokens[x.token].text;
        let off = mem_intern_lit(s);
        let r = mem_bits_call2(HELPER_F64_TEXT, mem_lit(off), mem_constant64(s.len as! u64), 64);
        if r.past == 0 { return MaybeValue {}; }
        if single { return mem_bits_call1(HELPER_F64_TO_F32, the_value(r), 32); }
        return r;
    }
    if x.tag == N_CAST && x.a.past > 0 {
        let a = the_node(x.a);
        if ctx.nodes[a].ty.past == 0 { return MaybeValue {}; }
        let at = decay(value_of(a)).ty;
        if ctx.types[at].kind == T_INTEGER {
            let v = flow_expression(a);
            if v.past == 0 { return MaybeValue {}; }
            let unsigned = ctx.types[at].flags & INT_UNSIGNED != 0 || is_index(at);
            let wide = ir_convert_to(the_value(v), 64, !unsigned);
            if single { return mem_bits_call1(if unsigned { HELPER_U_TO_F32 } else { HELPER_I_TO_F32 }, wide, 32); }
            return mem_bits_call1(if unsigned { HELPER_U_TO_F64 } else { HELPER_I_TO_F64 }, wide, 64);
        }
        if ctx.types[at].kind == T_FLOAT {
            let v = mem_float_bits(a);
            if v.past == 0 { return MaybeValue {}; }
            if ctx.types[at].bytes == ctx.types[ty].bytes { return v; }
            if single { return mem_bits_call1(HELPER_F64_TO_F32, the_value(v), 32); }
            return mem_bits_call1(HELPER_F32_TO_F64, the_value(v), 64);
        }
        return MaybeValue {};
    }
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "-" {
        let v = mem_float_bits(the_node(x.a));
        if v.past == 0 { return MaybeValue {}; }
        return mem_bits_call1(if single { HELPER_F32_NEG } else { HELPER_F64_NEG }, the_value(v), bits);
    }
    if x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 {
        let op = ctx.tokens[x.token].text;
        var helper = 0;
        if op == "+" { helper = if single { HELPER_F32_ADD } else { HELPER_F64_ADD }; }
        if op == "-" { helper = if single { HELPER_F32_SUB } else { HELPER_F64_SUB }; }
        if op == "*" { helper = if single { HELPER_F32_MUL } else { HELPER_F64_MUL }; }
        if op == "/" { helper = if single { HELPER_F32_DIV } else { HELPER_F64_DIV }; }
        if helper == 0 { return MaybeValue {}; }
        let a0 = mem_float_bits(the_node(x.a));
        if a0.past == 0 { return MaybeValue {}; }
        let carry = flow_carry(the_value(a0));
        let b = mem_float_bits(the_node(x.b));
        if b.past == 0 || now.flow_failed || !flow_open() { return MaybeValue {}; }
        return mem_bits_call2(helper, flow_uncarry(carry), the_value(b), bits);
    }
    return MaybeValue {};
}
// Closes the data stacks this function opened, before it returns.
fn mem_close_stacks() {
    if now.flow_data_slots <= 0 || !flow_open() { return; }
    let mark = ctx.flow_call_args.len;
    let slots = ctx.flow_call_slots.len;
    ctx.flow_call_args.push(flow_read(flow_base())); ctx.flow_call_slots.push(0);
    ctx.flow_call_args.push(flow_constant(64, true, now.flow_data_slots as! u64)); ctx.flow_call_slots.push(1);
    now.flow_helpers |= 1 << HELPER_CLOSE;
    flow_emit_call(-1 - HELPER_CLOSE, mark, 0, false, false, -1);
    ctx.flow_call_args.resize(mark); ctx.flow_call_slots.resize(slots);
}
