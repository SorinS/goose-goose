// C expressions are lowered to temporaries, preserving Goose's left-to-right
// evaluation. Newly generated snippets are owned by the text arena; existing
// views and static literals are borrowed without copying.
fn emit(s: const u8[:]) { ctx.c_output.append(s); }
fn save_text(s: const u8[:]) -> const u8[:] { return own_text(s); }
fn c_type(ty: TypeId) -> const u8[:] {
    let t = ctx.types[ty];
    if t.kind == T_VOID || t.kind == T_BOTTOM { return "void"; }
    if t.kind == T_BOOL { return "uint8_t"; }
    if t.kind == T_INTEGER {
        if t.flags & INT_UNSIGNED != 0 { return save_text(str("uint", t.bytes * 8, "_t")); }
        return save_text(str("int", t.bytes * 8, "_t"));
    }
    if t.kind == T_FLOAT { if t.bytes == 4 { return "float"; } return "double"; }
    if t.kind == T_SLICE { return "gg_slice"; }
    // A function value's frame, which its env symbol holds (spec 7.6).
    if t.kind == T_FUNCTION { return "void *"; }
    // A framed struct is its frame object (spec C.2), a C struct.
    if framed(ty) { return if t.boundary { goose_mangle(ty) } else { save_text(str("gg_type_", ty)) }; }
    if stacked(ty) { return "gg_header"; }
    if t.kind == T_REFERENCE && stacked(the_type(t.element)) { return "gg_reference"; }
    // A struct or an array at the extern boundary has goose's C name.
    if t.boundary { return goose_mangle(ty); }
    return save_text(str("gg_type_", ty));
}
fn c_name(symbol: SymbolId) -> const u8[:] { return save_text(str("v", symbol)); }
// The symbol of a function, in the C and in the assembly (B2.5): gg_, its
// Goose name, _ and its specialization, so that debuggers, profilers and
// linkers show which function it is (`gg_qr_step_3`). A name is an
// identifier, which NASM, ELF, Mach-O (behind --gprefix's `_`) and Graken's
// reader take as a label. The specialization makes it unique, and keeps it
// apart from the C's own families of that shape (gg_eq_N, gg_render_N,
// gg_equal_elements_N, gg_type_N, struct gg_frame_N; B2.5's islands,
// gg_island_N; an embedded file's bytes, gg_embed_N): a function named
// after one of those is that name and _fn.
fn function_symbol(id: SpecId) -> const u8[:] {
    let name = ctx.tokens[ctx.symbols[ctx.specializations[id].symbol].token].text;
    let clash = name == "eq" || name == "render" || name == "equal_elements" || name == "type" || name == "frame" || name == "island" || name == "embed";
    return save_text(str("gg_", name, if clash { "_fn_" } else { "_" }, shared(id)));
}
// The specialization whose C stands for id's (share_specializations): its
// own, or that of the first one made whose C is the same.
fn shared(id: SpecId) -> SpecId {
    return if id < ctx.share_rep.len { ctx.share_rep[id] } else { id };
}
// Specializations of a function made for arguments of other provenance (a
// reference to another local, a slice of another array) are checked apart,
// and their C is the same where their calls are of specializations whose
// C is the same: one C function stands for them all. Their classes are
// refined from the function's, by those of the calls each body makes, in
// order, until they hold. A function nested in another, or that another is
// nested in, one in assembly or called from it, and one a return in a block
// unwinds through, keeps a class of its own.
fn share_specializations() {
    let n = ctx.specializations.len;
    let calls = ctx.share_calls;
    let first = ctx.share_first;
    let class = ctx.share_class;
    let next = ctx.share_next;
    let table = ctx.share_table;
    // Which have children: those whose frames another's names.
    var parents: bool[>..<] = [];
    parents.resize(n, false);
    for spec in ctx.specializations {
        let parent = symbol_function(spec.symbol).past;
        if parent > 0 && parent - 1 < parents.len { parents[parent - 1] = true; }
    }
    for spec, i in ctx.specializations {
        first.push(calls.len);
        let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
        // A foreign function's are all the same: its C name.
        let alone = decl.flags & 2 == 0 && (spec.assembly || spec.called_from_assembly || spec.instance || spec.unwinds > 0 || spec.unwind_target || symbol_function(spec.symbol).past > 0 || (i < parents.len && parents[i]) || spec.body.past == 0);
        class.push(if alone { ctx.symbols.len + i } else { spec.symbol });
        if !alone && decl.flags & 2 == 0 { share_calls_of(spec.body); }
        next.push(0);
    }
    first.push(calls.len);
    var size = 1;
    while size < 2 * n + 2 { size *= 2; }
    table.resize(size, 0);
    var classes = -1;
    loop {
        for k in size { table[k] = 0; }
        var count = 0;
        for i in n {
            if i + 1 >= first.len || i >= class.len || i >= next.len { break; }
            var h: u64 = (class[i] as! u64) * 1099511628211;
            for k in first[i]..first[i + 1] {
                if k < 0 || k >= calls.len { continue; }
                let callee = calls[k];
                if callee >= 0 && callee < class.len { h = (h ^ (class[callee] as! u64)) * 1099511628211; }
            }
            var slot = (h % (size as u64)) as i64;
            var found = false;
            while slot >= 0 && slot < table.len && table[slot] != 0 {
                let r = table[slot] - 1;
                if share_same_key(r, i) && r >= 0 && r < next.len { next[i] = next[r]; found = true; break; }
                slot = (slot + 1) % size;
            }
            if !found && slot >= 0 && slot < table.len { table[slot] = i + 1; next[i] = count; count++; }
        }
        for i in n { if i < class.len && i < next.len { class[i] = next[i]; } }
        if count == classes { break; }
        classes = count;
    }
    // Each stands for itself, or the first one made of its class.
    let rep = ctx.share_rep;
    var seen: i64[>..<] = [];
    seen.resize(n, -1);
    for spec, i in ctx.specializations {
        let c = if i < class.len { class[i] } else { -1 };
        var r = i as SpecId;
        if c >= 0 && c < seen.len { let earlier = seen[c]; if earlier < 0 { seen[c] = i; } else if earlier < ctx.specializations.len { r = earlier as SpecId; } }
        rep.push(r);
    }
}
// The specializations a body calls, in order, onto ctx.share_calls: what
// its C names, but nested functions' bodies and blocks' own, which are not
// its C.
recursive fn share_calls_of(part: MaybeNode) {
    if part.past == 0 { return; }
    let x = ctx.nodes[the_node(part)];
    if x.tag == N_FUNCTION || x.tag == N_FUNVAL { return; }
    if x.tag == N_CALL && x.callee.past > 0 && (x.builtin == 0 || x.builtin == BUILTIN_FUNVAL_CALL || x.builtin == BUILTIN_FUNVAL_BINDING) { ctx.share_calls.push(x.callee.past - 1); }
    share_calls_of(x.a); share_calls_of(x.b); share_calls_of(x.c);
    var e = x.first.past;
    while e > 0 { share_calls_of(some_node(ctx.edges[e - 1].value)); e = ctx.edges[e - 1].next.past; }
}
// Whether two specializations are alike in their classes and their calls'.
fn share_same_key(a: i64, b: i64) -> bool {
    let class = ctx.share_class; let first = ctx.share_first; let calls = ctx.share_calls;
    if a < 0 || b < 0 || a >= class.len || b >= class.len || a + 1 >= first.len || b + 1 >= first.len { return false; }
    if class[a] != class[b] || first[a + 1] - first[a] != first[b + 1] - first[b] { return false; }
    for k in first[a + 1] - first[a] {
        let ka = first[a] + k; let kb = first[b] + k;
        if ka < 0 || kb < 0 || ka >= calls.len || kb >= calls.len { return false; }
        let ca = calls[ka]; let cb = calls[kb];
        if ca < 0 || cb < 0 || ca >= class.len || cb >= class.len || class[ca] != class[cb] { return false; }
    }
    return true;
}
// The specialization whose activation holds a symbol, or a function's own.
fn symbol_function(symbol: SymbolId) -> MaybeSpec { return ctx.scopes[ctx.symbols[symbol].scope].function; }
fn enclosing_function(spec: MaybeSpec) -> MaybeSpec { return symbol_function(ctx.specializations[the_spec(spec)].symbol); }
fn c_frame(target: MaybeSpec) -> const u8[:] {
    if target == now.c_function { return "(&frame)"; }
    var out: u8[>..] = [];
    out.append("frame.parent");
    var current = enclosing_function(now.c_function);
    while current != target {
        if current.past == 0 { abort("internal error: missing lexical frame"); }
        out.append("->parent");
        current = enclosing_function(current);
    }
    return save_text(out);
}
// Whether a local is built in the storage its function returns.
fn is_returned(symbol: SymbolId) -> bool {
    let owner = symbol_function(symbol).past;
    return owner > 0 && ctx.specializations[owner - 1].returned == some_symbol(symbol);
}
fn c_symbol(symbol: SymbolId) -> const u8[:] {
    if ctx.symbols[symbol].scope == 0 { return save_text(str("gg_globals.", c_name(symbol))); }
    let owner = symbol_function(symbol);
    if is_returned(symbol) { return save_text(str("(*", c_header_cast(symbol_type(symbol)), c_frame(owner), "->result.header)")); }
    return save_text(str(c_frame(owner), "->", c_name(symbol)));
}
// A parameter that takes a value on a data stack (spec C.3): the caller
// builds it on a stack of its own, which the callee is given with it and
// grows it on.
fn stack_parameter(symbol: SymbolId) -> bool {
    let s = ctx.symbols[symbol];
    return s.scope != 0 && s.decl.past > 0 && ctx.nodes[the_node(s.decl)].tag == N_PARAM && s.ty.past > 0 && stacked(the_type(s.ty));
}
fn c_stack(symbol: SymbolId) -> const u8[:] {
    if ctx.symbols[symbol].scope == 0 { return c_global_stack(ctx.symbols[symbol].slot); }
    let owner = symbol_function(symbol);
    if is_returned(symbol) { return save_text(str(c_frame(owner), "->result.stack")); }
    if stack_parameter(symbol) { return save_text(str(c_frame(owner), "->s", symbol)); }
    return save_text(str("gg_get_stack(", c_frame(owner), "->base + ", ctx.symbols[symbol].slot, ")"));
}
fn c_global_stack(slot: i64) -> const u8[:] { return save_text(str("gg_get_stack(", slot, ")")); }
// A field of a struct value. A root struct's resizable field has a stack of
// its own, counted from the owner's first.
fn c_field(owner: CValue, f: FieldId) -> CValue {
    let field = ctx.fielddefs[f];
    let code = save_text(str("(", owner.code, ").", c_member(owner.ty, f)));
    // One of several results that is not fixed-size is where its field, a
    // reference, points (tuple_type).
    if is_tuple(owner.ty) && stacked(field.ty) { return CValue { code: save_text(str("(*", c_header_cast(field.ty), code, ".header)")), ty: field.ty, address: save_text(str("(", c_header_cast(field.ty), code, ".header)")), stack: save_text(str(code, ".stack")) }; }
    var stack = if owner.slot >= 0 && stacked(field.ty) { c_global_stack(owner.slot + field.slot) } else { "" };
    // A framed struct's tail grows on the struct's stack.
    if framed(owner.ty) && stacked(field.ty) { stack = owner.stack; }
    return CValue { code: code, ty: field.ty, address: save_text(str("&(", code, ")")), stack: stack };
}
fn temporary_name(id: i64) -> const u8[:] { return save_text(str("t", id)); }
fn temporary(ty: TypeId) -> const u8[:] {
    let name = temporary_name(now.c_temporary); now.c_temporary++;
    format(ctx.c_declarations, "  ", c_type(ty), " ", name, ";\n");
    return name;
}
fn raw_temporary(type_name: const u8[:]) -> const u8[:] {
    let name = temporary_name(now.c_temporary); now.c_temporary++;
    format(ctx.c_declarations, "  ", type_name, " ", name, ";\n");
    return name;
}
fn snapshot(v: CValue) -> CValue {
    if ctx.types[v.ty].kind == T_VOID || ctx.types[v.ty].kind == T_BOTTOM { return v; }
    let name = temporary(v.ty); emit(str("  ", name, " = ", v.code, ";\n"));
    return CValue { code: name, ty: v.ty, address: save_text(str("&", name)), stack: v.stack, slot: v.slot };
}
fn c_decay(v: CValue) -> CValue {
    if ctx.types[v.ty].kind != T_REFERENCE { return v; }
    let ty = the_type(ctx.types[v.ty].element);
    // A reference to a framed struct holds its frame object's address where
    // an array's holds its header's.
    if framed(ty) { return CValue { code: save_text(str("(*(", c_type(ty), " *)(", v.code, ").header)")), ty: ty, address: save_text(str("((", c_type(ty), " *)(", v.code, ").header)")), stack: save_text(str("(", v.code, ").stack")) }; }
    if stacked(ty) { return CValue { code: save_text(str("(*(", v.code, ").header)")), ty: ty, address: save_text(str("(", v.code, ").header")), stack: save_text(str("(", v.code, ").stack")) }; }
    return CValue { code: save_text(str("(*(", v.code, "))")), ty: ty, address: v.code };
}
fn c_view(v: CValue) -> const u8[:] {
    let a = c_decay(v); let t = ctx.types[a.ty];
    if t.kind == T_SLICE { return a.code; }
    if t.kind != T_ARRAY { abort("internal error: array view expected"); }
    if t.flags == 0 { return save_text(str("gg_view((", a.code, ").", c_elements(a.ty), ", ", t.count, ")")); }
    if limited(a.ty) { return save_text(str("gg_view((", a.code, ").", c_elements(a.ty), ", (int64_t)(", a.code, ").len)")); }
    if stacked(a.ty) { return save_text(str("gg_view((", a.code, ").base, (", a.code, ").len)")); }
    abort("unsupported C array view");
}
fn c_reference(v: CValue) -> const u8[:] {
    if ctx.types[v.ty].kind == T_REFERENCE { return v.code; }
    if framed(v.ty) { return save_text(str("gg_ref((gg_header *)(", v.address, "), ", v.stack, ")")); }
    if stacked(v.ty) { return save_text(str("gg_ref(", v.address, ", ", v.stack, ")")); }
    return v.address;
}
fn c_adapt(v: CValue, target: TypeId) -> const u8[:] {
    if ctx.types[target].kind == T_REFERENCE { return c_reference(v); }
    let a = c_decay(v);
    if ctx.types[target].kind == T_SLICE { return c_view(a); }
    // A float to an integer: truncated, then wrapped (spec 6.3).
    if ctx.types[target].kind == T_INTEGER && ctx.types[a.ty].kind == T_FLOAT { return save_text(str("((", c_type(target), ")gg_float_wrap(", a.code, "))")); }
    if numeric(target) { return save_text(str("((", c_type(target), ")(", a.code, "))")); }
    if limited(target) && a.ty != target { let made = c_stored(temporary(target), target); c_limited_copy(a, made); return made.code; }
    // A string literal makes a fixed byte array of its length (the checker's
    // require_fit).
    if ctx.types[target].kind == T_ARRAY && ctx.types[target].flags == 0 && ctx.types[a.ty].kind == T_SLICE {
        let made = temporary(target);
        if ctx.types[target].count > 0 { emit(str("  memcpy(", made, ".", c_elements(target), ", (", c_view(a), ").data, ", ctx.types[target].count, ");\n")); }
        return made;
    }
    return a.code;
}
// The unsigned C type of a limited array's length field: the smallest that
// holds its capacity (spec C.2).
fn c_length_type(capacity: i64) -> const u8[:] {
    if capacity <= 255 { return "uint8_t"; }
    if capacity <= 65535 { return "uint16_t"; }
    if capacity <= 4294967295 { return "uint32_t"; }
    return "uint64_t";
}
// A limited array made from another array or a slice: its elements, which
// its capacity must hold (spec 4.2), copied as the source is viewed.
fn c_limited_copy(source: CValue, dest: CValue) {
    let view = raw_temporary("gg_slice");
    let element = c_type(the_type(ctx.types[dest.ty].element));
    emit(str("  ", view, " = ", c_view(source), ";\n  if ((uint64_t)", view, ".len > ", ctx.types[dest.ty].count, "u) gg_fail(\"limited array capacity exceeded\");\n"));
    emit(str("  if (", view, ".len) memmove((", dest.code, ").", c_elements(dest.ty), ", ", view, ".data, (size_t)", view, ".len * sizeof(", element, ")); (", dest.code, ").len = (", c_length_type(ctx.types[dest.ty].count), ")", view, ".len;\n"));
}
// A variable array's length within its field's range (spec 3.3), checked
// once it is built: what it was built from is checked as the program runs.
fn c_length_range(dest: CValue) {
    let limit = array_limit(dest.ty);
    if limit >= 0 && !limited(dest.ty) { emit(str("  if ((", dest.code, ").len > ", limit, ") gg_fail(\"array length exceeds storage range\");\n")); }
}
fn c_literal(s: const u8[:]) -> const u8[:] {
    var result: u8[>..] = [];
    result.push('"');
    for c in s {
        // Three octal digits cannot consume following hexadecimal digits.
        result.push('\\'); result.push('0' + (c >> 6));
        result.push('0' + ((c >> 3) & 7)); result.push('0' + (c & 7));
    }
    result.push('"'); return save_text(result);
}
// A temporary array, alone on a stack of its own, opened empty each time
// it is made: a loop's next turn makes it again over what the last left.
fn c_array_temp(ty: TypeId) -> CValue {
    let name = temporary(ty); let slot = now.c_slots; now.c_slots++;
    let stack = save_text(str("gg_get_stack(frame.base + ", slot, ")"));
    let made = CValue { code: name, ty: ty, address: save_text(str("&", name)), stack: stack };
    if framed(ty) { c_open_array(made); return made; }
    emit(str("  ", stack, "->top = 0; ", name, ".base = ", stack, "->base; ", name, ".len = 0;\n"));
    return made;
}

