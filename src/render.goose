// Structural equality and formatting are generated per semantic type, rather
// than comparing packed structs as opaque bytes (padding and floats matter).
// A field's or an element's text, `code` the place it lies in: a byte array
// quoted, unless the user formats its type; any other through its type's
// helper, given the place, which a user's format taking it by reference
// is given (spec 3.7).
fn render_field(ty: TypeId, code: const u8[:]) {
    if element_type(ty) == some_type(byte_type()) && ctx.types[ty].formatter.past == 0 {
        emit(str("gg_quote(out, ", c_view(CValue { code: code, ty: ty }), ");"));
    } else { emit(str("gg_render_", ty, "(out, &(", code, "), base);")); }
}
// A user format's call for a value at a pointer: the value, or for one taking
// it by reference the pointer (a resizable array's with no stack known).
fn user_format_call(user: SpecId, pointer: const u8[:], stacked_value: bool) -> const u8[:] {
    let spec = ctx.specializations[user];
    let parameter = the_symbol(ctx.nodes[second_child(spec.parameters)].symbol);
    let by_reference = ctx.types[symbol_type(parameter)].kind == T_REFERENCE;
    // A framed struct's reference holds its frame object's address where
    // an array's holds its header's.
    let framed_value = stacked_value && framed(the_type(ctx.types[symbol_type(parameter)].element));
    let before = if !by_reference { "*" } else if framed_value { "gg_ref((gg_header *)" } else if stacked_value { "gg_ref(" } else { "" };
    let after = if by_reference && stacked_value { ", NULL)" } else { "" };
    return save_text(str(function_symbol(user), "(out, ", before, pointer, after, ", base);"));
}
// The helpers' prototypes, before the functions' (c_frames): a helper may
// call the user's format, whose prototype follows them.
fn c_format_prototypes() {
    emit("static void gg_quote(gg_reference out,gg_slice text) { int64_t i; unsigned char c; gg_append(out,\"\\\"\",1,1); for(i=0;i<text.len;i++){c=((unsigned char*)text.data)[i]; if(c=='\\\"'||c=='\\\\'){gg_append(out,\"\\\\\",1,1);gg_append(out,&c,1,1);} else if(c=='\\n')gg_append(out,\"\\\\n\",2,1);else if(c=='\\r')gg_append(out,\"\\\\r\",2,1);else if(c=='\\t')gg_append(out,\"\\\\t\",2,1);else gg_append(out,&c,1,1);}gg_append(out,\"\\\"\",1,1);}\n");
    for t, i in ctx.types {
        let id = i as TypeId;
        // A function value is never compared or printed.
        if t.kind == T_VOID || t.kind == T_BOTTOM || t.kind == T_FUNCTION { continue; }
        emit(str("static uint8_t gg_eq_", id, "(", c_type(id), " a, ", c_type(id), " b);\n"));
        emit(str("static uint8_t gg_equal_elements_", id, "(gg_slice a, gg_slice b);\n"));
        emit(str("static void gg_render_", id, "(gg_reference out, ", c_type(id), " *value, int64_t base);\n"));
    }
}
fn c_format_helpers() {
    for t, i in ctx.types {
        let id = i as TypeId;
        if t.kind == T_VOID || t.kind == T_BOTTOM || t.kind == T_FUNCTION { continue; }
        // Several results, some not fixed-size, are never compared or
        // printed: they are no value of the program's.
        if tuple_nonfixed(id) {
            emit(str("static uint8_t gg_equal_elements_", id, "(gg_slice a,gg_slice b) { (void)a; (void)b; return 0; }\n"));
            emit(str("static uint8_t gg_eq_", id, "(", c_type(id), " a, ", c_type(id), " b) { (void)a; (void)b; return 0; }\n"));
            emit(str("static void gg_render_", id, "(gg_reference out, ", c_type(id), " *value, int64_t base) { (void)out; (void)value; (void)base; }\n"));
            continue;
        }
        // Void for a type that has none.
        let held = t.element.past;
        let element = if held > 0 { (held - 1) as TypeId } else { void_type() };
        emit(str("static uint8_t gg_equal_elements_", id, "(gg_slice a,gg_slice b) {int64_t i; if(a.len!=b.len)return 0;for(i=0;i<a.len;i++)if(!gg_eq_", id, "(((", c_type(id), "*)a.data)[i],((", c_type(id), "*)b.data)[i]))return 0;return 1;}\n"));
        emit(str("static uint8_t gg_eq_", id, "(", c_type(id), " a, ", c_type(id), " b) {\n"));
        if t.kind == T_STRUCT {
            var e = t.first.past;
            while e > 0 {
                let f = e - 1; let ft = ctx.fielddefs[f].ty; let m = c_member(id, f as FieldId);
                if ctx.types[ft].kind == T_SLICE { emit(str("if(a.", m, ".data!=b.", m, ".data || a.", m, ".len!=b.", m, ".len)return 0;\n")); }
                else { emit(str("if(!gg_eq_", ft, "(a.", m, ",b.", m, "))return 0;\n")); }
                e = ctx.fielddefs[e - 1].next.past;
            }
            emit("return 1;\n");
        } else if t.kind == T_ARRAY || t.kind == T_SLICE {
            emit(str("return gg_equal_elements_", element, "(", c_view(CValue { code: "a", ty: id }), ",", c_view(CValue { code: "b", ty: id }), ");\n"));
        } else if t.kind == T_REFERENCE && stacked(element) { emit("return a.header == b.header;\n"); }
        else { emit("return a == b;\n"); }
        emit("}\n");
        emit(str("static void gg_render_", id, "(gg_reference out, ", c_type(id), " *value, int64_t base) {\n(void)base;\n"));
        let user = t.formatter.past;
        if user > 0 { emit(str(user_format_call((user - 1) as SpecId, "value", stacked(id)), "\n}\n")); continue; }
        if t.kind == T_INTEGER { emit(str(if t.flags & INT_UNSIGNED != 0 { "gg_unsigned" } else { "gg_integer" }, "(out,*value);\n")); }
        else if t.kind == T_FLOAT { emit(if t.bytes == 4 { "gg_float32(out,*value);\n" } else { "gg_float(out,*value);\n" }); }
        else if t.kind == T_BOOL { emit("gg_bool(out,*value);\n"); }
        else if t.kind == T_REFERENCE {
            emit(str("gg_render_", element, "(out,", if stacked(element) { save_text(str(c_header_cast(element), "(*value).header")) } else { "*value" }, ", base);\n"));
        } else if t.kind == T_STRUCT {
            let name = ctx.tokens[ctx.nodes[the_node(t.decl)].token].text;
            let prefix = save_text(str(name, " { "));
            emit(str("gg_append(out,", c_literal(prefix), ",", prefix.len, ",1);\n"));
            var e = t.first.past; var first = true;
            while e > 0 {
                let f = e - 1;
                if !first { emit("gg_append(out,\", \",2,1);\n"); } first = false;
                render_field(ctx.fielddefs[f].ty, save_text(str("(*value).", c_member(id, f as FieldId)))); emit("\n"); e = ctx.fielddefs[e - 1].next.past;
            }
            emit("gg_append(out,\" }\",2,1);\n");
        } else if t.kind == T_ARRAY || t.kind == T_SLICE {
            let view = c_view(CValue { code: "(*value)", ty: id });
            if element == byte_type() { emit(str("gg_text(out,", view, ");\n")); }
            else {
                emit(str("int64_t i; gg_slice view=", view, ";gg_append(out,\"[\",1,1);for(i=0;i<view.len;i++){if(i)gg_append(out,\", \",2,1);"));
                render_field(element, save_text(str("((", c_type(element), "*)view.data)[i]")));
                emit("}gg_append(out,\"]\",1,1);\n");
            }
        }
        emit("}\n");
    }
}
