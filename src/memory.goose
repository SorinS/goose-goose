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

// The kinds of a parameter's or local's type beyond integers and booleans.
const MEM_NONE = 0;
const MEM_REF = 1;
const MEM_SLICE = 2;
const MEM_STRUCT = 3;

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
// The eightbytes a flat struct in registers takes: 1 or 2.
fn mem_eightbytes(ty: TypeId) -> i64 { return if ctx.types[ty].bytes > 8 { 2 } else { 1 }; }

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
        // as the C evaluates them; a call in the index would end the block
        // the object's values are in.
        if flow_has_call(x.b) { return FlowPlace {}; }
        if ctx.types[at].kind == T_SLICE {
            let s = mem_slice_value(a);
            if !s.ok || now.flow_failed { return FlowPlace {}; }
            let i = mem_index(the_node(x.b));
            if i.past == 0 || now.flow_failed || !flow_open() { return FlowPlace {}; }
            mem_check(the_value(i), the_value(s.len), false);
            let elem = the_type(ctx.types[at].element);
            return FlowPlace { ok: true, base: s.data, index: i, scale: ctx.types[elem].bytes, ty: some_type(elem) };
        }
        if ctx.types[at].kind == T_ARRAY && ctx.types[at].flags == 0 {
            var p = mem_place(a);
            if !p.ok || p.index.past > 0 { return FlowPlace {}; }
            let elem = the_type(ctx.types[at].element);
            let size = ctx.types[elem].bytes;
            if size != 1 && size != 2 && size != 4 && size != 8 { return FlowPlace {}; }
            let i = mem_index(the_node(x.b));
            if i.past == 0 || now.flow_failed || !flow_open() { return FlowPlace {}; }
            mem_check(the_value(i), mem_constant64(ctx.types[at].count as! u64), false);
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
        if view.variable < 0 || view.kind != MEM_SLICE { return FlowSlice {}; }
        return FlowSlice { ok: true, data: some_value(flow_read(view.variable)), len: some_value(flow_read(view.len_var)) };
    }
    if x.tag == N_SLICE && x.a.past > 0 {
        let a = the_node(x.a);
        let at = decay(value_of(a)).ty;
        // The object, then lo, then hi, as the C evaluates them (c_view, then
        // the bounds); a call in a bound would end the block.
        if flow_has_call(x.b) || flow_has_call(x.c) { return FlowSlice {}; }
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
        if x.b.past > 0 { lo = mem_index(the_node(x.b)); }
        if lo.past == 0 || now.flow_failed || !flow_open() { return FlowSlice {}; }
        var hi = MaybeValue {};
        if x.c.past > 0 {
            hi = mem_index(the_node(x.c));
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
    if p.disp != 0 { v = ir_value(IrValue { op: IR_ADD, bits: 64, signed: false, a: some_value(v), b: some_value(flow_constant(64, false, p.disp as! u64)) }); }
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
    if x.tag == N_NAME && x.symbol.past > 0 {
        let s = the_symbol(x.symbol);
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
    if x.tag == N_INDEX || x.tag == N_MEMBER {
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
    if t.tag == N_NAME && t.symbol.past > 0 && op == "=" && x.b.past > 0 {
        let s = the_symbol(t.symbol);
        let view = flow_view_of(s);
        let ty = symbol_type(s);
        // A whole slice variable.
        if view.variable >= 0 && view.kind == MEM_SLICE {
            if flow_has_call(x.b) { flow_fail(); return true; }
            let v = mem_slice_value(the_node(x.b));
            if !v.ok { flow_fail(); return true; }
            flow_write(view.variable, the_value(v.data)); flow_write(view.len_var, the_value(v.len));
            return true;
        }
        // A whole struct variable.
        if ctx.types[ty].kind == T_STRUCT && mem_field_variable(s, 0) >= 0 {
            if flow_has_call(x.b) { flow_fail(); return true; }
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
    if t.tag != N_INDEX && t.tag != N_MEMBER { return false; }
    if t.ty.past == 0 || mem_bits(the_type(t.ty)) == 0 { flow_fail(); return true; }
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
// A `let` or `var` binding of a slice or a struct value: its variables,
// written from the initializer. True where it took it (or failed).
fn mem_bind(n: NodeId, s: SymbolId) -> bool {
    let x = ctx.nodes[n];
    let ty = symbol_type(s);
    let kind = mem_kind(ty);
    if kind != MEM_SLICE && kind != MEM_STRUCT { return false; }
    if x.b.past == 0 || child_count(the_node(x.b)) != 1 { flow_fail(); return true; }
    let init = the_node(first_child(the_node(x.b)));
    if flow_has_call(some_node(init)) { flow_fail(); return true; }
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
    if flow_has_call(some_node(n)) { flow_fail(); return; }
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
    var words: ValueId[>..<] = [];
    words.push(mem_constant64(0)); words.push(mem_constant64(0));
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
        let w = off / 8;
        words[w] = ir_value(IrValue { op: IR_OR, bits: 64, signed: false, a: some_value(words[w]), b: some_value(v) });
        off += ctx.types[ft].bytes; k++;
        f = ctx.fielddefs[f - 1].next.past;
    }
    ctx.flow_struct_values.resize(mark);
    flow_end(IR_RETURN, some_value(words[0]), -1, -1);
    if mem_eightbytes(st) == 2 { ctx.ir_values[ctx.ir_values.len - 1].b = some_value(words[1]); }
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
                let word = if off >= 8 { view.len_var } else { view.variable };
                if word < 0 { return false; }
                var v = flow_read(word);
                if off % 8 != 0 { v = ir_value(IrValue { op: IR_SHR, bits: 64, signed: false, a: some_value(v), b: some_value(flow_constant(64, true, ((off % 8) * 8) as! u64)) }); }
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
