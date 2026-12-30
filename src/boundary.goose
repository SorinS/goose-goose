// goose's C conventions at the extern boundary (goose's docs/packages.md,
// spec 7.10): each package's sidecar, the C it compiles and links and the
// headers it puts in the program's C; goose's C names of the types an
// extern fn's signature reaches, which those headers and the package's C
// are written against (the program's C names them so too); the extern
// prototypes in those names, and each argument as goose passes it; and the
// native parts a program needs, for whatever compiles and links its C.

// ---- Sidecars --------------------------------------------------------------

// The keys a sidecar may have (goose's packages.h LoadSidecar), in goose's
// order for its message: kind 1 a list of paths, 2 a list of strings, 3 a
// string, 4 true or false; 0 for an unknown key.
const SIDECAR_LISTS = 8;
fn sidecar_list(k: i64) -> const u8[:] {
    if k == 0 { return "c_sources"; }
    if k == 1 { return "c_include"; }
    if k == 2 { return "c_headers"; }
    if k == 3 { return "c_defines"; }
    if k == 4 { return "c_flags_cc"; }
    if k == 5 { return "c_flags_msvc"; }
    if k == 6 { return "c_libs"; }
    return "dylibs";
}
fn sidecar_suffix(k: i64) -> const u8[:] {
    if k == 1 { return "_windows"; }
    if k == 2 { return "_linux"; }
    if k == 3 { return "_macos"; }
    return "";
}
fn sidecar_key_kind(key: const u8[:], program: bool) -> i64 {
    if key == "cmake_target" { return 3; }
    if key == "cmake_options" || key == "exclude" { return 2; }
    if key == "main_thread_only" { return 4; }
    if program && key == "output" { return 3; }
    for k in SIDECAR_LISTS {
        for s in 4 {
            if key == str(sidecar_list(k), sidecar_suffix(s)) { return if k <= 2 { 1 } else { 2 }; }
        }
    }
    return 0;
}
fn sidecar_keys(program: bool) -> const u8[:] {
    var out: u8[>..] = [];
    out.append("cmake_target, cmake_options, main_thread_only, exclude");
    for k in SIDECAR_LISTS { for s in 4 { out.append(", "); out.append(sidecar_list(k)); out.append(sidecar_suffix(s)); } }
    if program { out.append(", output"); }
    return own_text(out);
}
// The key of a list without its platform's suffix.
fn sidecar_base(key: const u8[:]) -> const u8[:] {
    for s in 1..4 {
        let suffix = sidecar_suffix(s);
        if key.len > suffix.len && key[key.len - suffix.len..] == suffix { return key[..key.len - suffix.len]; }
    }
    return key;
}
// The platform's suffix of a key ("" for every platform's).
fn sidecar_platform(key: const u8[:]) -> const u8[:] {
    for s in 1..4 {
        let suffix = sidecar_suffix(s);
        if key.len > suffix.len && key[key.len - suffix.len..] == suffix { return suffix; }
    }
    return "";
}
// A package's sidecar: `<name>.build` beside its entry, the program's beside
// its root file.
fn sidecar_path(p: PackageId) -> const u8[:] {
    let package = ctx.packages[p];
    if package.kind != PACKAGE_PROGRAM { return own_text(str(package.root, package.name, ".build")); }
    let file = package.source;
    var start = 0;
    for c, i in file { if c == '/' || c == '\\' { start = i + 1; } }
    var stem = file[start..];
    if stem.len > 6 && stem[stem.len - 6..] == ".goose" { stem = stem[..stem.len - 6]; }
    return own_text(str(package.root, stem, ".build"));
}
// A path a sidecar gives, under its package's root unless it is absolute.
fn sidecar_file(p: PackageId, entry: const u8[:]) -> const u8[:] {
    if entry.len > 0 && (entry[0] == '/' || entry[0] == '\\' || (entry.len > 1 && entry[1] == ':')) { return own_text(normalized(entry)); }
    return own_text(normalized(str(ctx.packages[p].root, entry)));
}
fn sidecar_error(path: const u8[:], line: i64, column: i64, message: const u8[:]) {
    write_stderr(str(path, ":", line, ":", column, ": error: ", message, "\n"));
    exit(1);
}
fn sidecar_fail(path: const u8[:], message: const u8[:]) {
    write_stderr(str(path, ": ", message, "\n"));
    exit(1);
}
// Reads the sidecars of the program and of each package it declares, as
// goose reads them (goose's buildfile.h: Goose's tokens, `key = value;`,
// strings, integers, true and false, lists of strings), into ctx.natives.
fn read_sidecars() {
    for package, i in ctx.packages {
        if package.kind == PACKAGE_PROGRAM || package.kind == PACKAGE_DECLARED { read_sidecar(i as PackageId); }
    }
}
fn read_sidecar(p: PackageId) {
    let path = sidecar_path(p);
    if !file_exists(path) { return; }
    var text: u8[>..] = [];
    if !read_file(path, text) { sidecar_fail(path, "cannot read build file"); }
    let program = ctx.packages[p].kind == PACKAGE_PROGRAM;
    var pos = 0; var line = 1; var column = 1;
    var keys: (const u8[:])[>..] = [];
    var sources = false; var cmake = false;
    fn peek(ahead: i64) -> u8 { let at = pos + ahead; return if at >= 0 && at < text.len { text[at] } else { 0 }; }
    fn advance() { if pos < 0 || pos >= text.len { return; } if text[pos] == '\n' { line++; column = 1; } else { column++; } pos++; }
    // Past blanks and comments.
    fn blank() {
        loop {
            if pos < 0 || pos >= text.len { return; }
            let c = text[pos];
            if c == ' ' || c == '\t' || c == '\r' || c == '\n' { advance(); }
            else if c == '/' && peek(1) == '/' { while pos < text.len && peek(0) != '\n' { advance(); } }
            else if c == '/' && peek(1) == '*' {
                advance(); advance();
                while !(peek(0) == '*' && peek(1) == '/') { if pos >= text.len { sidecar_error(path, line, column, "unterminated block comment"); } advance(); }
                advance(); advance();
            } else { return; }
        }
    }
    // A quoted string's bytes, its escapes decoded as the lexer decodes them.
    fn string_value() -> const u8[:] {
        var out: u8[>..] = [];
        advance();
        while peek(0) != '"' {
            if pos >= text.len || peek(0) == '\n' { sidecar_error(path, line, column, "unterminated quoted literal"); }
            var c = peek(0); advance();
            if c == '\\' {
                if pos >= text.len { sidecar_error(path, line, column, "unfinished escape"); }
                let e = peek(0); advance();
                if e == 'n' { c = '\n'; } else if e == 'r' { c = '\r'; } else if e == 't' { c = '\t'; } else if e == '0' { c = 0; }
                else if e == '\\' || e == '\'' || e == '"' { c = e; }
                else if e == 'x' && hex_digit(peek(0)) >= 0 && hex_digit(peek(1)) >= 0 { c = (hex_digit(peek(0)) * 16 + hex_digit(peek(1))) as u8; advance(); advance(); }
                else { sidecar_error(path, line, column, "unknown escape"); }
            }
            if c == 0 { sidecar_error(path, line, column, "a build setting cannot contain a NUL character"); }
            out.push(c);
        }
        advance();
        return own_text(out);
    }
    fn word() -> const u8[:] {
        let start = pos;
        while pos < text.len && (alpha(peek(0)) || digit(peek(0))) { advance(); }
        if start < 0 || start > pos || pos > text.len { return ""; }
        return text[start..pos];
    }
    loop {
        blank();
        if pos >= text.len { break; }
        let key_line = line; let key_column = column;
        if !alpha(peek(0)) { sidecar_error(path, line, column, "expected a key (an identifier) at the start of an entry"); }
        let key = own_text(word());
        for k in keys { if k == key { sidecar_error(path, key_line, key_column, str("the key ", key, " is given twice")); } }
        keys.push(key);
        blank();
        if peek(0) != '=' || peek(1) == '=' { sidecar_error(path, line, column, str("expected = after the key ", key)); }
        advance(); blank();
        // The value: 1 a string, 2 an integer, 3 true or false, 4 a list.
        var kind = 0; var flag = false;
        var values: (const u8[:])[>..] = [];
        if peek(0) == '"' { kind = 1; values.push(string_value()); }
        else if digit(peek(0)) { kind = 2; word(); }
        else if peek(0) == '[' {
            kind = 4; advance(); blank();
            while peek(0) != ']' {
                if peek(0) != '"' { sidecar_error(path, line, column, str(key, " must be a list of strings")); }
                values.push(string_value()); blank();
                if peek(0) == ',' { advance(); blank(); }
                else if peek(0) != ']' { sidecar_error(path, line, column, "expected , or ] in a list"); }
            }
            advance();
        } else if alpha(peek(0)) {
            let w = word();
            if w == "true" || w == "false" { kind = 3; flag = w == "true"; }
            else { sidecar_error(path, key_line, key_column, "expected a string, an integer, true, false or a [list]"); }
        } else { sidecar_error(path, line, column, "expected a string, an integer, true, false or a [list]"); }
        blank();
        if peek(0) != ';' { sidecar_error(path, line, column, str("expected ; after the value of ", key)); }
        advance();
        let expected = sidecar_key_kind(key, program);
        if expected == 0 { sidecar_fail(path, str("unknown key ", key, " (the keys are ", sidecar_keys(program), ")")); }
        if (expected == 1 || expected == 2) && kind != 1 && kind != 4 { sidecar_fail(path, str(key, " must be a list of strings")); }
        if expected == 3 && kind != 1 { sidecar_fail(path, str(key, " must be a string")); }
        if expected == 4 && kind != 3 { sidecar_fail(path, str(key, " must be true or false")); }
        if key == "cmake_target" { cmake = values.len > 0 && values[0].len > 0; }
        if sidecar_base(key) == "c_sources" && values.len > 0 { sources = true; }
        if sidecar_base(key) == "dylibs" {
            for v in values {
                var eq = -1;
                for c, i in v { if c == '=' && eq < 0 { eq = i; } }
                if eq <= 0 || eq + 1 == v.len { sidecar_fail(path, str(key, " entry \"", v, "\" is written name=spelling")); }
            }
        }
        if key == "cmake_target" || expected == 1 || (expected == 2 && key != "exclude" && key != "cmake_options" && sidecar_base(key) != "dylibs") {
            for v in values { ctx.natives.push(NativeEntry { package: p, key: key, value: if expected == 1 { sidecar_file(p, v) } else { v } }); }
        }
    }
    if sources && cmake { sidecar_fail(path, "a package has either c_sources or a cmake_target"); }
}

