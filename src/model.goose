// Clean-room compiler model. No compiler sources in src/ are used.
// All long-lived storage is append-only. Indices keep nodes freely mutable
// and let one node occur in several lists.
struct Source {
    path: const u8[:],
    text: const u8[:],
    first: TokenEnd = 0 as TokenEnd,
    limit: TokenEnd = 0 as TokenEnd,
    visited: bool = false,
    // The package the file belongs to.
    package: PackageId,
    // Its `namespace x;`, where it has one.
    file_namespace: MaybeToken = MaybeToken {},
}
// A package: its name, the directory its modules are under (with a
// trailing separator, or empty for the current directory), what it is, and
// for one the root declares, the source it gave; for the program, its root
// file.
struct Package { name: const u8[:], root: const u8[:], kind: i64, source: const u8[:] = "" }
const PACKAGE_PROGRAM = 0;
const PACKAGE_STD = 1;
const PACKAGE_DECLARED = 2;
// An entry of a package's sidecar (goose's docs/packages.md): its key as
// written, a platform's suffix included (c_sources_linux), and its value, a
// path made the package root's where the key's are paths.
struct NativeEntry { package: PackageId, key: const u8[:], value: const u8[:] }

struct Import { from: SourceId, to: SourceId }

struct Token {
    kind: i64,
    text: const u8[:],
    file: SourceId,
    offset: i64,
    line: i64,
    column: i64,
    integer: u64 = 0,
}

// Tags are named constants so debugging a node never requires a payload
// reference into a mutable fixed-mode ADT.
const N_NAME = 1;
const N_INT = 2;
const N_FLOAT = 3;
const N_STRING = 4;
const N_BOOL = 5;
const N_NULL = 6;
const N_UNARY = 7;
const N_BINARY = 8;
const N_CALL = 9;
const N_MEMBER = 10;
const N_INDEX = 11;
const N_SLICE = 12;
const N_CAST = 13;
const N_ARRAY = 14;
const N_FILL = 15;
const N_LIMITED = 16;
const N_CONSTRUCT = 17;
const N_INIT = 18;
const N_BLOCK = 19;
const N_IF = 20;
const N_WHILE = 21;
const N_FOR = 22;
const N_LOOP = 23;
const N_EARLY = 24;
const N_RETURN = 25;
const N_BREAK = 26;
const N_CONTINUE = 27;
const N_MATCH = 29;
const N_ARM = 30;
const N_BIND = 31;
const N_ASSIGN = 32;
const N_FUNCTION = 33;
const N_PARAM = 34;
const N_STRUCT = 35;
const N_ENUM = 36;
const N_VARIANT = 37;
const N_FIELD = 38;
const N_ALIAS = 39;
const N_IMPORT = 40;
const N_TYPE = 41;
const N_TYPE_ARRAY = 42;
const N_TYPE_REF = 43;
const N_TYPE_SLICE = 44;
const N_TYPE_OPTIONAL = 45;
const N_TYPE_MODE = 46;
const N_TYPE_MEMBER = 47;
const N_GENERIC = 48;
const N_FUNVAL = 49;
const N_EXPR_STMT = 50;
const N_RANGE = 51;
const N_PAD = 52;
const N_SELF = 53;
const N_TYPE_INDEX = 54;
// The forms ported from hiss's parser that goose-goose parses and does not
// compile yet: the checker refuses each where it meets it.
const N_DEFER = 55;
const N_CONST_FOR = 56;
const N_CONST_IF = 57;
const N_CONST_ASSERT = 58;
const N_MULTI_ASSIGN = 59;
const N_EXTERN_BLOCK = 60;
const N_NS_ALIAS = 61;