recursive fn emit_type(ty: TypeId) {
    if ctx.types[ty].c_state != 0 { return; }
    ctx.types[ty].c_state = 1;
    let t = ctx.types[ty];
    if t.kind == T_STRUCT {
        let name = c_type(ty);
        emit(str("typedef struct ", name, " ", name, ";\n"));
        var f = t.first.past;
        while f > 0 { emit_type(ctx.fielddefs[f - 1].ty); f = ctx.fielddefs[f - 1].next.past; }
        emit(str("#pragma pack(push, 1)\nstruct ", name, " {\n"));
        f = t.first.past;
        if f == 0 { emit(if t.boundary { "  uint8_t gs_empty;\n" } else { "unsigned char empty;\n" }); }
        while f > 0 { emit(str("  ", if is_tuple(ty) && stacked(ctx.fielddefs[f - 1].ty) { "gg_reference" } else { c_type(ctx.fielddefs[f - 1].ty) }, " ", c_member(ty, (f - 1) as FieldId), ";\n")); f = ctx.fielddefs[f - 1].next.past; }
        emit("};\n#pragma pack(pop)\n");
    } else if t.kind == T_ARRAY && t.flags == 0 {
        let element = the_type(t.element);
        emit_type(element);
        var extent = t.count; if extent == 0 { extent = 1; }
        emit(str("#pragma pack(push, 1)\ntypedef struct { ", c_type(element), " ", c_elements(ty), "[", extent, "]; } ", c_type(ty), ";\n#pragma pack(pop)\n"));
    } else if limited(ty) {
        let element = the_type(t.element);
        emit_type(element);
        var extent = t.count; if extent == 0 { extent = 1; }
        emit(str("#pragma pack(push, 1)\ntypedef struct { ", c_length_type(t.count), " len; ", c_type(element), " ", c_elements(ty), "[", extent, "]; } ", c_type(ty), ";\n#pragma pack(pop)\n"));
    } else if t.kind == T_REFERENCE && !stacked(the_type(t.element)) {
        let element = the_type(t.element);
        if ctx.types[element].size_class == SIZE_ROOT { error_at(ctx.nodes[the_node(ctx.types[element].decl)].token, "not supported by goose-goose yet: a reference to a root struct"); }
        emit_type(element); emit(str("typedef ", c_type(element), " *", c_type(ty), ";\n"));
    } else if t.kind == T_VARINT { abort("not supported by goose-goose yet: varint values"); }
}
// The length of the array an index or bound type names.
fn c_named_length(ty: TypeId) -> const u8[:] {
    var array = symbol_value(the_symbol(ctx.types[ty].owner));
    let part = index_part(ctx.types[ty]);
    if part.past > 0 { array = c_field(array, the_field(part)); }
    return save_text(str("(", c_view(array), ").len"));
}

fn c_binary(op: const u8[:], a: CValue, b: CValue, result: TypeId) -> const u8[:] {
    let t = ctx.types[a.ty];
    if op == "==" || op == "!=" {
        if element_type(a.ty).past > 0 { return save_text(str(if op == "!=" { "!" } else { "" }, "gg_equal_elements_", the_type(element_type(a.ty)), "(", c_view(a), ", ", c_view(b), ")")); }
        if t.kind == T_STRUCT { return save_text(str(if op == "!=" { "!" } else { "" }, "gg_eq_", a.ty, "(", a.code, ",", b.code, ")")); }
    }
    if t.kind == T_INTEGER {
        if op == "/" || op == "%" {
            let name = if t.flags & INT_UNSIGNED != 0 { if op == "/" { "gg_udiv" } else { "gg_umod" } } else { if op == "/" { "gg_div" } else { "gg_mod" } };
            return save_text(str("((", c_type(result), ")", name, "(", a.code, ", ", b.code, "))"));
        }
        if op == "+" || op == "-" || op == "*" || op == "<<" {
            if op == "<<" { return save_text(str("((", c_type(result), ")((uint64_t)(", a.code, ") << ((uint64_t)(", b.code, ") & ", t.bytes * 8 - 1, ")))")); }
            return save_text(str("((", c_type(result), ")((uint64_t)(", a.code, ") ", op, " (uint64_t)(", b.code, ")))"));
        }
        if op == ">>" { return save_text(str("((", a.code, ") >> ((uint64_t)(", b.code, ") & ", t.bytes * 8 - 1, "))")); }
    }
    if t.kind == T_FLOAT && op == "%" { return save_text(str("fmod(", a.code, ", ", b.code, ")")); }
    return save_text(str("((", a.code, ") ", op, " (", b.code, "))"));
}