// ---- goose's C names --------------------------------------------------------

// An extern the runtime defines (std's, os's and math's, which take
// goose-goose's own C types) or the C library declares: called as it is,
// with no prototype. Every other crosses goose's boundary.
fn runtime_extern(name: const u8[:]) -> bool {
    if holds_text(runtime_source(), str(" ", name, "(")) { return true; }
    for c in ["floor", "ceil", "round", "trunc", "copysign", "floorf", "ceilf", "roundf", "truncf", "copysignf", "fabs", "fabsf", "frexp", "ldexp", "sqrt", "sqrtf", "fmod", "exp", "log", "pow", "sin", "cos", "tan"] { if name == c { return true; } }
    return false;
}
fn is_extern(spec: SpecId) -> bool { return ctx.nodes[the_node(ctx.symbols[ctx.specializations[spec].symbol].decl)].flags & 2 != 0; }
// runtime_extern, each name looked up once (a program may have thousands
// of specializations of an extern, one for each provenance it is given).
fn runtime_extern_cached(name: const u8[:]) -> bool {
    let names = ctx.goose_runtime_names;
    for n, i in names { if n == name && i < ctx.goose_runtime_known.len { return ctx.goose_runtime_known[i]; } }
    let known = runtime_extern(name);
    ctx.goose_runtime_names.push(name); ctx.goose_runtime_known.push(known);
    return known;
}
// An extern fn whose calls cross goose's boundary: prepare_boundary's
// table once it is made.
fn boundary_extern(spec: SpecId) -> bool {
    if spec < ctx.goose_crossing.len { return ctx.goose_crossing[spec]; }
    return is_extern(spec) && !runtime_extern_cached(foreign_name(spec));
}
// goose's Sanitize (codegen_types.h): a name of the program with `_g`, a
// namespaced one as ns_name_g followed by the namespace's length.
fn goose_sanitized(ns: MaybeToken, name: const u8[:]) -> const u8[:] {
    var out: u8[>..] = [];
    if ns.past > 0 { out.append(ctx.tokens[the_token(ns)].text); out.push('_'); }
    for c in name { out.push(if c == '#' { '_' } else { c }); }
    out.append("_g");
    if ns.past > 0 { format(out, ctx.tokens[the_token(ns)].text.len); }
    return own_text(out);
}
// goose's mangle of a type (RawMangle), the C name of a struct, an array, a
// slice or a reference type.
recursive fn goose_mangle(ty: TypeId) -> const u8[:] {
    let t = ctx.types[ty];
    if t.kind == T_INTEGER { return save_text(str(if t.flags & INT_UNSIGNED != 0 { "u" } else { "i" }, t.bytes * 8)); }
    if t.kind == T_FLOAT { return if t.bytes == 4 { "f32" } else { "f64" }; }
    if t.kind == T_BOOL { return "b"; }
    if t.kind == T_STRUCT {
        let decl = ctx.nodes[the_node(t.decl)];
        var name = goose_sanitized(decl.ns, ctx.tokens[decl.token].text);
        var a = t.arguments.past;
        while a > 0 { let m = goose_mangle(ctx.type_edges[a - 1].value); name = save_text(str(name, "_", m)); a = ctx.type_edges[a - 1].next.past; }
        return name;
    }
    if t.kind == T_ARRAY && (t.flags == 0 || limited(ty)) { let m = goose_mangle(the_type(t.element)); return save_text(str(if t.flags == 0 { "a" } else { "l" }, t.count, "_", m)); }
    if t.kind == T_SLICE { let m = goose_mangle(the_type(t.element)); return save_text(str("sl_", m)); }
    if t.kind == T_REFERENCE { let m = goose_mangle(the_type(t.element)); return save_text(str("r_", m)); }
    return "void";
}
fn goose_defined(name: const u8[:]) -> bool {
    for n in ctx.goose_names { if n == name { return true; } }
    ctx.goose_names.push(name);
    return false;
}
// goose's C spelling of a type (CT): of a value of its own, a parameter or a
// result where `unaligned` (gs_u64), of a member of a struct or an array
// otherwise (uint64_t). A slice's or a reference's typedef goes to
// ctx.goose_types, after the structs and arrays, which emit_type defines in
// goose's names (boundary types).
recursive fn goose_ctype(ty: TypeId, unaligned: bool) -> const u8[:] {
    let t = ctx.types[ty];
    if t.kind == T_VOID || t.kind == T_BOTTOM { return "void"; }
    if t.kind == T_BOOL { return "uint8_t"; }
    if t.kind == T_INTEGER {
        let u = t.flags & INT_UNSIGNED != 0;
        if t.bytes == 1 { return if u { "uint8_t" } else { "int8_t" }; }
        if unaligned { return save_text(str(if u { "gs_u" } else { "gs_i" }, t.bytes * 8)); }
        return save_text(str(if u { "uint" } else { "int" }, t.bytes * 8, "_t"));
    }
    if t.kind == T_FLOAT { return if t.bytes == 4 { if unaligned { "gs_f32" } else { "float" } } else { if unaligned { "gs_f64" } else { "double" } }; }
    if t.kind == T_REFERENCE {
        let sub = the_type(t.element);
        if ctx.types[sub].size_class > 0 { return "gs_rref"; }
        let pointee = goose_ctype(sub, true);
        if !unaligned { return save_text(str(pointee, " *")); }
        let name = goose_mangle(ty);
        if !goose_defined(name) { format(ctx.goose_types, "typedef ", pointee, " *", name, " GS_ALIGN1;\n"); }
        return name;
    }
    if t.kind == T_SLICE {
        let name = goose_mangle(ty);
        if !goose_defined(name) { let e = goose_ctype(the_type(t.element), true); format(ctx.goose_types, "typedef struct { ", e, " *data; int64_t len; } ", name, ";\n"); }
        return name;
    }
    return goose_mangle(ty);
}
// The structs and arrays an extern's signature reaches, by value, through a
// reference or a slice, or in another such: the C names them as goose does.
recursive fn mark_boundary(ty: TypeId) {
    let t = ctx.types[ty];
    if t.kind == T_REFERENCE || t.kind == T_SLICE { mark_boundary(the_type(t.element)); return; }
    if t.boundary { return; }
    if t.kind == T_ARRAY && (t.flags == 0 || limited(ty)) { ctx.types[ty].boundary = true; mark_boundary(the_type(t.element)); return; }
    if t.kind == T_STRUCT && !is_tuple(ty) && t.size_class == 0 {
        ctx.types[ty].boundary = true;
        var f = t.first.past;
        while f > 0 { mark_boundary(ctx.fielddefs[f - 1].ty); f = ctx.fielddefs[f - 1].next.past; }
    }
}
// A struct's member for a field: goose's name for a boundary struct
// (lo_g), else goose-goose's own (f and the field's id).
fn c_member(owner: TypeId, f: FieldId) -> const u8[:] {
    if ctx.types[owner].boundary { return goose_sanitized(MaybeToken {}, ctx.tokens[ctx.fielddefs[f].token].text); }
    return save_text(str("f", f));
}
// An array's elements: goose's `e` for a boundary array, else `data`.
fn c_elements(ty: TypeId) -> const u8[:] { return if ctx.types[ty].boundary { "e" } else { "data" }; }
// Whether any package puts headers in the program's C.
fn has_c_headers() -> bool {
    for e in ctx.natives { if sidecar_base(e.key) == "c_headers" { return true; } }
    return false;
}
// Whether a type, as written, is one an extern's signature may name and
// goose-goose resolves without a check of its own: a scalar, a reference or
// a slice of such, a fixed or limited array of such of a literal size, or a
// struct already resolved, fixed-size.
recursive fn plain_type_syntax(n: NodeId, scope: ScopeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_TYPE {
        let name = ctx.tokens[x.token].text;
        if builtin_type(name).past > 0 { return name != "varint"; }
        if x.first.past > 0 { return false; }
        let found = lookup(n, scope, 1);
        if found.past == 0 { return false; }
        let decl = ctx.symbols[the_symbol(found)].decl;
        if decl.past == 0 || ctx.nodes[the_node(decl)].tag != N_STRUCT { return false; }
        for t in ctx.types { if t.kind == T_STRUCT && t.decl == decl && t.state == 2 && t.size_class == 0 { return true; } }
        return false;
    }
    if (x.tag == N_TYPE_SLICE || x.tag == N_TYPE_REF) && x.a.past > 0 { return plain_type_syntax(the_node(x.a), scope); }
    if x.tag == N_TYPE_ARRAY && x.a.past > 0 && x.b.past > 0 && ctx.nodes[the_node(x.b)].tag == N_INT && ((x.flags & 15) == 0 || (x.flags & 15) == 2) { return plain_type_syntax(the_node(x.a), scope); }
    return false;
}
// The types of each extern fn no call reaches (spec 7.10: they are in the
// C even where the function is unused, for a header that implements it),
// where they are plain (plain_type_syntax), into ctx.goose_unused.
fn unused_extern_types() {
    let limit = ctx.symbols.len;
    for i in limit {
        let sym = ctx.symbols[i];
        if sym.kind != 3 || sym.decl.past == 0 || sym.first_spec > 0 { continue; }
        let n = the_node(sym.decl);
        let x = ctx.nodes[n];
        if x.tag != N_FUNCTION || x.flags & 2 == 0 || x.a.past == 0 { continue; }
        if runtime_extern_cached(ctx.tokens[the_token(if x.foreign_name.past > 0 { x.foreign_name } else { some_token(x.token) })].text) { continue; }
        let scope = sym.scope;
        var plain = true;
        var p = ctx.nodes[the_node(x.a)].first.past;
        while p > 0 { let q = ctx.nodes[ctx.edges[p - 1].value]; if q.a.past == 0 || !plain_type_syntax(the_node(q.a), scope) { plain = false; } p = ctx.edges[p - 1].next.past; }
        if x.b.past > 0 { let results = ctx.nodes[the_node(x.b)]; if child_count(the_node(x.b)) != 1 || results.first.past == 0 || !plain_type_syntax(ctx.edges[the_edge(results.first)].value, scope) { plain = false; } }
        if !plain { continue; }
        p = ctx.nodes[the_node(x.a)].first.past;
        while p > 0 { let t = resolve_type(the_node(ctx.nodes[ctx.edges[p - 1].value].a), scope); ctx.goose_unused.push(t); mark_boundary(t); p = ctx.edges[p - 1].next.past; }
        if x.b.past > 0 { let t = resolve_type(ctx.edges[the_edge(ctx.nodes[the_node(x.b)].first)].value, scope); ctx.goose_unused.push(t); mark_boundary(t); }
    }
}
// Before the types are emitted: the boundary's structs and arrays, and
// whether the program's C crosses it at all (a package's header, or an
// extern fn neither the runtime nor the C library has).
fn prepare_boundary() {
    unused_extern_types();
    now.boundary = has_c_headers() || ctx.goose_unused.len > 0;
    var crossing: bool[>..<] = [];
    for spec, i in ctx.specializations { crossing.push(is_extern(i as SpecId) && !runtime_extern_cached(foreign_name(i as SpecId))); }
    ctx.goose_crossing.append(crossing);
    for spec, i in ctx.specializations {
        let id = i as SpecId;
        if !boundary_extern(id) { continue; }
        now.boundary = true;
        var e = ctx.nodes[spec.parameters].first.past;
        while e > 0 { mark_boundary(symbol_type(the_symbol(ctx.nodes[ctx.edges[e - 1].value].symbol))); e = ctx.edges[e - 1].next.past; }
        mark_boundary(the_type(spec.result));
    }
}
// What goose's generated C offers a header before the types (runtime.h's
// and runtime_ext.h's part of it): the alignment-one integers and floats,
// GS_PURE, and a resizable's header and reference, the program's own
// (goose.h's guard set, so that a header including it takes these).
fn boundary_prelude() -> const u8[:] {
    return """
    /* goose's C at the extern boundary (goose's docs/packages.md, spec 7.10):
       its names of the types an extern fn's signature reaches, which a
       package's c_headers and C are written against. */
    #if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
    #define GS_ALIGN1 __attribute__((aligned(1)))
    #else
    #define GS_ALIGN1
    #endif
    #if defined(__GNUC__) || defined(__clang__)
    #define GS_PURE __attribute__((pure))
    #else
    #define GS_PURE
    #endif
    typedef int16_t gs_i16 GS_ALIGN1;
    typedef int32_t gs_i32 GS_ALIGN1;
    typedef int64_t gs_i64 GS_ALIGN1;
    typedef uint16_t gs_u16 GS_ALIGN1;
    typedef uint32_t gs_u32 GS_ALIGN1;
    typedef uint64_t gs_u64 GS_ALIGN1;
    typedef float gs_f32 GS_ALIGN1;
    typedef double gs_f64 GS_ALIGN1;
    #define GOOSE_H 1
    typedef gg_stack gs_stack;
    typedef gg_header gs_rhdr;
    #pragma pack(push, 1)
    typedef struct { gs_rhdr *hdr; gs_stack *stk; } gs_rref;
    typedef struct { gs_rhdr *hdr; gs_stack *stk; gs_rhdr *fl; gs_stack *flstk; } gs_pref;
    #pragma pack(pop)
    static void gs_bld_append(gs_rref b, const void *p, int64_t n) { if (n > 0) gg_append(gg_ref(b.hdr, b.stk), p, n, 1); }

    """;
}
// After the types: the typedefs of the slices and references the externs'
// signatures name, u8's slice always (goose's EmitCoreTypes).
fn boundary_typedefs() {
    goose_ctype(slice_type(byte_type(), false), true);
    for t in ctx.goose_unused { goose_ctype(t, true); }
    for spec, i in ctx.specializations {
        let id = i as SpecId;
        if !boundary_extern(id) { continue; }
        var e = ctx.nodes[spec.parameters].first.past;
        while e > 0 { goose_ctype(symbol_type(the_symbol(ctx.nodes[ctx.edges[e - 1].value].symbol)), true); e = ctx.edges[e - 1].next.past; }
        goose_ctype(the_type(spec.result), true);
    }
}
// A path relative to a directory (both normalized, the directory in
// as_directory's form), where that can be told from the paths alone: both
// relative, the directory not above the current one; both absolute, the
// path under the directory (goose's std::filesystem::relative resolves
// symbolic links, which a path's `..` would cross wrongly from a directory
// reached through one, as macOS's /tmp; this cannot). Else the path as it
// is.
fn relative_to(path: const u8[:], dir: const u8[:]) -> const u8[:] {
    let absolute = path.len > 0 && (path[0] == '/' || (path.len > 1 && path[1] == ':'));
    let dir_absolute = dir.len > 0 && (dir[0] == '/' || (dir.len > 1 && dir[1] == ':'));
    if absolute != dir_absolute { return path; }
    var common = 0;
    var i = 0;
    while i < path.len && i < dir.len && path[i] == dir[i] { if path[i] == '/' { common = i + 1; } i++; }
    if i == dir.len && (i == path.len || dir.len == 0 || dir[dir.len - 1] == '/') { common = dir.len; }
    var out: u8[>..] = [];
    var j = common;
    while j < dir.len {
        let start = j;
        while j < dir.len && dir[j] != '/' { j++; }
        if dir[start..j] == ".." || absolute { return path; }
        out.append("../");
        j++;
    }
    out.append(path[common..]);
    return own_text(out);
}
// The headers the packages put in the program's C, where goose puts them:
// after the types, before the extern prototypes; the program's sidecar's,
// then each package's in the order the root declares them; a platform's
// own under its test (goose takes the platform it builds on). A header's
// path is written relative to the C file where it can be, as goose does.
fn c_includes() {
    var any = false;
    for e in ctx.natives { if sidecar_base(e.key) == "c_headers" { any = true; } }
    if !any { return; }
    emit("\n/* ---- includes ---- */\n");
    let dir = as_directory(directory(now.c_path));
    for p, i in ctx.packages {
        for s in 4 {
            var opened = false;
            for e in ctx.natives {
                if e.package != (i as PackageId) || sidecar_base(e.key) != "c_headers" || sidecar_platform(e.key) != sidecar_suffix(s) { continue; }
                if s > 0 && !opened { emit(if s == 1 { "#if defined(_WIN32)\n" } else if s == 2 { "#if !defined(_WIN32) && !defined(__APPLE__)\n" } else { "#if defined(__APPLE__)\n" }); opened = true; }
                let written = if file_exists(e.value) { relative_to(e.value, dir) } else { e.value };
                var spelled: u8[>..] = [];
                for c in written { spelled.push(if c == '\\' { '/' } else { c }); }
                emit(str("#include \"", spelled, "\"\n"));
            }
            if opened { emit("#endif\n"); }
        }
    }
}
// A prototype for each extern function the program calls (spec 7.10), but
// for those the runtime defines and the C library's that its headers
// declare: in goose's C types, as goose writes it (CodeGen::ExternProto).
fn c_extern_prototypes() {
    var any = false;
    var written: (const u8[:])[>..<] = [];
    for spec, i in ctx.specializations {
        let id = i as SpecId;
        if !boundary_extern(id) { continue; }
        let name = foreign_name(id);
        var earlier = false;
        for w in written { if w == name { earlier = true; } }
        if earlier { continue; }
        written.push(name);
        if !any { emit("\n/* ---- extern prototypes ---- */\n"); any = true; }
        let decl = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)];
        let result = the_type(spec.result);
        if decl.flags & FN_PURE != 0 && result != 0 { emit("GS_PURE "); }
        emit(str(goose_ctype(result, true), " ", name, "("));
        var e = ctx.nodes[spec.parameters].first.past; var comma = false;
        while e > 0 {
            if comma { emit(", "); } comma = true;
            emit(goose_ctype(symbol_type(the_symbol(ctx.nodes[ctx.edges[e - 1].value].symbol)), true));
            e = ctx.edges[e - 1].next.past;
        }
        if !comma { emit("void"); }
        emit(");\n");
    }
}
// An argument of an extern fn that crosses goose's boundary, from
// goose-goose's C value of the parameter's type to goose's: a reference as
// goose's pointer type, a slice as goose's slice struct; a scalar, a struct
// or an array is the same C type (the checker refuses a resizable's
// reference: goose's C appends to it on goose's runtime's stacks).
fn boundary_argument(code: const u8[:], expected: TypeId) -> const u8[:] {
    let t = ctx.types[expected];
    if t.kind == T_REFERENCE { return save_text(str("((", goose_ctype(expected, true), ")(", code, "))")); }
    if t.kind == T_SLICE {
        let name = goose_ctype(expected, true);
        let s = raw_temporary(name);
        emit(str("  ", s, ".data = (", goose_ctype(the_type(t.element), true), " *)(", code, ").data; ", s, ".len = (", code, ").len;\n"));
        return s;
    }
    return code;
}