// Flags of a struct declaration's node; 1 is a name written with `::`.
const NODE_ROOT = 2;
// Flags of an import's node: 1 is relative to the importing file, and this
// one declares a package, `import name from "source";` (its foreign_name
// is the source's token).
const IMPORT_SOURCED = 2;
// Flags of a function's node besides 1 (recursive), 2 (extern) and 4
// (thread_fn): its qualifiers. The first four change nothing goose-goose
// compiles; the others it does not implement, and rejects where it checks
// the function.
const FN_DEPRECATED = 8;
const FN_INLINE = 16;
const FN_SIMD = 32;
const FN_PURE = 64;
const FN_TRUSTED = 128;
const FN_CHECKFREE = 256;
const FN_EXPORT = 512;
const FN_CORO = 1024;
const FN_UNSUPPORTED = 1920;
// Flags of a parameter's node besides 1 (var): its default is being added
// to a call, which a default it leads to must not take again; `distinct`.
const PARAM_EXPANDING = 2;
const PARAM_DISTINCT = 4;
// A function's `requires` clause, a struct literal's `..`, a for's `simd`
// or `par` and its binders' types, a literal generic parameter (`i64 N`),
// and a type's `linear`.
const FN_REQUIRES = 2048;
const CONSTRUCT_REST = 1;
// A struct literal with a `const for` or `const if` among its initializers.
const CONSTRUCT_FRAGMENT = 4;
// An index type's flag besides INT_INDEX and INT_BOUND: `in?`.
const INDEX_OPTIONAL = 64;
// A struct literal the checker makes for a default value, of its type, and
// a zeroed default<T>() of its type: neither names it.
const CONSTRUCT_TYPED = 2;
const CALL_TYPED_DEFAULT = 1024;
// A call whose several results all go where it is (a `let` or assignment
// of several names, a return, a statement), not only its first (spec 7.1).
const CALL_RESULTS = 4096;
// A call whose value not fixed in size is built where it goes, a named
// destination (a binding, a whole assignment, a return, a body's value),
// not in a temporary of its statement (spec 7.8).
const CALL_RECEIVED = 16384;
// A binding of one of several results that is not fixed-size, which the
// call builds in the name's storage (check_binding): it stores nothing.
const BIND_RECEIVED = 65536;
// An env symbol: a specialization's hidden parameter that holds the frame a
// function value bound to it reaches its variables through (spec 7.6).
const SYMBOL_FUNVAL = 1048576;
// The builtin codes of a call of a function value (its callee the block's
// instance or the named function's specialization) and of a call that binds
// function values (its callee the specialization, its c the values).
const BUILTIN_FUNVAL_CALL = 30;
const BUILTIN_FUNVAL_BINDING = 31;
// Flags of a field besides 1 (let) and 2 (const): its declared default is
// being checked in a construction.
const FIELD_EXPANDING = 4;
// A field whose type is const (`b: const Tag`): its contents are read-only.
const FIELD_CONST_TYPE = 8;
const FOR_PARALLEL = 2;
// A member access whose name is a const for's field accessor (spec 6.5):
// its target holds the struct type the field belongs to.
const MEMBER_ACCESSOR = 8192;
// A type a const for's read-type binding stands for, its ty the type.
const TYPE_RESOLVED = 8192;
const FOR_TYPED = 4;
const GENERIC_LITERAL = 1;
const TYPE_LINEAR = 32;

struct Node {
    tag: i64,
    token: TokenId,
    a: MaybeNode = MaybeNode {},
    b: MaybeNode = MaybeNode {},
    c: MaybeNode = MaybeNode {},
    first: MaybeEdge = MaybeEdge {},
    last: MaybeEdge = MaybeEdge {},
    flags: i64 = 0,
    ns: MaybeToken = MaybeToken {},
    foreign_name: MaybeToken = MaybeToken {},
    ty: MaybeType = MaybeType {},
    target: MaybeType = MaybeType {},
    symbol: MaybeSymbol = MaybeSymbol {},
    field: MaybeField = MaybeField {},
    callee: MaybeSpec = MaybeSpec {},
    builtin: i64 = 0,
    root: MaybeSymbol = MaybeSymbol {},
    place: MaybeSymbol = MaybeSymbol {},
    readonly: bool = false,
    growshrink: bool = false,
    inexact: bool = false,
    known: bool = false,
    bits: u64 = 0,
    held: MaybeSymbol = MaybeSymbol {},
    fields: MaybeEdge = MaybeEdge {},
    standalone: bool = false,
    complemented: bool = false,
    // Checked already, its value annotated: a node the checker moves into
    // a form it makes (a call's first result, results forwarded).
    checked: bool = false,
}
// A cell of a list of nodes, and one of a list of type arguments. A field
// or a shrink is in one list only, and holds its own link.
struct Edge { value: NodeId, next: MaybeEdge = MaybeEdge {} }
struct TypeEdge { value: TypeId, next: MaybeTypeEdge = MaybeTypeEdge {} }


