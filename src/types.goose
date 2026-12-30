// Canonical semantic types and lexical symbols. Syntax type expressions stay
// immutable; nominal declarations are resolved lazily with cycle detection.
const T_VOID = 0;
const T_INTEGER = 1;
const T_FLOAT = 2;
const T_BOOL = 3;
const T_STRUCT = 4;
const T_ARRAY = 5;
const T_SLICE = 6;
const T_REFERENCE = 7;
const T_VARINT = 8;
const T_BOTTOM = 9;
// A function value (spec 7.6): a block literal, written in a scope, or a
// named function, bound to a generic parameter. It is no runtime data: a
// specialization it is bound to holds, as a hidden parameter, the frame its
// function reaches the variables it names through.
const T_FUNCTION = 10;

// The flags of an integer type. An index or bound type is one that names an
// array, a global or a field of one, by the global's symbol and the token
// that first named the field.
const INT_UNSIGNED = 2;
const INT_INDEX = 4;
const INT_BOUND = 8;

struct Type {
    kind: i64,
    element: MaybeType = MaybeType {},
    count: i64 = 0,
    flags: i64 = 0,
    decl: MaybeNode = MaybeNode {},
    owner: MaybeSymbol = MaybeSymbol {},
    part: MaybeToken = MaybeToken {},
    bytes: i64 = 0,
    size_class: i64 = 0,
    first: MaybeField = MaybeField {},
    state: i64 = 0,
    template: MaybeNode = MaybeNode {},
    arguments: MaybeTypeEdge = MaybeTypeEdge {},
    scope: ScopeId = 0 as ScopeId,
    view_visit: i64 = 0,
    slots: i64 = 0,
    c_state: i64 = 0,
    // The user's `format(out, v)` that renders a value of the type (spec
    // 3.7), once looked for: 1 none, 2 formatter.
    format_state: i64 = 0,
    formatter: MaybeSpec = MaybeSpec {},
    // F5: a struct or array an extern fn's signature reaches, which the C
    // names as goose's C does (boundary.goose).
    boundary: bool = false,
}
// Size classes are 0 for fixed, 1 for variable, 2 for resizable, and this
// for a root struct. Its resizable fields each have a data stack: `slots` of
// them, numbered in order by the fields' `slot`.
const SIZE_ROOT = 3;
struct Field {
    token: TokenId,
    ty: TypeId,
    initializer: MaybeNode,
    flags: i64,
    slot: i64,
    next: MaybeField = MaybeField {},
}
// A scope's symbols are chained from its latest, `last`, through each one's
// `earlier`, so that a lookup walks its own scope's alone.
struct Scope { parent: MaybeScope, function: MaybeSpec, depth: i64, last: SymbolEnd = 0 as SymbolEnd }
struct Symbol {
    token: TokenId,
    ns: MaybeToken,
    kind: i64,
    decl: MaybeNode,
    scope: ScopeId,
    ty: MaybeType = MaybeType {},
    state: i64 = 0,
    flags: i64 = 0,
    root: MaybeSymbol = MaybeSymbol {},
    known: bool = false,
    bits: u64 = 0,
    held: MaybeSymbol = MaybeSymbol {},
    fields: MaybeEdge = MaybeEdge {},
    length_root: MaybeSymbol = MaybeSymbol {},
    length_type: MaybeType = MaybeType {},
    readonly: bool = false,
    growshrink: bool = false,
    inexact: bool = false,
    capture_limit: i64 = -1,
    slot: i64 = -1,
    // A named constant used as a literal, at another type; and where one is
    // bound to a writable reference (spec 3.1).
    adapted: bool = false,
    written: MaybeToken = MaybeToken {},
    // The symbol of the same scope added before it (Scope's chain).
    earlier: SymbolEnd = 0 as SymbolEnd,
    // A function's first and last specializations, which chain the others
    // in the order they were made (Specialization's next_same), so that a
    // call looks among its own.
    first_spec: SpecEnd = 0 as SpecEnd,
    last_spec: SpecEnd = 0 as SpecEnd,
    // A global's, the global of its name's bucket added before it
    // (ctx.global_names), so that a lookup walks the globals of its name's.
    same_bucket: SymbolEnd = 0 as SymbolEnd,
    // A local declared without a value (spec 4.4): tracked by the flow of
    // definite assignment, whether it is assigned on every path to where
    // the checker is, and whether on some; and the function whose body
    // last assigned it.
    uninit: bool = false,
    assigned: bool = false,
    maybe: bool = false,
    assigner: MaybeSpec = MaybeSpec {},
    // What a local held when it was bound: a view's slot that nothing has
    // stored into since holds it still (check_shrink).
    bound_held: MaybeSymbol = MaybeSymbol {},
}

// The first scope and the first type, which register_declarations makes.
fn global_scope() -> ScopeId { return 0 as ScopeId; }
fn void_type() -> TypeId { return 0 as TypeId; }