// ---- The native parts --------------------------------------------------------

// The native parts the program needs (goose's NativePackagesUsed): its own
// package's, and each package's an extern fn it calls is declared in, the
// program's first, then in the order the root declares them. Written to
// `--native FILE`, one entry a line, `package NAME ROOT` before a
// package's: each list's key as the sidecar writes it, its platform's
// suffix kept (goose takes the platform it builds on; the C compiled for
// another takes that one's), and its value, a path as goose-goose resolved
// it (relative to the directory it ran in, or absolute).
fn write_native_plan() {
    var out: u8[>..] = [];
    out.append("# The native parts of the program (goose's docs/packages.md): of each package\n# whose C it needs, the sidecar's lists, a key and an entry a line, the key's\n# platform suffix kept; paths as goose-goose resolved them.\n");
    for p, i in ctx.packages {
        let id = i as PackageId;
        var needed = p.kind == PACKAGE_PROGRAM;
        if p.kind == PACKAGE_DECLARED {
            for spec, k in ctx.specializations {
                if !boundary_extern(k as SpecId) { continue; }
                let token = ctx.nodes[the_node(ctx.symbols[spec.symbol].decl)].token;
                if ctx.sources[ctx.tokens[token].file].package == id { needed = true; }
            }
        }
        if !needed { continue; }
        var entries = 0;
        for e in ctx.natives {
            if e.package != id || sidecar_base(e.key) == "c_headers" { continue; }
            if e.key == "cmake_target" { sidecar_fail(sidecar_path(id), "not supported by goose-goose yet: a package's cmake_target"); }
            if entries == 0 { format(out, "package ", if p.name.len > 0 { p.name } else { "-" }, " ", if p.root.len > 0 { p.root } else { "./" }, "\n"); }
            format(out, e.key, " ", e.value, "\n");
            entries++;
        }
    }
    if !write_file(now.native_plan, out) { write_stderr(str("cannot write ", now.native_plan, "\n")); exit(1); }
}