fn node(tag: i64, token: TokenId) -> NodeId {
    let id = ctx.nodes.len;
    ctx.nodes.push(Node { tag: tag, token: token, ns: now.current_namespace });
    return id as NodeId;
}
fn child(parent: NodeId, value: NodeId) {
    ctx.edges.push(Edge { value: value });
    let added = MaybeEdge { ctx.edges.len as EdgeEnd };
    let last = ctx.nodes[parent].last.past;
    if last > 0 { ctx.edges[last - 1].next = added; }
    else { ctx.nodes[parent].first = added; }
    ctx.nodes[parent].last = added;
}
fn own_text(s: const u8[:]) -> const u8[:] {
    // Interned: assembly retries save the same instruction text many times.
    // Helpers are inlined here: a slice result that calls another function
    // is a construct the lowering does not take.
    // The table doubles at half load: --all of the compiler interned more
    // than 262144 strings, and a full table with a 32-slot probe then
    // appended every retry until text_storage passed the 8 GB stack.
    if ctx.text_index.len == 0 { for z in 262144 { ctx.text_index.push(0); } }
    if ctx.text_starts.len * 2 >= ctx.text_index.len {
        // Grow by appending: a shrink of text_index is rejected while slices
        // into the compiler's tables are still live.
        let old = ctx.text_index.len;
        for z in old { ctx.text_index.push(0); }
        let mask0 = ctx.text_index.len - 1;
        for k in old {
            let slot0 = ctx.text_index[k];
            if slot0 == 0 { continue; }
            ctx.text_index[k] = 0;
            let e = slot0 - 1;
            var h0 = 1469598103934665603 as u64;
            if e >= 0 && e < ctx.text_starts.len {
                let start0 = ctx.text_starts[e];
                let len0 = ctx.text_lens[e];
                if start0 >= 0 && start0 + len0 <= ctx.text_storage.len {
                    for b in len0 { h0 = (h0 ^ ctx.text_storage[start0 + b]) * 1099511628211; }
                }
            }
            var i0 = (h0 & (mask0 as u64)) as i64;
            var n0 = 0;
            while n0 < ctx.text_index.len && ctx.text_index[i0] != 0 {
                i0 = (i0 + 1) & mask0; n0++;
            }
            if ctx.text_index[i0] == 0 { ctx.text_index[i0] = slot0; }
        }
    }
    var h = 1469598103934665603 as u64;
    for c in s { h = (h ^ c) * 1099511628211; }
    let mask = ctx.text_index.len - 1;
    var i = (h & (mask as u64)) as i64;
    var n = 0;
    while n < ctx.text_index.len {
        let slot = ctx.text_index[i];
        if slot == 0 { break; }
        let k = slot - 1;
        var same = false;
        if k >= 0 && k < ctx.text_starts.len && ctx.text_lens[k] == s.len {
            let start = ctx.text_starts[k];
            same = start >= 0 && start + s.len <= ctx.text_storage.len;
            if same { for b in s.len { if ctx.text_storage[start + b] != s[b] { same = false; } } }
            if same { return ctx.text_storage[start..start + s.len]; }
        }
        i = (i + 1) & mask; n++;
    }
    let begin = ctx.text_storage.len;
    ctx.text_storage.append(s);
    ctx.text_starts.push(begin); ctx.text_lens.push(s.len);
    if ctx.text_index[i] == 0 { ctx.text_index[i] = ctx.text_starts.len; }
    return ctx.text_storage[begin..];
}
fn diagnostic(file: SourceId, line: i64, column: i64, message: const u8[:]) {
    write_stderr(str(ctx.sources[file].path, ":", line, ":", column, ": error: ", message, "\n"));
    exit(1);
}
fn error_at(t: TokenId, message: const u8[:]) {
    diagnostic(ctx.tokens[t].file, ctx.tokens[t].line, ctx.tokens[t].column, message);
}