fn same_name(a: TokenId, b: TokenId) -> bool { return ctx.tokens[a].text == ctx.tokens[b].text; }
fn same_namespace(a: MaybeToken, b: MaybeToken) -> bool {
    let left = a.past; let right = b.past;
    if left == 0 || right == 0 { return left == right; }
    return ctx.tokens[left - 1].text == ctx.tokens[right - 1].text;
}
fn intern_type(t: Type) -> TypeId {
    for existing, i in ctx.types {
        if existing.kind == t.kind && existing.element == t.element && existing.count == t.count && existing.flags == t.flags && existing.decl == t.decl && existing.owner == t.owner && existing.part == t.part { return i as TypeId; }
    }
    let id = ctx.types.len; ctx.types.push(t); return id as TypeId;
}
fn integer_type(bytes: i64, unsigned: bool) -> TypeId {
    var flags = 0; if unsigned { flags = INT_UNSIGNED; }
    return intern_type(Type { kind: T_INTEGER, count: bytes, flags: flags, bytes: bytes });
}
fn is_index(ty: TypeId) -> bool { return ctx.types[ty].kind == T_INTEGER && ctx.types[ty].flags & (INT_INDEX | INT_BOUND) != 0; }
// What a value of an index or bound type is to an operator.
fn plain_type(ty: TypeId) -> TypeId {
    if is_index(ty) { return integer_type(ctx.types[ty].bytes, true); }
    return ty;
}
fn slice_type(element: TypeId, readonly: bool) -> TypeId {
    var flags = 0; if readonly { flags = 1; }
    return intern_type(Type { kind: T_SLICE, element: some_type(element), flags: flags, bytes: 16 });
}
fn reference_type(element: TypeId, readonly: bool) -> TypeId {
    var flags = 0; if readonly { flags = 1; }
    var bytes = 8; if stacked(element) { bytes = 16; }
    return intern_type(Type { kind: T_REFERENCE, element: some_type(element), flags: flags, bytes: bytes });
}
// An array whose elements are on a data stack, its header (base, length)
// in the frame: a resizable one, and (spec C.3: a nonfixed value passes
// its header) a variable one. A reference to one is fat, the header's
// address and the stack's (gg_reference).
//
// Since F5 also a struct with a resizable tail (framed): its frame object,
// the fixed fields and the tail's header, in the frame; the tail's
// elements on a data stack; a reference to it fat as an array's.
fn stacked(ty: TypeId) -> bool { return (ctx.types[ty].kind == T_ARRAY && ctx.types[ty].size_class > 0) || framed(ty); }
// An ordinary struct whose last field is resizable, every other one fixed
// (spec 3.4: an ordinary struct owns at most one resizable, on its tail):
// goose's frame object (spec C.2), a C struct of the fixed fields and then
// the tail's own header, or for a tail that is such a struct its frame
// object. Copying, passing and returning one move the object where an
// array moves its header and the tail's elements where an array moves its
// elements.
fn framed(ty: TypeId) -> bool { return ctx.types[ty].kind == T_STRUCT && ctx.types[ty].size_class == 2; }
// A framed struct's tail, its last field.
fn tail_field(ty: TypeId) -> FieldId {
    var f = the_field(ctx.types[ty].first);
    while ctx.fielddefs[f].next.past > 0 { f = the_field(ctx.fielddefs[f].next); }
    return f;
}
// A limited array of a static capacity, `T[..k]` (spec 3.3): fixed-size,
// its length field and its k slots inline.
fn limited(ty: TypeId) -> bool { return ctx.types[ty].kind == T_ARRAY && ctx.types[ty].flags == 2 && ctx.types[ty].count >= 0; }
// A variable array's length field, `T[]` (u32), `T[u8]` to `T[u64]` and
// `T[varint]`, is its type's count: the field's bytes, or this.
const LENGTH_VARINT = 16;
// The most elements an array of a type holds whatever its value: a limited
// array's capacity, a variable array's of a u8 or u16 length its range; -1
// where nothing smaller than memory bounds it.
fn array_limit(ty: TypeId) -> i64 {
    let t = ctx.types[ty];
    if t.kind != T_ARRAY { return -1; }
    if limited(ty) { return t.count; }
    if t.flags == 1 && t.count == 1 { return 255; }
    if t.flags == 1 && t.count == 2 { return 65535; }
    return -1;
}
// None where an array of the mode cannot hold the element.
fn array_type(element: TypeId, mode: i64, count: i64) -> MaybeType {
    var size_class = 0;
    var bytes = ctx.types[element].bytes * count;
    if mode == 1 || (mode == 2 && count < 0) { size_class = 1; bytes = -1; }
    if mode >= 3 { size_class = 2; bytes = -1; }
    if mode == 2 && count >= 0 {
        var prefix = 1;
        if count > 255 { prefix = 2; }
        if count > 65535 { prefix = 4; }
        if count > 4294967295 { prefix = 8; }
        bytes += prefix;
    }
    if (mode == 0 || mode == 2 || mode == 4) && ctx.types[element].size_class != 0 { return MaybeType {}; }
    if ctx.types[element].size_class >= 2 { return MaybeType {}; }
    return some_type(intern_type(Type { kind: T_ARRAY, element: some_type(element), count: count, flags: mode, bytes: bytes, size_class: size_class }));
}
fn byte_type() -> TypeId { return integer_type(1, true); }
fn boolean_type() -> TypeId { return intern_type(Type { kind: T_BOOL, bytes: 1 }); }
fn float_type(bytes: i64) -> TypeId { return intern_type(Type { kind: T_FLOAT, count: bytes, bytes: bytes }); }
fn bottom_type() -> TypeId { return intern_type(Type { kind: T_BOTTOM }); }
fn text_type() -> TypeId { return the_type(array_type(byte_type(), 3, -1)); }
fn builtin_type(name: const u8[:]) -> MaybeType {
    if name == "i8" { return some_type(integer_type(1, false)); }
    if name == "i16" { return some_type(integer_type(2, false)); }
    if name == "i32" { return some_type(integer_type(4, false)); }
    if name == "i64" { return some_type(integer_type(8, false)); }
    if name == "u8" { return some_type(integer_type(1, true)); }
    if name == "u16" { return some_type(integer_type(2, true)); }
    if name == "u32" { return some_type(integer_type(4, true)); }
    if name == "u64" { return some_type(integer_type(8, true)); }
    if name == "f32" { return some_type(float_type(4)); }
    if name == "f64" { return some_type(float_type(8)); }
    if name == "bool" { return some_type(boolean_type()); }
    if name == "varint" { return some_type(intern_type(Type { kind: T_VARINT, bytes: -1, size_class: 1 })); }
    return MaybeType {};
}
fn scope_new(parent: MaybeScope, function: MaybeSpec) -> ScopeId {
    let id = ctx.scopes.len;
    let outer = parent.past;
    var depth = 0; if outer > 0 { depth = ctx.scopes[outer - 1].depth + 1; }
    ctx.scopes.push(Scope { parent: parent, function: function, depth: depth });
    return id as ScopeId;
}
fn find_symbol(token: TokenId, ns: MaybeToken, scope: ScopeId, kind: i64) -> MaybeSymbol {
    var i = first_named(scope, token);
    while i > 0 {
        let s = ctx.symbols[i - 1];
        if (kind == 0 || s.kind == kind) && same_name(s.token, token) && (scope != 0 || same_namespace(s.ns, ns)) { return MaybeSymbol { i }; }
        i = if scope == 0 { s.same_bucket } else { s.earlier };
    }
    return MaybeSymbol {};
}
// The global scope's symbols are bucketed by their names' hashes too: a
// lookup there walks the bucket of its name, the latest first, as its scope's
// chain would those of the name.
const NAME_BUCKETS = 65536;
fn name_bucket(text: const u8[:]) -> i64 {
    var h: u64 = 2166136261;
    for c in text { h = (h ^ c) * 16777619; }
    return (h & 65535) as i64;
}
// Where a walk of a scope's symbols of a name begins (find_symbol), the
// next by `earlier`, or in the global scope by `same_bucket`.
fn first_named(scope: ScopeId, token: TokenId) -> SymbolEnd {
    if scope != 0 { return ctx.scopes[scope].last; }
    let b = name_bucket(ctx.tokens[token].text);
    if b >= 0 && b < ctx.global_names.len { return ctx.global_names[b]; }
    return 0 as SymbolEnd;
}
fn next_named(scope: ScopeId, s: SymbolId) -> SymbolEnd {
    return if scope == 0 { ctx.symbols[s].same_bucket } else { ctx.symbols[s].earlier };
}
// A symbol added to the table and to its scope's chain.
fn add_symbol(symbol: Symbol) -> SymbolId {
    var s = symbol;
    s.earlier = ctx.scopes[symbol.scope].last;
    let b = name_bucket(ctx.tokens[symbol.token].text);
    if symbol.scope == 0 {
        while ctx.global_names.len < NAME_BUCKETS { ctx.global_names.push(0 as SymbolEnd); }
        if b >= 0 && b < ctx.global_names.len { s.same_bucket = ctx.global_names[b]; }
    }
    ctx.symbols.push(s);
    let added = ctx.symbols.len as SymbolEnd;
    ctx.scopes[symbol.scope].last = added;
    if symbol.scope == 0 && b >= 0 && b < ctx.global_names.len { ctx.global_names[b] = added; }
    return (added - 1) as SymbolId;
}
fn lookup(n: NodeId, scope: ScopeId, kind: i64) -> MaybeSymbol {
    let x = ctx.nodes[n];
    if x.flags & 1 == 0 {
        let owner = ctx.scopes[scope].function;
        var s = scope;
        while s > 0 {
            let id = find_symbol(x.token, MaybeToken {}, s, kind);
            if id.past > 0 {
                var visible = true;
                if kind == 2 && owner.past > 0 && ctx.scopes[ctx.symbols[the_symbol(id)].scope].function != owner {
                    let limit = ctx.symbols[ctx.specializations[the_spec(owner)].symbol].capture_limit;
                    if limit >= 0 && id.past > limit { visible = false; }
                }
                if visible { return id; }
            }
            s = the_scope(ctx.scopes[s].parent);
        }
    }
    let id = find_symbol(x.token, x.ns, global_scope(), kind);
    if id.past > 0 { return id; }
    // Inside a declaration that names a namespace of its own (`fn
    // bignum_detail::f` in bignum's file), goose resolves a name the
    // declaration's namespace lacks in its file's too.
    if x.flags & 1 == 0 {
        let file_ns = ctx.sources[ctx.tokens[x.token].file].file_namespace;
        if file_ns.past > 0 && !same_namespace(file_ns, x.ns) {
            let in_file = find_symbol(x.token, file_ns, global_scope(), kind);
            if in_file.past > 0 { return in_file; }
        }
    }
    if x.flags & 1 == 0 && x.ns.past > 0 { return find_symbol(x.token, MaybeToken {}, global_scope(), kind); }
    return MaybeSymbol {};
}
fn register_symbol(token: TokenId, ns: MaybeToken, kind: i64, decl: MaybeNode, scope: ScopeId, flags: i64) -> SymbolId {
    let previous = find_symbol(token, ns, scope, kind).past;
    // A local may be declared again in its scope, the later hiding the
    // earlier from then on, as goose has it; functions overload.
    if previous > 0 && !(kind == 3 && ctx.symbols[previous - 1].kind == 3) && !(kind == 2 && scope != 0) { error_at(token, "name already declared in this scope"); }
    return add_symbol(Symbol { token: token, ns: ns, kind: kind, decl: decl, scope: scope, flags: flags });
}
fn register_declarations() {
    scope_new(MaybeScope {}, MaybeSpec {});
    intern_type(Type { kind: T_VOID });
    for n in ctx.declarations {
        let x = ctx.nodes[n];
        if x.tag == N_STRUCT || x.tag == N_ENUM || x.tag == N_ALIAS { register_symbol(x.token, x.ns, 1, some_node(n), global_scope(), 0); }
        if x.tag == N_FUNCTION {
            if !(ctx.tokens[x.token].file != 0 && ctx.tokens[x.token].text == "main" && x.ns.past == 0) { register_symbol(x.token, x.ns, 3, some_node(n), global_scope(), 0); }
        }
        if x.tag == N_BIND {
            var e = x.first.past;
            while e > 0 {
                let name = ctx.edges[e - 1].value;
                ctx.nodes[name].symbol = some_symbol(register_symbol(ctx.nodes[name].token, ctx.nodes[name].ns, 2, some_node(n), global_scope(), x.flags));
                e = ctx.edges[e - 1].next.past;
            }
        }
    }
}