fn no_c_value() -> CValue { return CValue { code: "", ty: void_type() }; }
fn symbol_value(symbol: SymbolId) -> CValue {
    let ty = symbol_type(symbol); let name = c_symbol(symbol);
    let size_class = ctx.types[ty].size_class;
    return CValue { code: name, ty: ty, address: save_text(str("&(", name, ")")), stack: if stacked(ty) { c_stack(symbol) } else { "" }, slot: if size_class == SIZE_ROOT { ctx.symbols[symbol].slot } else { -1 } };
}
// The type an operand is computed in: the one it was fitted to, or its own.
fn operand_type(n: NodeId) -> TypeId {
    if ctx.nodes[n].target.past > 0 { return the_type(ctx.nodes[n].target); }
    return decay(value_of(n)).ty;
}
// The storage of a type, as a value of it.
fn c_stored(name: const u8[:], ty: TypeId) -> CValue { return CValue { code: name, ty: ty, address: save_text(str("&", name)) }; }
fn converted(v: CValue, target: TypeId) -> CValue {
    return CValue { code: c_adapt(v, target), ty: target, address: v.address, stack: v.stack };
}
fn c_render(out: CValue, v: CValue) {
    let a = c_decay(v); let t = ctx.types[a.ty]; let dst = c_reference(out);
    let base = save_text(str("frame.base + ", now.c_slots));
    // A type the user formats is rendered by the user's function, given the
    // storage the value lies in, or a temporary (spec 3.7); a resizable
    // array's whole reference.
    let user = ctx.types[a.ty].formatter.past;
    if user > 0 && stacked(a.ty) {
        let parameter = the_symbol(ctx.nodes[second_child(ctx.specializations[user - 1].parameters)].symbol);
        let by_reference = ctx.types[symbol_type(parameter)].kind == T_REFERENCE;
        emit(str("  ", function_symbol((user - 1) as SpecId), "(", dst, ", ", if by_reference { c_reference(a) } else { a.code }, ", ", base, ");\n")); return;
    }
    if user > 0 || !(t.kind == T_INTEGER || t.kind == T_FLOAT || t.kind == T_BOOL || element_type(a.ty) == some_type(byte_type())) {
        let place = if a.address.len > 0 { a.address } else { snapshot(a).address };
        emit(str("  gg_render_", a.ty, "(", dst, ", ", place, ", ", base, ");\n")); return;
    }
    if t.kind == T_INTEGER { emit(str("  ", if t.flags & INT_UNSIGNED != 0 { "gg_unsigned" } else { "gg_integer" }, "(", dst, ", ", a.code, ");\n")); }
    else if t.kind == T_FLOAT { emit(str("  gg_float", if t.bytes == 4 { "32" } else { "" }, "(", dst, ", ", a.code, ");\n")); }
    else if t.kind == T_BOOL { emit(str("  gg_bool(", dst, ", ", a.code, ");\n")); }
    else if element_type(a.ty) == some_type(byte_type()) { emit(str("  gg_text(", dst, ", ", c_view(a), ");\n")); }
    else { emit(str("  gg_render_", a.ty, "(", dst, ", ", snapshot(a).address, ", ", base, ");\n")); }
}
recursive fn c_expression(n: NodeId) -> CValue {
    let x = ctx.nodes[n];
    let tag = x.tag;
    if tag == N_NAME { return symbol_value(the_symbol(x.symbol)); }
    let ty = the_type(x.ty);
    if tag == N_INT || tag == N_BOOL {
        return CValue { code: save_text(str("((", c_type(ty), ")UINT64_C(", x.bits, "))")), ty: ty };
    }
    // Keep the validated spelling and let the C library round it exactly.
    // This also handles overflow literals without an invalid C constant.
    if tag == N_FLOAT { return CValue { code: save_text(str("strtod(\"", ctx.tokens[x.token].text, "\", NULL)")), ty: ty }; }
    if tag == N_STRING { return CValue { code: save_text(str("gg_view((void *)", c_literal(ctx.tokens[x.token].text), ", ", ctx.tokens[x.token].text.len, ")")), ty: ty }; }
    if tag == N_UNARY {
        let a = c_expression(the_node(x.a)); let op = ctx.tokens[x.token].text;
        if op == "&" { return CValue { code: c_reference(a), ty: ty, address: "", stack: a.stack }; }
        if op == "(" { return a; }
        let v = snapshot(c_decay(a));
        if op == "-" && ctx.types[v.ty].kind == T_INTEGER { return CValue { code: save_text(str("((", c_type(ty), ")((uint64_t)0 - (uint64_t)(", v.code, ")))")), ty: ty }; }
        // C computes ~ of an 8- or 16-bit value in int: back to its type.
        if op == "~" { return CValue { code: save_text(str("((", c_type(ty), ")(~(", v.code, ")))")), ty: ty }; }
        return CValue { code: save_text(str("(", op, "(", v.code, "))")), ty: ty };
    }
    if tag == N_BINARY {
        let op = ctx.tokens[x.token].text;
        let a = snapshot(converted(c_expression(the_node(x.a)), operand_type(the_node(x.a))));
        if op == "&&" || op == "||" {
            let result = temporary(ty); emit(str("  ", result, " = ", a.code, ";\n  if (", if op == "||" { "!" } else { "" }, result, ") {\n"));
            let b = c_decay(c_expression(the_node(x.b))); emit(str("  ", result, " = ", b.code, ";\n  }\n"));
            return c_stored(result, ty);
        }
        let b = snapshot(converted(c_expression(the_node(x.b)), operand_type(the_node(x.b))));
        return CValue { code: c_binary(op, a, b, ty), ty: ty };
    }
    if tag == N_CAST {
        let v = c_expression(the_node(x.a));
        if !is_index(ty) { return converted(v, ty); }
        // Checked here, once, whatever the value's uses. A negative value
        // is out of range as it is in an index expression.
        let past = if ctx.types[ty].flags & INT_BOUND != 0 { " + 1" } else { "" };
        return snapshot(CValue { code: save_text(str("((", c_type(ty), ")gg_index(", snapshot(c_decay(v)).code, ", ", c_named_length(ty), past, "))")), ty: ty });
    }
    if tag == N_MEMBER {
        let a = c_decay(c_expression(the_node(x.a)));
        if element_type(a.ty).past > 0 {
            // A limited array's capacity is its type's (the checker allows
            // `cap` on no other).
            if ctx.tokens[x.token].text == "cap" { return CValue { code: save_text(str("((int64_t)", ctx.types[a.ty].count, ")")), ty: ty }; }
            return CValue { code: save_text(str("(", c_view(a), ").len")), ty: ty };
        }
        return c_field(a, the_field(x.field));
    }
    if tag == N_INDEX || tag == N_SLICE {
        let a = c_expression(the_node(x.a));
        let view = raw_temporary("gg_slice"); emit(str("  ", view, " = ", c_view(a), ";\n"));
        var lo = CValue { code: "0", ty: default_integer() };
        if x.b.past > 0 { lo = snapshot(c_decay(c_expression(the_node(x.b)))); }
        let lower = if x.flags & 1 != 0 { save_text(str(view, ".len - ", lo.code)) } else { lo.code };
        let elem = the_type(element_type(a.ty));
        if tag == N_INDEX {
            let pointer = save_text(str("((", c_type(elem), " *)", view, ".data) + gg_index(", lower, ", ", view, ".len)"));
            let sampled = raw_temporary(save_text(str(c_type(elem), " *"))); emit(str("  ", sampled, " = ", pointer, ";\n"));
            return CValue { code: save_text(str("(*", sampled, ")")), ty: ty, address: sampled };
        }
        var hi = CValue { code: save_text(str(view, ".len")), ty: default_integer() };
        if x.c.past > 0 { hi = snapshot(c_decay(c_expression(the_node(x.c)))); }
        let upper = if x.flags & 2 != 0 { save_text(str(view, ".len - ", hi.code)) } else { hi.code };
        return CValue { code: save_text(str("gg_sub(", view, ", ", lower, ", ", upper, ", sizeof(", c_type(elem), "))")), ty: ty };
    }
    if tag == N_CALL { return c_call(n, no_c_value()); }
    if tag == N_ARRAY || tag == N_FILL || tag == N_CONSTRUCT {
        let name = temporary(ty);
        let dest = c_stored(name, ty);
        c_into(n, dest); return dest;
    }
    if tag == N_IF || tag == N_BLOCK {
        if ty == 0 || ctx.types[ty].kind == T_BOTTOM { c_into(n, no_c_value()); return no_c_value(); }
        if ctx.types[ty].size_class > 0 { let dest = c_array_temp(ty); c_into(n, dest); return dest; }
        let name = temporary(ty);
        let dest = c_stored(name, ty);
        c_into(n, dest); return dest;
    }
    c_statement(n); return no_c_value();
}
// Whether an expression may leave itself by a break, a continue or a
// return (a nested function's are its own).
recursive fn c_exits(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_FUNCTION { return false; }
    if x.tag == N_BREAK || x.tag == N_CONTINUE || x.tag == N_RETURN { return true; }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 && c_exits(the_node(sub)) { return true; } }
    var e = x.first.past;
    while e > 0 { if c_exits(ctx.edges[e - 1].value) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// Makes the array that is alone on its stack an empty one; a framed
// struct's tail, its fixed fields left to what builds it.
recursive fn c_open_array(array: CValue) {
    if framed(array.ty) { c_open_array(c_field(array, tail_field(array.ty))); return; }
    emit(str("  ", array.stack, "->top = 0;\n  ", array.code, ".base = ", array.stack, "->base; ", array.code, ".len = 0;\n"));
}
// The cast that makes a reference's header pointer a framed struct's.
fn c_header_cast(ty: TypeId) -> const u8[:] { return if framed(ty) { save_text(str("(", c_type(ty), " *)")) } else { "" }; }
// A copy of a framed struct into one opened on its stack (spec 4.1): its
// fixed fields, then its tail's elements appended there, so that the copy
// shares nothing with the source.
recursive fn c_copy_framed(dest: CValue, source: CValue) {
    let tail = tail_field(dest.ty);
    var f = ctx.types[dest.ty].first.past;
    while f > 0 {
        let id = (f - 1) as FieldId;
        if id != tail { let member = c_member(dest.ty, id); emit(str("  (", dest.code, ").", member, " = (", source.code, ").", member, ";\n")); }
        f = ctx.fielddefs[id].next.past;
    }
    let to = c_field(dest, tail); let from = c_field(source, tail);
    if framed(to.ty) { c_copy_framed(to, from); return; }
    let view = c_view(from);
    emit(str("  gg_append(", c_reference(to), ", (", view, ").data, (", view, ").len, sizeof(", c_type(the_type(element_type(to.ty))), "));\n"));
}
recursive fn c_into(n: NodeId, dest: CValue) {
    let x = ctx.nodes[n];
    if x.tag == N_IF {
        let condition = snapshot(c_decay(c_expression(the_node(x.a)))); emit(str("  if (", condition.code, ") {\n"));
        c_into(the_node(x.b), dest); emit("  }");
        if x.c.past > 0 { emit(" else {\n"); c_into(the_node(x.c), dest); emit("  }"); }
        emit("\n"); return;
    }
    if x.tag == N_BLOCK {
        emit("  {\n"); var e = x.first.past;
        while e > 0 { c_statement(ctx.edges[e - 1].value); e = ctx.edges[e - 1].next.past; }
        if x.a.past > 0 { c_into(the_node(x.a), dest); }
        emit("  }\n"); return;
    }
    if x.tag == N_CALL && dest.ty != 0 && stacked(the_type(x.ty)) && stacked(dest.ty) { c_call(n, dest); c_length_range(dest); return; }
    // Several results of which some are not fixed-size go where dest's
    // references point.
    if dest.ty != 0 && tuple_nonfixed(dest.ty) {
        if x.tag == N_UNARY && ctx.tokens[x.token].text == "(" && x.a.past > 0 { c_into(the_node(x.a), dest); return; }
        if x.tag == N_CALL && the_type(x.ty) == dest.ty { c_call(n, dest); return; }
    }
    if x.tag == N_CONSTRUCT {
        var e = x.first.past;
        while e > 0 {
            let init = ctx.nodes[ctx.edges[e - 1].value];
            let field = c_field(dest, the_field(init.field));
            if field.stack.len > 0 { c_open_array(field); }
            c_into(the_node(init.a), field);
            e = ctx.edges[e - 1].next.past;
        }
        return;
    }
    if x.tag == N_ARRAY || x.tag == N_FILL {
        let elem = the_type(element_type(dest.ty)); let count = ctx.types[the_type(x.ty)].count;
        if stacked(dest.ty) {
            if x.tag == N_FILL {
                let value = snapshot(converted(c_expression(the_node(x.a)), elem));
                let index = raw_temporary("int64_t");
                emit(str("  for (", index, "=0; ", index, "<", count, "; ", index, "++) gg_append(", c_reference(dest), ", &", value.code, ", 1, sizeof(", c_type(elem), "));\n"));
            } else {
                var e = x.first.past;
                while e > 0 { let value = snapshot(converted(c_expression(ctx.edges[e - 1].value), elem)); emit(str("  gg_append(", c_reference(dest), ", &", value.code, ", 1, sizeof(", c_type(elem), "));\n")); e = ctx.edges[e - 1].next.past; }
            }
            c_length_range(dest);
        } else {
            // A limited array is built in a temporary of its type, its length
            // first (spec 4.2), and then copied: an element may read the
            // array it replaces.
            let bounded = limited(dest.ty);
            let target = if bounded { c_stored(temporary(dest.ty), dest.ty) } else { dest };
            if bounded { emit(str("  ", target.code, ".len = ", count, ";\n")); }
            if x.tag == N_FILL {
                let value = snapshot(converted(c_expression(the_node(x.a)), elem)); let i = raw_temporary("int64_t");
                emit(str("  for (", i, "=0; ", i, "<", count, "; ", i, "++) (", target.code, ").", c_elements(dest.ty), "[", i, "] = ", value.code, ";\n"));
            } else {
                var e = x.first.past; var i = 0;
                while e > 0 { let field = save_text(str("(", target.code, ").", c_elements(dest.ty), "[", i, "]")); let address = save_text(str("&", field)); c_into(ctx.edges[e - 1].value, CValue { code: field, ty: elem, address: address }); i++; e = ctx.edges[e - 1].next.past; }
            }
            if bounded { emit(str("  ", dest.code, " = ", target.code, ";\n")); }
        }
        return;
    }
    let v = c_expression(n);
    // A value that never exists (a return or other exit inside it) stores nothing.
    if dest.ty == 0 || ctx.types[v.ty].kind == T_BOTTOM || (ctx.types[v.ty].kind == T_VOID && v.code.len == 0) { if v.code.len > 0 { emit(str("  (void)(", v.code, ");\n")); } return; }
    if stacked(dest.ty) {
        if x.tag == N_NAME && is_returned(the_symbol(x.symbol)) { return; }
        if framed(dest.ty) { c_copy_framed(dest, c_decay(v)); return; }
        let view = c_view(v); emit(str("  gg_append(", c_reference(dest), ", (", view, ").data, (", view, ").len, sizeof(", c_type(the_type(element_type(dest.ty))), "));\n"));
        c_length_range(dest);
    } else { emit(str("  ", dest.code, " = ", c_adapt(v, dest.ty), ";\n")); }
}

recursive fn c_call(n: NodeId, destination: CValue) -> CValue {
    let x = ctx.nodes[n];
    let callee = ctx.nodes[the_node(x.a)];
    let builtin = x.builtin; let ty = the_type(x.ty);
    if builtin >= 10 && builtin <= 14 {
        let original = c_expression(the_node(callee.a));
        let receiver = snapshot(CValue { code: c_reference(original), ty: reference_type(decay(value_of(the_node(callee.a))).ty, false) });
        let array = c_decay(receiver); let element = the_type(element_type(array.ty));
        if limited(array.ty) { return c_limited_member(n, builtin, array, element, ty); }
        let ref = c_reference(array);
        let arg = first_child(n);
        if builtin == 10 {
            let v = snapshot(converted(c_expression(the_node(arg)), element));
            emit(str("  gg_append(", ref, ", &", v.code, ", 1, sizeof(", c_type(element), "));\n"));
            return CValue { code: save_text(str("((", c_type(element), " *)(", array.code, ").base) + (", array.code, ").len - 1")), ty: ty };
        }
        if builtin == 11 {
            // A non-fixed value made for the append (spec 4.2) is built in
            // an array of its own, emptied first, then added.
            var v = no_c_value();
            let made = decay(value_of(the_node(arg)));
            if stacked(made.ty) && made.place.past == 0 { v = c_array_temp(made.ty); c_open_array(v); c_into(the_node(arg), v); }
            else { v = snapshot(c_expression(the_node(arg))); }
            let view = c_view(v);
            emit(str("  gg_append(", ref, ", (", view, ").data, (", view, ").len, sizeof(", c_type(element), "));\n"));
        } else if builtin == 12 {
            let count = snapshot(c_decay(c_expression(the_node(arg))));
            if child_count(n) == 2 { let fill = snapshot(converted(c_expression(second_child(n)), element)); emit(str("  gg_resize(", ref, ", ", count.code, ", sizeof(", c_type(element), "), &", fill.code, ");\n")); }
            else { emit(str("  gg_resize(", ref, ", ", count.code, ", sizeof(", c_type(element), "), NULL);\n")); }
        } else if builtin == 13 { emit(str("  gg_resize(", ref, ", 0, sizeof(", c_type(element), "), NULL);\n")); }
        else {
            let result = temporary(element);
            emit(str("  ", result, " = ((", c_type(element), " *)(", array.code, ").base)[gg_index((", array.code, ").len-1, (", array.code, ").len)];\n  gg_resize(", ref, ", (", array.code, ").len-1, sizeof(", c_type(element), "), NULL);\n"));
            return CValue { code: result, ty: element, address: save_text(str("&", result)) };
        }
        return no_c_value();
    }
    if builtin == 20 || builtin == 21 || builtin == 22 {
        var out = destination; var e = x.first.past;
        if builtin == 22 && e > 0 { out = c_expression(ctx.edges[e - 1].value); e = ctx.edges[e - 1].next.past; }
        else if out.ty == 0 { out = c_array_temp(text_type()); }
        while e > 0 { c_render(out, c_expression(ctx.edges[e - 1].value)); e = ctx.edges[e - 1].next.past; }
        if builtin == 20 { emit(str("  gg_append(", c_reference(out), ", \"\\n\", 1, 1);\n  gg_write(stdout, ", c_view(out), ");\n")); return no_c_value(); }
        if builtin == 22 { return no_c_value(); }
        return out;
    }
    // bytes_of: the element region, as bytes.
    if builtin == 29 {
        let arg = c_expression(the_node(first_child(n)));
        let view = raw_temporary("gg_slice");
        emit(str("  ", view, " = ", c_view(arg), ";\n"));
        return CValue { code: save_text(str("gg_view(", view, ".data, ", view, ".len * (int64_t)sizeof(", c_type(the_type(element_type(decay(value_of(the_node(first_child(n)))).ty))), "))")), ty: ty };
    }
    // embed_file: the file's bytes, static data of their own (generate_c).
    if builtin == 28 { let k = x.bits as EmbedId; return CValue { code: save_text(str("gg_view((void *)gg_embed_", k, ", ", ctx.embeds[k].data.len, ")")), ty: ty }; }
    if builtin == 27 {
        let name = temporary(ty); emit(str("  memset(&", name, ", 0, sizeof(", name, "));\n"));
        return CValue { code: name, ty: ty, address: save_text(str("&", name)) };
    }
    if builtin >= 23 && builtin <= 26 {
        let arg = c_decay(c_expression(the_node(first_child(n))));
        if builtin == 26 {
            if framed(arg.ty) {
                var dest = destination; if dest.ty == 0 { dest = c_array_temp(arg.ty); }
                c_copy_framed(dest, arg);
                return dest;
            }
            if stacked(arg.ty) {
                var dest = destination; if dest.ty == 0 { dest = c_array_temp(arg.ty); }
                let view = c_view(arg);
                emit(str("  gg_append(", c_reference(dest), ", (", view, ").data, (", view, ").len, sizeof(", c_type(the_type(element_type(arg.ty))), "));\n"));
                return dest;
            }
            return snapshot(arg);
        }
        if builtin == 23 { emit(str("  if (!(", arg.code, ")) gg_fail(\"assertion failed\");\n")); }
        if builtin == 24 { emit(str("  gg_write(stderr, ", c_view(arg), "); gg_fail(\"abort\");\n")); }
        if builtin == 25 { emit(str("  exit((int)(", arg.code, "));\n")); }
        return no_c_value();
    }
    let id = the_spec(x.callee);
    let spec = ctx.specializations[id]; let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    let result = the_type(spec.result); let size_class = ctx.types[result].size_class;
    // Borrow once: the watermark and restore share a stable reference path.
    let arguments = ctx.c_arguments;
    let argument_mark = arguments.len;
    var e = x.first.past; var p = ctx.nodes[spec.parameters].first.past;
    // An extern fn neither the runtime nor the C library has takes each
    // argument as goose's C passes it (boundary.goose).
    let crossing = decl.flags & 2 != 0 && boundary_extern(id);
    while e > 0 && p > 0 {
        let expected = symbol_type(the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol));
        // A nonfixed value parameter's argument is built in a slot of its
        // own (spec 7.2), whatever array or slice it is made from.
        if stacked(expected) {
            let slot = c_array_temp(expected); c_into(ctx.edges[e - 1].value, slot);
            arguments.push(slot.code); arguments.push(slot.stack);
        } else {
            let value = snapshot(converted(c_expression(ctx.edges[e - 1].value), expected));
            arguments.push(if crossing { boundary_argument(value.code, expected) } else { value.code });
        }
        e = ctx.edges[e - 1].next.past; p = ctx.edges[p - 1].next.past;
    }
    var dest = destination;
    if size_class > 0 && dest.ty == 0 { dest = c_array_temp(result); }
    // Several results of which some are not fixed-size: each of those is
    // built where its reference points, the destination's, or a temporary
    // array's of its own.
    let results_at = tuple_nonfixed(result) && dest.ty == result;
    let ret = if results_at { dest.code } else if result != 0 && size_class == 0 { temporary(result) } else { "" };
    if tuple_nonfixed(result) && !results_at { c_point_results(c_stored(ret, result), MaybeNode {}); }
    emit("  "); if ret.len > 0 { emit(str(ret, " = ")); }
    if decl.flags & 2 != 0 { emit(ctx.tokens[the_token(if decl.foreign_name.past > 0 { decl.foreign_name } else { some_token(decl.token) })].text); }
    else { emit(function_symbol(id)); }
    emit("(");
    var comma = false;
    for i in argument_mark..arguments.len {
        if comma { emit(", "); } comma = true;
        emit(arguments[i]);
    }
    arguments.resize(argument_mark);
    // The frames of the function values it binds (spec 7.6).
    if x.c.past > 0 {
        var f = ctx.nodes[the_node(x.c)].first.past;
        while f > 0 {
            if comma { emit(", "); } comma = true;
            emit(c_funval_frame(ctx.edges[f - 1].value));
            f = ctx.edges[f - 1].next.past;
        }
    }
    if decl.flags & 2 == 0 {
        let parent = symbol_function(spec.symbol);
        // A function value's call: its frame is the one its env symbol holds.
        if parent.past > 0 && builtin == BUILTIN_FUNVAL_CALL { if comma { emit(", "); } emit(str("(struct gg_frame_", parent.past - 1, " *)(", c_symbol(the_symbol(x.symbol)), ")")); comma = true; }
        else if parent.past > 0 { if comma { emit(", "); } emit(c_frame(parent)); comma = true; }
        if size_class > 0 { if comma { emit(", "); } emit(c_reference(dest)); comma = true; }
        if tuple_nonfixed(result) {
            var f = ctx.types[result].first.past;
            while f > 0 {
                if stacked(ctx.fielddefs[f - 1].ty) { if comma { emit(", "); } emit(str(ret, ".f", f - 1)); comma = true; }
                f = ctx.fielddefs[f - 1].next.past;
            }
        }
        if comma { emit(", "); } emit(str("frame.base + ", now.c_slots));
    }
    emit(");\n");
    c_unwinding(id);
    if size_class > 0 { return dest; }
    return c_stored(ret, result);
}
// The frame a function value passed reaches its variables through: the
// frame it is written in, for a block; the one an env symbol holds, for a
// function value passed on; for a nested function, the frame it is
// declared in; none for another.
fn c_funval_frame(v: NodeId) -> const u8[:] {
    let x = ctx.nodes[v];
    if x.tag == N_FUNVAL { return if now.c_function.past > 0 { "(void *)(&frame)" } else { "(void *)0" }; }
    let s = the_symbol(x.symbol);
    if ctx.symbols[s].kind == 2 { return c_symbol(s); }
    let parent = symbol_function(s);
    if parent.past > 0 { return save_text(str("(void *)", c_frame(parent))); }
    return "(void *)0";
}
// After a call that a return in a block may unwind through: return at once,
// or where the return leaves this function, take its result.
fn c_unwinding(callee: SpecId) {
    let own = now.c_function;
    if own.past == 0 || ctx.specializations[callee].unwinds == 0 { return; }
    emit("  if (gg_unwind) {");
    var u = ctx.specializations[callee].unwinds; var caught = false;
    while u > 0 { if some_spec(ctx.unwinds[u - 1].target) == own { caught = true; } u = ctx.unwinds[u - 1].next; }
    if caught {
        emit(" if (gg_unwind == (void *)&frame) { gg_unwind = 0;");
        let r = the_type(ctx.specializations[the_spec(own)].result);
        if r != 0 && ctx.types[r].size_class == 0 { emit(str(" ", temporary_name(now.c_result), " = frame.ret;")); }
        emit(" }");
    }
    emit(" goto gg_done; }\n");
}
// Where a return in a block puts the result of the function it leaves,
// whose frame is `frame`: the caller's storage, or the frame's own.
fn c_target_result(target: SpecId, frame: const u8[:]) -> CValue {
    let ty = the_type(ctx.specializations[target].result);
    if ctx.types[ty].size_class > 0 { return CValue { code: save_text(str("(*", frame, "->result.header)")), ty: ty, address: save_text(str(frame, "->result.header")), stack: save_text(str(frame, "->result.stack")) }; }
    if ty != 0 { return CValue { code: save_text(str(frame, "->ret")), ty: ty, address: save_text(str("&", frame, "->ret")) }; }
    return no_c_value();
}