// A constant expression's names are globals: a local of that name where
// the expression is written means the local, which is no constant.
recursive fn constant_names(n: NodeId, scope: ScopeId, what: const u8[:]) {
    let x = ctx.nodes[n];
    if x.tag == N_NAME && x.flags & 1 == 0 {
        let found = lookup(n, scope, 2).past;
        if found > 0 && ctx.symbols[found - 1].scope != 0 { error_at(x.token, str(what, " ", ctx.tokens[x.token].text, " names a local variable, not a constant")); }
        // A type parameter stands for a type (spec 3.3), whatever global
        // has its name.
        let ty = lookup(n, scope, 1).past;
        if ty > 0 && ctx.symbols[ty - 1].decl.past == 0 && ctx.symbols[ty - 1].scope != 0 { error_at(x.token, str(what, " ", ctx.tokens[x.token].text, " names a type parameter, not a constant")); }
    }
    if x.a.past > 0 { constant_names(the_node(x.a), scope, what); }
    if x.b.past > 0 { constant_names(the_node(x.b), scope, what); }
}
recursive fn constant_integer(n: NodeId) -> u64 {
    let x = ctx.nodes[n];
    if x.tag == N_INT { return ctx.tokens[x.token].integer; }
    if x.tag == N_NAME {
        let s = lookup(n, global_scope(), 2).past;
        if s > 0 && ctx.symbols[s - 1].flags & 1 == 0 {
            if ctx.symbols[s - 1].state == 3 { error_at(x.token, "cyclic constant initializer"); }
            ctx.symbols[s - 1].state = 3;
            let values = ctx.nodes[the_node(ctx.symbols[s - 1].decl)].b;
            if values.past > 0 {
                let first = ctx.nodes[the_node(values)].first.past;
                if first > 0 {
                    let result = constant_integer(ctx.edges[first - 1].value);
                    ctx.symbols[s - 1].state = 0; return result;
                }
            }
        }
    }
    let op = ctx.tokens[x.token].text;
    // A global's `.len`, or a limited array's `.cap`, where its declaration
    // fixes it (spec 3.3).
    if x.tag == N_MEMBER && (op == "len" || op == "cap") && x.a.past > 0 && ctx.nodes[the_node(x.a)].tag == N_NAME {
        let s = lookup(the_node(x.a), global_scope(), 2).past;
        if s > 0 && ctx.symbols[s - 1].scope == 0 { return global_length((s - 1) as SymbolId, op == "cap", x.token, MaybeSymbol {}); }
    }
    if x.tag == N_UNARY {
        let v = constant_integer(the_node(x.a));
        if op == "(" { return v; }
        if op == "-" { return 0 - v; }
        if op == "~" { return ~v; }
    }
    if x.tag == N_BINARY {
        let a = constant_integer(the_node(x.a)); let b = constant_integer(the_node(x.b));
        if op == "+" { return a + b; }
        if op == "-" { return a - b; }
        if op == "*" { return a * b; }
        if op == "/" || op == "%" {
            if b == 0 { error_at(x.token, "zero divisor in constant"); }
            if a == 9223372036854775808 && b == 18446744073709551615 { error_at(x.token, "constant division overflow"); }
            if op == "/" { return a / b; } return a % b;
        }
        if op == "<<" { return a << b; }
        if op == ">>" { return a >> b; }
        if op == "&" { return a & b; }
        if op == "|" { return a | b; }
        if op == "^" { return a ^ b; }
    }
    error_at(x.token, "expected integer constant expression");
    return 0;
}