// push, append, resize, clear and pop of a limited array of a static
// capacity, in place: its capacity checked after the argument is (spec 3.3).
recursive fn c_limited_member(n: NodeId, builtin: i64, array: CValue, element: TypeId, ty: TypeId) -> CValue {
    let capacity = ctx.types[array.ty].count;
    let cell = c_type(element);
    let full = "gg_fail(\"limited array capacity exceeded\")";
    let d = c_elements(array.ty);
    if builtin == 10 {
        let v = snapshot(converted(c_expression(the_node(first_child(n))), element));
        emit(str("  if ((uint64_t)(", array.code, ").len >= ", capacity, "u) ", full, ";\n  (", array.code, ").", d, "[(", array.code, ").len] = ", v.code, "; (", array.code, ").len++;\n"));
        let r = temporary(ty);
        emit(str("  ", r, " = &(", array.code, ").", d, "[(", array.code, ").len - 1];\n"));
        return CValue { code: r, ty: ty };
    }
    if builtin == 11 {
        let v = snapshot(c_expression(the_node(first_child(n))));
        let view = raw_temporary("gg_slice");
        emit(str("  ", view, " = ", c_view(v), ";\n  if ((uint64_t)", view, ".len > ", capacity, "u - (uint64_t)(", array.code, ").len) ", full, ";\n"));
        emit(str("  if (", view, ".len) memmove(&(", array.code, ").", d, "[(", array.code, ").len], ", view, ".data, (size_t)", view, ".len * sizeof(", cell, ")); (", array.code, ").len += ", view, ".len;\n"));
        return no_c_value();
    }
    if builtin == 12 {
        let count = snapshot(c_decay(c_expression(the_node(first_child(n)))));
        var fill = no_c_value();
        if child_count(n) == 2 { fill = snapshot(converted(c_expression(second_child(n)), element)); }
        emit(str("  if (", count.code, " < 0) gg_fail(\"negative array length\");\n  if ((uint64_t)", count.code, " > ", capacity, "u) ", full, ";\n"));
        if fill.ty != 0 {
            let i = raw_temporary("int64_t");
            emit(str("  for (", i, " = (", array.code, ").len; ", i, " < ", count.code, "; ", i, "++) (", array.code, ").", d, "[", i, "] = ", fill.code, ";\n"));
        } else { emit(str("  if (", count.code, " > (", array.code, ").len) gg_fail(\"resize without fill may only shrink\");\n")); }
        emit(str("  (", array.code, ").len = (", c_length_type(capacity), ")", count.code, ";\n"));
        return no_c_value();
    }
    if builtin == 13 { emit(str("  (", array.code, ").len = 0;\n")); return no_c_value(); }
    let result = temporary(element);
    emit(str("  if ((", array.code, ").len == 0) gg_fail(\"pop on empty array\");\n  (", array.code, ").len--; ", result, " = (", array.code, ").", d, "[(", array.code, ").len];\n"));
    return CValue { code: result, ty: element, address: save_text(str("&", result)) };
}