// The length, or the capacity, a global's declaration fixes (spec 3.3): its
// written fixed or limited array type's, or that of the array, fill or
// string literal, or other such global, it is initialized to; a `var`'s
// where its type fixes it, and through, the global whose length rests on it.
recursive fn global_length(s: SymbolId, capacity: bool, at: TokenId, through: MaybeSymbol) -> u64 {
    let name = ctx.tokens[ctx.symbols[s].token].text;
    let decl = ctx.symbols[s].decl;
    if decl.past == 0 || ctx.nodes[the_node(decl)].tag != N_BIND { error_at(at, "constant integer expression expected for array size"); }
    let d = the_node(decl);
    if ctx.symbols[s].state == 3 { error_at(at, str("cycle in constant initializer: ", name)); }
    let previous = ctx.symbols[s].state;
    ctx.symbols[s].state = 3;
    var result: u64 = 0;
    var fixed = false;
    if ctx.nodes[d].a.past > 0 {
        let t = ctx.nodes[the_node(ctx.nodes[d].a)];
        if t.tag == N_TYPE_ARRAY && t.b.past > 0 && ctx.nodes[the_node(t.b)].tag != N_TYPE && (t.flags & 15 == 0 || t.flags & 15 == 2) {
            if t.flags & 15 == 2 && !capacity { error_at(at, "constant integer expression expected for array size"); }
            result = constant_integer(the_node(t.b)); fixed = true;
        }
    }
    if !fixed && !capacity && ctx.nodes[d].b.past > 0 {
        let init = the_node(first_child(the_node(ctx.nodes[d].b)));
        let v = ctx.nodes[init];
        let var_binding = ctx.nodes[d].flags & 1 != 0;
        if v.tag == N_ARRAY { result = child_count(init) as u64; fixed = true; }
        else if v.tag == N_FILL && v.b.past > 0 { result = constant_integer(the_node(v.b)); fixed = true; }
        else if v.tag == N_STRING {
            // A string literal's view, whose length an assignment of a var
            // may change.
            if var_binding || through.past > 0 && ctx.nodes[the_node(ctx.symbols[the_symbol(through)].decl)].flags & 1 != 0 { error_at(at, str("the array size relies on ", if through.past > 0 { ctx.tokens[ctx.symbols[the_symbol(through)].token].text } else { name }, " keeping its initializer's length, but ", name, " is a var of type const u8[:], which does not fix it")); }
            result = ctx.tokens[v.token].text.len as u64; fixed = true;
        } else if v.tag == N_NAME {
            let other = lookup(init, global_scope(), 2).past;
            if other > 0 && ctx.symbols[other - 1].scope == 0 {
                let od = ctx.symbols[other - 1].decl;
                // A copy of a var's view relies on its length when copied.
                if od.past > 0 && ctx.nodes[the_node(od)].flags & 1 != 0 && ctx.nodes[the_node(od)].a.past == 0 && ctx.nodes[the_node(od)].b.past > 0 && ctx.nodes[the_node(first_child(the_node(ctx.nodes[the_node(od)].b)))].tag == N_STRING {
                    error_at(at, str("the array size relies on ", name, " keeping its initializer's length, which rests on ", ctx.tokens[ctx.symbols[other - 1].token].text, "'s, but ", ctx.tokens[ctx.symbols[other - 1].token].text, " is a var of type const u8[:]"));
                }
                result = global_length((other - 1) as SymbolId, false, at, some_symbol(s)); fixed = true;
            }
        }
    }
    ctx.symbols[s].state = previous;
    if !fixed { error_at(at, "constant integer expression expected for array size"); }
    return result;
}
// The type of `uN in a` or `uN upto a`. The array may be a field of a global
// whose own type is being resolved, so it is known by name until its length
// is read, and is checked once all types are (check_index_types).
fn index_type(n: NodeId) -> TypeId {
    let syntax = ctx.nodes[n];
    let integer = the_type(builtin_type(ctx.tokens[ctx.nodes[the_node(syntax.a)].token].text));
    let base = ctx.types[integer];
    let owner = lookup(the_node(syntax.b), global_scope(), 2);
    if owner.past == 0 { error_at(syntax.token, "an index type names a global array"); }
    var part = MaybeToken {};
    if syntax.c.past > 0 {
        part = some_token(ctx.nodes[the_node(syntax.c)].token);
        for t in ctx.types {
            if t.owner == owner && t.part.past > 0 && same_namespace(t.part, part) { part = t.part; break; }
        }
    }
    return intern_type(Type { kind: T_INTEGER, count: base.count, flags: INT_UNSIGNED | syntax.flags, owner: owner, part: part, bytes: base.bytes });
}
recursive fn resolve_type(n: NodeId, scope: ScopeId) -> TypeId {
    return resolve_type_at(n, scope, false);
}
recursive fn resolve_type_at(n: NodeId, scope: ScopeId, reference_target: bool) -> TypeId {
    let syntax = ctx.nodes[n];
    if syntax.tag == N_TYPE && syntax.flags & TYPE_RESOLVED != 0 && syntax.ty.past > 0 { return the_type(syntax.ty); }
    if syntax.flags & TYPE_LINEAR != 0 && syntax.tag != N_TYPE_INDEX { error_at(syntax.token, "not supported by goose-goose yet: linear types"); }
    var resolved = MaybeType {};
    if syntax.tag == N_TYPE {
        resolved = builtin_type(ctx.tokens[syntax.token].text);
        if resolved.past == 0 {
            let found = lookup(n, scope, 1);
            if found.past == 0 { error_at(syntax.token, str("unknown type '", ctx.tokens[syntax.token].text, "'")); }
            let s = the_symbol(found);
            if ctx.symbols[s].decl.past == 0 {
                if ctx.symbols[s].ty.past == 0 { error_at(syntax.token, "cannot infer type parameter"); }
                if syntax.first.past > 0 { error_at(syntax.token, "a type parameter takes no type arguments"); }
                return the_type(ctx.symbols[s].ty);
            }
            let d = the_node(ctx.symbols[s].decl);
            if ctx.nodes[d].tag == N_ALIAS {
                if ctx.symbols[s].state == 1 { error_at(syntax.token, "cyclic type alias"); }
                if syntax.first.past > 0 { error_at(syntax.token, "a type alias takes no type arguments"); }
                ctx.symbols[s].state = 1; resolved = some_type(resolve_type_at(the_node(ctx.nodes[d].a), ctx.symbols[s].scope, reference_target)); ctx.symbols[s].state = 2;
            } else {
                if ctx.nodes[d].tag == N_ENUM { error_at(syntax.token, "not supported by goose-goose yet: enum type checking"); }
                resolved = some_type(instantiate_struct(d, syntax.first, scope, reference_target));
            }
        }
    } else if syntax.tag == N_TYPE_INDEX {
        if syntax.flags & INDEX_OPTIONAL != 0 { error_at(syntax.token, "not supported by goose-goose yet: optional index types (in?)"); }
        resolved = some_type(index_type(n));
    }
    else if syntax.tag == N_TYPE_ARRAY {
        let mode = syntax.flags & 15;
        if mode == 2 && syntax.b.past == 0 { error_at(syntax.token, "not supported by goose-goose yet: a limited array whose capacity each value chooses (T[..])"); }
        let element = resolve_type(the_node(syntax.a), scope);
        var count = -1;
        if syntax.b.past > 0 && ctx.nodes[the_node(syntax.b)].tag != N_TYPE {
            constant_names(the_node(syntax.b), scope, "array size");
            let value = constant_integer(the_node(syntax.b));
            if value > 281474976710656 { error_at(syntax.token, "array size is negative or exceeds the 48-bit limit"); }
            count = value as i64;
        } else if mode == 1 {
            // The length field's type: u32 unless written (spec 3.3).
            count = 4;
            if syntax.b.past > 0 {
                let spelling = ctx.tokens[ctx.nodes[the_node(syntax.b)].token].text;
                if spelling == "u8" { count = 1; } else if spelling == "u16" { count = 2; } else if spelling == "u64" { count = 8; } else if spelling == "varint" { count = LENGTH_VARINT; }
            }
        }
        resolved = array_type(element, mode, count);
        if resolved.past == 0 { error_at(syntax.token, "array element size class is not permitted"); }
        // Elements of a variable size are walked in sequence (spec 3.3).
        if ctx.types[element].size_class != 0 { error_at(syntax.token, "not supported by goose-goose yet: arrays of variable-size elements, which are walked in sequence"); }
    } else if syntax.tag == N_TYPE_SLICE {
        resolved = some_type(slice_type(resolve_type(the_node(syntax.a), scope), syntax.flags & 16 != 0));
    } else if syntax.tag == N_TYPE_REF || syntax.tag == N_TYPE_OPTIONAL {
        let element = resolve_type_at(the_node(syntax.a), scope, true);
        resolved = some_type(reference_type(element, syntax.flags & 16 != 0));
        if syntax.b.past > 0 || syntax.tag == N_TYPE_OPTIONAL { error_at(syntax.token, "not supported by goose-goose yet: relative and optional references"); }
    } else { error_at(syntax.token, "not supported by goose-goose yet: this type form"); }
    ctx.nodes[n].ty = resolved;
    return the_type(resolved);
}
fn same_type_arguments(a: MaybeTypeEdge, b: MaybeTypeEdge) -> bool {
    var left = a.past; var right = b.past;
    while left > 0 && right > 0 {
        if ctx.type_edges[left - 1].value != ctx.type_edges[right - 1].value { return false; }
        left = ctx.type_edges[left - 1].next.past; right = ctx.type_edges[right - 1].next.past;
    }
    return left == right;
}
recursive fn instantiate_struct(decl: NodeId, written: MaybeEdge, caller_scope: ScopeId, reference_target: bool) -> TypeId {
    let first_param = ctx.nodes[the_node(ctx.nodes[decl].a)].first.past;
    var param = first_param;
    var supplied = written.past;
    if param == 0 {
        if supplied > 0 { error_at(ctx.nodes[decl].token, "non-generic struct takes no type arguments"); }
        let ty = intern_type(Type { kind: T_STRUCT, decl: some_node(decl) });
        if reference_target && ctx.types[ty].state == 1 { return ty; }
        return struct_type(decl, global_scope());
    }
    var types = MaybeTypeEdge {}; var last = 0 as TypeEdgeEnd;
    while param > 0 && supplied > 0 {
        if ctx.nodes[ctx.edges[param - 1].value].flags & GENERIC_LITERAL != 0 { error_at(ctx.nodes[decl].token, "not supported by goose-goose yet: literal parameters"); }
        if ctx.nodes[ctx.edges[param - 1].value].a.past > 0 { error_at(ctx.nodes[decl].token, "not supported by goose-goose yet: constrained type parameters"); }
        let ty = resolve_type(ctx.edges[supplied - 1].value, caller_scope);
        ctx.type_edges.push(TypeEdge { value: ty });
        let added = ctx.type_edges.len as TypeEdgeEnd;
        if last > 0 { ctx.type_edges[last - 1].next.past = added; } else { types.past = added; } last = added;
        param = ctx.edges[param - 1].next.past; supplied = ctx.edges[supplied - 1].next.past;
    }
    if param > 0 || supplied > 0 { error_at(ctx.nodes[decl].token, "generic struct requires its type arguments"); }
    for t, i in ctx.types {
        if t.kind == T_STRUCT && t.template == some_node(decl) && same_type_arguments(t.arguments, types) {
            if t.state == 1 && !reference_target { error_at(ctx.nodes[decl].token, "struct contains itself by value"); }
            return i as TypeId;
        }
    }
    let bindings = scope_new(some_scope(global_scope()), MaybeSpec {});
    param = first_param; var argument = types.past;
    while param > 0 && argument > 0 {
        let symbol = register_symbol(ctx.nodes[ctx.edges[param - 1].value].token, MaybeToken {}, 1, MaybeNode {}, bindings, 0);
        ctx.symbols[symbol].ty = some_type(ctx.type_edges[argument - 1].value); ctx.symbols[symbol].state = 2;
        param = ctx.edges[param - 1].next.past; argument = ctx.type_edges[argument - 1].next.past;
    }
    let specialized = clone_tree(decl);
    let ty = intern_type(Type { kind: T_STRUCT, decl: some_node(specialized) });
    ctx.types[ty].template = some_node(decl); ctx.types[ty].arguments = types; ctx.types[ty].scope = bindings;
    return struct_type(specialized, bindings);
}
// Const on an owned value qualifies its contents. Its var binding can still
// be replaced as a whole. References and slices also carry type qualifiers.
recursive fn syntax_readonly(written: MaybeNode, scope: ScopeId) -> bool {
    if written.past == 0 { return false; }
    let n = the_node(written);
    let syntax = ctx.nodes[n];
    if syntax.flags & 16 != 0 { return true; }
    if syntax.tag == N_TYPE && builtin_type(ctx.tokens[syntax.token].text).past == 0 {
        let s = lookup(n, scope, 1).past;
        if s > 0 && ctx.symbols[s - 1].decl.past > 0 {
            let decl = ctx.nodes[the_node(ctx.symbols[s - 1].decl)];
            if decl.tag == N_ALIAS { return syntax_readonly(decl.a, scope); }
        }
    }
    return false;
}
recursive fn struct_type(decl: NodeId, scope: ScopeId) -> TypeId {
    let id = intern_type(Type { kind: T_STRUCT, decl: some_node(decl) });
    if ctx.types[id].state == 2 { return id; }
    if ctx.types[id].state == 1 { error_at(ctx.nodes[decl].token, "struct contains itself by value"); }
    ctx.types[id].state = 1;
    let root = ctx.nodes[decl].flags & NODE_ROOT != 0;
    var offset = 0;
    var slots = 0;
    var tailed = false;
    var e = ctx.nodes[decl].first.past;
    var last = 0 as FieldEnd;
    while e > 0 {
        let field = ctx.nodes[ctx.edges[e - 1].value];
        if field.tag == N_PAD { error_at(field.token, "not supported by goose-goose yet: explicit padding"); }
        let ft = resolve_type(the_node(field.a), scope);
        let size_class = ctx.types[ft].size_class;
        // A zero-size value is no field (spec 3.4): its C slot would take
        // bytes its layout does not count.
        if ctx.types[ft].kind == T_ARRAY && ctx.types[ft].count == 0 && (ctx.types[ft].flags == 0 || ctx.types[ft].flags == 2) { error_at(field.token, str("field ", ctx.tokens[field.token].text, " cannot be a zero-length array")); }
        // A resizable field ends an ordinary struct, which is then resizable
        // itself (spec 3.4); a variable-size one is not supported yet.
        if size_class == 2 && !root && ctx.edges[e - 1].next.past > 0 { error_at(field.token, str("resizable field ", ctx.tokens[field.token].text, " of struct ", ctx.tokens[ctx.nodes[decl].token].text, " must be the final field; use root struct for independently stored fields")); }
        if size_class > 0 && !(size_class == 2 && !root) && !(root && size_class == 2) { error_at(field.token, "not supported by goose-goose yet: nonfixed struct fields"); }
        if size_class == 2 && !root { tailed = true; }
        // A field of a const type is read-only, as a const field is.
        ctx.fielddefs.push(Field { token: field.token, ty: ft, initializer: field.b, flags: field.flags | (if syntax_readonly(field.a, scope) && ctx.types[ft].kind != T_SLICE && ctx.types[ft].kind != T_REFERENCE { FIELD_CONST_TYPE } else { 0 }), slot: slots });
        if size_class == 2 { slots++; }
        let added = ctx.fielddefs.len as FieldEnd;
        if last > 0 { ctx.fielddefs[last - 1].next.past = added; } else { ctx.types[id].first.past = added; }
        last = added;
        offset += ctx.types[ft].bytes;
        e = ctx.edges[e - 1].next.past;
    }
    if offset == 0 { offset = 1; }
    if root { offset = -1; ctx.types[id].size_class = SIZE_ROOT; ctx.types[id].slots = slots; }
    else if tailed { offset = -1; ctx.types[id].size_class = 2; }
    ctx.types[id].bytes = offset; ctx.types[id].state = 2;
    return id;
}
// A function's several results (spec 7.1), to the checker and the backends
// a struct of one field for each, r0, r1, ..., in order: one type for each
// list of result types. Goose has no tuple type, and no source names one.
// A result that is not fixed-size (an array on a data stack) is built where
// the caller wants it, as goose builds each such result at a destination of
// its own (implementation.md 6.4): its field is the reference to that
// destination, which the C passes as a parameter of its own (c_signature).
const STRUCT_TUPLE = 1;
fn is_tuple(ty: TypeId) -> bool { return ctx.types[ty].kind == T_STRUCT && ctx.types[ty].flags & STRUCT_TUPLE != 0; }
// Whether several results have one that is not fixed-size.
fn tuple_nonfixed(ty: TypeId) -> bool {
    if !is_tuple(ty) { return false; }
    var f = ctx.types[ty].first.past;
    while f > 0 { if stacked(ctx.fielddefs[f - 1].ty) { return true; } f = ctx.fielddefs[f - 1].next.past; }
    return false;
}
fn tuple_type(results: MaybeTypeEdge, at: TokenId) -> TypeId {
    for t, i in ctx.types { if t.kind == T_STRUCT && t.flags & STRUCT_TUPLE != 0 && same_type_arguments(t.arguments, results) { return i as TypeId; } }
    let place = ctx.tokens[at];
    ctx.tokens.push(Token { kind: TK_NAME, text: "results", file: place.file, offset: place.offset, line: place.line, column: place.column });
    let decl = node(N_STRUCT, (ctx.tokens.len - 1) as TokenId);
    ctx.types.push(Type { kind: T_STRUCT, flags: STRUCT_TUPLE, decl: some_node(decl), state: 2, arguments: results });
    let id = (ctx.types.len - 1) as TypeId;
    var bytes = 0;
    var k = 0;
    var last = 0 as FieldEnd;
    var e = results.past;
    while e > 0 {
        let ty = ctx.type_edges[e - 1].value;
        ctx.tokens.push(Token { kind: TK_NAME, text: own_text(str("r", k)), file: place.file, offset: place.offset, line: place.line, column: place.column });
        ctx.fielddefs.push(Field { token: (ctx.tokens.len - 1) as TokenId, ty: ty, initializer: MaybeNode {}, flags: 0, slot: 0 });
        let added = ctx.fielddefs.len as FieldEnd;
        if last > 0 { ctx.fielddefs[last - 1].next.past = added; } else { ctx.types[id].first.past = added; }
        last = added;
        // A result on a data stack is its destination's reference.
        bytes += if stacked(ty) { 16 } else { ctx.types[ty].bytes };
        k++;
        e = ctx.type_edges[e - 1].next.past;
    }
    ctx.types[id].bytes = bytes;
    return id;
}
fn tuple_count(ty: TypeId) -> i64 {
    var count = 0;
    var f = ctx.types[ty].first.past;
    while f > 0 { count++; f = ctx.fielddefs[f - 1].next.past; }
    return count;
}
fn find_field(ty: TypeId, token: TokenId) -> MaybeField {
    var f = ctx.types[ty].first.past;
    while f > 0 { if same_name(ctx.fielddefs[f - 1].token, token) { return MaybeField { f }; } f = ctx.fielddefs[f - 1].next.past; }
    return MaybeField {};
}
// What an array or slice, or a reference to one, holds. None for others.
fn element_type(ty: TypeId) -> MaybeType {
    if ctx.types[ty].kind == T_REFERENCE { return element_type_plain(the_type(ctx.types[ty].element)); }
    return element_type_plain(ty);
}
fn element_type_plain(ty: TypeId) -> MaybeType {
    if ctx.types[ty].kind == T_ARRAY || ctx.types[ty].kind == T_SLICE { return ctx.types[ty].element; }
    return MaybeType {};
}