recursive fn c_statement(n: NodeId) {
    let x = ctx.nodes[n];
    if x.tag == N_FUNCTION { return; }
    if x.tag == N_BIND {
        // Built by the call of several results it is one of.
        if x.flags & BIND_RECEIVED != 0 { return; }
        let symbol = the_symbol(ctx.nodes[the_node(first_child(n))].symbol);
        let dest = symbol_value(symbol);
        if stacked(dest.ty) && !is_returned(symbol) { c_open_array(dest); }
        if tuple_nonfixed(dest.ty) { c_point_results(dest, x.c); }
        if x.b.past > 0 { c_into(the_node(first_child(the_node(x.b))), dest); }
        return;
    }
    if x.tag == N_RETURN {
        // A return in a block (spec 7.6): its value goes to the result of
        // the function it leaves, whose frame it names; every call in
        // between returns at once (c_call's unwinding).
        if x.callee.past > 0 {
            let target = the_spec(x.callee);
            let frame = c_frame(x.callee);
            let value = first_child(n);
            if value.past > 0 { c_into(the_node(value), c_target_result(target, frame)); }
            emit(str("  gg_unwind = (void *)", frame, ";\n  goto gg_done;\n")); return;
        }
        let first = first_child(n); if first.past > 0 { c_into(the_node(first), c_result()); }
        emit("  goto gg_done;\n"); return;
    }
    if x.tag == N_BREAK || x.tag == N_CONTINUE {
        var control = ctx.c_controls.len - 1;
        if x.tag == N_CONTINUE { while control >= 0 && ctx.c_controls[control].again < 0 { control--; } }
        if control < 0 { abort("internal error: no loop target"); }
        let label = if x.tag == N_CONTINUE { ctx.c_controls[control].again } else { ctx.c_controls[control].done };
        emit(str("  goto label", label, ";\n")); return;
    }
    if x.tag == N_ASSIGN {
        let raw = c_expression(the_node(x.a)); let dest = c_decay(raw); let op = ctx.tokens[x.token].text;
        // A whole resizable array (a local's, alone on its stack) is emptied,
        // then its new contents are built in its place (spec 4.4); a value
        // that may exit partway is built apart first, so that the exit
        // leaves the array empty.
        if op == "=" && stacked(dest.ty) && ctx.types[dest.ty].size_class == 2 {
            c_open_array(dest);
            if !c_exits(the_node(x.b)) { c_into(the_node(x.b), dest); return; }
            let apart = c_array_temp(dest.ty); c_open_array(apart);
            c_into(the_node(x.b), apart);
            if framed(dest.ty) { c_copy_framed(dest, apart); return; }
            let view = c_view(apart);
            emit(str("  gg_append(", c_reference(dest), ", (", view, ").data, (", view, ").len, sizeof(", c_type(the_type(element_type(dest.ty))), "));\n"));
            return;
        }
        if op == "=" { c_into(the_node(x.b), dest); return; }
        if op == ".=" { let rhs = c_expression(the_node(x.b)); emit(str("  ", raw.code, " = ", c_reference(rhs), ";\n")); return; }
        let old = snapshot(dest);
        var right = CValue { code: "1", ty: dest.ty };
        if x.b.past > 0 { right = snapshot(converted(c_expression(the_node(x.b)), dest.ty)); }
        let operation = if op == "++" { "+" } else if op == "--" { "-" } else { op[..op.len - 1] };
        emit(str("  ", dest.code, " = ", c_binary(operation, old, right, dest.ty), ";\n")); return;
    }
    if x.tag == N_WHILE || x.tag == N_LOOP || x.tag == N_EARLY || x.tag == N_FOR {
        let controls = ctx.c_controls;
        let control_mark = controls.len;
        let start = now.c_label; let advance = now.c_label + 1; let done = now.c_label + 2; now.c_label += 3;
        controls.push(Control { again: if x.tag == N_EARLY { -1 } else { advance }, done: done });
        if x.tag == N_FOR {
            let index = raw_temporary("int64_t");
            var iterable = no_c_value(); var upper = no_c_value();
            let range = ctx.nodes[the_node(x.b)].tag == N_RANGE;
            if range {
                let lo = snapshot(c_decay(c_expression(the_node(ctx.nodes[the_node(x.b)].a)))); upper = snapshot(c_decay(c_expression(the_node(ctx.nodes[the_node(x.b)].b))));
                emit(str("  ", index, " = ", lo.code, ";\n"));
            } else {
                iterable = c_decay(c_expression(the_node(x.b)));
                if ctx.types[iterable.ty].kind == T_INTEGER { upper = snapshot(iterable); }
                emit(str("  ", index, " = 0;\n"));
            }
            emit(str("label", start, ":;\n"));
            let symbol = the_symbol(ctx.nodes[the_node(x.a)].symbol);
            if upper.ty != 0 {
                emit(str("  if (", index, " >= ", upper.code, ") goto label", done, ";\n  ", c_symbol(symbol), " = ", index, ";\n"));
            } else {
                let view = c_view(iterable); let elem = the_type(element_type(iterable.ty));
                emit(str("  if (", index, " >= (", view, ").len) goto label", done, ";\n  ", c_symbol(symbol), " = "));
                if x.flags & 1 != 0 || ctx.types[elem].size_class > 0 { emit("&"); }
                emit(str("((", c_type(elem), " *)(", view, ").data)[", index, "];\n"));
            }
            let counter = first_child(n);
            if counter.past > 0 { emit(str("  ", c_symbol(the_symbol(ctx.nodes[the_node(counter)].symbol)), " = ", index, ";\n")); }
            c_statement(the_node(x.c));
            emit(str("label", advance, ":;\n  ", index, "++; goto label", start, ";\n"));
        } else if x.tag == N_EARLY { c_statement(the_node(x.a)); }
        else {
            emit(str("label", advance, ":;\n"));
            if x.tag == N_WHILE { let condition = c_decay(c_expression(the_node(x.a))); emit(str("  if (!(", condition.code, ")) goto label", done, ";\n")); c_statement(the_node(x.b)); }
            else { c_statement(the_node(x.a)); }
            emit(str("  goto label", advance, ";\n"));
        }
        emit(str("label", done, ":;\n")); controls.resize(control_mark); return;
    }
    if x.tag == N_EXPR_STMT { c_into(the_node(x.a), no_c_value()); return; }
    c_into(n, no_c_value());
}
// The one local that all of a body's returns name, whose storage can then be
// the result's. `clash` where a return names something else, or another.
struct Returned { symbol: MaybeSymbol = MaybeSymbol {}, clash: bool = false }
fn returned_both(a: Returned, b: Returned) -> Returned {
    if a.clash || b.clash || (a.symbol.past > 0 && b.symbol.past > 0 && a.symbol != b.symbol) { return Returned { clash: true }; }
    if b.symbol.past > 0 { return b; }
    return a;
}
recursive fn returned_local(part: MaybeNode, spec: SpecId) -> Returned {
    if part.past == 0 { return Returned {}; }
    let n = the_node(part); let x = ctx.nodes[n];
    if x.tag == N_FUNCTION || x.tag == N_FUNVAL { return Returned {}; }
    if x.tag == N_RETURN {
        let arg = first_child(n);
        if arg.past == 0 || ctx.nodes[the_node(arg)].tag != N_NAME { return Returned { clash: true }; }
        let symbol = ctx.nodes[the_node(arg)].symbol;
        if symbol_function(the_symbol(symbol)) != some_spec(spec) { return Returned { clash: true }; }
        return Returned { symbol: symbol };
    }
    var result = Returned {};
    for sub in [x.a, x.b, x.c] { result = returned_both(result, returned_local(sub, spec)); }
    var e = x.first.past;
    while e > 0 {
        result = returned_both(result, returned_local(some_node(ctx.edges[e - 1].value), spec));
        e = ctx.edges[e - 1].next.past;
    }
    return result;
}
fn c_signature(id: SpecId) {
    let spec = ctx.specializations[id]; let result = the_type(spec.result);
    // In assembly: declared extern. Called from assembly: defined with
    // external linkage, so that the assembly's call reaches it.
    emit(str(if spec.assembly { "extern " } else if spec.called_from_assembly { "" } else { "static " }, if ctx.types[result].size_class > 0 { "void" } else { c_type(result) }, " ", function_symbol(id), "("));
    var e = ctx.nodes[spec.parameters].first.past; var comma = false;
    while e > 0 {
        let symbol = the_symbol(ctx.nodes[ctx.edges[e - 1].value].symbol);
        if comma { emit(", "); } comma = true;
        emit(str(c_type(symbol_type(symbol)), " p", symbol));
        if stack_parameter(symbol) { emit(str(", gg_stack *s", symbol)); }
        e = ctx.edges[e - 1].next.past;
    }
    // The frame of each function value it is bound to (spec 7.6).
    if spec.funvals.past > 0 {
        var f = ctx.nodes[the_node(spec.funvals)].first.past;
        while f > 0 {
            if comma { emit(", "); } comma = true;
            emit(str("void *p", the_symbol(ctx.nodes[ctx.edges[f - 1].value].symbol)));
            f = ctx.edges[f - 1].next.past;
        }
    }
    let parent = symbol_function(spec.symbol).past;
    if parent > 0 { if comma { emit(", "); } emit(str("struct gg_frame_", parent - 1, " *parent")); comma = true; }
    if ctx.types[result].size_class > 0 { if comma { emit(", "); } emit("gg_reference result"); comma = true; }
    // Each of several results that is not fixed-size: where the caller
    // wants it built.
    if tuple_nonfixed(result) {
        var f = ctx.types[result].first.past;
        while f > 0 {
            if stacked(ctx.fielddefs[f - 1].ty) { if comma { emit(", "); } emit(str("gg_reference result", f - 1)); comma = true; }
            f = ctx.fielddefs[f - 1].next.past;
        }
    }
    if comma { emit(", "); } emit("int64_t base)");
}
// Points each of several results' references that is not fixed-size at
// where it is built: the storage of the name a binding gives it (receivers,
// a list of names whose field is the result's), opened empty; else an array
// of its own.
fn c_point_results(results: CValue, receivers: MaybeNode) {
    var f = ctx.types[results.ty].first.past;
    while f > 0 {
        let id = (f - 1) as FieldId;
        if stacked(ctx.fielddefs[id].ty) {
            var target = no_c_value();
            if receivers.past > 0 {
                var e = ctx.nodes[the_node(receivers)].first.past;
                while e > 0 {
                    let r = ctx.nodes[ctx.edges[e - 1].value];
                    if r.field.past == f { target = symbol_value(the_symbol(r.symbol)); if !is_returned(the_symbol(r.symbol)) { c_open_array(target); } }
                    e = ctx.edges[e - 1].next.past;
                }
            }
            if target.ty == 0 { target = c_array_temp(ctx.fielddefs[id].ty); }
            emit(str("  (", results.code, ").f", id, " = ", c_reference(target), ";\n"));
        }
        f = ctx.fielddefs[id].next.past;
    }
}
// B3: gg_globals' bytes for difftest's random calls, as runs of a count and a
// kind: i of an integer (any bits), b of a boolean (0 or 1), - of anything
// else (pointers, the dummy, padding), which difftest leaves as they are;
// up to the first global of a layout the backend does not know.
fn c_global_kinds() {
    emit("/* gg_globals bytes:");
    var at = 0;
    for g, i in ctx.symbols {
        if g.kind != 2 || g.scope != 0 { continue; }
        let off = global_offset(i as SymbolId);
        if off < 0 { break; }
        if off > at { emit(str(" ", off - at, "-")); }
        // A `let` whose value the checker knows is that constant in the
        // assembly (B2.4): its bytes stay as the C initializes them.
        let k = ctx.types[the_type(g.ty)].kind;
        if g.known && (k == T_INTEGER || k == T_BOOL) { emit(str(" ", c_layout_size(the_type(g.ty), 0), "-")); }
        else { c_type_kinds(the_type(g.ty), 0); }
        at = off + c_layout_size(the_type(g.ty), 0);
    }
    emit(" */\n");
}
recursive fn c_type_kinds(ty: TypeId, depth: i64) {
    let t = ctx.types[ty];
    if t.kind == T_BOOL { emit(" 1b"); return; }
    if t.kind == T_INTEGER && ir_bits(ty) > 0 { emit(str(" ", t.bytes, "i")); return; }
    if depth < 8 && t.kind == T_STRUCT && t.size_class == 0 && t.first.past > 0 && !is_tuple(ty) && c_layout_size(ty, 0) > 0 {
        var f = t.first.past;
        while f > 0 { c_type_kinds(ctx.fielddefs[f - 1].ty, depth + 1); f = ctx.fielddefs[f - 1].next.past; }
        return;
    }
    if depth < 8 && t.kind == T_ARRAY && t.flags == 0 && t.count > 0 && t.element.past > 0 {
        let e = the_type(t.element);
        if ctx.types[e].kind == T_INTEGER && ir_bits(e) > 0 { emit(str(" ", t.count * ctx.types[e].bytes, "i")); return; }
        if ctx.types[e].kind == T_BOOL { emit(str(" ", t.count, "b")); return; }
        if t.count <= 64 { for k in t.count { c_type_kinds(e, depth + 1); } return; }
    }
    emit(str(" ", c_layout_size(ty, 0), "-"));
}
fn c_frames() {
    // B3: where a function in assembly reads or writes a global variable,
    // gg_globals has external linkage, its type a name for offsetof, and a
    // comment gives its bytes' kinds (difftest's random globals); each
    // offset the assembly takes is asserted below.
    let shared_globals = now.asm_helpers & (1 << HELPER_GLOBALS) != 0;
    if shared_globals { c_global_kinds(); emit("struct gg_globals {\n  unsigned char dummy;\n"); }
    else { emit("static struct {\n  unsigned char dummy;\n"); }
    for s, i in ctx.symbols { if s.kind == 2 && s.scope == 0 { emit(str("  ", c_type(the_type(s.ty)), " ", c_name(i as SymbolId), ";\n")); } }
    // A global `let` of a value the checker knows holds it from the start
    // (the program's start assigns it again): the assembly reads it as that
    // constant (B2.4), and a function's C copy outside the program, which
    // difftest and bench call, sees it too.
    emit("} gg_globals");
    var first = true;
    for s, i in ctx.symbols {
        if s.kind != 2 || s.scope != 0 || !s.known || s.ty.past == 0 { continue; }
        let k = ctx.types[the_type(s.ty)].kind;
        if k != T_INTEGER && k != T_BOOL { continue; }
        emit(str(if first { " = { " } else { ", " }, ".", c_name(i as SymbolId), " = (", c_type(the_type(s.ty)), ")UINT64_C(", s.bits, ")"));
        first = false;
    }
    if !first { emit(" }"); }
    emit(";\n");
    if shared_globals {
        for g, i in ctx.symbols {
            let off = global_offset(i as SymbolId);
            if off >= 0 { emit(str("_Static_assert(offsetof(struct gg_globals, ", c_name(i as SymbolId), ") == ", off, ", \"gg_globals: the offset of ", c_name(i as SymbolId), " the assembly takes\");\n")); }
        }
    }
    for spec, i in ctx.specializations {
        let id = i as SpecId;
        if ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)].flags & 2 != 0 || shared(id) != id { continue; }
        let parent = symbol_function(spec.symbol).past;
        emit(str("struct gg_frame_", id, " {\n  int64_t base;\n"));
        if parent > 0 { emit(str("  struct gg_frame_", parent - 1, " *parent;\n")); }
        if ctx.types[the_type(spec.result)].size_class > 0 { emit("  gg_reference result;\n"); }
        // A return in a block leaves it: the result it gives, which a call
        // it unwinds to takes (c_call).
        let r = the_type(spec.result);
        if spec.unwind_target && r != 0 && ctx.types[r].size_class == 0 { emit(str("  ", c_type(r), " ret;\n")); }
        let own = some_spec(id);
        for s, j in ctx.symbols {
            if s.kind != 2 || s.scope == 0 || ctx.scopes[s.scope].function != own { continue; }
            let symbol = j as SymbolId;
            if spec.returned != some_symbol(symbol) { emit(str("  ", c_type(the_type(s.ty)), " ", c_name(symbol), ";\n")); }
            if stack_parameter(symbol) { emit(str("  gg_stack *s", symbol, ";\n")); }
        }
        emit("};\n"); c_signature(id); emit(";\n");
    }
}
fn prepare_emission() {
    // Rendering itself uses byte types; close that dependency before emitting
    // the helper prototypes rather than discovering it in their bodies.
    byte_type();
    for spec, i in ctx.specializations {
        // A block's instance gives its value, and a return in a block may
        // give another value to the function it leaves.
        if ctx.types[the_type(spec.result)].size_class > 0 && !spec.instance && !spec.unwind_target { ctx.specializations[i].returned = returned_local(spec.body, i as SpecId).symbol; }
    }
    for s, i in ctx.symbols {
        if s.kind != 2 || s.ty.past == 0 { continue; }
        if s.scope != 0 && ctx.scopes[s.scope].function.past == 0 { error_at(s.token, "not supported by goose-goose yet: a local in a global's initializer"); }
        let t = ctx.types[the_type(s.ty)];
        if s.scope == 0 {
            let slots = if stacked(the_type(s.ty)) { 1 } else { t.slots };
            if slots > 0 { ctx.symbols[i].slot = now.c_global_slots; now.c_global_slots += slots; }
        } else if stacked(the_type(s.ty)) && !stack_parameter(i as SymbolId) {
            let owner = the_spec(ctx.scopes[s.scope].function);
            if !is_returned(i as SymbolId) { ctx.symbols[i].slot = ctx.specializations[owner].c_slots; ctx.specializations[owner].c_slots++; }
        }
    }
}
// Where the function that is being emitted puts its result: the caller's
// storage, or for a fixed one a temporary of its own.
fn c_result() -> CValue {
    let function = now.c_function.past;
    if function > 0 {
        let ty = the_type(ctx.specializations[function - 1].result);
        if framed(ty) { return CValue { code: save_text(str("(*", c_header_cast(ty), "result.header)")), ty: ty, address: save_text(str("(", c_header_cast(ty), "result.header)")), stack: "result.stack" }; }
        if ctx.types[ty].size_class > 0 { return CValue { code: "(*result.header)", ty: ty, address: "result.header", stack: "result.stack" }; }
        if ty != 0 { return c_stored(temporary_name(now.c_result), ty); }
    }
    return no_c_value();
}
fn emit_function(id: SpecId) {
    let spec = ctx.specializations[id]; let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
    let result = the_type(spec.result);
    if decl.flags & 2 != 0 || spec.assembly || shared(id) != id { return; }
    now.c_function = some_spec(id); now.c_slots = spec.c_slots;
    let declaration_start = ctx.c_declarations.len;
    let signature_start = ctx.c_output.len;
    c_signature(id); emit(" {\n");
    ctx.c_final.append(ctx.c_output[signature_start..]);
    format(ctx.c_final, "  struct gg_frame_", id, " frame;\n");
    let body_start = ctx.c_output.len;
    emit("  frame.base = base;\n");
    if symbol_function(spec.symbol).past > 0 { emit("  frame.parent = parent;\n"); }
    if ctx.types[result].size_class > 0 { emit("  frame.result = result;\n"); }
    else if result != 0 { now.c_result = now.c_temporary; temporary(result); }
    // Several results: each that is not fixed-size goes where the caller's
    // reference points.
    if tuple_nonfixed(result) {
        var f = ctx.types[result].first.past;
        while f > 0 {
            if stacked(ctx.fielddefs[f - 1].ty) { emit(str("  ", temporary_name(now.c_result), ".f", f - 1, " = result", f - 1, ";\n")); }
            f = ctx.fielddefs[f - 1].next.past;
        }
    }
    var e = ctx.nodes[spec.parameters].first.past;
    while e > 0 {
        let symbol = the_symbol(ctx.nodes[ctx.edges[e - 1].value].symbol); emit(str("  ", c_symbol(symbol), " = p", symbol, ";\n"));
        if stack_parameter(symbol) { emit(str("  frame.s", symbol, " = s", symbol, ";\n")); }
        e = ctx.edges[e - 1].next.past;
    }
    if spec.funvals.past > 0 {
        e = ctx.nodes[the_node(spec.funvals)].first.past;
        while e > 0 { let symbol = the_symbol(ctx.nodes[ctx.edges[e - 1].value].symbol); emit(str("  ", c_symbol(symbol), " = p", symbol, ";\n")); e = ctx.edges[e - 1].next.past; }
    }
    c_into(the_node(spec.body), c_result());
    emit("gg_done:;\n");
    if now.c_slots > 0 {
        let k = raw_temporary("int64_t"); emit(str("  for (", k, " = 0; ", k, " < ", now.c_slots, "; ", k, "++) gg_stacks[base + ", k, "].top = 0;\n"));
    }
    if result != 0 && ctx.types[result].size_class == 0 { emit(str("  return ", c_result().code, ";\n")); }
    emit("}\n");
    ctx.c_final.append(ctx.c_declarations[declaration_start..]); ctx.c_final.append(ctx.c_output[body_start..]);
}
// B2.5: island k (flow.goose), a statement of a function in assembly run in
// C: a function of the locals the statement reads, then the stack base,
// with external linkage for the assembly's call. It puts them in a frame
// of its function's type, runs the statement as the function's C would,
// and clears the stacks the function's frame uses, as the function's end
// does (the assembly uses none of them).
fn emit_island(k: i64) {
    let isl = ctx.islands[k];
    let spec = ctx.specializations[isl.spec];
    now.c_function = some_spec(isl.spec); now.c_slots = spec.c_slots;
    let declaration_start = ctx.c_declarations.len;
    let signature_start = ctx.c_output.len;
    emit(str("void ", island_symbol(k), "("));
    for j in 0..isl.count {
        let ty = symbol_type(ctx.island_reads[isl.first + j]);
        if flow_bits(ty) > 0 || mem_kind(ty) == MEM_SLICE { emit(str(c_type(ty), " a", j, ", ")); }
        else { emit(str("void *a", j, ", ")); }
    }
    emit("int64_t base) {\n");
    ctx.c_final.append(ctx.c_output[signature_start..]);
    format(ctx.c_final, "  struct gg_frame_", isl.spec, " frame;\n");
    let body_start = ctx.c_output.len;
    emit("  frame.base = base;\n");
    for j in 0..isl.count {
        let s = ctx.island_reads[isl.first + j];
        let ty = symbol_type(s);
        if flow_bits(ty) > 0 || mem_kind(ty) == MEM_SLICE { emit(str("  ", c_symbol(s), " = a", j, ";\n")); }
        else { emit(str("  memcpy(&", c_symbol(s), ", a", j, ", sizeof ", c_symbol(s), ");\n")); }
    }
    c_statement(isl.node);
    if now.c_slots > 0 {
        let t = raw_temporary("int64_t"); emit(str("  for (", t, " = 0; ", t, " < ", now.c_slots, "; ", t, "++) gg_stacks[base + ", t, "].top = 0;\n"));
    }
    emit("}\n");
    ctx.c_final.append(ctx.c_declarations[declaration_start..]); ctx.c_final.append(ctx.c_output[body_start..]);
    now.c_function = MaybeSpec {}; now.c_slots = 0;
}
// An extern function's C name: its foreign name, else its own.
fn foreign_name(spec: SpecId) -> const u8[:] {
    let decl = ctx.nodes[the_node(ctx.symbols[ctx.specializations[spec].symbol].decl)];
    return ctx.tokens[the_token(if decl.foreign_name.past > 0 { decl.foreign_name } else { some_token(decl.token) })].text;
}
// Whether text holds part.
fn holds_text(text: const u8[:], part: const u8[:]) -> bool {
    if part.len > text.len { return false; }
    for i in text.len - part.len + 1 { if text[i..i + part.len] == part { return true; } }
    return false;
}
fn generate_c() {
    prepare_emission();
    share_specializations();
    ctx.c_final.append(runtime_source()); ctx.c_final.push('\n');
    // The frame a return in a block leaves to, while the calls in between
    // return (spec 7.6).
    if ctx.unwinds.len > 0 { ctx.c_final.append("static void *gg_unwind;\n"); }
    // The runtime's helpers the assembly calls, with external linkage: the
    // same functions the C calls, and the panic of a zero divisor.
    if now.asm_helpers & (1 << HELPER_DIV) != 0 { ctx.c_final.append("int64_t gg_asm_div(int64_t a, int64_t b) { return gg_div(a, b); }\n"); }
    if now.asm_helpers & (1 << HELPER_MOD) != 0 { ctx.c_final.append("int64_t gg_asm_mod(int64_t a, int64_t b) { return gg_mod(a, b); }\n"); }
    if now.asm_helpers & (1 << HELPER_DIVISION_BY_ZERO) != 0 { ctx.c_final.append("void gg_asm_division_by_zero(void) { gg_fail(\"division by zero\"); }\n"); }
    if now.asm_helpers & (1 << HELPER_INDEX) != 0 { ctx.c_final.append("void gg_asm_index_out_of_bounds(void) { gg_fail(\"array index out of bounds\"); }\n"); }
    if now.asm_helpers & (1 << HELPER_SLICE) != 0 { ctx.c_final.append("void gg_asm_slice_out_of_bounds(void) { gg_fail(\"slice out of bounds\"); }\n"); }
    if now.asm_helpers & (1 << HELPER_EQUAL) != 0 { ctx.c_final.append("int gg_asm_equal(void *ad, int64_t al, void *bd, int64_t bl, int64_t element) { return gg_equal(gg_view(ad, al), gg_view(bd, bl), (size_t)element); }\n"); }
    if now.asm_helpers & (1 << HELPER_STACK) != 0 { ctx.c_final.append("gg_stack *gg_asm_stack(int64_t id) { return gg_get_stack(id); }\n"); }
    if now.asm_helpers & (1 << HELPER_APPEND) != 0 { ctx.c_final.append("void gg_asm_append(void *header, gg_stack *stack, const void *p, int64_t n, int64_t element) { gg_append(gg_ref((gg_header *)header, stack), p, n, (size_t)element); }\n"); }
    if now.asm_helpers & (1 << HELPER_PUSH) != 0 { ctx.c_final.append("void gg_asm_push(void *header, gg_stack *stack, const void *p, int64_t element) { gg_append(gg_ref((gg_header *)header, stack), p, 1, (size_t)element); }\n"); }
    if now.asm_helpers & (1 << HELPER_RESIZE) != 0 { ctx.c_final.append("void gg_asm_resize(void *header, gg_stack *stack, int64_t n, int64_t element, const void *fill) { gg_resize(gg_ref((gg_header *)header, stack), n, (size_t)element, fill); }\n"); }
    if now.asm_helpers & (1 << HELPER_CLEAR) != 0 { ctx.c_final.append("void gg_asm_clear(void *header, gg_stack *stack, int64_t element) { gg_resize(gg_ref((gg_header *)header, stack), 0, (size_t)element, NULL); }\n"); }
    if now.asm_helpers & (1 << HELPER_OPEN) != 0 { ctx.c_final.append("void gg_asm_open(void *header, gg_stack *s) { s->top = 0; ((gg_header *)header)->base = s->base; ((gg_header *)header)->len = 0; }\n"); }
    if now.asm_helpers & (1 << HELPER_INTEGER) != 0 { ctx.c_final.append("void gg_asm_integer(void *header, gg_stack *stack, int64_t n) { gg_integer(gg_ref((gg_header *)header, stack), n); }\n"); }
    if now.asm_helpers & (1 << HELPER_UNSIGNED) != 0 { ctx.c_final.append("void gg_asm_unsigned(void *header, gg_stack *stack, uint64_t n) { gg_unsigned(gg_ref((gg_header *)header, stack), n); }\n"); }
    if now.asm_helpers & (1 << HELPER_BOOL) != 0 { ctx.c_final.append("void gg_asm_bool(void *header, gg_stack *stack, uint8_t n) { gg_bool(gg_ref((gg_header *)header, stack), n); }\n"); }
    if now.asm_helpers & (1 << HELPER_CLOSE) != 0 { ctx.c_final.append("void gg_asm_close(int64_t base, int64_t n) { int64_t k; for (k = 0; k < n; k++) gg_stacks[base + k].top = 0; }\n"); }
    if now.asm_helpers & (1 << HELPER_EXIT) != 0 { ctx.c_final.append("void gg_asm_exit(int64_t n) { exit((int)n); }\n"); }
    if now.asm_helpers & (1 << HELPER_ABORT) != 0 { ctx.c_final.append("void gg_asm_abort(void *data, int64_t len) { gg_write(stderr, gg_view(data, len)); gg_fail(\"abort\"); }\n"); }
    if now.asm_helpers & (1 << HELPER_ASSERT) != 0 { ctx.c_final.append("void gg_asm_assert(uint8_t ok) { if (!ok) gg_fail(\"assertion failed\"); }\n"); }
    if now.asm_helpers & (1 << HELPER_WRITE) != 0 { ctx.c_final.append("void gg_asm_write_stdout(void *data, int64_t len) { gg_write(stdout, gg_view(data, len)); }\n"); }
    // B3, --all: floats as bits in general registers, so the assembly needs no xmm.
    if now.asm_helpers & (1 << HELPER_FLOAT) != 0 { ctx.c_final.append("void gg_asm_float(void *header, gg_stack *stack, uint64_t bits) { double n; memcpy(&n, &bits, 8); gg_float(gg_ref((gg_header *)header, stack), n); }\n"); }
    if now.asm_helpers & (1 << HELPER_FLOAT32) != 0 { ctx.c_final.append("void gg_asm_float32(void *header, gg_stack *stack, uint32_t bits) { float n; memcpy(&n, &bits, 4); gg_float32(gg_ref((gg_header *)header, stack), n); }\n"); }
    if now.asm_helpers & (1 << HELPER_F64_TEXT) != 0 { ctx.c_final.append("uint64_t gg_asm_f64_text(void *data, int64_t len) { char b[128]; double n; uint64_t bits; if (len < 0 || len >= 128) gg_fail(\"float literal\"); if (len > 0) memcpy(b, data, (size_t)len); b[len] = 0; n = strtod(b, NULL); memcpy(&bits, &n, 8); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_I_TO_F64) != 0 { ctx.c_final.append("uint64_t gg_asm_i_to_f64(int64_t n) { double d = (double)n; uint64_t bits; memcpy(&bits, &d, 8); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_U_TO_F64) != 0 { ctx.c_final.append("uint64_t gg_asm_u_to_f64(uint64_t n) { double d = (double)n; uint64_t bits; memcpy(&bits, &d, 8); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F64_ADD) != 0 { ctx.c_final.append("uint64_t gg_asm_f64_add(uint64_t a, uint64_t b) { double x, y, z; uint64_t bits; memcpy(&x, &a, 8); memcpy(&y, &b, 8); z = x + y; memcpy(&bits, &z, 8); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F64_SUB) != 0 { ctx.c_final.append("uint64_t gg_asm_f64_sub(uint64_t a, uint64_t b) { double x, y, z; uint64_t bits; memcpy(&x, &a, 8); memcpy(&y, &b, 8); z = x - y; memcpy(&bits, &z, 8); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F64_MUL) != 0 { ctx.c_final.append("uint64_t gg_asm_f64_mul(uint64_t a, uint64_t b) { double x, y, z; uint64_t bits; memcpy(&x, &a, 8); memcpy(&y, &b, 8); z = x * y; memcpy(&bits, &z, 8); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F64_DIV) != 0 { ctx.c_final.append("uint64_t gg_asm_f64_div(uint64_t a, uint64_t b) { double x, y, z; uint64_t bits; memcpy(&x, &a, 8); memcpy(&y, &b, 8); z = x / y; memcpy(&bits, &z, 8); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F64_NEG) != 0 { ctx.c_final.append("uint64_t gg_asm_f64_neg(uint64_t a) { double x, z; uint64_t bits; memcpy(&x, &a, 8); z = -x; memcpy(&bits, &z, 8); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_I_TO_F32) != 0 { ctx.c_final.append("uint32_t gg_asm_i_to_f32(int64_t n) { float d = (float)n; uint32_t bits; memcpy(&bits, &d, 4); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_U_TO_F32) != 0 { ctx.c_final.append("uint32_t gg_asm_u_to_f32(uint64_t n) { float d = (float)n; uint32_t bits; memcpy(&bits, &d, 4); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F32_ADD) != 0 { ctx.c_final.append("uint32_t gg_asm_f32_add(uint32_t a, uint32_t b) { float x, y, z; uint32_t bits; memcpy(&x, &a, 4); memcpy(&y, &b, 4); z = x + y; memcpy(&bits, &z, 4); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F32_SUB) != 0 { ctx.c_final.append("uint32_t gg_asm_f32_sub(uint32_t a, uint32_t b) { float x, y, z; uint32_t bits; memcpy(&x, &a, 4); memcpy(&y, &b, 4); z = x - y; memcpy(&bits, &z, 4); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F32_MUL) != 0 { ctx.c_final.append("uint32_t gg_asm_f32_mul(uint32_t a, uint32_t b) { float x, y, z; uint32_t bits; memcpy(&x, &a, 4); memcpy(&y, &b, 4); z = x * y; memcpy(&bits, &z, 4); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F32_DIV) != 0 { ctx.c_final.append("uint32_t gg_asm_f32_div(uint32_t a, uint32_t b) { float x, y, z; uint32_t bits; memcpy(&x, &a, 4); memcpy(&y, &b, 4); z = x / y; memcpy(&bits, &z, 4); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F32_NEG) != 0 { ctx.c_final.append("uint32_t gg_asm_f32_neg(uint32_t a) { float x, z; uint32_t bits; memcpy(&x, &a, 4); z = -x; memcpy(&bits, &z, 4); return bits; }\n"); }
    if now.asm_helpers & (1 << HELPER_F32_TO_F64) != 0 { ctx.c_final.append("uint64_t gg_asm_f32_to_f64(uint32_t bits) { float f; double d; uint64_t out; memcpy(&f, &bits, 4); d = (double)f; memcpy(&out, &d, 8); return out; }\n"); }
    if now.asm_helpers & (1 << HELPER_F64_TO_F32) != 0 { ctx.c_final.append("uint32_t gg_asm_f64_to_f32(uint64_t bits) { double d; float f; uint32_t out; memcpy(&d, &bits, 8); f = (float)d; memcpy(&out, &f, 4); return out; }\n"); }
    if now.asm_helpers & (1 << HELPER_LITS) != 0 {
        ctx.c_final.append("const unsigned char gg_asm_lits[");
        format(ctx.c_final, if ctx.asm_lit_bytes.len > 0 { ctx.asm_lit_bytes.len } else { 1 }, "] = {");
        if ctx.asm_lit_bytes.len == 0 { ctx.c_final.push('0'); }
        for c, i in ctx.asm_lit_bytes { if i > 0 { ctx.c_final.push(','); } format(ctx.c_final, c); }
        ctx.c_final.append("};\n");
    }
    // The files embed_file reads, each once.
    for e, k in ctx.embeds {
        format(ctx.c_final, "static const unsigned char gg_embed_", k, "[", if e.data.len > 0 { e.data.len } else { 1 }, "] = {");
        for c, i in e.data { if i % 32 == 0 { ctx.c_final.push('\n'); } format(ctx.c_final, c, ","); }
        if e.data.len == 0 { ctx.c_final.push('0'); }
        ctx.c_final.append("};\n");
    }
    // goose's C at the extern boundary, where the program's crosses it
    // (boundary.goose): its names before the types, the slices' and
    // references' after them, then the packages' headers and the extern
    // prototypes, before goose-goose's own prototypes and functions.
    prepare_boundary();
    if now.boundary { ctx.c_final.append(boundary_prelude()); }
    let type_start = ctx.c_output.len;
    for t, i in ctx.types { emit_type(i as TypeId); }
    if now.boundary { boundary_typedefs(); emit(ctx.goose_types); }
    c_includes(); c_extern_prototypes();
    c_format_prototypes(); c_frames(); c_format_helpers(); ctx.c_final.append(ctx.c_output[type_start..]);
    for spec, i in ctx.specializations { emit_function(i as SpecId); }
    for k in 0..ctx.islands.len { if ctx.islands[k].used { emit_island(k); } }
    now.c_function = MaybeSpec {}; now.c_slots = 0;
    let declaration_start = ctx.c_declarations.len; let body_start = ctx.c_output.len;
    emit(str("  struct { int64_t base; } frame;\n  frame.base = ", now.c_global_slots, ";\n  gg_argc = argc; gg_argv = argv;\n"));
    for n in ctx.global_order { c_statement(n); }
    var main_id = -1;
    for spec, i in ctx.specializations {
        let symbol = ctx.symbols[spec.symbol]; if symbol.ns.past == 0 && symbol.scope == 0 && ctx.tokens[symbol.token].text == "main" { main_id = i; }
    }
    if main_id < 0 { write_stderr("error: no root-file main function\n"); exit(1); }
    emit(str("  ", function_symbol(main_id as SpecId), "(frame.base + ", now.c_slots, ");\n  return 0;\n}\n"));
    ctx.c_final.append("static int gg_program(int argc, char **argv) {\n");
    ctx.c_final.append(ctx.c_declarations[declaration_start..]); ctx.c_final.append(ctx.c_output[body_start..]);
    ctx.c_final.append("int main(int argc, char **argv) {\n#ifdef _MSC_VER\n  __try { return gg_program(argc, argv); }\n  __except (GetExceptionCode() == EXCEPTION_STACK_OVERFLOW ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {\n    _resetstkoflw(); gg_fail(\"native call stack overflow\"); return 1;\n  }\n#else\n  return gg_program(argc, argv);\n#endif\n}\n");
}
