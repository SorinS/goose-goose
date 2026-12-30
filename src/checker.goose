// Semantic checking is separate from emission. This is an experimental
// bootstrap checker; the fixture's scope is described in README.md.
struct Value {
    ty: TypeId = 0 as TypeId,
    root: MaybeSymbol = MaybeSymbol {},
    place: MaybeSymbol = MaybeSymbol {},
    readonly: bool = false,
    growshrink: bool = false,
    inexact: bool = false,
    known: bool = false,
    bits: u64 = 0,
    held: MaybeSymbol = MaybeSymbol {},
    fields: MaybeEdge = MaybeEdge {},
    // A known value that is `~` of a constant, which adapts to a type as
    // that constant does, its bits then complemented at the type's width.
    complemented: bool = false,
}
struct Specialization {
    symbol: SymbolId,
    body: MaybeNode,
    scope: ScopeId,
    result: MaybeType,
    state: i64 = 0,
    result_root: MaybeSymbol = MaybeSymbol {},
    parameters: NodeId,
    shrinks: MaybeShrink = MaybeShrink {},
    caller: MaybeSpec = MaybeSpec {},
    in_cycle: bool = false,
    return_seen: bool = false,
    result_fields: MaybeEdge = MaybeEdge {},
    result_readonly: bool = false,
    result_growshrink: bool = false,
    result_inexact: bool = false,
    result_used: bool = false,
    visit: i64 = 0,
    c_slots: i64 = 0,
    returned: MaybeSymbol = MaybeSymbol {},
    // In a NASM file of its own (x86.goose), and only declared in the C.
    assembly: bool = false,
    // view_revision when its body was last checked (recheck_nested).
    revision: i64 = 0,
    // It shrinks what its first parameter refers to (a format's builder).
    shrinks_out: bool = false,
    // Called from such a file: defined with external linkage in the C.
    called_from_assembly: bool = false,
    // Its strongly connected component of the call graph, and Tarjan's
    // marks that find it (strong_connect).
    scc_index: i64 = -1,
    scc_low: i64 = 0,
    scc_on: bool = false,
    scc: i64 = -1,
    // A specialization of function values (spec 7.6): the env symbol of
    // each, a list of names (check_function); one of a block literal's body
    // at a call of its value (check_funval_call), and the function its
    // returns leave (the named function the literal is written in).
    funvals: MaybeNode = MaybeNode {},
    instance: bool = false,
    funval_target: MaybeSpec = MaybeSpec {},
    // The functions a return in a block may leave whose activations a call
    // of this one may unwind to (ctx.unwinds, a list), and whether a return
    // in a block leaves this one (its frame then holds the result).
    unwinds: UnwindEnd = 0 as UnwindEnd,
    unwind_target: bool = false,
    // The function's specialization made after this one (Symbol's specs).
    next_same: SpecEnd = 0 as SpecEnd,
    // The checked calls its body makes, chained by their next_from
    // (link_calls), once all bodies are checked.
    calls_from: CallEnd = 0 as CallEnd,
    // No way out of its body returns, its last check found (spec 4.4): a
    // call of it does not complete.
    returns_never: bool = false,
    // now.da_revision where its body's last check began: a nested
    // function called where a tracked local it may name is otherwise
    // assigned is checked again (recheck_nested).
    da_revision: i64 = 0,
}
// The functions a call may unwind to, a list per specialization.
struct Unwind { target: SpecId, next: UnwindEnd = 0 as UnwindEnd }
struct CheckedCall { node: NodeId, scope: ScopeId, callee: SpecId, caller: MaybeSpec = MaybeSpec {}, statement: i64 = 0, next_from: CallEnd = 0 as CallEnd }
// What a for loop walks, live for its whole body (spec 5.2, 6.5): its type,
// what it may view, and the loop's scope.
struct LiveView { over: NodeId, scope: ScopeId }
// Whether a view an expression gives may be of root's storage: a branch's
// either way, a call's result of any view it was given.
recursive fn may_view(n: NodeId, root: MaybeSymbol) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && ctx.tokens[x.token].text == "(" && x.a.past > 0 { return may_view(the_node(x.a), root); }
    if x.tag == N_IF && x.c.past > 0 { return may_view(the_node(x.b), root) || may_view(the_node(x.c), root); }
    if x.tag == N_BLOCK && x.a.past > 0 { return may_view(the_node(x.a), root); }
    if x.tag == N_CALL && (x.builtin == 0 || x.builtin == BUILTIN_FUNVAL_CALL || x.builtin == BUILTIN_FUNVAL_BINDING) {
        var e = x.first.past;
        while e > 0 {
            let a = ctx.edges[e - 1].value;
            if contains_view(decay(value_of(a)).ty) && may_view(a, root) { return true; }
            e = ctx.edges[e - 1].next.past;
        }
    }
    let v = value_of(n);
    return v.root == root || v.held == root;
}
// A file embed_file reads when the program is compiled (spec 12), once
// whatever calls name it: its path, as read, and its bytes.
struct Embed { path: const u8[:], data: const u8[:] }
// A nonfixed value a by-value parameter takes, built in a temporary of the
// statement that makes the call (spec 4.1): a call into a recursive cycle
// in that statement would find it live (spec 7.8).
struct Carried { function: MaybeSpec, statement: i64, token: TokenId }
// A value read out of one variable stored into another, which holds what
// the first views or holds from then on, whatever that becomes later (a
// loop's later statement, a nested function's captured variable): made
// good once all bodies are checked (settle_held).
struct HeldEdge { from: SymbolId, to: SymbolId }
// A specialization shrinks an array with such elements in the root's storage.
struct Shrink { root: SymbolId, element: TypeId, balanced: bool, next: MaybeShrink = MaybeShrink {} }

fn value_of(n: NodeId) -> Value {
    let x = ctx.nodes[n];
    return Value { ty: the_type(x.ty), root: x.root, place: x.place, readonly: x.readonly, growshrink: x.growshrink, inexact: x.inexact, known: x.known, bits: x.bits, held: x.held, fields: x.fields, complemented: x.complemented };
}
fn annotate(n: NodeId, v: Value) -> Value {
    ctx.nodes[n].ty = some_type(v.ty); ctx.nodes[n].root = v.root; ctx.nodes[n].place = v.place;
    ctx.nodes[n].readonly = v.readonly; ctx.nodes[n].known = v.known; ctx.nodes[n].bits = v.bits;
    ctx.nodes[n].complemented = v.complemented;
    ctx.nodes[n].held = v.held;
    ctx.nodes[n].fields = v.fields;
    ctx.nodes[n].growshrink = v.growshrink;
    ctx.nodes[n].inexact = v.inexact;
    return v;
}
fn decay(v: Value) -> Value {
    var r = v;
    if ctx.types[r.ty].kind == T_REFERENCE { r.ty = the_type(ctx.types[r.ty].element); }
    return r;
}
// An operand: an index is a plain integer to every operator.
fn operand_of(v: Value) -> Value {
    var r = decay(v); r.ty = plain_type(r.ty); return r;
}
fn numeric(ty: TypeId) -> bool { return ctx.types[ty].kind == T_INTEGER || ctx.types[ty].kind == T_FLOAT; }
fn default_integer() -> TypeId { return integer_type(8, false); }
fn symbol_type(s: SymbolId) -> TypeId { return the_type(ctx.symbols[s].ty); }
fn root_depth(root: MaybeSymbol) -> i64 {
    let r = root.past;
    if r == 0 { return 0; }
    return ctx.scopes[ctx.symbols[r - 1].scope].depth;
}
// The owner that ends first of two that a value may refer into, the later
// where they end together. None is a constant's, and says nothing.
fn innermost(root: MaybeSymbol, other: MaybeSymbol) -> MaybeSymbol {
    if other.past > 0 && root_depth(other) >= root_depth(root) { return other; }
    return root;
}
fn root_outlives(source: MaybeSymbol, bound: MaybeSymbol) -> bool {
    let s = source.past; let b = bound.past;
    if s == 0 || s == b { return true; }
    if b == 0 { return false; }
    return scope_contains(ctx.symbols[s - 1].scope, ctx.symbols[b - 1].scope);
}
recursive fn contains_view(ty: TypeId) -> bool {
    let t = ctx.types[ty];
    if t.kind == T_REFERENCE || t.kind == T_SLICE { return true; }
    if t.kind == T_ARRAY { return contains_view(the_type(t.element)); }
    if t.kind == T_STRUCT {
        var f = t.first.past;
        while f > 0 { if contains_view(ctx.fielddefs[f - 1].ty) { return true; } f = ctx.fielddefs[f - 1].next.past; }
    }
    return false;
}
fn store_lifetime(v: Value, destination: MaybeSymbol, token: TokenId) {
    if !contains_view(v.ty) { return; }
    if v.place.past > 0 && destination.past > 0 && v.place != destination && ctx.symbols[the_symbol(v.place)].kind == 2 { ctx.held_edges.push(HeldEdge { from: the_symbol(v.place), to: the_symbol(destination) }); }
    let root = content_root(v);
    if root_depth(root) > root_depth(destination) { error_at(token, "stored reference would outlive its owner"); }
    let d = destination.past;
    if d > 0 && root_depth(root) >= root_depth(ctx.symbols[d - 1].held) {
        if ctx.symbols[d - 1].held != root { now.view_revision++; if d - 1 < now.loop_mark { now.held_revision++; } }
        ctx.symbols[d - 1].held = root;
    }
}
fn content_root(v: Value) -> MaybeSymbol {
    if ctx.types[v.ty].kind == T_REFERENCE || ctx.types[v.ty].kind == T_SLICE { return v.root; }
    return v.held;
}
fn received(v: Value, target: TypeId) -> Value {
    var result = v; result.ty = target; return result;
}
fn scope_contains(outer: ScopeId, inner: ScopeId) -> bool {
    var s = some_scope(inner).past;
    while s > 0 { if s - 1 == outer { return true; } s = ctx.scopes[s - 1].parent.past; }
    return false;
}
fn holds_view_of(ty: TypeId, element: MaybeType) -> bool {
    now.visit++;
    return holds_view_walk(ty, element, now.visit);
}

recursive fn holds_view_walk(ty: TypeId, element: MaybeType, visit: i64) -> bool {
    if ctx.types[ty].view_visit == visit { return false; }
    ctx.types[ty].view_visit = visit;
    let t = ctx.types[ty];
    let hit = view_into(t.element, element);
    // A view's target may hold views of its own: a slice of slices.
    if t.kind == T_SLICE || t.kind == T_REFERENCE { return hit || holds_view_walk(the_type(t.element), element, visit); }
    if t.kind == T_ARRAY { return holds_view_walk(the_type(t.element), element, visit); }
    if t.kind == T_STRUCT {
        var f = t.first.past;
        while f > 0 { if holds_view_walk(ctx.fielddefs[f - 1].ty, element, visit) { return true; } f = ctx.fielddefs[f - 1].next.past; }
    }
    return false;
}
// Whether a view of what it views may point into an element of an array of
// such elements: one of the element's type, or of a type the element holds
// by value, a field or an element of its own (a slice of a struct's bytes).
fn view_into(viewed: MaybeType, element: MaybeType) -> bool {
    if viewed == element { return true; }
    if viewed.past == 0 || element.past == 0 { return false; }
    return holds_by_value(the_type(element), the_type(viewed), 0);
}
recursive fn holds_by_value(outer: TypeId, inner: TypeId, depth: i64) -> bool {
    if depth > 16 { return false; }
    let t = ctx.types[outer];
    if t.kind == T_ARRAY && t.size_class == 0 { let e = the_type(t.element); return e == inner || holds_by_value(e, inner, depth + 1); }
    if t.kind == T_STRUCT {
        var f = t.first.past;
        while f > 0 {
            let ft = ctx.fielddefs[f - 1].ty;
            if ft == inner || holds_by_value(ft, inner, depth + 1) { return true; }
            f = ctx.fielddefs[f - 1].next.past;
        }
    }
    return false;
}
// Whether a view of type `ty` may point into storage that `root` names and
// that can shrink under it.
fn views_grow_shrink(ty: TypeId, root: MaybeSymbol) -> bool {
    if root.past == 0 || !contains_view(ty) { return false; }
    let owner_ty = decay(Value { ty: symbol_type(the_symbol(root)) }).ty;
    let owner = ctx.types[owner_ty];
    if owner.kind == T_ARRAY && owner.flags == 4 && (holds_view_of(ty, owner.element) || holds_view_of(ty, some_type(byte_type()))) { return true; }
    // A struct whose tail is (or ends in) a grow-shrink array holds one.
    return framed(owner_ty) && grow_shrink_tail_viewed(ty, owner_ty);
}
// Whether a view of type `ty` may point into the grow-shrink array a
// framed struct's tail is or ends in.
recursive fn grow_shrink_tail_viewed(ty: TypeId, holder: TypeId) -> bool {
    let tail = ctx.types[ctx.fielddefs[tail_field(holder)].ty];
    if framed(ctx.fielddefs[tail_field(holder)].ty) { return grow_shrink_tail_viewed(ty, ctx.fielddefs[tail_field(holder)].ty); }
    return tail.kind == T_ARRAY && tail.flags == 4 && (holds_view_of(ty, tail.element) || holds_view_of(ty, some_type(byte_type())));
}
fn check_stored_view(v: Value, token: TokenId) {
    // A value holding no reference or slice refers into nothing (an
    // integer read from a grow-shrink array's slice).
    if v.growshrink && contains_view(v.ty) { error_at(token, "a value that may refer into a grow-shrink array cannot be stored in a container"); }
    if views_grow_shrink(v.ty, content_root(v)) { error_at(token, "a reference into a grow-shrink array cannot be stored in a container"); }
}
fn store_in_array(value: Value, array: Value, scope: ScopeId, token: TokenId) {
    check_stored_view(value, token);
    check_slot(value, value.ty, array.readonly, token);
    store_lifetime(value, array.root, token);
    if array.inexact && contains_view(value.ty) {
        // A borrowed field's bound is not an identity guarantee. A reference
        // parameter to an array of the same shape can reach that storage too.
        for s in ctx.symbols {
            if s.kind == 2 && s.decl.past > 0 && ctx.nodes[the_node(s.decl)].tag == N_PARAM && s.ty.past > 0 && scope_contains(s.scope, scope) && ctx.types[the_type(s.ty)].kind == T_REFERENCE && ctx.types[the_type(s.ty)].element == some_type(array.ty) {
                store_lifetime(value, s.root, token);
            }
        }
        // So can a merged reference reach a variable holding a struct whose
        // tail the array is: a store must outlive every such variable.
        let limit = ctx.symbols.len;
        for i in limit {
            let s = ctx.symbols[i];
            if s.kind != 2 || s.state != 2 || s.ty.past == 0 || !scope_contains(s.scope, scope) { continue; }
            let st = the_type(s.ty);
            if framed(st) && holds_by_value(st, array.ty, 0) { store_lifetime(value, some_symbol(i as SymbolId), token); }
        }
    }
}
fn check_shrink(root: SymbolId, element: TypeId, scope: ScopeId, token: TokenId, balanced: bool, at_call: bool, site: NodeId, op: const u8[:]) {
    let shrunk = some_symbol(root); let shape = some_type(element);
    // A shrink of the first parameter's array, in its own function.
    let current = now.checking_function.past;
    if current > 0 && !at_call && ctx.symbols[root].decl.past > 0 && ctx.nodes[the_node(ctx.symbols[root].decl)].tag == N_PARAM && ctx.scopes[ctx.symbols[root].scope].function == now.checking_function {
        let first = first_child(ctx.specializations[current - 1].parameters);
        if first.past > 0 && ctx.nodes[the_node(first)].symbol == shrunk { ctx.specializations[current - 1].shrinks_out = true; }
    }
    for s, i in ctx.symbols {
        if balanced && at_call { continue; }
        if s.kind != 2 || s.state != 2 || s.ty.past == 0 || !scope_contains(s.scope, scope) { continue; }
        let ty = the_type(s.ty);
        // A view's own target is its root, exactly unless merged; what a
        // holder or a view's target holds is bounded by its held owner.
        let view = ctx.types[ty].kind == T_SLICE || ctx.types[ty].kind == T_REFERENCE;
        // A byte view (bytes_of) may be of any element's storage: rooted at
        // the array exactly, it counts whatever the elements are (not where
        // the root is a root struct, whose fields are apart).
        let bytes = if ctx.types[symbol_type(root)].size_class == SIZE_ROOT { MaybeType {} } else { some_type(byte_type()) };
        let direct_view = view && (view_into(ctx.types[ty].element, shape) || (ctx.types[ty].element == bytes && s.root == shrunk)) && (s.root == shrunk || (s.inexact && root_depth(s.root) >= root_depth(shrunk)));
        // A `let` reference, or a `let` slice of a const type, points where
        // its binding said for good (spec 5.1): nothing writes its slot.
        var settled = view && s.flags & 1 == 0 && (ctx.types[ty].kind == T_REFERENCE || ctx.types[ty].flags & 1 != 0);
        var held = !settled && s.held.past > 0 && ((root_depth(s.held) >= root_depth(shrunk) && holds_view_of(ty, shape)) || (s.held == shrunk && holds_view_of(ty, bytes)));
        // So does a `let` slice of elements that hold no views, held where
        // it was bound, whose slot its function never refers to (bignum's
        // parse_rec): nothing re-points it, and its own root says what it
        // views.
        if held && view && s.flags & 1 == 0 && ctx.types[ty].kind == T_SLICE && s.held == s.bound_held && s.held == s.root && !s.inexact && !contains_view(the_type(ctx.types[ty].element)) {
            let owner = ctx.scopes[s.scope].function;
            let body = if owner.past > 0 { ctx.specializations[the_spec(owner)].body } else { MaybeNode {} };
            if body.past > 0 && !slot_referenced(the_node(body), s.token) { held = false; settled = true; }
        }
        // goose ends a view's life at its last use (spec 5.1, 5.2).
        if direct_view || held {
            let live = view_liveness(i as SymbolId, site);
            // goose's error where it views the array itself, and a call
            // passes the array: a holder's contents, which this checker
            // never empties, and a bound only its roots by depth give, may
            // well be of another array.
            let exact = direct_view && s.root == shrunk && !s.inexact && (!at_call || passes_array(site, shrunk));
            if live == 1 && exact { shrink_error(token, root, i as SymbolId, op); }
            if live == 1 { error_at(token, str("not supported by goose-goose yet: a shrink while ", ctx.tokens[s.token].text, " is used after it, which may refer into the array as far as this checker's roots tell")); }
            if live == 2 { error_at(token, str("not supported by goose-goose yet: a shrink while ", ctx.tokens[s.token].text, " may still be used: this checker cannot find its last use")); }
        }
    }
    // The for loops around the shrink walk the views they iterate in place
    // (an array itself the loop reads the length of again).
    for w, k in ctx.live_views {
        if (balanced && at_call) || k >= now.live_count { break; }
        if !scope_contains(w.scope, scope) { continue; }
        let t = ctx.types[decay(value_of(w.over)).ty];
        if t.kind == T_SLICE && view_into(t.element, shape) && may_view(w.over, shrunk) { error_at(token, "shrink while a for loop walks a view of the array"); }
    }
    let checking = now.checking_function.past;
    if checking > 0 && ctx.scopes[ctx.symbols[root].scope].function != now.checking_function {
        var e = ctx.specializations[checking - 1].shrinks.past;
        while e > 0 {
            let effect = ctx.shrinks[e - 1];
            if effect.root == root && effect.element == element {
                if !balanced && effect.balanced { ctx.shrinks[e - 1].balanced = false; now.effect_revision++; }
                return;
            }
            e = effect.next.past;
        }
        ctx.shrinks.push(Shrink { root: root, element: element, balanced: balanced, next: ctx.specializations[checking - 1].shrinks });
        ctx.specializations[checking - 1].shrinks.past = ctx.shrinks.len as ShrinkEnd;
        now.effect_revision++;
    }
}
// Whether a call passes an array itself: a name of it, or & of one.
fn passes_array(call: NodeId, array: MaybeSymbol) -> bool {
    if ctx.nodes[call].tag != N_CALL { return false; }
    var e = ctx.nodes[call].first.past;
    while e > 0 {
        var a = ctx.nodes[ctx.edges[e - 1].value];
        if a.tag == N_UNARY && ctx.tokens[a.token].text == "&" && a.a.past > 0 { a = ctx.nodes[the_node(a.a)]; }
        if a.tag == N_NAME && a.symbol == array { return true; }
        e = ctx.edges[e - 1].next.past;
    }
    return false;
}
// goose's words for a shrink (op: "pop", "assign", "call f, which
// shrinks", ...) while a view of the array, or a holder of views, may still
// be read: of a grow-only array (spec 5.1), of a grow-shrink one (5.2).
fn shrink_error(at: TokenId, root: SymbolId, view: SymbolId, op: const u8[:]) {
    let array = ctx.tokens[ctx.symbols[root].token].text;
    let bound = ctx.tokens[ctx.symbols[view].token];
    let name = bound.text;
    let owner = ctx.types[decay(Value { ty: symbol_type(root) }).ty];
    if owner.kind == T_ARRAY && owner.flags == 3 { error_at(at, str("cannot ", op, " ", array, " while ", name, " is still used: it may hold a reference or slice into it (§5.1)")); }
    error_at(at, str("cannot ", op, " ", array, " while ", name, " (bound at ", ctx.sources[bound.file].path, ":", bound.line, ") is still used: it may refer into ", array, " (§5.2)"));
}
// Whether a view, or a holder of views, is read after the shrink at site,
// as goose ends a view's life at its last use (spec 5.1, 5.2): 0 where it
// is not, 1 where it is, 2 where this checker cannot tell. A global's is
// read after; a local's or a parameter's of the function being checked is
// read where the rest of the shrink's statement, a statement after it that
// control reaches, or another turn of a loop around it names it before its
// block (a parameter's: the body) ends. One that a nested function names,
// or that a reference to a slot of a slice or a reference, or anything
// rooted at it or holding what it holds, may read, it cannot tell.
fn view_liveness(view: SymbolId, site: NodeId) -> i64 {
    let checking = now.checking_function.past;
    let decl = ctx.symbols[view].decl;
    if ctx.symbols[view].scope == 0 { return 1; }
    if checking == 0 || ctx.scopes[ctx.symbols[view].scope].function != now.checking_function || decl.past == 0 { return 2; }
    let parameter = ctx.nodes[the_node(decl)].tag == N_PARAM;
    if !parameter && ctx.nodes[the_node(decl)].tag != N_BIND { return 2; }
    for other, i in ctx.symbols {
        if other.kind != 2 || other.ty.past == 0 || i as SymbolId == view { continue; }
        let t = ctx.types[the_type(other.ty)];
        if t.kind == T_REFERENCE && (ctx.types[the_type(t.element)].kind == T_SLICE || ctx.types[the_type(t.element)].kind == T_REFERENCE) && other.scope != 0 && ctx.scopes[other.scope].function == now.checking_function { return 2; }
        if other.root == some_symbol(view) || other.held == some_symbol(view) { return 2; }
    }
    let body = ctx.specializations[checking - 1].body;
    if body.past == 0 { return 2; }
    let name = ctx.symbols[view].token;
    if names_in_functions(the_node(body), name) { return 2; }
    let state = live_walk(the_node(body), site, name, if parameter { the_node(body) } else { the_node(decl) }, ctx.tokens[ctx.nodes[site].token].offset);
    if state == LIVE_USED { return 1; }
    if state == LIVE_RETURNED || state == LIVE_DEAD { return 0; }
    return 2;
}
// What control does after a subtree holding the shrink (live_walk): the
// subtree does not hold it; the view is read; control goes on after it;
// it returns, breaks, continues; the view's block has ended.
const LIVE_NOT_HERE = 0;
const LIVE_USED = 1;
const LIVE_FLOW = 2;
const LIVE_RETURNED = 3;
const LIVE_BROKE = 4;
const LIVE_CONTINUED = 5;
const LIVE_DEAD = 6;
recursive fn live_walk(n: NodeId, site: NodeId, name: TokenId, decl: NodeId, at: i64) -> i64 {
    if n == site { return LIVE_FLOW; }
    let x = ctx.nodes[n];
    if x.tag == N_FUNCTION { return LIVE_NOT_HERE; }
    if x.tag == N_BLOCK {
        // The view's block: the one its binding is a statement of, or for a
        // parameter the body (decl).
        var declaring = n == decl;
        var e = x.first.past;
        while e > 0 {
            let t = ctx.edges[e - 1].value;
            if t == decl { declaring = true; }
            let state = live_walk(t, site, name, decl, at);
            if state != LIVE_NOT_HERE {
                if state == LIVE_USED || state == LIVE_DEAD { return state; }
                if state == LIVE_FLOW && site_in_expression(t, site) && names_after(t, name, at) { return LIVE_USED; }
                var result = state;
                // A break or a continue a later statement may take goes on
                // past this block, whatever the statements after it do.
                var escapes = false;
                var f = ctx.edges[e - 1].next.past;
                while f > 0 && result == LIVE_FLOW {
                    let u = ctx.edges[f - 1].value;
                    if names_view(u, name) { return LIVE_USED; }
                    result = statement_exit(u);
                    if result == LIVE_FLOW && leaves_loop(u) { escapes = true; }
                    f = ctx.edges[f - 1].next.past;
                }
                // The block's value, which may itself leave it.
                if result == LIVE_FLOW && x.a.past > 0 {
                    if names_view(the_node(x.a), name) { return LIVE_USED; }
                    result = statement_exit(the_node(x.a));
                    if result == LIVE_FLOW && leaves_loop(the_node(x.a)) { escapes = true; }
                }
                if escapes { result = LIVE_FLOW; }
                return if declaring { LIVE_DEAD } else { result };
            }
            e = ctx.edges[e - 1].next.past;
        }
        if x.a.past > 0 {
            let state = live_walk(the_node(x.a), site, name, decl, at);
            if state == LIVE_NOT_HERE { return state; }
            if state == LIVE_FLOW && site_in_expression(the_node(x.a), site) && names_after(the_node(x.a), name, at) { return LIVE_USED; }
            return if declaring && state != LIVE_USED { LIVE_DEAD } else { state };
        }
        return LIVE_NOT_HERE;
    }
    var state = LIVE_NOT_HERE;
    var at_condition = false;
    for sub in [x.a, x.b, x.c] {
        if state == LIVE_NOT_HERE && sub.past > 0 {
            state = live_walk(the_node(sub), site, name, decl, at);
            if state != LIVE_NOT_HERE && sub == x.a { at_condition = true; }
        }
    }
    var e = x.first.past;
    while state == LIVE_NOT_HERE && e > 0 { state = live_walk(ctx.edges[e - 1].value, site, name, decl, at); e = ctx.edges[e - 1].next.past; }
    if state == LIVE_NOT_HERE || state == LIVE_USED || state == LIVE_DEAD || state == LIVE_RETURNED { return state; }
    // An assignment's target is written after its value is computed.
    if x.tag == N_ASSIGN && !at_condition && x.a.past > 0 && names_view(the_node(x.a), name) { return LIVE_USED; }
    // After an if's condition, either branch.
    if x.tag == N_IF && at_condition && state == LIVE_FLOW {
        if (x.b.past > 0 && names_view(the_node(x.b), name)) || (x.c.past > 0 && names_view(the_node(x.c), name)) { return LIVE_USED; }
        return LIVE_FLOW;
    }
    // A block a break leaves; a continue goes on to the loop around it.
    if x.tag == N_EARLY { return if state == LIVE_BROKE { LIVE_FLOW } else { state }; }
    if x.tag == N_WHILE || x.tag == N_LOOP || x.tag == N_FOR {
        if state == LIVE_BROKE { return LIVE_FLOW; }
        // Another turn: the loop's condition and body.
        if names_view(n, name) { return LIVE_USED; }
        return LIVE_FLOW;
    }
    return state;
}
// How a statement after the shrink ends, by its form: a return (or a call
// of abort or exit) leaves the function, a break or a continue its loop;
// anything else is taken to complete.
fn statement_exit(n: NodeId) -> i64 {
    var x = ctx.nodes[n];
    if x.tag == N_EXPR_STMT && x.a.past > 0 { x = ctx.nodes[the_node(x.a)]; }
    if x.tag == N_RETURN { return LIVE_RETURNED; }
    if x.tag == N_BREAK { return LIVE_BROKE; }
    if x.tag == N_CONTINUE { return LIVE_CONTINUED; }
    if x.tag == N_CALL && x.a.past > 0 && ctx.nodes[the_node(x.a)].tag == N_NAME {
        let callee = ctx.tokens[ctx.nodes[the_node(x.a)].token].text;
        if callee == "abort" || callee == "exit" { return LIVE_RETURNED; }
    }
    return LIVE_FLOW;
}
// Whether a subtree names the view (by its name, wherever: a later name of
// the same spelling is taken for it).
recursive fn names_view(n: NodeId, name: TokenId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_NAME && x.flags & 1 == 0 && same_name(x.token, name) { return true; }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 && names_view(the_node(sub), name) { return true; } }
    var e = x.first.past;
    while e > 0 { if names_view(ctx.edges[e - 1].value, name) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// Whether a body may refer to a slice variable's slot, so that a store
// through the reference re-points it (spec 3.8): its name anywhere but
// read as a slice (indexed or sliced, its .len, a for loop's iterable, an
// argument where no function of the called name takes a reference), or in
// a nested function or block, which captures it.
recursive fn slot_referenced(n: NodeId, name: TokenId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_FUNCTION || x.tag == N_FUNVAL { return names_view(n, name); }
    if x.tag == N_NAME { return x.flags & 1 == 0 && same_name(x.token, name); }
    // A binding's names are declared, not used: its value is scanned.
    if x.tag == N_BIND { return x.b.past > 0 && slot_referenced(the_node(x.b), name); }
    if (x.tag == N_INDEX || x.tag == N_SLICE) && names_alone(x.a, name) { return (x.b.past > 0 && slot_referenced(the_node(x.b), name)) || (x.c.past > 0 && slot_referenced(the_node(x.c), name)); }
    if x.tag == N_MEMBER && names_alone(x.a, name) && ctx.tokens[x.token].text == "len" { return false; }
    if x.tag == N_FOR && names_alone(x.b, name) { return (x.a.past > 0 && slot_referenced(the_node(x.a), name)) || (x.c.past > 0 && slot_referenced(the_node(x.c), name)) || children_reference_slot(x.first, name); }
    if x.tag == N_CALL && x.a.past > 0 {
        let callee = ctx.nodes[the_node(x.a)];
        var k = 0;
        if callee.tag == N_MEMBER && callee.a.past > 0 {
            // A method's receiver is its first argument.
            if names_alone(callee.a, name) { if !argument_by_value(callee.token, 0) { return true; } }
            else if slot_referenced(the_node(callee.a), name) { return true; }
            k = 1;
        } else if callee.tag != N_NAME && slot_referenced(the_node(x.a), name) { return true; }
        var e = x.first.past;
        while e > 0 {
            let arg = ctx.edges[e - 1].value;
            if names_alone(some_node(arg), name) { if !argument_by_value(callee.token, k) { return true; } }
            else if slot_referenced(arg, name) { return true; }
            k++;
            e = ctx.edges[e - 1].next.past;
        }
        return (x.b.past > 0 && slot_referenced(the_node(x.b), name)) || (x.c.past > 0 && slot_referenced(the_node(x.c), name));
    }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 && slot_referenced(the_node(sub), name) { return true; } }
    return children_reference_slot(x.first, name);
}
recursive fn children_reference_slot(first: MaybeEdge, name: TokenId) -> bool {
    var e = first.past;
    while e > 0 { if slot_referenced(ctx.edges[e - 1].value, name) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// Whether a node is the bare name.
fn names_alone(m: MaybeNode, name: TokenId) -> bool {
    if m.past == 0 { return false; }
    let x = ctx.nodes[the_node(m)];
    return x.tag == N_NAME && x.flags & 1 == 0 && same_name(x.token, name);
}
// Whether every function of a name takes its k-th parameter by a type of
// its own, no reference (`T[:]&` would bind the caller's slot), or the name
// is no function's, a builtin's (push, append, print: none takes a slot);
// false where the parameter is not there or not typed.
fn argument_by_value(callee: TokenId, k: i64) -> bool {
    for s in ctx.symbols {
        if s.kind != 3 || s.decl.past == 0 || !same_name(s.token, callee) || ctx.nodes[the_node(s.decl)].tag != N_FUNCTION { continue; }
        let d = ctx.nodes[the_node(s.decl)];
        if d.a.past == 0 { return false; }
        var p = ctx.nodes[the_node(d.a)].first.past;
        var i = 0;
        while p > 0 && i < k { p = ctx.edges[p - 1].next.past; i++; }
        if p == 0 { return false; }
        let param = ctx.nodes[ctx.edges[p - 1].value];
        if param.a.past == 0 || ctx.nodes[the_node(param.a)].tag == N_TYPE_REF { return false; }
    }
    return true;
}
// Whether a break or a continue in a statement may leave the loops and
// blocks around it: one not inside a loop or a function of its own.
recursive fn leaves_loop(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_BREAK || x.tag == N_CONTINUE { return true; }
    if x.tag == N_WHILE || x.tag == N_FOR || x.tag == N_LOOP || x.tag == N_FUNCTION { return false; }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 && leaves_loop(the_node(sub)) { return true; } }
    var e = x.first.past;
    while e > 0 { if leaves_loop(ctx.edges[e - 1].value) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// Whether the shrink is in a statement's own expression, not in a block,
// a loop or a branch of it, whose levels follow what comes after it.
recursive fn site_in_expression(n: NodeId, site: NodeId) -> bool {
    if n == site { return true; }
    let x = ctx.nodes[n];
    if x.tag == N_BLOCK || x.tag == N_WHILE || x.tag == N_LOOP || x.tag == N_FOR || x.tag == N_EARLY || x.tag == N_IF || x.tag == N_FUNCTION { return false; }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 && site_in_expression(the_node(sub), site) { return true; } }
    var e = x.first.past;
    while e > 0 { if site_in_expression(ctx.edges[e - 1].value, site) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// Whether a subtree names the view after a place in the source.
recursive fn names_after(n: NodeId, name: TokenId, at: i64) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_NAME && x.flags & 1 == 0 && same_name(x.token, name) && ctx.tokens[x.token].offset > at { return true; }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 && names_after(the_node(sub), name, at) { return true; } }
    var e = x.first.past;
    while e > 0 { if names_after(ctx.edges[e - 1].value, name, at) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// Whether a nested function in a subtree names the view.
recursive fn names_in_functions(n: NodeId, name: TokenId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_FUNCTION { return names_view(n, name); }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 && names_in_functions(the_node(sub), name) { return true; } }
    var e = x.first.past;
    while e > 0 { if names_in_functions(ctx.edges[e - 1].value, name) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// What a shrink of an array frees: its elements; of a framed struct (a
// whole assignment of one), its innermost tail's elements, the fixed
// fields staying where they are.
recursive fn shrunk_element(ty: TypeId) -> TypeId {
    if framed(ty) { return shrunk_element(ctx.fielddefs[tail_field(ty)].ty); }
    return the_type(element_type(ty));
}
fn shrink_array(array: Value, scope: ScopeId, token: TokenId, balanced: bool, site: NodeId, op: const u8[:]) {
    if array.root.past == 0 { error_at(token, "not supported by goose-goose yet: shrink through an unknown root"); }
    if now.checking_function.past == 0 && ctx.types[array.ty].flags == 3 { error_at(token, "cannot shrink a grow-only array in a global initializer"); }
    let element = shrunk_element(array.ty);
    check_shrink(the_symbol(array.root), element, scope, token, balanced, false, site, op);
    if array.inexact {
        // A merged root is an outlives bound, not a unique storage identity.
        // Keep effects for every compatible owned array inside that bound.
        let limit = ctx.symbols.len;
        for i in limit {
            let id = i as SymbolId;
            // Of the array's type, or holding it as a framed struct's tail.
            let candidate = ctx.symbols[id].ty == some_type(array.ty) || (ctx.symbols[id].ty.past > 0 && framed(the_type(ctx.symbols[id].ty)) && holds_by_value(the_type(ctx.symbols[id].ty), array.ty, 0));
            if some_symbol(id) != array.root && ctx.symbols[id].kind == 2 && candidate && root_depth(some_symbol(id)) <= root_depth(array.root) {
                check_shrink(id, element, scope, token, balanced, false, site, op);
            }
        }
    }
}
// What a call shrinks, checked against what the caller has in view.
fn check_shrinks(callee: SpecId, call: NodeId, scope: ScopeId) {
    var e = ctx.specializations[callee].shrinks.past;
    while e > 0 {
        let shrink = ctx.shrinks[e - 1];
        if !shrink.balanced && !ctx.nodes[call].standalone { error_at(ctx.nodes[call].token, "not supported by goose-goose yet: call that shrinks within a larger expression"); }
        check_shrink(shrink.root, shrink.element, scope, ctx.nodes[call].token, shrink.balanced, true, call, str("call ", ctx.tokens[ctx.symbols[ctx.specializations[callee].symbol].token].text, ", which shrinks"));
        e = ctx.shrinks[e - 1].next.past;
    }
}
fn integer_fits(bits: u64, ty: TypeId) -> bool {
    let t = ctx.types[ty];
    if t.flags & INT_UNSIGNED != 0 {
        if t.bytes == 8 { return true; }
        return bits < (1 as u64) << (t.bytes * 8);
    }
    let signed = bits as! i64;
    if t.bytes == 8 { return true; }
    let bound = 1 << (t.bytes * 8 - 1);
    return signed >= -bound && signed < bound;
}
fn fits(v: Value, target: TypeId) -> bool {
    if target == v.ty || ctx.types[v.ty].kind == T_BOTTOM { return true; }
    let b = ctx.types[target];
    if b.kind == T_REFERENCE { return v.place.past > 0 && some_type(decay(v).ty) == b.element && (!v.readonly || b.flags & 1 != 0); }
    return fits_plain(decay(v), target);
}
fn fits_plain(v: Value, target: TypeId) -> bool {
    let a = ctx.types[v.ty]; let b = ctx.types[target];
    if v.ty == target { return true; }
    if a.kind == T_INTEGER && b.kind == T_INTEGER {
        // Only an index of the array is one, and only `as` makes one.
        if b.owner.past > 0 { return a.owner == b.owner && a.part == b.part && a.bytes <= b.bytes && (a.flags == b.flags || b.flags & INT_BOUND != 0); }
        // `~c` fits where c does: goose computes it at the type (spec 3.1).
        if v.known && v.complemented && a.flags & INT_UNSIGNED == 0 {
            let c = ~v.bits;
            if (c as! i64) < 0 && b.flags & INT_UNSIGNED != 0 { return false; }
            return integer_fits(c, target);
        }
        if v.known {
            if a.flags & INT_UNSIGNED == 0 && (v.bits as! i64) < 0 && b.flags & INT_UNSIGNED != 0 { return false; }
            if a.flags & INT_UNSIGNED != 0 && v.bits > 9223372036854775807 && b.flags & INT_UNSIGNED == 0 { return false; }
            return integer_fits(v.bits, target);
        }
        return (a.flags & INT_UNSIGNED == b.flags & INT_UNSIGNED && a.bytes <= b.bytes) || (a.flags & INT_UNSIGNED != 0 && b.flags & INT_UNSIGNED == 0 && a.bytes < b.bytes);
    }
    if a.kind == T_FLOAT && b.kind == T_FLOAT { return a.bytes <= b.bytes || v.known; }
    // Every integer type becomes either float type implicitly (spec 6.3).
    if a.kind == T_INTEGER && b.kind == T_FLOAT { return true; }
    if (a.kind == T_ARRAY || a.kind == T_SLICE) && (b.kind == T_ARRAY || b.kind == T_SLICE) && a.element == b.element {
        if b.kind == T_SLICE { return !v.readonly || b.flags & 1 != 0; }
        if b.flags == 0 { return a.kind == T_ARRAY && a.flags == 0 && a.count == b.count; }
        return true;
    }
    return false;
}
// What a parameter of a type refers to, given an argument: a reference to
// a slice or reference variable refers to that variable, its slot (spec
// 3.8), not to what it views, and a reference to such a slot passed on
// refers to the same slot; any other, what the argument refers to.
fn parameter_root(ty: TypeId, argument: Value) -> MaybeSymbol {
    let t = ctx.types[ty];
    if t.kind != T_REFERENCE || argument.place.past == 0 { return argument.root; }
    let pointee = ctx.types[the_type(t.element)].kind;
    if pointee != T_SLICE && pointee != T_REFERENCE { return argument.root; }
    let place = ctx.symbols[the_symbol(argument.place)];
    if place.ty.past > 0 && ctx.types[the_type(place.ty)].kind == T_REFERENCE { return place.root; }
    return argument.place;
}
// Whether a parameter of a type takes an argument read-only: a read-only
// value, or for a reference, a slot in read-only storage, a field or an
// element of a value reached through a read-only place, whatever the view
// the slot holds (spec 9.5).
fn argument_readonly(ty: TypeId, arg: NodeId) -> bool {
    return value_of(arg).readonly || (ctx.types[ty].kind == T_REFERENCE && ctx.types[ty].flags & 1 == 0 && slot_readonly(arg));
}
recursive fn slot_readonly(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && ctx.tokens[x.token].text == "(" && x.a.past > 0 { return slot_readonly(the_node(x.a)); }
    if x.tag == N_MEMBER && x.a.past > 0 && x.field.past > 0 {
        if ctx.fielddefs[the_field(x.field)].flags & (1 | 2 | FIELD_CONST_TYPE) != 0 { return true; }
        return decay(value_of(the_node(x.a))).readonly || slot_readonly(the_node(x.a));
    }
    if x.tag == N_INDEX && x.a.past > 0 {
        let a = decay(value_of(the_node(x.a)));
        if ctx.types[a.ty].kind == T_SLICE { return a.readonly; }
        return a.readonly || slot_readonly(the_node(x.a));
    }
    return false;
}
// The type a parameter takes an argument at: a slice or reference
// parameter not declared const takes a read-only argument too, its
// specialization then read-only (spec 9.5: parameters are generic over
// constness).
fn parameter_type(v: Value, expected: TypeId) -> TypeId {
    let t = ctx.types[expected];
    if !v.readonly || t.flags & 1 != 0 { return expected; }
    if t.kind == T_SLICE { return slice_type(the_type(t.element), true); }
    if t.kind == T_REFERENCE { return reference_type(the_type(t.element), true); }
    return expected;
}
// The named constant, or untyped float `let`, an expression reads (through
// parentheses, `-` and `~`), whose uses adapt as literals (spec 3.1, 6.3).
recursive fn named_constant(n: NodeId) -> MaybeSymbol {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && (ctx.tokens[x.token].text == "(" || ctx.tokens[x.token].text == "-" || ctx.tokens[x.token].text == "~") { return named_constant(the_node(x.a)); }
    if x.tag != N_NAME || x.symbol.past == 0 { return MaybeSymbol {}; }
    let s = ctx.symbols[the_symbol(x.symbol)];
    if !s.known || s.flags & 1 != 0 || s.decl.past == 0 || ctx.nodes[the_node(s.decl)].tag != N_BIND || ctx.nodes[the_node(s.decl)].a.past > 0 { return MaybeSymbol {}; }
    return x.symbol;
}
// A slot says what it holds (spec 9.5): a read-only view, which a read-only
// instantiation may give a writable view's type, is stored only in a slot
// of a const type, or one that is read-only itself.
fn check_slot(v: Value, slot: TypeId, slot_readonly: bool, token: TokenId) {
    let t = ctx.types[slot];
    if v.readonly && !slot_readonly && (t.kind == T_SLICE || t.kind == T_REFERENCE) && t.flags & 1 == 0 { error_at(token, "storing a read-only view in a slot of a writable type"); }
}
fn require_fit(n: NodeId, v: Value, target: TypeId) {
    if v.known && v.ty != target { let c = named_constant(n); if c.past > 0 { ctx.symbols[the_symbol(c)].adapted = true; } }
    // A string literal makes a fixed byte array of its length.
    var literal = n;
    while ctx.nodes[literal].tag == N_UNARY && ctx.tokens[ctx.nodes[literal].token].text == "(" && ctx.nodes[literal].a.past > 0 { literal = the_node(ctx.nodes[literal].a); }
    let t = ctx.types[target];
    if ctx.nodes[literal].tag == N_STRING && t.kind == T_ARRAY && t.flags == 0 && t.element == some_type(byte_type()) && v.ty != target {
        let length = ctx.tokens[ctx.nodes[literal].token].text.len;
        if length != t.count { error_at(ctx.nodes[literal].token, str("string literal of length ", length, " does not fit u8[", t.count, "]")); }
        ctx.nodes[n].target = some_type(target);
        return;
    }
    if !fits(v, target) { error_at(ctx.nodes[n].token, str("incompatible types (type ", v.ty, " kind ", ctx.types[v.ty].kind, " width ", ctx.types[v.ty].bytes, " -> ", target, " kind ", ctx.types[target].kind, " width ", ctx.types[target].bytes, ")")); }
    literal_within(n, v, target);
    ctx.nodes[n].target = some_type(target);
}
// A literal that builds a limited array of a static capacity, or a variable
// one of a u8 or u16 length, must fit it (spec 3.3, 4.2): an array or fill
// literal's count, a string literal's length. Other values are checked as
// the program runs.
recursive fn literal_within(n: NodeId, v: Value, target: TypeId) {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && ctx.tokens[x.token].text == "(" && x.a.past > 0 { literal_within(the_node(x.a), v, target); return; }
    let limit = array_limit(target);
    if limit < 0 || v.ty == target { return; }
    var count = -1;
    if (x.tag == N_ARRAY || x.tag == N_FILL) && ctx.types[v.ty].kind == T_ARRAY && ctx.types[v.ty].flags == 0 { count = ctx.types[v.ty].count; }
    else if x.tag == N_STRING { count = ctx.tokens[x.token].text.len; }
    if count <= limit { return; }
    let what = if x.tag == N_FILL { "a fill count of " } else if x.tag == N_STRING { "a string literal of length " } else { "an array literal of length " };
    let room = if limited(target) { "the capacity of the limited array, " } else { "the range of the array's length field, " };
    error_at(x.token, str(what, count, " exceeds ", room, limit));
}
// The operands are operand_of's.
fn merge_numeric(a: Value, b: Value, token: TokenId) -> TypeId {
    if !numeric(a.ty) || !numeric(b.ty) { error_at(token, "numeric operands required"); }
    if a.ty == b.ty { return a.ty; }
    // An integer becomes a float implicitly (spec 6.3).
    let af = ctx.types[a.ty].kind == T_FLOAT; let bf = ctx.types[b.ty].kind == T_FLOAT;
    if af != bf { return if af { a.ty } else { b.ty }; }
    if a.known && !b.known { if !fits(a, b.ty) { error_at(token, "constant operand does not fit the other operand's type"); } return b.ty; }
    if b.known && !a.known { if !fits(b, a.ty) { error_at(token, "constant operand does not fit the other operand's type"); } return a.ty; }
    if fits(a, b.ty) { return b.ty; }
    if fits(b, a.ty) { return a.ty; }
    error_at(token, "numeric operands require an explicit conversion"); return void_type();
}
recursive fn clone_tree(n: NodeId) -> NodeId {
    let original = ctx.nodes[n];
    let id = node(original.tag, original.token);
    ctx.nodes[id] = original; ctx.nodes[id].first = MaybeEdge {}; ctx.nodes[id].last = MaybeEdge {};
    // Only syntax edges are cloned. Tokens and namespace IDs are immutable.
    ctx.nodes[id].a = clone_part(original.a);
    ctx.nodes[id].b = clone_part(original.b);
    ctx.nodes[id].c = clone_part(original.c);
    var e = original.first.past;
    while e > 0 { child(id, clone_tree(ctx.edges[e - 1].value)); e = ctx.edges[e - 1].next.past; }
    return id;
}
recursive fn clone_part(n: MaybeNode) -> MaybeNode {
    if n.past == 0 { return n; }
    return some_node(clone_tree(the_node(n)));
}
fn first_child(n: NodeId) -> MaybeNode {
    let e = ctx.nodes[n].first.past;
    if e == 0 { return MaybeNode {}; }
    return some_node(ctx.edges[e - 1].value);
}
fn second_child(n: NodeId) -> NodeId {
    return ctx.edges[the_edge(ctx.edges[the_edge(ctx.nodes[n].first)].next)].value;
}
fn child_count(n: NodeId) -> i64 {
    var count = 0; var e = ctx.nodes[n].first.past;
    while e > 0 { count++; e = ctx.edges[e - 1].next.past; }
    return count;
}

recursive fn check_expression(n: NodeId, scope: ScopeId, expected: MaybeType) -> Value {
    if ctx.nodes[n].checked { return value_of(n); }
    let x = ctx.nodes[n];
    let tag = x.tag;
    var v = Value {};
    if tag == N_INT { v.ty = default_integer(); v.known = true; v.bits = ctx.tokens[x.token].integer; if v.bits > 9223372036854775807 { v.ty = integer_type(8, true); } }
    else if tag == N_FLOAT { v.ty = float_type(8); v.known = true; }
    else if tag == N_BOOL { v.ty = boolean_type(); v.known = true; if ctx.tokens[x.token].text == "true" { v.bits = 1; } }
    else if tag == N_STRING { v.ty = slice_type(byte_type(), true); v.readonly = true; }
    else if tag == N_NAME {
        let found = lookup(n, scope, 2);
        // A function value is called, or passed to a call that takes one
        // (spec 7.6): naming it otherwise does nothing.
        if found.past > 0 && is_funval_symbol(the_symbol(found)) { error_at(x.token, str(ctx.tokens[x.token].text, " is a function value: it is only called, or passed as a call's function value argument (§7.6)")); }
        if found.past == 0 {
            // An enum's name, whose variants are values (spec 3.5).
            let ty = lookup(n, scope, 1).past;
            if ty > 0 && ctx.symbols[ty - 1].decl.past > 0 && ctx.nodes[the_node(ctx.symbols[ty - 1].decl)].tag == N_ENUM { error_at(x.token, "not supported by goose-goose yet: enum type checking"); }
            error_at(x.token, str("unknown variable '", ctx.tokens[x.token].text, "'"));
        }
        let s = the_symbol(found);
        if ctx.symbols[s].state != 2 { error_at(x.token, "variable read before initialization"); }
        if ctx.symbols[s].uninit && !ctx.symbols[s].assigned && !now.da_assigning { error_at(x.token, str("variable ", ctx.tokens[x.token].text, " may be used before it is assigned")); }
        now.da_assigning = false;
        ctx.nodes[n].symbol = found;
        v.ty = symbol_type(s); v.place = found; v.root = found;
        v.held = ctx.symbols[s].held;
        v.fields = ctx.symbols[s].fields;
        if ctx.types[v.ty].kind == T_REFERENCE || ctx.types[v.ty].kind == T_SLICE { v.root = ctx.symbols[s].root; }
        // A reference to a slice variable's slot reads what that variable
        // views; a store through it writes the slot (check_assignment).
        if ctx.types[v.ty].kind == T_REFERENCE && v.root.past > 0 && ctx.symbols[the_symbol(v.root)].ty == ctx.types[v.ty].element && v.root != found && (ctx.types[the_type(ctx.types[v.ty].element)].kind == T_SLICE || ctx.types[the_type(ctx.types[v.ty].element)].kind == T_REFERENCE) { v.root = ctx.symbols[the_symbol(v.root)].root; }
        v.readonly = ctx.symbols[s].readonly || ctx.symbols[s].flags & 2 != 0 || (ctx.types[v.ty].kind == T_SLICE && ctx.types[v.ty].flags & 1 != 0) || (ctx.types[v.ty].kind == T_REFERENCE && ctx.types[v.ty].flags & 1 != 0);
        v.growshrink = ctx.symbols[s].growshrink;
        v.inexact = ctx.symbols[s].inexact;
        v.known = false; v.bits = ctx.symbols[s].bits;
        // A named constant, a `let` or `const` global of no written type and
        // an integer constant's value, adapts as its value would; so does an
        // untyped float `let`, local or global (spec 3.1, 6.3).
        let decl = ctx.symbols[s].decl;
        if ctx.symbols[s].known && ctx.symbols[s].flags & 1 == 0 && decl.past > 0 && ctx.nodes[the_node(decl)].tag == N_BIND && ctx.nodes[the_node(decl)].a.past == 0 {
            if (ctx.symbols[s].scope == 0 && ctx.types[v.ty].kind == T_INTEGER) || ctx.types[v.ty].kind == T_FLOAT { v.known = true; }
        }
    } else if tag == N_UNARY {
        let op = ctx.tokens[x.token].text;
        let operand = check_expression(the_node(x.a), scope, if op == "(" { expected } else { MaybeType {} });
        if op == "&" {
            if operand.place.past == 0 { error_at(x.token, "cannot take a reference to a temporary"); }
            let c = named_constant(the_node(x.a));
            if c.past > 0 && !operand.readonly { ctx.symbols[the_symbol(c)].written = some_token(x.token); }
            v = operand; v.ty = reference_type(decay(operand).ty, operand.readonly);
        } else {
            v = decay(operand);
            if op == "!" { if v.ty != boolean_type() { error_at(x.token, "boolean operand required"); } if v.known { v.bits = 0; if operand.bits == 0 { v.bits = 1; } } }
            else if op == "-" || op == "~" {
                if !numeric(v.ty) { error_at(x.token, "numeric operand required"); }
                v.ty = plain_type(v.ty);
                if op == "-" && ctx.types[v.ty].kind == T_INTEGER && ctx.types[v.ty].flags & 2 != 0 && v.bits != 9223372036854775808 { error_at(x.token, "cannot negate an unsigned value"); }
                if v.known && ctx.types[v.ty].kind == T_INTEGER { if op == "-" { v.bits = 0 - v.bits; v.ty = default_integer(); v.complemented = false; } else { v.bits = ~v.bits; v.complemented = !v.complemented; } }
                v.place = MaybeSymbol {};
            }
        }
    } else if tag == N_BINARY {
        let op = ctx.tokens[x.token].text;
        // An arithmetic operation's integer destination is its left operand's
        // too, and the left's type the right's: a literal shifted there
        // adapts as a literal does (spec 3.1).
        let arithmetic = op == "+" || op == "-" || op == "*" || op == "/" || op == "%" || op == "&" || op == "|" || op == "^" || op == "<<" || op == ">>";
        let down = if arithmetic && expected.past > 0 && ctx.types[the_type(expected)].kind == T_INTEGER { expected } else { MaybeType {} };
        let a = operand_of(check_expression(the_node(x.a), scope, down));
        // An if of constants on the right is wanted at the left's type.
        let right = the_node(x.b);
        let comparison = op == "==" || op == "!=" || op == "<" || op == "<=" || op == ">" || op == ">=";
        let wanted = if (constant_choice(right) || ((arithmetic || comparison) && op != "<<" && op != ">>")) && numeric(a.ty) { some_type(a.ty) } else { MaybeType {} };
        // The right of && and || may not run (spec 4.4).
        let short = op == "&&" || op == "||";
        let before_right = if short { da_save() } else { -1 };
        let b = operand_of(check_expression(right, scope, wanted));
        if short { da_join(before_right); da_pop(before_right); }
        if op == "&&" || op == "||" { require_fit(the_node(x.a), a, boolean_type()); require_fit(the_node(x.b), b, boolean_type()); v.ty = boolean_type(); }
        else if op == "==" || op == "!=" {
            if numeric(a.ty) && numeric(b.ty) { let common = merge_numeric(a, b, x.token); require_fit(the_node(x.a), a, common); require_fit(the_node(x.b), b, common); }
            else if a.ty != b.ty && !(element_type(a.ty).past > 0 && element_type(a.ty) == element_type(b.ty)) { error_at(x.token, "equality operands have different types"); }
            // goose's C compares no struct with a resizable tail (its codegen:
            // "comparing resizable structs is unsupported").
            if framed(a.ty) || holds_framed(a.ty) { error_at(x.token, "not supported by goose-goose yet: comparing structs with a resizable tail, which goose's C does not compare either"); }
            v.ty = boolean_type();
        } else {
            var common = a.ty;
            if op != "<<" && op != ">>" { common = merge_numeric(a, b, x.token); }
            else if ctx.types[a.ty].kind != T_INTEGER || ctx.types[b.ty].kind != T_INTEGER { error_at(x.token, "integer shift operands required"); }
            else if a.known && !b.known && expected.past > 0 && ctx.types[the_type(expected)].kind == T_INTEGER && fits(a, the_type(expected)) { common = the_type(expected); }
            // A float whose float-ness is a literal's beside an integer adapts
            // to the float type it is wanted at (spec 6.3).
            let literal_float = (a.known && ctx.types[a.ty].kind == T_FLOAT && ctx.types[b.ty].kind == T_INTEGER) || (b.known && ctx.types[b.ty].kind == T_FLOAT && ctx.types[a.ty].kind == T_INTEGER);
            if literal_float && expected.past > 0 && ctx.types[the_type(expected)].kind == T_FLOAT && op != "<" && op != "<=" && op != ">" && op != ">=" { common = the_type(expected); }
            require_fit(the_node(x.a), a, common);
            if op != "<<" && op != ">>" { require_fit(the_node(x.b), b, common); }
            v.ty = common;
            // Literals' arithmetic is literal-like (spec 6.3): it adapts.
            if ctx.types[common].kind == T_FLOAT && a.known && b.known { v.known = true; }
            // So is a constant integer expression's, folded where its value
            // is exact (spec 3.1).
            if a.known && b.known && ctx.types[a.ty].kind == T_INTEGER && ctx.types[b.ty].kind == T_INTEGER && !a.complemented && !b.complemented { v = folded(op, a, b, v); }
            if op == "<" || op == "<=" || op == ">" || op == ">=" { v.ty = boolean_type(); v.known = false; }
        }
    } else if tag == N_CAST {
        let a = decay(check_expression(the_node(x.a), scope, MaybeType {})); v.ty = resolve_type(the_node(x.b), scope);
        if !numeric(a.ty) || !numeric(v.ty) { error_at(x.token, "casts require numeric types"); }
        if is_index(v.ty) {
            if ctx.types[a.ty].kind != T_INTEGER || x.flags & 1 != 0 { error_at(x.token, "an index type takes an integer, checked"); }
            if ctx.symbols[the_symbol(ctx.types[v.ty].owner)].state != 2 { error_at(x.token, "index conversion reads an uninitialized global"); }
        } else { v.known = a.known; v.bits = a.bits; }
    } else if tag == N_MEMBER {
        // A const for's accessor (spec 6.5) is of its struct alone.
        let accessor_owner = if x.flags & MEMBER_ACCESSOR != 0 { x.target } else { MaybeType {} };
        if accessor_owner.past > 0 { ctx.nodes[n].target = MaybeType {}; }
        let a = decay(check_expression(the_node(x.a), scope, MaybeType {}));
        if accessor_owner.past > 0 && a.ty != the_type(accessor_owner) { error_at(x.token, str("const for accessor belongs to ", rendered_name(the_type(accessor_owner)), ", not ", rendered_name(a.ty))); }
        if element_type(a.ty).past > 0 && (ctx.tokens[x.token].text == "len" || ctx.tokens[x.token].text == "cap") {
            if ctx.tokens[x.token].text == "cap" && (ctx.types[a.ty].kind != T_ARRAY || ctx.types[a.ty].flags != 2) { error_at(x.token, "capacity exists only on limited arrays"); }
            v.ty = default_integer();
        } else {
            if ctx.types[a.ty].kind != T_STRUCT { error_at(x.token, "member access requires a struct"); }
            let found = find_field(a.ty, x.token);
            if found.past == 0 { error_at(x.token, "unknown field"); }
            let f = the_field(found);
            ctx.nodes[n].field = found; v.ty = ctx.fielddefs[f].ty; v.root = a.root; v.place = a.place; v.readonly = a.readonly || ctx.fielddefs[f].flags & (2 | FIELD_CONST_TYPE) != 0;
            v.held = a.held;
            // A part of what a merged reference names may be in any of them.
            v.inexact = a.inexact;
            v.growshrink = a.growshrink;
            // A holder read out of a struct whose tail is a grow-shrink array
            // may view it, as far as the types tell (spec 5.2).
            if framed(a.ty) && contains_view(v.ty) && grow_shrink_tail_viewed(v.ty, a.ty) { v.growshrink = true; }
            var initializer = a.fields.past;
            while initializer > 0 {
                let field = ctx.edges[initializer - 1].value;
                if ctx.nodes[field].field == found {
                    let stored = value_of(the_node(ctx.nodes[field].a));
                    v.fields = stored.fields;
                    if ctx.types[v.ty].kind == T_REFERENCE || ctx.types[v.ty].kind == T_SLICE { v.root = stored.root; v.held = stored.held; v.growshrink = stored.growshrink; }
                    break;
                }
                initializer = ctx.edges[initializer - 1].next.past;
            }
            if ctx.types[v.ty].kind == T_REFERENCE || ctx.types[v.ty].kind == T_SLICE { if initializer == 0 { v.root = a.held; } v.readonly = ctx.types[v.ty].flags & 1 != 0; v.inexact = true; }
            if ctx.types[v.ty].kind == T_REFERENCE && v.root.past > 0 { v.held = ctx.symbols[the_symbol(v.root)].held; v.fields = ctx.symbols[the_symbol(v.root)].fields; }
        }
    } else if tag == N_INDEX || tag == N_SLICE {
        let a = decay(check_expression(the_node(x.a), scope, MaybeType {})); let held = element_type(a.ty);
        if held.past == 0 { error_at(x.token, "indexing requires an array or slice"); }
        let element = the_type(held);
        if ctx.types[element].size_class != 0 { error_at(x.token, "variable-size elements require sequential iteration"); }
        if x.b.past > 0 { let b = decay(check_expression(the_node(x.b), scope, MaybeType {})); if ctx.types[b.ty].kind != T_INTEGER { error_at(x.token, "index must be an integer"); } }
        if x.c.past > 0 { let c = decay(check_expression(the_node(x.c), scope, MaybeType {})); if ctx.types[c.ty].kind != T_INTEGER { error_at(x.token, "slice bound must be an integer"); } }
        v.ty = element; v.root = a.root; v.place = a.place; v.readonly = a.readonly;
        v.held = a.held;
        v.growshrink = a.growshrink;
        v.inexact = a.inexact;
        if tag == N_INDEX && (ctx.types[element].kind == T_REFERENCE || ctx.types[element].kind == T_SLICE) { v.root = a.held; v.inexact = true; }
        if tag == N_SLICE { v.ty = slice_type(element, a.readonly); v.place = MaybeSymbol {}; }
    } else if tag == N_ARRAY || tag == N_FILL || tag == N_LIMITED { v = check_array(n, scope, expected); }
    else if tag == N_CONSTRUCT { v = check_construct(n, scope); }
    else if tag == N_CALL && x.flags & CALL_TYPED_DEFAULT != 0 { v.ty = the_type(x.ty); }
    else if tag == N_CALL {
        // Checked again (a loop's body): its arguments are, in the state
        // the earlier pass left (spec 9.2).
        ctx.nodes[n].flags &= ~(256 | 512);
        v = check_call(n, scope, expected);
        // Of several results a value takes the first (spec 7.1): the call,
        // checked, moves under a member access of its first field.
        if is_tuple(v.ty) && ctx.nodes[n].flags & CALL_RESULTS == 0 {
            let call = node(N_CALL, x.token);
            ctx.nodes[call] = ctx.nodes[n];
            var made = temporary_value(call, v, scope);
            if views_grow_shrink(made.ty, content_root(made)) { made.growshrink = true; }
            annotate(call, made); ctx.nodes[call].checked = true;
            ctx.nodes[n] = Node { tag: N_MEMBER, token: ctx.fielddefs[the_field(ctx.types[v.ty].first)].token, a: some_node(call), ns: x.ns };
            return check_expression(n, scope, expected);
        }
    }
    else if tag == N_BLOCK { v = check_block(n, scope, expected); }
    else if tag == N_IF {
        mark_condition_call(the_node(x.a));
        let c = decay(check_expression(the_node(x.a), scope, MaybeType {})); require_fit(the_node(x.a), c, boolean_type());
        // Either branch, from the state the condition leaves (spec 4.4).
        let before = da_save();
        let a = check_expression(the_node(x.b), scope, expected);
        if x.c.past == 0 { da_join(before); }
        else {
            let then_state = da_save();
            da_restore(before);
            let b = check_expression(the_node(x.c), scope, expected);
            da_join(then_state);
            v = a;
            if ctx.types[a.ty].kind == T_BOTTOM { v = b; }
            else if a.known && b.known && expected.past > 0 && numeric(the_type(expected)) && fits(a, the_type(expected)) && fits(b, the_type(expected)) {
                // Two constants take the type they are wanted at, as each
                // would alone (spec 3.1).
                v.ty = the_type(expected); require_fit(the_node(x.b), a, v.ty); require_fit(the_node(x.c), b, v.ty);
            }
            else if ctx.types[b.ty].kind != T_BOTTOM && a.ty != b.ty {
                // A constant branch adapts to the other's type.
                if a.known && !b.known && fits(a, b.ty) { v.ty = b.ty; require_fit(the_node(x.b), a, b.ty); }
                else if fits(b, a.ty) { require_fit(the_node(x.c), b, a.ty); }
                else if fits(a, b.ty) { v.ty = b.ty; require_fit(the_node(x.b), a, b.ty); }
                // Arrays of other lengths, each fitting where the value goes.
                else if expected.past > 0 && element_type(a.ty).past > 0 && fits(a, the_type(expected)) && fits(b, the_type(expected)) { v.ty = the_type(expected); require_fit(the_node(x.b), a, v.ty); require_fit(the_node(x.c), b, v.ty); }
                else { error_at(x.token, "branches have incompatible types"); }
            }
            if root_depth(b.root) > root_depth(v.root) { v.root = b.root; }
            if root_depth(b.held) > root_depth(v.held) { v.held = b.held; }
            if b.fields != v.fields { v.fields = MaybeEdge {}; }
            v.readonly = a.readonly || b.readonly;
            v.growshrink = a.growshrink || b.growshrink;
            v.inexact = a.inexact || b.inexact || a.root != b.root;
            // A branch that exits gives nothing: the other's constant stays
            // one, which adapts (spec 3.1).
            v.place = MaybeSymbol {};
            if ctx.types[a.ty].kind != T_BOTTOM && ctx.types[b.ty].kind != T_BOTTOM { v.known = false; }
        }
        da_pop(before);
    } else if tag == N_EARLY && x.a.past > 0 && ctx.nodes[the_node(x.a)].a.past > 0 && !leaves_block(the_node(x.a)) {
        // A `block` with a value that no break leaves gives its value, as
        // the plain block it then is (spec 6.4).
        ctx.nodes[n] = ctx.nodes[the_node(x.a)];
        return check_expression(n, scope, expected);
    } else if tag == N_WHILE || tag == N_FOR || tag == N_LOOP || tag == N_EARLY { v = check_loop(n, scope); }
    else if tag == N_RETURN {
        if now.checking_function.past == 0 { error_at(x.token, "return outside a function"); }
        if x.a.past > 0 { error_at(x.token, "not supported by goose-goose yet: long-distance returns"); }
        var spec = the_spec(now.checking_function);
        // A return in a block leaves the named function it is written in
        // (spec 7.6): its value is that function's result.
        let from_block = ctx.specializations[spec].instance;
        if from_block {
            let target = ctx.specializations[spec].funval_target;
            if target.past == 0 { error_at(x.token, "return outside a function: a block in a global's initializer"); }
            spec = the_spec(target);
        }
        // Several values are the results' struct, built from them in order;
        // one call gives all of its results (spec 7.1).
        if child_count(n) > 1 { several_results(n, spec, scope); }
        else if x.first.past > 0 {
            // A call returned evaluates nothing after it, as a call
            // statement does: it may shrink.
            let call = results_call(the_node(first_child(n)));
            if call.past > 0 { ctx.nodes[the_node(call)].standalone = true; }
        }
        let expected_result = ctx.specializations[spec].result;
        let e = first_child(n);
        var result = Value {};
        if e.past > 0 {
            result = check_expression(the_node(e), scope, expected_result);
            mark_received(the_node(e));
            if expected_result.past > 0 && is_tuple(decay(result).ty) && is_tuple(the_type(expected_result)) && decay(result).ty != the_type(expected_result) && tuple_count(decay(result).ty) == tuple_count(the_type(expected_result)) {
                result = forwarded_results(the_node(e), the_type(expected_result), scope);
            }
        }
        check_return(e, result, spec, x.token);
        if from_block { funval_return(n, result, spec, x.token); }
        da_return(spec);
        v.ty = bottom_type();
    } else if tag == N_BREAK || tag == N_CONTINUE {
        if now.loop_depth == 0 { error_at(x.token, "loop exit outside a loop or block"); }
        if x.first.past > 0 { error_at(x.token, "not supported by goose-goose yet: value-producing break"); }
        if x.tag == N_BREAK { now.break_seen = true; }
        da_exit(x.tag == N_BREAK);
        v.ty = bottom_type();
    } else if tag == N_EXPR_STMT {
        // A call statement discards all of its results.
        results_call(the_node(x.a));
        let inner = check_expression(the_node(x.a), scope, MaybeType {}); if ctx.types[inner.ty].kind == T_BOTTOM { v = inner; }
    }
    else if tag == N_BIND { check_binding(n, scope); }
    else if tag == N_ASSIGN { check_assignment(n, scope); }
    else if tag == N_DEFER { error_at(x.token, "not supported by goose-goose yet: defer"); }
    else if tag == N_CONST_FOR {
        // Expanded where it is checked, into the block of a copy of its
        // body for each entry (expand_const_for), which is then checked.
        now.const_for_depth++;
        if now.const_for_depth == 1 { now.const_for_nodes = 0; }
        expand_const_for(n, scope);
        let expanded = check_expression(n, scope, expected);
        now.const_for_depth--;
        return expanded;
    }
    else if tag == N_CONST_IF { error_at(x.token, "not supported by goose-goose yet: const if"); }
    else if tag == N_CONST_ASSERT { error_at(x.token, "not supported by goose-goose yet: const assert"); }
    else if tag == N_MULTI_ASSIGN { error_at(x.token, "not supported by goose-goose yet: an assignment of several results"); }
    else if tag == N_MATCH { error_at(x.token, "not supported by goose-goose yet: match"); }
    else if tag == N_FUNVAL { error_at(x.token, "a block here is a function value, which is only passed as a call's last argument (§7.6)"); }
    else if tag == N_FUNCTION {
        let s = the_symbol(ctx.nodes[n].symbol);
        ctx.symbols[s].state = 2; ctx.symbols[s].capture_limit = ctx.symbols.len;
    }
    else { error_at(x.token, str("not supported by goose-goose yet: expression tag ", tag)); }
    let function_body = tag == N_BLOCK && now.checking_function.past > 0 && ctx.specializations[the_spec(now.checking_function)].body == some_node(n);
    if (tag == N_IF || tag == N_BLOCK) && !function_body && v.ty != 0 && ctx.types[v.ty].kind != T_BOTTOM {
        if expected.past > 0 && ctx.types[the_type(expected)].kind == T_REFERENCE {
            require_fit(n, v, the_type(expected)); v.ty = the_type(expected);
        } else {
            v = decay(v);
            if v.place.past > 0 && ctx.types[v.ty].size_class > 0 { error_at(x.token, "nonfixed storage is not copied implicitly by a control expression; use copy or a reference destination"); }
        }
        v.place = MaybeSymbol {};
    }
    if tag == N_ARRAY || tag == N_FILL || tag == N_CONSTRUCT || tag == N_CALL || tag == N_IF || (tag == N_BLOCK && !function_body) { v = temporary_value(n, v, scope); }
    if views_grow_shrink(v.ty, content_root(v)) { v.growshrink = true; }
    return annotate(n, v);
}
// An array or struct a constructing expression makes in no place of its
// own is a temporary, which what refers into it may not outlive.
fn temporary_value(n: NodeId, value: Value, scope: ScopeId) -> Value {
    var v = value;
    if (ctx.types[v.ty].kind != T_ARRAY && ctx.types[v.ty].kind != T_STRUCT) || v.place.past > 0 { return v; }
    let temporary_scope = scope_new(some_scope(scope), now.checking_function);
    v.root = some_symbol(add_symbol(Symbol { token: ctx.nodes[n].token, ns: MaybeToken {}, kind: 4, decl: some_node(n), scope: temporary_scope, ty: some_type(v.ty), state: 2 }));
    if ctx.nodes[n].tag != N_CALL || ctx.nodes[n].builtin == 27 { v.readonly = true; }
    return v;
}
// The call an expression is, in parentheses or not, marked to keep all of
// its results; none where it is no call.
recursive fn results_call(n: NodeId) -> MaybeNode {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && ctx.tokens[x.token].text == "(" && x.a.past > 0 { return results_call(the_node(x.a)); }
    if x.tag != N_CALL { return MaybeNode {}; }
    ctx.nodes[n].flags |= CALL_RESULTS;
    return some_node(n);
}

// `const for <B> in source { body }` (spec 6.5), expanded where it is
// checked: n becomes a block of one block for each entry of the source, a
// copy of the body in which each use of the binding is the entry, a copy of
// a constant of `[c1, c2, ...]` or of a type of `types<T1, T2, ...>`. The
// copies count against goose's limit on what an expansion generates.
fn expand_const_for(n: NodeId, scope: ScopeId) {
    let x = ctx.nodes[n];
    let source = the_node(x.b);
    let src = ctx.nodes[source];
    let name = if src.tag == N_NAME { ctx.tokens[src.token].text } else { "" };
    if name == "fields" && src.flags & 1 == 0 { expand_fields(n, scope); return; }
    // variants<E> needs an enum, which goose-goose does not check yet.
    let argument = src.first.past;
    if name == "variants" && src.flags & 1 == 0 && argument > 0 { resolve_type(ctx.edges[argument - 1].value, scope); }
    if name == "variants" { error_at(src.token, "not supported by goose-goose yet: const for over variants<...>"); }
    let types = src.tag == N_NAME && name == "types" && src.flags & 1 == 0;
    if !types && src.tag != N_ARRAY { error_at(src.token, "const for source must be fields<T>, variants<E>, types<...>, or [constants]"); }
    if child_count(n) != 1 { error_at(x.token, str("a const for over ", if types { "types<...>" } else { "[constants]" }, " takes one binding")); }
    let binder = ctx.nodes[the_node(first_child(n))].token;
    var e = src.first.past;
    while e > 0 {
        let entry = ctx.edges[e - 1].value;
        if !types {
            constant_names(entry, scope, "const for source");
            if !const_for_constant(entry, scope) { error_at(ctx.nodes[entry].token, "const for source requires a scalar or string constant"); }
        }
        e = ctx.edges[e - 1].next.past;
    }
    let body = the_node(x.c);
    ctx.nodes[n] = Node { tag: N_BLOCK, token: x.token, ns: x.ns };
    e = src.first.past;
    while e > 0 {
        let before = ctx.nodes.len;
        let copy = clone_tree(body);
        substitute_binding(copy, binder, ctx.edges[e - 1].value, types, 0);
        now.const_for_nodes += ctx.nodes.len - before;
        if now.const_for_nodes > 100000 { error_at(x.token, "const for expansion exceeds 100000 generated nodes"); }
        child(n, copy);
        e = ctx.edges[e - 1].next.past;
    }
}
// `const for <N, A> in fields<T>` and `<N, A, U>` (spec 6.5): a copy of the
// body for each field of the struct T, in order, in which N is the field's
// name, a string; A its accessor, in a member access or an initializer's
// label, of that struct alone; U the type reading the field gives.
fn expand_fields(n: NodeId, scope: ScopeId) {
    let x = ctx.nodes[n];
    let src = ctx.nodes[the_node(x.b)];
    let count = child_count(n);
    if count < 2 || count > 3 { error_at(x.token, "fields requires two or three bindings"); }
    var b = x.first.past;
    while b > 0 {
        var c = ctx.edges[b - 1].next.past;
        while c > 0 { if same_name(ctx.nodes[ctx.edges[b - 1].value].token, ctx.nodes[ctx.edges[c - 1].value].token) { error_at(ctx.nodes[ctx.edges[c - 1].value].token, str("duplicate const for binding: ", ctx.tokens[ctx.nodes[ctx.edges[c - 1].value].token].text)); } c = ctx.edges[c - 1].next.past; }
        b = ctx.edges[b - 1].next.past;
    }
    if child_count(the_node(x.b)) != 1 { error_at(src.token, "fields requires one type argument"); return; }
    let ty = resolve_type(the_node(first_child(the_node(x.b))), scope);
    if ctx.types[ty].kind != T_STRUCT || is_tuple(ty) { error_at(src.token, "fields requires a concrete struct or variant type"); }
    let first = x.first.past;
    if first == 0 { return; }
    let name_binder = ctx.nodes[ctx.edges[first - 1].value].token;
    let second = ctx.edges[first - 1].next.past;
    if second == 0 { return; }
    let accessor = ctx.nodes[ctx.edges[second - 1].value].token;
    let third = ctx.edges[second - 1].next.past;
    let read = if third > 0 { some_token(ctx.nodes[ctx.edges[third - 1].value].token) } else { MaybeToken {} };
    let body = the_node(x.c);
    ctx.nodes[n] = Node { tag: N_BLOCK, token: x.token, ns: x.ns };
    var f = ctx.types[ty].first.past;
    while f > 0 {
        let field = (f - 1) as FieldId;
        let before = ctx.nodes.len;
        let copy = clone_tree(body);
        substitute_field(copy, name_binder, accessor, read, field, ty, 0);
        now.const_for_nodes += ctx.nodes.len - before;
        if now.const_for_nodes > 100000 { error_at(x.token, "const for expansion exceeds 100000 generated nodes"); }
        child(n, copy);
        f = ctx.fielddefs[f - 1].next.past;
    }
}
// The uses of fields<T>'s bindings in a copy of the body made for a field:
// the name a string literal, the accessor the field's name, of the struct
// alone, the read type the field's type; none is a value but the name.
recursive fn substitute_field(n: NodeId, name: TokenId, accessor: TokenId, read: MaybeToken, field: FieldId, owner: TypeId, loops: i64) {
    let x = ctx.nodes[n];
    let hides = "not supported by goose-goose yet: a name in a const for's body that hides its binding";
    let field_token = ctx.fielddefs[field].token;
    let reads = read.past > 0;
    if x.tag == N_BIND {
        var e = x.first.past;
        while e > 0 {
            let t = ctx.nodes[ctx.edges[e - 1].value].token;
            if same_name(t, name) || same_name(t, accessor) || (reads && same_name(t, the_token(read))) { error_at(t, hides); }
            e = ctx.edges[e - 1].next.past;
        }
    }
    if (x.tag == N_FUNCTION || x.tag == N_PARAM || x.tag == N_GENERIC) && (same_name(x.token, name) || same_name(x.token, accessor) || (reads && same_name(x.token, the_token(read)))) { error_at(x.token, hides); }
    if x.tag == N_NAME && x.flags & 1 == 0 {
        if same_name(x.token, name) {
            ctx.nodes[n] = Node { tag: N_STRING, token: synthetic_token(TK_STRING, ctx.tokens[field_token].text, x.token, 0), ns: x.ns };
            return;
        }
        if same_name(x.token, accessor) || (reads && same_name(x.token, the_token(read))) { error_at(x.token, str("const for binding ", ctx.tokens[x.token].text, " is not a value")); }
    }
    if x.tag == N_TYPE && reads && same_name(x.token, the_token(read)) && x.first.past == 0 {
        ctx.nodes[n] = Node { tag: N_TYPE, token: x.token, ns: x.ns, flags: TYPE_RESOLVED | (x.flags & 16), ty: some_type(ctx.fielddefs[field].ty) };
        return;
    }
    if x.tag == N_CONST_FOR {
        // Its source sees these bindings, and its body, unless it binds one
        // of their names again.
        var e = x.first.past;
        while e > 0 {
            let t = ctx.nodes[ctx.edges[e - 1].value].token;
            if same_name(t, name) || same_name(t, accessor) || (reads && same_name(t, the_token(read))) { error_at(t, hides); }
            e = ctx.edges[e - 1].next.past;
        }
    }
    if x.tag == N_CALL && x.a.past > 0 && ctx.nodes[the_node(x.a)].tag == N_MEMBER && same_name(ctx.nodes[the_node(x.a)].token, accessor) { error_at(ctx.nodes[the_node(x.a)].token, "const for field accessor is not callable"); }
    if x.tag == N_MEMBER && same_name(x.token, accessor) {
        ctx.nodes[n].token = synthetic_token(TK_NAME, ctx.tokens[field_token].text, x.token, 0);
        ctx.nodes[n].flags |= MEMBER_ACCESSOR;
        ctx.nodes[n].target = some_type(owner);
    }
    if x.tag == N_INIT && x.flags & 1 != 0 && same_name(x.token, accessor) { ctx.nodes[n].token = synthetic_token(TK_NAME, ctx.tokens[field_token].text, x.token, 0); }
    if (x.tag == N_BREAK || x.tag == N_CONTINUE) && loops == 0 { error_at(x.token, str(if x.tag == N_BREAK { "break" } else { "continue" }, " cannot cross a const for expansion boundary")); }
    let inner = if x.tag == N_WHILE || x.tag == N_FOR || x.tag == N_LOOP || x.tag == N_EARLY || x.tag == N_FUNCTION { loops + 1 } else { loops };
    for sub in [x.a, x.b, x.c] { if sub.past > 0 { substitute_field(the_node(sub), name, accessor, read, field, owner, inner); } }
    var e = x.first.past;
    while e > 0 { substitute_field(ctx.edges[e - 1].value, name, accessor, read, field, owner, inner); e = ctx.edges[e - 1].next.past; }
}
// A constant a const for's list may hold (spec 6.5): a scalar or string
// literal, a named global constant, an integer constant expression.
recursive fn const_for_constant(n: NodeId, scope: ScopeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_INT || x.tag == N_FLOAT || x.tag == N_STRING || x.tag == N_BOOL { return true; }
    return const_for_integer(n, scope);
}
recursive fn const_for_integer(n: NodeId, scope: ScopeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_INT { return true; }
    if x.tag == N_NAME {
        let found = lookup(n, scope, 2).past;
        return found > 0 && ctx.symbols[found - 1].scope == 0 && ctx.symbols[found - 1].flags & 1 == 0;
    }
    let op = ctx.tokens[x.token].text;
    if x.tag == N_UNARY && x.a.past > 0 && (op == "-" || op == "~" || op == "(") { return const_for_integer(the_node(x.a), scope); }
    if x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 && op != "&&" && op != "||" && op != "==" && op != "!=" && op != "<" && op != "<=" && op != ">" && op != ">=" { return const_for_integer(the_node(x.a), scope) && const_for_integer(the_node(x.b), scope); }
    return false;
}
// The uses of a const for's binding in a copy of its body made its entry,
// in nested functions too; a name the body declares that hides it is not
// supported yet. A break or a continue may not leave the copy (loops, the
// loops and blocks around it inside the body).
recursive fn substitute_binding(n: NodeId, binder: TokenId, entry: NodeId, types: bool, loops: i64) {
    let x = ctx.nodes[n];
    let hides = "not supported by goose-goose yet: a name in a const for's body that hides its binding";
    if x.tag == N_BIND {
        var e = x.first.past;
        while e > 0 { if same_name(ctx.nodes[ctx.edges[e - 1].value].token, binder) { error_at(ctx.nodes[ctx.edges[e - 1].value].token, hides); } e = ctx.edges[e - 1].next.past; }
    }
    if (x.tag == N_FUNCTION || x.tag == N_PARAM || x.tag == N_GENERIC) && same_name(x.token, binder) { error_at(x.token, hides); }
    if x.tag == N_FOR {
        if x.a.past > 0 && same_name(ctx.nodes[the_node(x.a)].token, binder) { error_at(x.token, hides); }
        let counter = x.first.past;
        if counter > 0 && same_name(ctx.nodes[ctx.edges[counter - 1].value].token, binder) { error_at(x.token, hides); }
    }
    if x.tag == N_CONST_FOR {
        // Its source sees this binding; its body, unless it binds the name.
        if x.b.past > 0 { substitute_binding(the_node(x.b), binder, entry, types, loops); }
        var bound = false;
        var e = x.first.past;
        while e > 0 { if same_name(ctx.nodes[ctx.edges[e - 1].value].token, binder) { bound = true; } e = ctx.edges[e - 1].next.past; }
        if !bound && x.c.past > 0 { substitute_binding(the_node(x.c), binder, entry, types, loops); }
        return;
    }
    if x.flags & 1 == 0 && same_name(x.token, binder) && ((!types && x.tag == N_NAME) || (types && x.tag == N_TYPE)) {
        let made = clone_tree(entry);
        ctx.nodes[n] = ctx.nodes[made];
        // A type keeps the qualifiers written on its binding's use.
        if types { ctx.nodes[n].flags |= x.flags & (16 | TYPE_LINEAR); }
        return;
    }
    if (x.tag == N_BREAK || x.tag == N_CONTINUE) && loops == 0 { error_at(x.token, str(if x.tag == N_BREAK { "break" } else { "continue" }, " cannot cross a const for expansion boundary")); }
    let inner = if x.tag == N_WHILE || x.tag == N_FOR || x.tag == N_LOOP || x.tag == N_EARLY || x.tag == N_FUNCTION { loops + 1 } else { loops };
    for sub in [x.a, x.b, x.c] { if sub.past > 0 { substitute_binding(the_node(sub), binder, entry, types, inner); } }
    var e = x.first.past;
    while e > 0 { substitute_binding(ctx.edges[e - 1].value, binder, entry, types, inner); e = ctx.edges[e - 1].next.past; }
}
// A constant integer operation's value, as goose folds it (spec 3.1): the
// operation at i64, or at u64 where an operand is one, wrapping, a shift's
// count masked; a division by zero, or of i64's minimum by -1, is left to
// run time.
fn folded(op: const u8[:], a: Value, b: Value, computed: Value) -> Value {
    var v = computed;
    let unsigned = ctx.types[a.ty].flags & INT_UNSIGNED != 0 || ctx.types[b.ty].flags & INT_UNSIGNED != 0;
    let x = a.bits; let y = b.bits;
    let sx = x as! i64; let sy = y as! i64;
    var r: u64 = 0;
    if op == "+" { r = x + y; } else if op == "-" { r = x - y; } else if op == "*" { r = x * y; }
    else if op == "&" { r = x & y; } else if op == "|" { r = x | y; } else if op == "^" { r = x ^ y; }
    else if op == "<<" { r = x << (y & 63); }
    else if op == ">>" { r = if unsigned { x >> (y & 63) } else { (sx >> (y & 63)) as! u64 }; }
    else if op == "/" || op == "%" {
        if y == 0 { return v; }
        if unsigned { r = if op == "/" { x / y } else { x % y }; }
        else if sy == -1 { if op == "/" { if sx == -9223372036854775807 - 1 { return v; } r = (0 - sx) as! u64; } else { r = 0; } }
        else if op == "/" { r = (sx / sy) as! u64; }
        else { var m = sx % sy; if m < 0 { m += if sy < 0 { 0 - sy } else { sy }; } r = m as! u64; }
    }
    else { return v; }
    v.known = true; v.bits = r; v.ty = if unsigned { integer_type(8, true) } else { default_integer() };
    return v;
}
// An if (in parentheses or not) whose value an operand is.
recursive fn constant_choice(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && ctx.tokens[x.token].text == "(" && x.a.past > 0 { return constant_choice(the_node(x.a)); }
    return x.tag == N_IF && x.c.past > 0;
}
recursive fn check_array(n: NodeId, scope: ScopeId, expected: MaybeType) -> Value {
    let x = ctx.nodes[n];
    var element = MaybeType {};
    if expected.past > 0 { element = element_type(the_type(expected)); }
    var count = 0;
    var root = MaybeSymbol {};
    if x.tag == N_LIMITED {
        if element.past == 0 { error_at(x.token, "limited literal needs an element type"); }
        require_fit(the_node(x.a), decay(check_expression(the_node(x.a), scope, MaybeType {})), default_integer());
        return Value { ty: the_type(array_type(the_type(element), 2, -1)) };
    }
    if x.tag == N_FILL {
        let a = decay(check_expression(the_node(x.a), scope, element));
        if element.past == 0 { element = some_type(a.ty); } else { require_fit(the_node(x.a), a, the_type(element)); }
        constant_names(the_node(x.b), scope, "fill count");
        count = constant_integer(the_node(x.b)) as i64; root = a.root;
    } else {
        var e = x.first.past;
        while e > 0 {
            let item = ctx.edges[e - 1].value; let a = decay(check_expression(item, scope, element));
            if element.past == 0 { element = some_type(a.ty); } else { require_fit(item, a, the_type(element)); }
            let stored = received(a, the_type(element));
            check_stored_view(stored, ctx.nodes[item].token);
            root = innermost(root, content_root(stored));
            count++; e = ctx.edges[e - 1].next.past;
        }
    }
    if element.past == 0 { error_at(x.token, "empty array needs an element type"); }
    // A literal of variable-size elements is a T[] (spec 4.2), walked in
    // sequence.
    if ctx.types[the_type(element)].size_class > 0 { error_at(x.token, "not supported by goose-goose yet: arrays of variable-size elements, which are walked in sequence"); }
    let ty = array_type(the_type(element), 0, count);
    if ty.past == 0 { error_at(x.token, "invalid array element type"); }
    return Value { ty: the_type(ty), held: root };
}
// The struct type a literal names.
recursive fn construct_type(n: NodeId, scope: ScopeId) -> TypeId {
    let name = the_node(ctx.nodes[n].a);
    if ctx.nodes[name].tag != N_NAME { error_at(ctx.nodes[name].token, "not supported by goose-goose yet: variant constructors"); }
    if lookup(name, scope, 1).past == 0 { error_at(ctx.nodes[name].token, "unknown constructor"); }
    let type_name = node(N_TYPE, ctx.nodes[name].token);
    ctx.nodes[type_name].ns = ctx.nodes[name].ns; ctx.nodes[type_name].flags = ctx.nodes[name].flags;
    ctx.nodes[type_name].first = ctx.nodes[name].first;
    let ty = resolve_type(type_name, scope);
    if ctx.types[ty].kind != T_STRUCT { error_at(ctx.nodes[n].token, "constructor needs a struct type"); }
    return ty;
}
// A token the checker makes, at another's place: a literal's spelling and
// value.
fn synthetic_token(kind: i64, text: const u8[:], at: TokenId, integer: u64) -> TokenId {
    let t = ctx.tokens[at];
    ctx.tokens.push(Token { kind: kind, text: text, file: t.file, offset: t.offset, line: t.line, column: t.column, integer: integer });
    return (ctx.tokens.len - 1) as TokenId;
}
// Whether a type declares a field default anywhere in it, which
// default<T>() and a literal's `..` apply (spec 4.2).
recursive fn declares_defaults(ty: TypeId) -> bool {
    let t = ctx.types[ty];
    if t.kind == T_ARRAY && t.flags == 0 { return declares_defaults(the_type(t.element)); }
    if t.kind != T_STRUCT { return false; }
    var f = t.first.past;
    while f > 0 { if ctx.fielddefs[f - 1].initializer.past > 0 || declares_defaults(ctx.fielddefs[f - 1].ty) { return true; } f = ctx.fielddefs[f - 1].next.past; }
    return false;
}
// Whether a type has a default value: none holds a reference without a
// declared default (spec 4.2).
recursive fn has_default_value(ty: TypeId) -> bool {
    let t = ctx.types[ty];
    if t.kind == T_REFERENCE { return false; }
    if t.kind == T_ARRAY && t.flags == 0 { return has_default_value(the_type(t.element)); }
    if t.kind == T_STRUCT {
        var f = t.first.past;
        while f > 0 { if ctx.fielddefs[f - 1].initializer.past == 0 && !has_default_value(ctx.fielddefs[f - 1].ty) { return false; } f = ctx.fielddefs[f - 1].next.past; }
    }
    return true;
}
// The default value of a type (spec 4.2), as an expression of the forms the
// rest of the compiler already knows: 0, 0.0 or false; a fill of a fixed
// array; a struct literal of its fields' declared defaults and default
// values (one of no fields written, `..`, of the type itself); the empty
// array; a slice zeroed, as default<T>() zeroes. A reference has none, nor
// an index (zero need not name an element of its array).
recursive fn default_value_node(ty: TypeId, at: TokenId) -> NodeId {
    let t = ctx.types[ty];
    if t.kind == T_INTEGER {
        if is_index(ty) { error_at(at, "cannot zero-fill an index type"); }
        return node(N_INT, synthetic_token(TK_INT, "0", at, 0));
    }
    if t.kind == T_FLOAT { return node(N_FLOAT, synthetic_token(TK_FLOAT, "0.0", at, 0)); }
    if t.kind == T_BOOL { return node(N_BOOL, synthetic_token(TK_NAME, "false", at, 0)); }
    if t.kind == T_STRUCT {
        let n = node(N_CONSTRUCT, at);
        ctx.nodes[n].flags = CONSTRUCT_REST | CONSTRUCT_TYPED; ctx.nodes[n].ty = some_type(ty);
        return n;
    }
    if t.kind == T_ARRAY && t.flags == 0 {
        let n = node(N_FILL, at);
        ctx.nodes[n].a = some_node(default_value_node(the_type(t.element), at));
        ctx.nodes[n].b = some_node(node(N_INT, synthetic_token(TK_INT, "0", at, t.count as u64)));
        return n;
    }
    // An array of no fixed length is empty (spec 4.2).
    if t.kind == T_ARRAY && t.flags >= 1 { return node(N_ARRAY, at); }
    if t.kind == T_SLICE {
        let n = node(N_CALL, at);
        ctx.nodes[n].a = some_node(node(N_NAME, at));
        ctx.nodes[n].builtin = 27; ctx.nodes[n].flags = CALL_TYPED_DEFAULT; ctx.nodes[n].ty = some_type(ty);
        return n;
    }
    if t.kind == T_REFERENCE { error_at(at, "a reference has no default value"); }
    error_at(at, "not supported by goose-goose yet: the default value of this type");
    return node(N_INT, at);
}
recursive fn check_construct(n: NodeId, scope: ScopeId) -> Value {
    if ctx.nodes[n].flags & CONSTRUCT_FRAGMENT != 0 { error_at(ctx.nodes[n].token, "not supported by goose-goose yet: const for and const if among a struct literal's initializers"); }
    let rest = ctx.nodes[n].flags & CONSTRUCT_REST != 0;
    let ty = if ctx.nodes[n].flags & CONSTRUCT_TYPED != 0 { the_type(ctx.nodes[n].ty) } else { construct_type(n, scope) };
    var f = ctx.types[ty].first.past; var e = ctx.nodes[n].first.past;
    let written_first = e;
    // Named initializers are taken by name, in any order (spec 4.2); each
    // added initializer's bits are its place in the source, 0 for a default.
    let named = e > 0 && ctx.nodes[ctx.edges[e - 1].value].flags == 1;
    ctx.nodes[n].first = MaybeEdge {}; ctx.nodes[n].last = MaybeEdge {};
    var root = MaybeSymbol {};
    while f > 0 {
        let field = ctx.fielddefs[f - 1];
        var init = MaybeNode {};
        var written_at: u64 = 0;
        if named {
            var w = written_first;
            var k: u64 = 1;
            while w > 0 {
                let written = ctx.edges[w - 1].value;
                if ctx.nodes[written].field.past == 0 && same_name(ctx.nodes[written].token, field.token) { init = ctx.nodes[written].a; ctx.nodes[written].field.past = f; written_at = k; break; }
                k++; w = ctx.edges[w - 1].next.past;
            }
        } else if e > 0 {
            let written = ctx.edges[e - 1].value;
            init = ctx.nodes[written].a; ctx.nodes[written].field.past = f; e = ctx.edges[e - 1].next.past;
        }
        var init_scope = scope;
        var defaulted = false;
        if init.past == 0 {
            if field.initializer.past > 0 {
                init = clone_part(field.initializer);
                init_scope = ctx.types[ty].scope;
                defaulted = true;
            } else if rest {
                // `..`: the field's type's default value (spec 4.2).
                if !has_default_value(field.ty) { error_at(ctx.nodes[n].token, str("field '", ctx.tokens[field.token].text, "' has no default value: its type holds a reference")); }
                init = some_node(default_value_node(field.ty, field.token));
            } else { error_at(ctx.nodes[n].token, str("missing field '", ctx.tokens[field.token].text, "'")); }
        }
        let added = node(N_INIT, field.token); ctx.nodes[added].a = init; ctx.nodes[added].field.past = f; ctx.nodes[added].bits = written_at; child(n, added);
        let value = the_node(init);
        // A declared default may not lead to a construction that takes it
        // again (spec 3.2).
        if defaulted && ctx.fielddefs[f - 1].flags & FIELD_EXPANDING != 0 { error_at(ctx.nodes[n].token, str("the default of field ", ctx.tokens[field.token].text, " leads to this construction, which takes it again")); }
        if defaulted { ctx.fielddefs[f - 1].flags |= FIELD_EXPANDING; }
        let v = check_expression(value, init_scope, some_type(field.ty)); require_fit(value, v, field.ty);
        // A result that is not fixed-size is a fresh value or a local of
        // the function's own, as one returned alone is (check_return).
        let place = v.place.past;
        if is_tuple(ty) && stacked(field.ty) && place > 0 && !(ctx.scopes[ctx.symbols[place - 1].scope].function == now.checking_function && ctx.types[symbol_type((place - 1) as SymbolId)].kind != T_REFERENCE) { error_at(ctx.nodes[value].token, "returning nonfixed storage by value requires an explicit copy"); }
        check_slot(v, field.ty, ctx.fielddefs[f - 1].flags & 2 != 0, ctx.nodes[value].token);
        if defaulted { ctx.fielddefs[f - 1].flags &= ~FIELD_EXPANDING; }
        let stored = received(v, field.ty);
        check_stored_view(stored, ctx.nodes[value].token);
        if contains_view(stored.ty) { root = innermost(root, content_root(stored)); }
        f = field.next.past;
    }
    if !named && e > 0 { error_at(ctx.nodes[ctx.edges[e - 1].value].token, "unknown or out-of-order field initializer"); }
    if named {
        var w = written_first;
        while w > 0 {
            let written = ctx.edges[w - 1].value;
            if ctx.nodes[written].field.past == 0 {
                let again = find_field(ty, ctx.nodes[written].token).past > 0;
                error_at(ctx.nodes[written].token, str(if again { "duplicate initializer of field '" } else { "unknown field '" }, ctx.tokens[ctx.nodes[written].token].text, "'"));
            }
            w = ctx.edges[w - 1].next.past;
        }
        check_initializer_order(n, written_first, ty);
    }
    return Value { ty: ty, held: root, fields: ctx.nodes[n].first };
}
// Named initializers written out of declaration order (spec 4.2), which are
// evaluated in declaration order all the same: every initializer of a
// reversed pair, and every default between them, is free of effects,
// runtime checks and nonlocal exits (order_free). The initializers are n's,
// in declaration order; written, the source's.
fn check_initializer_order(n: NodeId, written: EdgeEnd, ty: TypeId) {
    var worst = 0;
    var k = ctx.nodes[n].first.past;
    while k > 0 {
        // Inside a reversed span: a source place before it, or at it, later
        // than one at or after it.
        var high: u64 = 0;
        var low: u64 = 18446744073709551615;
        var seen_self = false;
        var j = ctx.nodes[n].first.past;
        while j > 0 {
            let place = ctx.nodes[ctx.edges[j - 1].value].bits;
            if j == k { seen_self = true; }
            if place > 0 {
                if !seen_self || j == k { if place > high { high = place; } }
                if seen_self { if place < low { low = place; } }
            }
            j = ctx.edges[j - 1].next.past;
        }
        if high > low {
            let item = ctx.nodes[ctx.edges[k - 1].value];
            let init = item.a;
            if init.past > 0 {
                var free = order_free(the_node(init));
                // A destination whose construction checks the value: a
                // limited array's capacity, a variable array's length range.
                let ft = ctx.fielddefs[the_field(item.field)].ty;
                // An array literal of as many elements as it holds, or
                // fewer, is not checked (`cr_context: []` in goose-crypto's
                // tls).
                let literal = ctx.nodes[the_node(init)];
                let fits = (literal.tag == N_ARRAY && child_count(the_node(init)) <= array_limit(ft)) || (literal.tag == N_FILL && literal.ty.past > 0 && ctx.types[the_type(literal.ty)].count >= 0 && ctx.types[the_type(literal.ty)].count <= array_limit(ft));
                if array_limit(ft) >= 0 && decay(value_of(the_node(init))).ty != ft && !fits { free = 1; }
                if free > worst { worst = free; }
            }
        }
        k = ctx.edges[k - 1].next.past;
    }
    if worst == 0 { return; }
    // goose's words: the first field written after one declared later.
    var later = MaybeNode {}; var earlier = MaybeNode {};
    var w = written;
    while w > 0 && later.past == 0 {
        let item = ctx.edges[w - 1].value;
        var v = written;
        while v > 0 && v != w {
            let before = ctx.edges[v - 1].value;
            if field_position(ty, ctx.nodes[before].field) > field_position(ty, ctx.nodes[item].field) { later = some_node(item); earlier = some_node(before); break; }
            v = ctx.edges[v - 1].next.past;
        }
        w = ctx.edges[w - 1].next.past;
    }
    if worst == 2 { error_at(ctx.nodes[n].token, "not supported by goose-goose yet: initializers out of declaration order around a call, which goose may prove free of effects"); }
    var supplied: u8[>..] = [];
    var a = ctx.nodes[n].first.past;
    while a > 0 {
        let item = ctx.nodes[ctx.edges[a - 1].value];
        if item.bits > 0 { if supplied.len > 0 { supplied.append(", "); } supplied.append(ctx.tokens[ctx.fielddefs[the_field(item.field)].token].text); }
        a = ctx.edges[a - 1].next.past;
    }
    let first = if later.past > 0 { ctx.tokens[ctx.nodes[the_node(later)].token].text } else { "" };
    let second = if earlier.past > 0 { ctx.tokens[ctx.nodes[the_node(earlier)].token].text } else { "" };
    error_at(ctx.nodes[n].token, str("field initializers must follow declaration order: ", first, " comes before ", second, "; reordering may cross a side effect, runtime check, or nonlocal exit; supplied fields in declaration order: ", supplied, "; fields are evaluated and constructed front-to-back"));
}
fn field_position(ty: TypeId, field: MaybeField) -> i64 {
    var k = 0;
    var f = ctx.types[ty].first.past;
    while f > 0 { if f == field.past { return k; } k++; f = ctx.fielddefs[f - 1].next.past; }
    return -1;
}
// Whether an initializer is free of effects, runtime checks and nonlocal
// exits, so that it may be evaluated before what is written before it
// (spec 4.2): 0 where it is (literals, constants, reads, the operations
// that cannot fail; goose's arithmetic is checked, even of constants, and
// so are `-` and conversions), 1 where it may not be, 2 where it calls a function,
// whose checked body goose may prove free of them, which this checker does
// not do yet.
recursive fn order_free(n: NodeId) -> i64 {
    let x = ctx.nodes[n];
    if x.tag == N_INT || x.tag == N_FLOAT || x.tag == N_STRING || x.tag == N_BOOL || x.tag == N_NULL || x.tag == N_NAME { return 0; }
    let op = ctx.tokens[x.token].text;
    if x.tag == N_MEMBER && x.a.past > 0 { return order_free(the_node(x.a)); }
    if x.tag == N_UNARY && x.a.past > 0 && (op == "(" || op == "&" || op == "!" || op == "~") { return order_free(the_node(x.a)); }
    if x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 && (op == "&" || op == "|" || op == "^" || op == "==" || op == "!=" || op == "<" || op == "<=" || op == ">" || op == ">=" || op == "&&" || op == "||") {
        let a = order_free(the_node(x.a)); let b = order_free(the_node(x.b));
        return if a > b { a } else { b };
    }
    if x.tag == N_CALL && x.builtin == 0 && x.callee.past > 0 {
        var e = x.first.past;
        while e > 0 { if order_free(ctx.edges[e - 1].value) == 1 { return 1; } e = ctx.edges[e - 1].next.past; }
        return 2;
    }
    // An array literal or a fill of values free of effects is free too (its
    // destination's checks are the caller's).
    if x.tag == N_FILL && x.a.past > 0 { return order_free(the_node(x.a)); }
    if x.tag == N_ARRAY {
        var worst = 0;
        var e = x.first.past;
        while e > 0 { let k = order_free(ctx.edges[e - 1].value); if k > worst { worst = k; } e = ctx.edges[e - 1].next.past; }
        return worst;
    }
    return 1;
}
recursive fn check_block(n: NodeId, parent: ScopeId, expected: MaybeType) -> Value {
    let scope = scope_new(some_scope(parent), now.checking_function);
    var declaration = ctx.nodes[n].first.past;
    while declaration > 0 {
        let d = ctx.edges[declaration - 1].value;
        if ctx.nodes[d].tag == N_FUNCTION { ctx.nodes[d].symbol = some_symbol(register_symbol(ctx.nodes[d].token, ctx.nodes[d].ns, 3, some_node(d), scope, 0)); }
        declaration = ctx.edges[declaration - 1].next.past;
    }
    var e = ctx.nodes[n].first.past;
    var terminated = false;
    while e > 0 {
        now.statement++;
        let wanted = expand_results(n, the_edge(MaybeEdge { e }));
        let statement = check_expression(ctx.edges[e - 1].value, scope, MaybeType {});
        if wanted != 0 { check_results_count(ctx.edges[e - 1].value, wanted); }
        if ctx.types[statement.ty].kind == T_BOTTOM { terminated = true; }
        e = ctx.edges[e - 1].next.past;
    }
    var result = Value {};
    now.statement++;
    if ctx.nodes[n].a.past > 0 { result = check_expression(the_node(ctx.nodes[n].a), scope, expected); }
    else if terminated { result.ty = bottom_type(); }
    let root = content_root(result).past;
    if contains_view(result.ty) && root > 0 && scope_contains(scope, ctx.symbols[root - 1].scope) { error_at(ctx.nodes[n].token, "block result refers to a local or temporary that has ended"); }
    return result;
}
// A statement of several names or targets, which check_block calls on each
// before checking it (spec 7.1): `let a, b = f();` and `x, y[i] = f();`
// are `let #r = f();` and a `let a = #r.r0;` or `x = #r.r0;` for each, in
// order, after it in block n; `let a, b = e1, e2;` is `let a = e1; let b
// = e2;`, each value seeing the names before it, as goose has it. The
// number of results that `#r`'s call must give, negative for targets, 0
// where the statement is neither.
fn expand_results(n: NodeId, edge: EdgeId) -> i64 {
    let s = ctx.edges[edge].value;
    let x = ctx.nodes[s];
    let multi = x.tag == N_MULTI_ASSIGN;
    if !multi && !(x.tag == N_BIND && child_count(s) > 1) { return 0; }
    let count = child_count(s);
    var after = edge;
    if !multi && (x.b.past == 0 || child_count(the_node(x.b)) > 1) {
        // As many values as names, one each, or none (a typed `var`).
        let values = if x.b.past > 0 { child_count(the_node(x.b)) } else { 0 };
        if x.b.past > 0 && values != count { error_at(x.token, str(count, " name(s) with ", values, " initializer(s)")); }
        // The statement keeps its first name and value, the others follow.
        let first_name = the_edge(x.first);
        var e = ctx.edges[first_name].next.past;
        ctx.edges[first_name].next = MaybeEdge {}; ctx.nodes[s].last = x.first;
        var v = 0 as EdgeEnd;
        if x.b.past > 0 {
            let values_node = the_node(x.b);
            let first_value = the_edge(ctx.nodes[values_node].first);
            v = ctx.edges[first_value].next.past;
            ctx.edges[first_value].next = MaybeEdge {}; ctx.nodes[values_node].last = ctx.nodes[values_node].first;
        }
        while e > 0 {
            let name = ctx.edges[e - 1].value;
            let bind = node(N_BIND, ctx.nodes[name].token);
            ctx.nodes[bind].flags = x.flags; ctx.nodes[bind].a = x.a; ctx.nodes[bind].ns = x.ns;
            child(bind, name);
            if v > 0 {
                let one = node(N_BLOCK, ctx.nodes[ctx.edges[v - 1].value].token); child(one, ctx.edges[v - 1].value); ctx.nodes[bind].b = some_node(one);
                v = ctx.edges[v - 1].next.past;
            }
            after = insert_after(n, after, bind);
            e = ctx.edges[e - 1].next.past;
        }
        return 0;
    }
    let call = if multi { the_node(x.a) } else { the_node(first_child(the_node(x.b))) };
    results_call(call);
    let at = x.token;
    let name = results_name(at);
    // The statement becomes `let #r = f();`, its targets after it.
    let bind = node(N_BIND, at);
    child(bind, node(N_NAME, name));
    let values = node(N_BLOCK, at); child(values, call); ctx.nodes[bind].b = some_node(values);
    ctx.nodes[s] = ctx.nodes[bind];
    var k = 0;
    var e = x.first.past;
    while e > 0 {
        let target = ctx.edges[e - 1].value;
        let member = node(N_MEMBER, synthetic_token(TK_NAME, own_text(str("r", k)), ctx.nodes[target].token, 0));
        ctx.nodes[member].a = some_node(node(N_NAME, name));
        var each = target;
        if multi {
            each = node(N_ASSIGN, synthetic_token(TK_PUNCT, "=", ctx.nodes[target].token, 0));
            ctx.nodes[each].a = some_node(target); ctx.nodes[each].b = some_node(member);
        } else {
            each = node(N_BIND, ctx.nodes[target].token);
            ctx.nodes[each].flags = x.flags; ctx.nodes[each].a = x.a; ctx.nodes[each].ns = x.ns;
            child(each, target);
            let one = node(N_BLOCK, at); child(one, member); ctx.nodes[each].b = some_node(one);
        }
        after = insert_after(n, after, each);
        k++; e = ctx.edges[e - 1].next.past;
    }
    return if multi { 0 - count } else { count };
}
// A statement after the edge of block n: its new edge.
fn insert_after(n: NodeId, edge: EdgeId, value: NodeId) -> EdgeId {
    ctx.edges.push(Edge { value: value, next: ctx.edges[edge].next });
    let added = ctx.edges.len as EdgeEnd;
    ctx.edges[edge].next = MaybeEdge { added };
    if ctx.nodes[n].last.past == edge + 1 { ctx.nodes[n].last = MaybeEdge { added }; }
    return (added - 1) as EdgeId;
}
// `#r`'s call, checked: as many results as names or targets (spec 7.1).
// The members of `#r` take their fields then.
fn check_results_count(bind: NodeId, wanted: i64) {
    let what = if wanted < 0 { "targets" } else { "names" };
    let count = if wanted < 0 { 0 - wanted } else { wanted };
    let init = the_node(first_child(the_node(ctx.nodes[bind].b)));
    let ty = decay(value_of(init)).ty;
    var inner = init;
    while ctx.nodes[inner].tag == N_UNARY && ctx.tokens[ctx.nodes[inner].token].text == "(" && ctx.nodes[inner].a.past > 0 { inner = the_node(ctx.nodes[inner].a); }
    let given = if is_tuple(ty) { tuple_count(ty) } else { 1 };
    if ctx.nodes[inner].tag != N_CALL { error_at(ctx.nodes[bind].token, str(count, " ", what, " need that many values")); }
    if given != count { error_at(ctx.nodes[bind].token, str(count, " ", what, " need that many values, and the call gives ", given)); }
}
recursive fn check_binding(n: NodeId, scope: ScopeId) {
    if child_count(n) != 1 { error_at(ctx.nodes[n].token, "not supported by goose-goose yet: a global binding of several names"); }
    if ctx.nodes[n].b.past > 0 && child_count(the_node(ctx.nodes[n].b)) > 1 { error_at(ctx.nodes[n].token, str("1 name(s) with ", child_count(the_node(ctx.nodes[n].b)), " initializer(s)")); }
    let name = the_node(first_child(n));
    var written = MaybeType {};
    if ctx.nodes[n].a.past > 0 { written = some_type(resolve_type(the_node(ctx.nodes[n].a), scope)); }
    if ctx.nodes[n].b.past == 0 {
        if written.past == 0 { error_at(ctx.nodes[n].token, "uninitialized variable needs a type"); }
        if scope != 0 { ctx.nodes[name].symbol = some_symbol(register_symbol(ctx.nodes[name].token, ctx.nodes[name].ns, 2, some_node(n), scope, ctx.nodes[n].flags)); }
        let declared = the_symbol(ctx.nodes[name].symbol);
        ctx.symbols[declared].ty = written;
        // Assigned on its paths before its use (spec 4.4).
        if scope != 0 { ctx.symbols[declared].state = 2; da_track(declared); }
        return;
    }
    let init = the_node(first_child(the_node(ctx.nodes[n].b)));
    let raw = check_expression(init, scope, written);
    // A local's name is visible from after its initializer on: `let x = x
    // + 1;` reads the x it hides (spec 4.4).
    if scope != 0 { ctx.nodes[name].symbol = some_symbol(register_symbol(ctx.nodes[name].token, ctx.nodes[name].ns, 2, some_node(n), scope, ctx.nodes[n].flags)); }
    let s = the_symbol(ctx.nodes[name].symbol);
    if ctx.types[raw.ty].kind == T_BOTTOM || raw.ty == 0 { error_at(ctx.nodes[init].token, "initializer has no value"); }
    // A binding of a call's several results with one not fixed-size: the
    // names that receive those are recorded as the binding's c, afresh
    // each time it is checked (c_point_results).
    if ctx.nodes[n].a.past == 0 && tuple_nonfixed(raw.ty) {
        ctx.nodes[n].c = some_node(node(N_BLOCK, ctx.nodes[n].token));
    }
    // A result that is not fixed-size, of several a call gave (`let a, b =
    // f();`), is built in the storage of the name it goes to: the call
    // receives it there, and nothing is copied (spec 7.1).
    let received = ctx.nodes[init].tag == N_MEMBER && ctx.nodes[init].a.past > 0 && is_results_name(the_node(ctx.nodes[init].a)) && stacked(decay(raw).ty) && ctx.nodes[n].a.past == 0;
    var v = decay(raw);
    var declared = v.ty;
    if written.past > 0 { declared = the_type(written); }
    else if !received && (ctx.nodes[n].flags & 16 != 0 || ((v.place.past > 0 || ctx.types[raw.ty].kind == T_REFERENCE) && ctx.types[v.ty].size_class > 0) || (ctx.nodes[init].tag == N_UNARY && ctx.tokens[ctx.nodes[init].token].text == "&")) { declared = reference_type(v.ty, v.readonly); }
    if ctx.types[declared].kind == T_REFERENCE { v = raw; }
    if !received && ctx.types[declared].size_class > 0 && (raw.place.past > 0 || ctx.types[raw.ty].kind == T_REFERENCE) { error_at(ctx.nodes[init].token, "nonfixed storage is not copied implicitly; use copy or bind by reference"); }
    if received {
        let results = the_node(ctx.nodes[init].a);
        let bind = ctx.symbols[the_symbol(ctx.nodes[results].symbol)].decl;
        if bind.past > 0 && ctx.nodes[the_node(bind)].c.past > 0 {
            let receiver = node(N_NAME, ctx.nodes[name].token);
            ctx.nodes[receiver].symbol = some_symbol(s); ctx.nodes[receiver].field = ctx.nodes[init].field;
            child(the_node(ctx.nodes[the_node(bind)].c), receiver);
            ctx.nodes[n].flags |= BIND_RECEIVED;
        }
        v.place = MaybeSymbol {};
    }
    if ctx.types[declared].size_class == SIZE_ROOT && (scope != 0 || ctx.nodes[init].tag != N_CONSTRUCT) { error_at(ctx.nodes[n].token, "not supported by goose-goose yet: a root struct other than a global made by a literal"); }
    require_fit(init, v, declared);
    if written.past > 0 { check_slot(v, declared, syntax_readonly(ctx.nodes[n].a, scope), ctx.nodes[init].token); }
    ctx.symbols[s].ty = some_type(declared); ctx.symbols[s].state = 2; ctx.symbols[s].root = v.root;
    ctx.symbols[s].held = v.held;
    ctx.symbols[s].fields = raw.fields;
    ctx.symbols[s].growshrink = raw.growshrink;
    ctx.symbols[s].inexact = raw.inexact;
    ctx.symbols[s].readonly = syntax_readonly(ctx.nodes[n].a, scope) || ((ctx.types[declared].kind == T_REFERENCE || ctx.types[declared].kind == T_SLICE) && raw.readonly);
    if ctx.nodes[n].flags & 1 == 0 && ctx.nodes[init].tag == N_MEMBER && ctx.tokens[ctx.nodes[init].token].text == "len" {
        let receiver = the_node(ctx.nodes[init].a);
        let owner = decay(value_of(receiver));
        if owner.root.past > 0 && ctx.types[owner.ty].kind == T_ARRAY && ctx.types[owner.ty].flags == 4 && stable_array_path(receiver) { ctx.symbols[s].length_root = owner.root; ctx.symbols[s].length_type = some_type(owner.ty); }
    }
    if ctx.nodes[n].flags & 1 == 0 && v.known { ctx.symbols[s].known = true; ctx.symbols[s].bits = v.bits; }
    store_lifetime(Value { ty: declared, root: v.root, held: v.held }, some_symbol(s), ctx.nodes[n].token);
    ctx.symbols[s].bound_held = ctx.symbols[s].held;
    if stacked(declared) { mark_received(init); }
}
// Whether a value of a type holds a framed struct by value (a frame object
// inside a fixed array cannot be; a struct's tail can).
recursive fn holds_framed(ty: TypeId) -> bool {
    let t = ctx.types[ty];
    if t.kind != T_STRUCT || t.size_class == SIZE_ROOT { return false; }
    var f = t.first.past;
    while f > 0 { let ft = ctx.fielddefs[f - 1].ty; if framed(ft) || holds_framed(ft) { return true; } f = ctx.fielddefs[f - 1].next.past; }
    return false;
}
// A node without the parentheses around it.
recursive fn unparenthesized(n: NodeId) -> Node {
    let x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return unparenthesized(the_node(x.a)); }
    return x;
}
// A path of names and fields as the source writes it (f.marks), for a
// message; `...` for anything else.
recursive fn rendered_path(n: NodeId) -> const u8[:] {
    let x = ctx.nodes[n];
    if x.tag == N_NAME { return ctx.tokens[x.token].text; }
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "(" { return rendered_path(the_node(x.a)); }
    if x.tag == N_MEMBER && x.a.past > 0 { let owner = rendered_path(the_node(x.a)); return own_text(str(owner, ".", ctx.tokens[x.token].text)); }
    return "...";
}
// Generic code (spec 3.8): the body of a function with type parameters or
// untyped parameters, and the nested functions and function values written
// in one.
fn generic_code() -> bool {
    var spec = now.checking_function;
    var depth = 0;
    while spec.past > 0 && depth < 256 {
        let symbol = ctx.specializations[the_spec(spec)].symbol;
        // A block's instance is generic code where it is written in some
        // (spec 3.8), whatever function calls it, its parameters as they
        // may be.
        let in_block = ctx.specializations[the_spec(spec)].instance;
        // An instance of a generic function (generics.goose's kind 5).
        if !in_block && ctx.symbols[symbol].kind == 5 { return true; }
        let decl = ctx.symbols[symbol].decl;
        if !in_block && decl.past > 0 && ctx.nodes[the_node(decl)].tag == N_FUNCTION {
            let d = the_node(decl);
            var e = ctx.nodes[d].first.past;
            while e > 0 { if ctx.nodes[ctx.edges[e - 1].value].tag == N_GENERIC { return true; } e = ctx.edges[e - 1].next.past; }
            if ctx.nodes[d].a.past > 0 {
                var p = ctx.nodes[the_node(ctx.nodes[d].a)].first.past;
                while p > 0 { let q = ctx.nodes[ctx.edges[p - 1].value]; if q.tag == N_PARAM && q.a.past == 0 { return true; } p = ctx.edges[p - 1].next.past; }
            }
        }
        spec = ctx.scopes[ctx.symbols[symbol].scope].function;
        depth++;
    }
    return false;
}
recursive fn check_assignment(n: NodeId, scope: ScopeId) {
    let x = ctx.nodes[n];
    let target = the_node(x.a);
    // A local declared with a type and no value is assigned on its paths
    // before its use (spec 4.4), which this checker does not follow yet; so
    // are the elements and fields of one written.
    var root = target;
    while (ctx.nodes[root].tag == N_INDEX || ctx.nodes[root].tag == N_MEMBER) && ctx.nodes[root].a.past > 0 { root = the_node(ctx.nodes[root].a); }
    var tracked = MaybeSymbol {};
    if ctx.nodes[root].tag == N_NAME {
        let found = lookup(root, scope, 2).past;
        if found > 0 && ctx.symbols[found - 1].uninit {
            if root != target && !ctx.symbols[found - 1].assigned { error_at(x.token, "not supported by goose-goose yet: filling a variable declared without a value part by part"); }
            if root == target && ctx.tokens[x.token].text == "=" && ctx.types[symbol_type((found - 1) as SymbolId)].kind != T_REFERENCE { tracked = MaybeSymbol { found }; }
        }
    }
    now.da_assigning = tracked.past > 0;
    let raw = check_expression(target, scope, MaybeType {}); let dest = decay(raw);
    now.da_assigning = false;
    if dest.place.past == 0 { error_at(x.token, "assignment requires a stored value"); }
    let place = the_symbol(dest.place);
    let tag = ctx.nodes[target].tag;
    let direct = tag == N_NAME && ctx.types[raw.ty].kind != T_REFERENCE;
    var slice_slot = direct && ctx.types[raw.ty].kind == T_SLICE;
    if ctx.types[raw.ty].kind == T_SLICE && (tag == N_MEMBER || tag == N_INDEX) { slice_slot = !ctx.nodes[the_node(ctx.nodes[target].a)].readonly; }
    // A field of a const type is assigned as a whole along a writable path
    // (spec 9.5): only its contents are read-only.
    if tag == N_MEMBER && ctx.nodes[target].field.past > 0 && ctx.fielddefs[the_field(ctx.nodes[target].field)].flags & (1 | 2) == 0 && ctx.fielddefs[the_field(ctx.nodes[target].field)].flags & FIELD_CONST_TYPE != 0 && !decay(value_of(the_node(ctx.nodes[target].a))).readonly { slice_slot = true; }
    // .= rebinds the reference, whatever it may write (spec 3.8); in
    // generic code, on a location that is not a reference, it assigns as
    // `=` does (std's swap_at and copy_from store whole values so).
    if ctx.tokens[x.token].text == ".=" {
        if ctx.types[raw.ty].kind != T_REFERENCE && generic_code() { ctx.nodes[n].token = synthetic_token(TK_PUNCT, "=", x.token, 0); }
        else if ctx.types[raw.ty].kind != T_REFERENCE { error_at(x.token, ".= rebinds references only"); }
        else { error_at(x.token, "not supported by goose-goose yet: reference rebinding analysis"); }
    }
    if dest.readonly && !direct && !slice_slot { error_at(x.token, "cannot write through read-only storage"); }
    if direct && ctx.symbols[place].flags & 1 == 0 && tracked.past == 0 { error_at(x.token, "cannot reassign a let binding"); }
    if ctx.types[dest.ty].size_class == 1 { error_at(x.token, "cannot replace a variable-size value"); }
    // A whole resizable array is emptied, then its new contents are built
    // in its place (spec 4.4): a local variable of the function's own.
    let whole = ctx.types[dest.ty].size_class == 2;
    if ctx.types[dest.ty].size_class == SIZE_ROOT { error_at(x.token, "not supported by goose-goose yet: a whole assignment of a root struct"); }
    if whole && ctx.tokens[ctx.nodes[n].token].text != "=" { error_at(x.token, "not supported by goose-goose yet: elementwise compound assignment"); }
    // What a whole assignment builds over (spec 4.4): a variable's array, a
    // local's or a global's, the one a reference refers to, or a field of a
    // root struct.
    var over = WholeTarget { kind: 0, place: place, root: dest.root, ty: dest.ty, field: MaybeField {} };
    if whole {
        let reference = ctx.types[raw.ty].kind == T_REFERENCE;
        if tag == N_NAME && !reference { over.kind = if ctx.symbols[place].scope == 0 { WHOLE_GLOBAL } else { WHOLE_LOCAL }; }
        else if tag == N_NAME { over.kind = WHOLE_REFERENCE; over.root = raw.root; }
        else if tag == N_MEMBER && ctx.symbols[place].scope == 0 && ctx.types[symbol_type(place)].size_class == SIZE_ROOT && ctx.nodes[the_node(ctx.nodes[target].a)].tag == N_NAME { over.kind = WHOLE_FIELD; over.field = ctx.nodes[target].field; }
        // A framed struct's tail, the struct a variable's or the one a
        // reference refers to: what may name the struct may name its tail.
        else if tag == N_MEMBER && ctx.nodes[the_node(ctx.nodes[target].a)].tag == N_NAME && framed(decay(value_of(the_node(ctx.nodes[target].a))).ty) {
            let owner = value_of(the_node(ctx.nodes[target].a));
            over.holder = some_type(decay(owner).ty);
            if ctx.types[owner.ty].kind == T_REFERENCE { over.kind = WHOLE_REFERENCE; over.root = raw.root; }
            else { over.kind = if ctx.symbols[place].scope == 0 { WHOLE_GLOBAL } else { WHOLE_LOCAL }; }
        }
        else { error_at(x.token, "not supported by goose-goose yet: a whole assignment of a resizable array other than a variable's, a reference's or a root struct's field"); }
        // An index type names the array: its length never goes down.
        let named = if over.kind == WHOLE_REFERENCE { over.root } else { some_symbol(place) };
        for t in ctx.types {
            if t.kind != T_INTEGER || named.past == 0 || t.owner != named { continue; }
            let part_named = if over.kind == WHOLE_FIELD { t.part.past > 0 && index_part(t) == over.field } else { t.part.past == 0 };
            if part_named { let name = ctx.tokens[ctx.symbols[the_symbol(named)].token].text; error_at(x.token, str("cannot assign ", name, ": an index type names ", name, ", so its length never goes down")); }
        }
    }
    if is_index(dest.ty) && ctx.tokens[ctx.nodes[n].token].text != "=" { error_at(x.token, "an index cannot be computed in place; make one with `as`"); }
    if ctx.symbols[place].flags & 32 != 0 { error_at(x.token, "cannot write a by-value iteration binding"); }
    if tag == N_MEMBER && ctx.nodes[target].field.past > 0 && ctx.fielddefs[the_field(ctx.nodes[target].field)].flags & 1 != 0 { error_at(x.token, "cannot reassign a let field"); }
    if x.b.past > 0 {
        let source = the_node(x.b);
        if tag != N_NAME { ctx.nodes[source].standalone = false; }
        let op = ctx.tokens[ctx.nodes[n].token].text;
        let shift = op == "<<=" || op == ">>=";
        let rhs = check_expression(source, scope, if shift { MaybeType {} } else { some_type(dest.ty) });
        if whole { check_whole_assignment(source, rhs, dest, over, scope, x.token, n); mark_received(source); }
        if !direct { check_stored_view(received(rhs, dest.ty), x.token); }
        // A shift's count is any integer, whatever the shifted type.
        if shift { if ctx.types[decay(rhs).ty].kind != T_INTEGER || ctx.types[dest.ty].kind != T_INTEGER { error_at(x.token, "integer shift operands required"); } }
        else { require_fit(source, rhs, dest.ty); }
        check_slot(rhs, dest.ty, dest.readonly, x.token);
        // A view stored in a field or an element is held by what that field
        // or element is part of: the root of the value it is reached from,
        // where the target's own root is what the view it held viewed.
        var owner = if direct { dest.place } else { dest.root };
        if !direct && (tag == N_MEMBER || tag == N_INDEX) && (ctx.types[dest.ty].kind == T_SLICE || ctx.types[dest.ty].kind == T_REFERENCE) {
            let holder = decay(value_of(the_node(ctx.nodes[target].a)));
            let k = ctx.types[holder.ty].kind;
            if k == T_STRUCT || k == T_ARRAY || k == T_SLICE {
                owner = holder.root;
                // A slice reached through a reference to its variable: its
                // elements are what that variable views.
                if k == T_SLICE && owner.past > 0 && ctx.symbols[the_symbol(owner)].ty == some_type(holder.ty) { owner = ctx.symbols[the_symbol(owner)].root; }
                // Through a reference that may name several values, a store
                // into each value of its type there (spec 5.1).
                if holder.inexact && contains_view(rhs.ty) {
                    for v, i in ctx.symbols {
                        if v.kind == 2 && v.ty.past > 0 && the_type(v.ty) == holder.ty && scope_contains(v.scope, scope) { store_lifetime(received(rhs, dest.ty), some_symbol(i as SymbolId), x.token); }
                    }
                }
            }
        }
        store_lifetime(received(rhs, dest.ty), owner, x.token);
        // A store through a reference to a slice variable's slot assigns
        // that variable, as `s = v` does (spec 9.2).
        let referenced = if raw.place.past > 0 { ctx.symbols[the_symbol(raw.place)].root } else { MaybeSymbol {} };
        if !direct && tag == N_NAME && ctx.types[raw.ty].kind == T_REFERENCE && ctx.types[dest.ty].kind == T_SLICE && referenced.past > 0 && referenced != raw.place && ctx.symbols[the_symbol(referenced)].ty == some_type(dest.ty) {
            let slot = the_symbol(referenced);
            if root_depth(rhs.root) >= root_depth(ctx.symbols[slot].root) {
                if ctx.symbols[slot].root != rhs.root { now.view_revision++; if slot < now.loop_mark { now.held_revision++; } }
                ctx.symbols[slot].root = rhs.root;
            }
        }
        if direct && ctx.types[dest.ty].kind == T_SLICE {
            // A slice variable commits to the depth of its first binding's
            // root (spec 9.2): static data and a local of the function do not
            // mix.
            let old = ctx.symbols[place].root;
            if old != rhs.root && root_depth(old) != root_depth(rhs.root) && (own_local(old) || own_local(rhs.root)) { error_at(x.token, str("re-binding ", ctx.tokens[ctx.symbols[place].token].text, " with a reference rooted at a different scope depth is not supported; declare a new variable")); }
            if root_depth(rhs.root) >= root_depth(old) {
                if old != rhs.root { now.view_revision++; if place < now.loop_mark { now.held_revision++; } }
                ctx.symbols[place].root = rhs.root;
            }
        }
        if direct { ctx.symbols[place].growshrink = ctx.symbols[place].growshrink || rhs.growshrink; }
    } else if ctx.types[dest.ty].kind != T_INTEGER { error_at(x.token, "increment requires an integer"); }
    ctx.symbols[place].known = false;
    // Updating an aggregate, or a field or element of one, invalidates a
    // remembered constructor mapping.
    if ctx.types[dest.ty].kind == T_STRUCT || tag == N_MEMBER || tag == N_INDEX { ctx.symbols[place].fields = MaybeEdge {}; }
    // A local declared without a value is assigned once its value, which
    // may assign it too, is computed; a `let` only where no path may have
    // assigned it (spec 4.4).
    if tracked.past > 0 {
        let t = the_symbol(tracked);
        let owner = ctx.scopes[ctx.symbols[t].scope].function;
        let current = now.checking_function;
        if ctx.symbols[t].flags & 1 == 0 {
            if ctx.symbols[t].maybe { error_at(x.token, str("cannot assign to let ", ctx.tokens[ctx.symbols[t].token].text, ", which may be assigned already")); }
            if current.past > 0 && current != owner && ctx.specializations[the_spec(current)].in_cycle && (owner.past == 0 || !ctx.specializations[the_spec(owner)].in_cycle) { error_at(x.token, str("cannot assign to let ", ctx.tokens[ctx.symbols[t].token].text, ", which may be assigned already: a recursive cycle assigns it, and its activations share it")); }
        }
        da_set(t, true, true);
        ctx.symbols[t].assigner = current;
    }
}
// The value of a whole assignment of a local resizable array (spec 4.4),
// which runs after the old contents are gone, while the new ones are built
// in their place: a fresh value, a copy, a fixed-size value, or a result a
// call of several gave (a results variable's, moved); it may not use the
// array, and the assignment shrinks the array.
fn check_whole_assignment(source: NodeId, rhs: Value, dest: Value, over: WholeTarget, scope: ScopeId, token: TokenId, site: NodeId) {
    let moved = ctx.nodes[source].tag == N_MEMBER && ctx.nodes[source].a.past > 0 && is_results_name(the_node(ctx.nodes[source].a)) && ctx.types[rhs.ty].kind != T_REFERENCE;
    if !moved && ctx.types[decay(rhs).ty].size_class > 0 && (rhs.place.past > 0 || ctx.types[rhs.ty].kind == T_REFERENCE) { error_at(ctx.nodes[source].token, "nonfixed storage is not copied implicitly; use copy or bind by reference"); }
    shrink_array(dest, scope, token, false, site, "assign");
    now.visit++;
    whole_assignment_uses(source, over, now.visit, MaybeSpec {});
}
// The array a whole assignment builds over (spec 4.4): a local's, a
// global's, the one a reference (place) refers to (root), or a root
// struct's (place) field; of type ty.
const WHOLE_LOCAL = 1;
const WHOLE_GLOBAL = 2;
const WHOLE_REFERENCE = 3;
const WHOLE_FIELD = 4;
struct WholeTarget { kind: i64, place: SymbolId, root: MaybeSymbol, ty: TypeId, field: MaybeField, holder: MaybeType = MaybeType {} }
// Whether the array may be any of its type a function can name: a global's,
// a root struct's field, or one a reference refers to that this checker's
// roots do not tell (a parameter's own, a global's).
fn whole_wide(over: WholeTarget) -> bool {
    if over.kind == WHOLE_GLOBAL || over.kind == WHOLE_FIELD { return true; }
    if over.kind != WHOLE_REFERENCE || over.root.past == 0 { return over.kind == WHOLE_REFERENCE; }
    let r = ctx.symbols[the_symbol(over.root)];
    return r.scope == 0 || the_symbol(over.root) == over.place || (r.decl.past > 0 && ctx.nodes[the_node(r.decl)].tag == N_PARAM && ctx.types[the_type(r.ty)].kind == T_REFERENCE);
}
// Whether a variable may be the array, or refer to it: the variable
// assigned, the array a reference refers to, a reference rooted there, a
// holder of what refers there; where the array may be any of its type, a
// reference of that type to what a parameter of the function assigning it
// refers to, which a caller may bind to it (a global reference points where
// its initializer bound it, since goose-goose rebinds none; a callee's
// parameter where its call bound it), or, for a reference's, a global of
// its type.
fn whole_names(s: SymbolId, over: WholeTarget) -> bool {
    if s == over.place || some_symbol(s) == over.root { return true; }
    let sym = ctx.symbols[s];
    if sym.kind != 2 || sym.ty.past == 0 { return false; }
    let t = the_type(sym.ty);
    let reference = ctx.types[t].kind == T_REFERENCE;
    // A framed struct's tail assigned whole: a reference to the struct, to
    // a value holding it by value, or to an array or struct on the way from
    // the struct to the array refers to it too (spec 4.4); one a merged root
    // bounds may be any of its type.
    let of_type = reference && (ctx.types[t].element == some_type(over.ty) || (over.holder.past > 0 && whole_tail_type(the_type(ctx.types[t].element), the_type(over.holder), over.ty)));
    if of_type && (sym.root == over.root || sym.root == some_symbol(over.place)) { return true; }
    if of_type && over.holder.past > 0 && (sym.inexact || sym.root.past == 0) { return true; }
    if sym.held.past > 0 && (sym.held == over.root || sym.held == some_symbol(over.place)) && contains_view(t) { return true; }
    if !whole_wide(over) || over.kind == WHOLE_FIELD { return false; }
    if of_type && (own_parameter(s) || (sym.root.past > 0 && own_parameter(the_symbol(sym.root)))) { return true; }
    return over.kind == WHOLE_REFERENCE && sym.scope == 0 && (t == over.ty || (over.holder.past > 0 && some_type(t) == over.holder));
}
// Whether a reference to a type may refer to a framed struct's tail
// assigned whole: the type is the holder, holds it by value, or is a
// resizable on the way from the holder to the assigned array.
fn whole_tail_type(t: TypeId, holder: TypeId, assigned: TypeId) -> bool {
    if t == holder || t == assigned || holds_by_value(t, holder, 0) { return true; }
    return holds_by_value(holder, t, 0) && ctx.types[t].size_class == 2;
}
// A parameter of the function being checked.
fn own_parameter(s: SymbolId) -> bool {
    let sym = ctx.symbols[s];
    return sym.scope != 0 && sym.decl.past > 0 && ctx.nodes[the_node(sym.decl)].tag == N_PARAM && ctx.scopes[sym.scope].function == now.checking_function;
}
// What uses the array a whole assignment builds over, in its value: a
// variable that may be it or refer to it (whole_names), a function that
// names one (through, the call of the value that reaches it: a nested one,
// or any where the array may be any of its type), or a call into a
// recursive cycle still being checked, which counts as using every
// variable in scope. A root struct's other fields are other arrays.
recursive fn whole_assignment_uses(n: NodeId, over: WholeTarget, visit: i64, through: MaybeSpec) {
    let x = ctx.nodes[n];
    if x.tag == N_FUNCTION { return; }
    if over.kind == WHOLE_FIELD && x.tag == N_MEMBER && x.a.past > 0 && ctx.nodes[the_node(x.a)].tag == N_NAME && ctx.nodes[the_node(x.a)].symbol == some_symbol(over.place) {
        if x.field == over.field { whole_use_error(x.token, over.place, over.place, through, false); }
        // Another field holds no view of the assigned one's elements.
        if x.field.past > 0 && holds_view_of(ctx.fielddefs[the_field(x.field)].ty, element_type(over.ty)) { error_at(x.token, "not supported by goose-goose yet: a field that may refer into the root struct's field assigned whole, in its value"); }
        return;
    }
    // A framed struct's tail assigned whole: the struct's other fields that
    // hold no views cannot lead back to it (spec 4.4: `t.chars =
    // render(t.font)` is fine).
    if over.holder.past > 0 && x.tag == N_MEMBER && x.a.past > 0 && x.field.past > 0 && ctx.nodes[the_node(x.a)].tag == N_NAME && ctx.nodes[the_node(x.a)].symbol == some_symbol(over.place) {
        let ft = ctx.fielddefs[the_field(x.field)].ty;
        if !stacked(ft) && !contains_view(ft) { return; }
    }
    if x.tag == N_NAME && x.symbol.past > 0 {
        let s = the_symbol(x.symbol);
        if whole_names(s, over) { whole_use_error(x.token, over.place, s, through, false); }
    }
    // print, str and format call the user's format of what they render.
    if x.tag == N_CALL && (x.builtin == 20 || x.builtin == 21 || x.builtin == 22) {
        var e = x.first.past;
        while e > 0 {
            let user = ctx.types[decay(value_of(ctx.edges[e - 1].value)).ty].formatter;
            if user.past > 0 { whole_callee_uses(the_spec(user), over, visit, if through.past > 0 { through } else { user }, x.token); }
            e = ctx.edges[e - 1].next.past;
        }
    }
    if x.tag == N_CALL && x.callee.past > 0 {
        let callee = the_spec(x.callee);
        let by = if through.past > 0 { through } else { x.callee };
        if ctx.specializations[callee].state == 1 { whole_use_error(x.token, over.place, over.place, by, true); }
        // Only a nested function names another function's locals; any may
        // name a global, and the array a global or a parameter refers to.
        let body = ctx.specializations[callee].body;
        if (whole_wide(over) || ctx.symbols[ctx.specializations[callee].symbol].scope != 0) && ctx.specializations[callee].visit != visit && body.past > 0 {
            ctx.specializations[callee].visit = visit;
            whole_assignment_uses(the_node(body), over, visit, by);
        }
    }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 { whole_assignment_uses(the_node(sub), over, visit, through); } }
    var e = x.first.past;
    while e > 0 { whole_assignment_uses(ctx.edges[e - 1].value, over, visit, through); e = ctx.edges[e - 1].next.past; }
}
// A function the value calls (through): its body's uses of the array.
fn whole_callee_uses(callee: SpecId, over: WholeTarget, visit: i64, through: MaybeSpec, at: TokenId) {
    if ctx.specializations[callee].state == 1 { whole_use_error(at, over.place, over.place, through, true); }
    let body = ctx.specializations[callee].body;
    if (whole_wide(over) || ctx.symbols[ctx.specializations[callee].symbol].scope != 0) && ctx.specializations[callee].visit != visit && body.past > 0 {
        ctx.specializations[callee].visit = visit;
        whole_assignment_uses(the_node(body), over, visit, through);
    }
}
// goose's words for a use of the array a whole assignment builds over: of
// `used` (the array, or what may refer to it), or of a function still
// being checked, by the value or by a call of it.
fn whole_use_error(at: TokenId, place: SymbolId, used: SymbolId, through: MaybeSpec, checking: bool) {
    let array = ctx.tokens[ctx.symbols[place].token].text;
    let name = ctx.tokens[ctx.symbols[used].token].text;
    let after = str("that value is built over the old contents of ", array, " (§4.4); build it in a variable of its own, and assign copy() of that");
    if through.past > 0 {
        let callee = ctx.tokens[ctx.symbols[ctx.specializations[the_spec(through)].symbol].token].text;
        let call = str("cannot call ", callee, " in the value assigned to ", array, ": ", callee);
        if checking { error_at(at, str(call, ", still being checked, may use ", array, ", and ", after)); }
        if used == place { error_at(at, str(call, " uses ", array, ", and ", after)); }
        error_at(at, str(call, " uses ", name, ", which may refer to ", array, ", and ", after));
    }
    if used == place { error_at(at, str("cannot use ", array, " in the value assigned to ", array, ": ", after)); }
    error_at(at, str("cannot use ", name, " in the value assigned to ", array, ": ", name, " may refer to ", array, ", and ", after));
}
// A value not fixed-size that a call or a copy makes, appended to a
// resizable array, is built in that array (spec 4.2): nothing in the value
// may grow, shrink or assign the array, nor any function it calls. The
// array is a variable's: a local's, which only a nested function can name
// besides the value; or a global's, or one a reference reaches, which may
// be any array of its type that a function can name (wide).
fn check_appended_construction(receiver: NodeId, array: Value, value: NodeId) {
    // Or a root struct's field, its other fields other arrays.
    let field = ctx.nodes[receiver].tag == N_MEMBER && ctx.nodes[receiver].field.past > 0 && ctx.nodes[receiver].a.past > 0 && ctx.nodes[the_node(ctx.nodes[receiver].a)].tag == N_NAME && array.root.past > 0 && ctx.symbols[the_symbol(array.root)].scope == 0 && ctx.types[symbol_type(the_symbol(array.root))].size_class == SIZE_ROOT;
    if (ctx.nodes[receiver].tag != N_NAME && !field) || array.root.past == 0 { error_at(ctx.nodes[value].token, "not supported by goose-goose yet: a constructed array appended to an array other than a variable's or a root struct's field"); }
    let place = the_symbol(array.root);
    let decl = ctx.symbols[place].decl;
    let wide = ctx.symbols[place].scope == 0 || array.inexact || (decl.past > 0 && ctx.nodes[the_node(decl)].tag == N_PARAM && ctx.types[symbol_type(place)].kind == T_REFERENCE);
    let previous = now.construct_field;
    now.construct_field = if field { ctx.nodes[receiver].field } else { MaybeField {} };
    now.visit++;
    construction_uses(value, place, array.ty, wide, now.visit, MaybeSpec {}, receiver);
    now.construct_field = previous;
}
// What in a value appended to an array may change it (check_appended_
// construction): a growth or a shrink of it by a builtin, in goose's words;
// any other use of it, or of what may refer to it, by the value or by a
// function it calls (through), is not supported yet, but reads: its length
// or capacity, an element or a slice of it read, a loop over it, printing
// it, passing it to a slice parameter.
recursive fn construction_uses(n: NodeId, place: SymbolId, ty: TypeId, wide: bool, visit: i64, through: MaybeSpec, receiver: NodeId) {
    let x = ctx.nodes[n];
    if x.tag == N_FUNCTION { return; }
    // A root struct's other field than the one built in, which holds no
    // view of its elements, is another array.
    let field = now.construct_field;
    if field.past > 0 && x.tag == N_MEMBER && x.field.past > 0 && x.field != field && x.a.past > 0 && ctx.nodes[the_node(x.a)].tag == N_NAME && ctx.nodes[the_node(x.a)].symbol == some_symbol(place) && !holds_view_of(ctx.fielddefs[the_field(x.field)].ty, element_type(ty)) { return; }
    if x.tag == N_CALL && through.past == 0 && ((x.builtin >= 10 && x.builtin <= 14) || x.builtin == 22) {
        let target = if x.builtin == 22 { first_child(n) } else { ctx.nodes[the_node(x.a)].a };
        if target.past > 0 && names_array(the_node(target), place, ty, false) { construction_error(x.token, x.builtin, the_node(target), receiver); }
    }
    if x.tag == N_NAME && names_array(n, place, ty, wide) {
        let what = if through.past > 0 { "a function called in the value appended to an array that may use the array" } else { "a value appended to an array that uses the array" };
        error_at(x.token, str("not supported by goose-goose yet: ", what));
    }
    // Reads of it.
    let read = x.a.past > 0 && names_array(the_node(x.a), place, ty, wide);
    if x.tag == N_MEMBER && read && (ctx.tokens[x.token].text == "len" || ctx.tokens[x.token].text == "cap") { return; }
    if (x.tag == N_INDEX || x.tag == N_SLICE) && read {
        if x.b.past > 0 { construction_uses(the_node(x.b), place, ty, wide, visit, through, receiver); }
        if x.c.past > 0 { construction_uses(the_node(x.c), place, ty, wide, visit, through, receiver); }
        return;
    }
    if x.tag == N_FOR && x.b.past > 0 && names_array(the_node(x.b), place, ty, wide) {
        if x.c.past > 0 { construction_uses(the_node(x.c), place, ty, wide, visit, through, receiver); }
        return;
    }
    var params = MaybeEdge {};
    if x.tag == N_CALL && x.callee.past > 0 {
        let callee = the_spec(x.callee);
        params = ctx.nodes[ctx.specializations[callee].parameters].first;
        let by = if through.past > 0 { through } else { x.callee };
        let nested = ctx.symbols[ctx.specializations[callee].symbol].scope != 0;
        if (wide || nested) && ctx.specializations[callee].state == 1 { error_at(x.token, "not supported by goose-goose yet: a value appended to an array that calls into a recursive cycle still being checked"); }
        let body = ctx.specializations[callee].body;
        if (wide || nested) && ctx.specializations[callee].visit != visit && body.past > 0 {
            ctx.specializations[callee].visit = visit;
            construction_uses(the_node(body), place, ty, wide, visit, by, receiver);
        }
    }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 { construction_uses(the_node(sub), place, ty, wide, visit, through, receiver); } }
    var e = x.first.past;
    var first = true;
    while e > 0 {
        let arg = ctx.edges[e - 1].value;
        // An argument a slice parameter takes, or one printed (not the
        // builder format writes), is read.
        var reads = false;
        let p = params.past;
        if p > 0 { reads = ctx.types[symbol_type(the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol))].kind == T_SLICE; params = ctx.edges[p - 1].next; }
        if x.tag == N_CALL && (x.builtin == 20 || x.builtin == 21 || (x.builtin == 22 && !first)) { reads = true; }
        if !(reads && names_array(arg, place, ty, wide)) { construction_uses(arg, place, ty, wide, visit, through, receiver); }
        first = false;
        e = ctx.edges[e - 1].next.past;
    }
}
// Whether a node is a variable that may be the array place names, or
// refer to it (may_name_array).
fn names_array(n: NodeId, place: SymbolId, ty: TypeId, wide: bool) -> bool {
    return ctx.nodes[n].tag == N_NAME && ctx.nodes[n].symbol.past > 0 && may_name_array(the_symbol(ctx.nodes[n].symbol), place, ty, wide);
}
// Whether a variable may be the array place names, or refer to it: the
// array itself, a reference rooted there, a holder of what refers there;
// where the array may be any of its type, a global of that type or any
// reference to one.
fn may_name_array(s: SymbolId, place: SymbolId, ty: TypeId, wide: bool) -> bool {
    if s == place { return true; }
    if ctx.symbols[s].kind != 2 || ctx.symbols[s].ty.past == 0 { return false; }
    let t = symbol_type(s);
    if ctx.types[t].kind == T_REFERENCE && ctx.symbols[s].root == some_symbol(place) { return true; }
    if ctx.symbols[s].held == some_symbol(place) && contains_view(t) { return true; }
    if !wide { return false; }
    return (ctx.symbols[s].scope == 0 && t == ty) || (ctx.types[t].kind == T_REFERENCE && ctx.types[t].element == some_type(ty));
}
// goose's words for a builtin that grows or shrinks the array a value is
// being built in, by its own name.
fn construction_error(at: TokenId, builtin: i64, target: NodeId, receiver: NodeId) {
    let name = ctx.tokens[ctx.nodes[target].token].text;
    let into = ctx.tokens[ctx.nodes[receiver].token].text;
    let action = if builtin == 10 { str("push into ", name) } else if builtin == 11 { str("append to ", name) } else if builtin == 12 { str("resize ", name) } else if builtin == 13 { str("clear ", name) } else if builtin == 14 { str("pop ", name) } else { str("format into ", name) };
    let effect = if builtin == 10 || builtin == 11 || builtin == 22 { "the growth would land inside it" } else { "the shrink would free the storage it is built in" };
    error_at(at, str("cannot ", action, ": the run appended to ", into, " is still under construction, and ", effect, " (§1.3)"));
}
// A variable of the function being checked, declared in its body.
fn own_local(root: MaybeSymbol) -> bool {
    if root.past == 0 || now.checking_function.past == 0 { return false; }
    let s = ctx.symbols[the_symbol(root)];
    return s.kind == 2 && s.scope != 0 && ctx.scopes[s.scope].function == now.checking_function && s.decl.past > 0 && ctx.nodes[the_node(s.decl)].tag == N_BIND;
}
// A call a condition evaluates before anything else in it, or after
// booleans alone (the whole condition, under `!` or parentheses, the left
// operand of an operator, either side of && and ||), has nothing before it
// that could hold a view across it: it may shrink, as a call statement
// does.
recursive fn mark_condition_call(e: NodeId) {
    let x = ctx.nodes[e];
    if x.tag == N_CALL { ctx.nodes[e].standalone = true; return; }
    if x.a.past == 0 { return; }
    let op = ctx.tokens[x.token].text;
    if x.tag == N_UNARY && (op == "!" || op == "(") { mark_condition_call(the_node(x.a)); return; }
    if x.tag == N_BINARY {
        mark_condition_call(the_node(x.a));
        if (op == "&&" || op == "||") && x.b.past > 0 { mark_condition_call(the_node(x.b)); }
    }
}
recursive fn check_loop(n: NodeId, scope: ScopeId) -> Value {
    let x = ctx.nodes[n];
    if x.tag == N_FOR && x.flags & FOR_PARALLEL != 0 { error_at(x.token, "not supported by goose-goose yet: simd and par loops"); }
    now.loop_depth++;
    let outer_break = now.break_seen;
    now.break_seen = false;
    // A loop body is checked in the state its earlier iterations leave
    // (spec 9.2): again where its first pass changed what a variable from
    // before the loop holds or views.
    let outer_mark = now.loop_mark;
    let revision = now.held_revision;
    if x.tag != N_EARLY { now.loop_mark = ctx.symbols.len; }
    // Definite assignment (spec 4.4): the state at the loop's head, where
    // its breaks and continues join, and where it exits when its condition
    // is found false or a for's last turn ends.
    let entry = da_save();
    let breaks = da_enter_loop(x.tag == N_EARLY);
    let exit = da_nowhere();
    if x.tag == N_WHILE {
        mark_condition_call(the_node(x.a)); require_fit(the_node(x.a), decay(check_expression(the_node(x.a), scope, MaybeType {})), boolean_type());
        da_store(exit);
        check_expression(the_node(x.b), scope, some_type(void_type()));
        if da_turn(entry) || now.held_revision != revision {
            da_restore(entry); da_clear(breaks); da_clear(da_loop().continues);
            require_fit(the_node(x.a), decay(check_expression(the_node(x.a), scope, MaybeType {})), boolean_type());
            da_store(exit);
            check_expression(the_node(x.b), scope, some_type(void_type()));
        }
        da_restore(exit); da_join(breaks);
    }
    else if x.tag == N_LOOP || x.tag == N_EARLY {
        check_expression(the_node(x.a), scope, some_type(void_type()));
        if x.tag == N_LOOP && (da_turn(entry) || now.held_revision != revision) {
            da_restore(entry); da_clear(breaks); da_clear(da_loop().continues);
            check_expression(the_node(x.a), scope, some_type(void_type()));
        }
        // A loop exits at its breaks alone; a block at its end and its breaks.
        if x.tag == N_LOOP { da_restore(breaks); } else { da_join(breaks); }
    }
    else {
        let inner = scope_new(some_scope(scope), now.checking_function);
        let name = the_node(x.a); let over = the_node(x.b);
        var binding_type = default_integer();
        var root = MaybeSymbol {};
        // A type on the binder is its values' (spec 6.5): each bound a value
        // of it, the end one past its largest where literals alone write it.
        let counter = x.first.past;
        let counter_typed = counter > 0 && ctx.nodes[ctx.edges[counter - 1].value].a.past > 0;
        var typed = MaybeType {};
        if ctx.nodes[name].a.past > 0 {
            let t = resolve_type(the_node(ctx.nodes[name].a), scope);
            if ctx.types[t].kind != T_INTEGER { error_at(x.token, "a type on a for loop's binder is an integer type"); }
            if is_index(t) { error_at(x.token, "not supported by goose-goose yet: a range of indices"); }
            typed = some_type(t);
        }
        if counter_typed && ctx.nodes[over].tag == N_RANGE { error_at(x.token, "the index of a range or count counts its iterations as an i64; a type on the loop's binder gives the values their type"); }
        if ctx.nodes[over].tag == N_RANGE {
            let a = decay(check_expression(the_node(ctx.nodes[over].a), scope, typed));
            let b = decay(check_expression(the_node(ctx.nodes[over].b), scope, typed));
            if is_index(a.ty) && is_index(b.ty) { error_at(x.token, "not supported by goose-goose yet: a range of indices"); }
            if typed.past > 0 {
                binding_type = the_type(typed);
                typed_bound(the_node(ctx.nodes[over].a), a, binding_type, false);
                typed_bound(the_node(ctx.nodes[over].b), b, binding_type, true);
            } else { binding_type = merge_numeric(operand_of(a), operand_of(b), x.token); }
            ctx.nodes[over].ty = some_type(binding_type);
        } else {
            let iterable = decay(check_expression(over, scope, typed));
            let element = element_type(iterable.ty); root = iterable.root;
            if element.past > 0 && typed.past > 0 { error_at(x.token, "an array's element binds at its element type; a type on a for loop's binder is for an integer range or count"); }
            if element.past == 0 && counter_typed { error_at(x.token, "the index of a range or count counts its iterations as an i64; a type on the loop's binder gives the values their type"); }
            if element.past == 0 && typed.past > 0 {
                binding_type = the_type(typed);
                if ctx.types[iterable.ty].kind != T_INTEGER { error_at(x.token, "for requires an integer or array"); }
                typed_bound(over, iterable, binding_type, true);
            } else if element.past == 0 {
                binding_type = iterable.ty;
                if ctx.types[binding_type].kind != T_INTEGER { error_at(x.token, "for requires an integer or array"); }
                if is_index(binding_type) { error_at(x.token, "not supported by goose-goose yet: a range of indices"); }
            } else {
                binding_type = the_type(element);
                if x.flags & 1 != 0 || ctx.types[binding_type].size_class > 0 { binding_type = reference_type(binding_type, iterable.readonly); }
            }
        }
        let s = register_symbol(ctx.nodes[name].token, MaybeToken {}, 2, some_node(n), inner, if ctx.types[binding_type].kind == T_REFERENCE { 0 } else { 32 });
        ctx.symbols[s].ty = some_type(binding_type); ctx.symbols[s].root = root; ctx.symbols[s].state = 2; ctx.nodes[name].symbol = some_symbol(s);
        if ctx.nodes[over].tag != N_RANGE && element_type(decay(value_of(over)).ty).past > 0 {
            // A copy of an element is read-only, and so is a view of it (spec
            // 6.5, 9.5); it holds what the elements may refer into.
            if ctx.types[binding_type].kind != T_REFERENCE { ctx.symbols[s].readonly = true; }
            ctx.symbols[s].held = held_of(value_of(over));
            // A copy of an element that is a view points where the elements
            // do, as one read by an index does (spec 9.2).
            let elem = ctx.types[the_type(element_type(decay(value_of(over)).ty))].kind;
            if x.flags & 1 == 0 && ctx.types[binding_type].kind != T_REFERENCE && (elem == T_SLICE || elem == T_REFERENCE) { ctx.symbols[s].root = ctx.symbols[s].held; ctx.symbols[s].inexact = true; }
        }
        let view_mark = now.live_count;
        if ctx.nodes[over].tag != N_RANGE && element_type(decay(value_of(over)).ty).past > 0 {
            let walked = LiveView { over: over, scope: inner };
            let k = now.live_count;
            if k >= 0 && k < ctx.live_views.len { ctx.live_views[k] = walked; } else { ctx.live_views.push(walked); }
            now.live_count++;
        }
        let counter = x.first.past;
        if counter > 0 {
            let index = ctx.edges[counter - 1].value; let i = register_symbol(ctx.nodes[index].token, MaybeToken {}, 2, some_node(n), inner, 0);
            // An array's index binder may name a type that holds every
            // index the array can have (spec 6.5).
            var index_type = default_integer();
            if counter_typed {
                index_type = resolve_type(the_node(ctx.nodes[index].a), scope);
                if ctx.types[index_type].kind != T_INTEGER || is_index(index_type) { error_at(x.token, "a type on a for loop's index is an integer type"); }
                let arr = ctx.types[decay(value_of(over)).ty];
                let fixed = arr.kind == T_ARRAY && (arr.flags == 0 || limited(decay(value_of(over)).ty));
                let reach: u64 = if fixed { if arr.count > 0 { (arr.count - 1) as u64 } else { 0 } } else { 281474976710655 };
                if !integer_fits(reach, index_type) { error_at(x.token, str("an index into the array can reach ", if fixed { str(reach) } else { str("2^48 - 1") }, ", which ", rendered_name(index_type), " does not hold; bind the index as an i64 and convert it with `as`")); }
            }
            ctx.symbols[i].ty = some_type(index_type); ctx.symbols[i].state = 2; ctx.nodes[index].symbol = some_symbol(i);
        }
        da_store(entry); da_store(exit);
        check_expression(the_node(x.c), inner, some_type(void_type()));
        if da_turn(entry) || now.held_revision != revision {
            da_restore(entry); da_clear(breaks); da_clear(da_loop().continues); da_store(exit);
            check_expression(the_node(x.c), inner, some_type(void_type()));
        }
        da_restore(exit); da_join(breaks);
        now.live_count = view_mark;
    }
    da_leave_loop();
    da_pop(entry);
    now.loop_mark = outer_mark;
    now.loop_depth--;
    // A loop no break leaves never completes (spec 7.3).
    let broke = now.break_seen;
    now.break_seen = outer_break;
    if x.tag == N_LOOP && !broke { return Value { ty: bottom_type() }; }
    return Value {};
}
// Whether a break leaves the block around a body: one not inside a loop,
// a block or a function of its own.
recursive fn leaves_block(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_BREAK { return true; }
    if x.tag == N_WHILE || x.tag == N_FOR || x.tag == N_LOOP || x.tag == N_EARLY || x.tag == N_FUNCTION { return false; }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 && leaves_block(the_node(sub)) { return true; } }
    var e = x.first.past;
    while e > 0 { if leaves_block(ctx.edges[e - 1].value) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}
// A bound of a typed for binder's range (spec 6.5): a value of its type,
// or for the end, where the type is narrower than 64 bits, one past its
// largest value written with literals alone (`for i: u8 in 0..256`).
fn typed_bound(n: NodeId, v: Value, t: TypeId, end: bool) {
    let width = ctx.types[t].bytes * 8;
    let past = if ctx.types[t].flags & INT_UNSIGNED != 0 { (1 as u64) << width } else { (1 as u64) << (width - 1) };
    if end && v.known && width < 64 && v.bits == past && literals_alone(n) { return; }
    require_fit(n, v, t);
}
recursive fn literals_alone(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_INT { return true; }
    if x.tag == N_UNARY && x.a.past > 0 { return literals_alone(the_node(x.a)); }
    if x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 { return literals_alone(the_node(x.a)) && literals_alone(the_node(x.b)); }
    return false;
}
// `return a, b, ...` (spec 7.1): its values, the results' struct built
// from them, its type the function's, or theirs where its result is
// inferred.
recursive fn several_results(n: NodeId, spec: SpecId, scope: ScopeId) {
    let count = child_count(n);
    let declared = ctx.specializations[spec].result;
    var ty = MaybeType {};
    if declared.past > 0 {
        let wanted = if is_tuple(the_type(declared)) { tuple_count(the_type(declared)) } else if the_type(declared) == void_type() { 0 } else { 1 };
        if wanted != count { error_at(ctx.nodes[n].token, str("returning ", count, " value(s), function ", ctx.tokens[ctx.symbols[ctx.specializations[spec].symbol].token].text, " has ", wanted)); }
        ty = declared;
    } else {
        var types = MaybeTypeEdge {}; var last = 0 as TypeEdgeEnd;
        var e = ctx.nodes[n].first.past;
        while e > 0 {
            let value = ctx.edges[e - 1].value;
            let t = decay(check_expression(value, scope, MaybeType {})).ty;
            ctx.nodes[value].checked = true;
            if ctx.types[t].size_class != 0 || ctx.types[t].kind == T_BOTTOM || t == void_type() { error_at(ctx.nodes[value].token, "not supported by goose-goose yet: an inferred result of several values, one of them not fixed-size"); }
            ctx.type_edges.push(TypeEdge { value: t });
            let added = ctx.type_edges.len as TypeEdgeEnd;
            if last > 0 { ctx.type_edges[last - 1].next.past = added; } else { types.past = added; } last = added;
            e = ctx.edges[e - 1].next.past;
        }
        ty = some_type(tuple_type(types, ctx.nodes[n].token));
    }
    let made = node(N_CONSTRUCT, ctx.nodes[n].token);
    ctx.nodes[made].flags = CONSTRUCT_TYPED; ctx.nodes[made].ty = ty;
    var e = ctx.nodes[n].first.past;
    while e > 0 {
        let item = node(N_INIT, ctx.nodes[ctx.edges[e - 1].value].token);
        ctx.nodes[item].a = some_node(ctx.edges[e - 1].value);
        child(made, item);
        e = ctx.edges[e - 1].next.past;
    }
    ctx.nodes[n].first = MaybeEdge {}; ctx.nodes[n].last = MaybeEdge {};
    child(n, made);
}
// `return f()` of results of other types than the function's: each adapts
// to its own (spec 7.1), as `{ let r = f(); results { r.r0, r.r1, ... } }`.
recursive fn forwarded_results(value: NodeId, target: TypeId, scope: ScopeId) -> Value {
    let moved = node(ctx.nodes[value].tag, ctx.nodes[value].token);
    ctx.nodes[moved] = ctx.nodes[value]; ctx.nodes[moved].checked = true;
    let at = ctx.nodes[value].token;
    let name = results_name(at);
    let bind = node(N_BIND, at);
    let bound = node(N_NAME, name); child(bind, bound);
    let values = node(N_BLOCK, at); child(values, moved); ctx.nodes[bind].b = some_node(values);
    let made = node(N_CONSTRUCT, at);
    ctx.nodes[made].flags = CONSTRUCT_TYPED; ctx.nodes[made].ty = some_type(target);
    var f = ctx.types[decay(value_of(moved)).ty].first.past;
    while f > 0 {
        let item = node(N_INIT, at);
        let member = node(N_MEMBER, ctx.fielddefs[f - 1].token);
        ctx.nodes[member].a = some_node(node(N_NAME, name));
        ctx.nodes[item].a = some_node(member);
        child(made, item);
        f = ctx.fielddefs[f - 1].next.past;
    }
    ctx.nodes[value] = Node { tag: N_BLOCK, token: at, a: some_node(made) };
    child(value, bind);
    return check_expression(value, scope, some_type(target));
}
// A name the checker gives a call's results, which no source can write.
fn results_name(at: TokenId) -> TokenId { return synthetic_token(TK_NAME, own_text(str("#results", ctx.nodes.len)), at, 0); }
fn is_results_name(n: NodeId) -> bool {
    let text = ctx.tokens[ctx.nodes[n].token].text;
    return ctx.nodes[n].tag == N_NAME && text.len > 8 && text[..8] == "#results";
}
// What the elements of an iterated array or slice may refer into: a slice's
// root where they are views, else what the array holds.
fn held_of(v: Value) -> MaybeSymbol {
    let element = element_type(decay(v).ty);
    // An array's own elements hold what it holds: none of them views it.
    if ctx.types[decay(v).ty].kind == T_ARRAY { return v.held; }
    if element.past > 0 && (ctx.types[the_type(element)].kind == T_SLICE || ctx.types[the_type(element)].kind == T_REFERENCE) { return innermost(v.held, v.root); }
    return v.held;
}
fn check_return(n: MaybeNode, raw: Value, spec: SpecId, token: TokenId) {
    var v = raw;
    // As many values as the function has results (spec 7.1).
    let declared = ctx.specializations[spec].result;
    if n.past > 0 && declared.past > 0 && the_type(declared) != void_type() {
        let given = if is_tuple(decay(v).ty) { tuple_count(decay(v).ty) } else { 1 };
        let wanted = if is_tuple(the_type(declared)) { tuple_count(the_type(declared)) } else { 1 };
        if given != wanted { error_at(token, str("returning ", given, " value(s), function ", ctx.tokens[ctx.symbols[ctx.specializations[spec].symbol].token].text, " has ", wanted)); }
    }
    let place = v.place.past; let own = some_spec(spec);
    // A return moves the function's own local itself (spec 7.3), not a part
    // of it (a framed struct's tail), which dies with the function.
    let named = n.past > 0 && unparenthesized(the_node(n)).tag == N_NAME;
    let in_own = place > 0 && ctx.scopes[ctx.symbols[place - 1].scope].function == own && ctx.types[symbol_type((place - 1) as SymbolId)].kind != T_REFERENCE;
    let own_local = in_own && named;
    if in_own && !named && ctx.types[decay(v).ty].size_class > 0 {
        let text = rendered_path(the_node(n));
        if ctx.specializations[spec].result.past == 0 { error_at(token, str("its storage does not outlive this function: return copy(", text, ")")); }
        error_at(token, str(text, " is not fixed-size and is not copied implicitly (spec 4.1): pass copy(", text, ") for a copy, or bind it by reference"));
    }
    if ctx.specializations[spec].result.past == 0 {
        let value = decay(v);
        var inferred = value.ty;
        let explicit_ref = n.past > 0 && ctx.nodes[the_node(n)].tag == N_UNARY && ctx.tokens[ctx.nodes[the_node(n)].token].text == "&";
        if explicit_ref || (ctx.types[value.ty].size_class > 0 && (ctx.types[v.ty].kind == T_REFERENCE || (place > 0 && !own_local))) { inferred = reference_type(value.ty, v.readonly); }
        ctx.specializations[spec].result = some_type(inferred);
    }
    let target = the_type(ctx.specializations[spec].result);
    if ctx.types[target].kind != T_REFERENCE { v = decay(v); }
    if ctx.types[target].size_class > 0 && place > 0 && !own_local { error_at(token, "returning nonfixed storage by value requires an explicit copy"); }
    let decl = the_node(ctx.symbols[ctx.specializations[spec].symbol].decl);
    if ctx.specializations[spec].in_cycle && ctx.nodes[decl].b.past == 0 && ctx.types[target].kind == T_REFERENCE { error_at(token, "a recursive cycle needs an explicit reference result type"); }
    // A result is read-only where a return is (spec 9.5).
    if n.past > 0 { require_fit(the_node(n), v, parameter_type(v, target)); }
    else if target != 0 { error_at(token, "missing return value"); }
    let root = content_root(received(v, target));
    // A reference parameter's own root is what the caller gives it.
    let given = root.past > 0 && ctx.symbols[the_symbol(root)].root == root;
    if contains_view(target) && root.past > 0 && !given && ctx.scopes[ctx.symbols[the_symbol(root)].scope].function == own { error_at(token, "returned reference refers to a local"); }
    let bound = ctx.specializations[spec].result_root;
    if contains_view(target) && ctx.specializations[spec].result_used {
        if root_depth(root) > root_depth(bound) || (v.growshrink && !ctx.specializations[spec].result_growshrink) { error_at(token, "return weakens the provenance already used by a recursive call"); }
        if root != bound && v.inexact && place > 0 && ctx.symbols[place - 1].scope != 0 && ctx.scopes[ctx.symbols[place - 1].scope].function != own { error_at(token, "not supported by goose-goose yet: recursive result gains a captured inexact reference"); }
    }
    // Each return must be safe on its own. A merged result is bounded by
    // the innermost owner, rather than forcing all paths to one arena.
    ctx.specializations[spec].result_root = innermost(bound, root);
    if !ctx.specializations[spec].return_seen { ctx.specializations[spec].result_fields = v.fields; }
    else if ctx.specializations[spec].result_fields != v.fields { ctx.specializations[spec].result_fields = MaybeEdge {}; }
    ctx.specializations[spec].return_seen = true;
    ctx.specializations[spec].result_readonly = ctx.specializations[spec].result_readonly || v.readonly;
    ctx.specializations[spec].result_growshrink = ctx.specializations[spec].result_growshrink || v.growshrink;
    ctx.specializations[spec].result_inexact = ctx.specializations[spec].result_inexact || v.inexact;
}

// The emitter zero-fills default<T>(). Zero need not name an element of
// an index type's array, even when the index is part of a larger value.
recursive fn contains_index(ty: TypeId) -> bool {
    let t = ctx.types[ty];
    if t.kind == T_ARRAY && t.flags == 0 && t.count > 0 { return contains_index(the_type(t.element)); }
    var f = t.first.past;
    while f > 0 {
        if contains_index(ctx.fielddefs[f - 1].ty) { return true; }
        f = ctx.fielddefs[f - 1].next.past;
    }
    return is_index(ty);
}

recursive fn check_call(n: NodeId, scope: ScopeId, expected: MaybeType) -> Value {
    let callee = the_node(ctx.nodes[n].a);
    let token = ctx.nodes[n].token;
    let member = ctx.nodes[callee].tag == N_MEMBER;
    let name = ctx.tokens[ctx.nodes[callee].token].text;
    var receiver = Value {};
    let array_method = member && (name == "push" || name == "append" || name == "resize" || name == "clear" || name == "pop");
    if array_method { receiver = check_expression(the_node(ctx.nodes[callee].a), scope, MaybeType {}); }
    // Builtin arguments are checked with their construction destination.
    if array_method && element_type(receiver.ty).past > 0 {
        let array = decay(receiver); let element = the_type(element_type(array.ty));
        // A limited array shrinks anywhere: what refers into it reads a
        // valid, maybe other, element (spec 5.3).
        let bounded = limited(array.ty);
        if (name == "resize" || name == "clear" || name == "pop") && !ctx.nodes[n].standalone && !bounded { error_at(token, "not supported by goose-goose yet: shrinking within a larger expression"); }
        // The C takes the receiver by reference, a type emitted with the others.
        reference_type(array.ty, false);
        if array.readonly { error_at(ctx.nodes[callee].token, "cannot mutate a read-only array"); }
        if ctx.types[array.ty].kind != T_ARRAY || ctx.types[array.ty].flags < 2 { error_at(ctx.nodes[callee].token, "operation requires a growable array"); }
        let count = child_count(n);
        if name == "push" {
            if count != 1 { error_at(token, "push takes one element"); }
            let arg = the_node(first_child(n));
            // A push statement evaluates its receiver, a variable's array
            // taken by reference, before its argument: a call there may
            // shrink, as a call statement does (not where the receiver is an
            // element or a field, a place in what the call may shrink).
            if ctx.nodes[n].standalone && ctx.nodes[arg].tag == N_CALL && ctx.nodes[the_node(ctx.nodes[callee].a)].tag == N_NAME { ctx.nodes[arg].standalone = true; }
            let v = check_expression(arg, scope, some_type(element)); require_fit(arg, v, element); store_in_array(received(v, element), array, scope, token);
            ctx.nodes[n].builtin = 10; return Value { ty: reference_type(element, false), root: array.root, place: array.place };
        }
        if name == "append" {
            if count != 1 { error_at(token, "append takes one array or slice"); }
            let arg = the_node(first_child(n)); let v = decay(check_expression(arg, scope, array_type(element, 3, -1)));
            if element_type(v.ty) != some_type(element) { error_at(ctx.nodes[arg].token, "append element type mismatch"); }
            if ctx.types[v.ty].size_class > 0 && v.place.past == 0 && !bounded { check_appended_construction(the_node(ctx.nodes[callee].a), array, arg); }
            store_in_array(Value { ty: element, root: v.held, held: v.held }, array, scope, token); ctx.nodes[n].builtin = 11;
        } else if name == "resize" {
            if count < 1 || count > 2 { error_at(token, "resize takes a length and optional fill"); }
            let length = the_node(first_child(n)); require_fit(length, decay(check_expression(length, scope, MaybeType {})), default_integer());
            var balanced = false;
            if ctx.types[array.ty].flags == 4 && ctx.nodes[length].tag == N_NAME {
                let mark = ctx.symbols[the_symbol(ctx.nodes[length].symbol)];
                balanced = mark.length_root == array.root && mark.length_type == some_type(array.ty) && ctx.scopes[mark.scope].function == now.checking_function && stable_array_path(the_node(ctx.nodes[callee].a));
            }
            if !bounded { shrink_array(array, scope, token, balanced, n, "resize"); }
            if count == 2 { let fill = second_child(n); let v = check_expression(fill, scope, some_type(element)); require_fit(fill, v, element); store_in_array(received(v, element), array, scope, token); }
            ctx.nodes[n].builtin = 12;
        } else {
            if !bounded { shrink_array(array, scope, token, false, n, name); }
            if count != 0 { error_at(token, str(name, " takes no arguments")); }
            // A popped element holds what the elements may: a reference or
            // a slice among them points where they did (spec 9.2), as one
            // read by an index does.
            if name == "pop" {
                ctx.nodes[n].builtin = 14;
                let view = ctx.types[element].kind == T_REFERENCE || ctx.types[element].kind == T_SLICE;
                return Value { ty: element, root: if view { array.held } else { MaybeSymbol {} }, held: array.held, inexact: view };
            }
            ctx.nodes[n].builtin = 13;
        }
        return Value {};
    }
    if !member && (name == "print" || name == "str" || name == "format") {
        ctx.nodes[n].builtin = if name == "str" { 21 } else if name == "print" { 20 } else { 22 };
        var e = ctx.nodes[n].first.past;
        if name == "format" {
            if e == 0 { error_at(token, "format needs a destination"); }
            let out = decay(check_expression(the_node(first_child(n)), scope, MaybeType {}));
            if element_type(out.ty) != some_type(byte_type()) || out.readonly { error_at(token, "format needs a writable byte builder"); }
            if e > 0 { e = ctx.edges[e - 1].next.past; }
        }
        while e > 0 {
            let rendered = decay(check_expression(ctx.edges[e - 1].value, scope, MaybeType {}));
            // goose renders a value of a type with a format of its own by
            // calling it; goose-goose would render the fields instead.
            now.visit++;
            // The storage a rendered value lies in: a field's or element's
            // is as writable as what it is part of (spec 3.7, 9.5).
            let arg = ctx.edges[e - 1].value;
            let raw = value_of(arg);
            var slot_readonly = raw.readonly || (raw.place.past == 0 && ctx.types[raw.ty].kind != T_REFERENCE);
            if (ctx.nodes[arg].tag == N_MEMBER || ctx.nodes[arg].tag == N_INDEX) && ctx.nodes[arg].a.past > 0 { slot_readonly = slot_readonly || decay(value_of(the_node(ctx.nodes[arg].a))).readonly; }
            // A slice's elements lie where it points, as writable as it is.
            let t = ctx.types[rendered.ty];
            if t.kind == T_SLICE && formatter_for(rendered.ty, token).past == 0 { prepare_rendering(the_type(t.element), now.visit, token, raw.readonly || t.flags & 1 != 0, n, scope); }
            else { prepare_rendering(rendered.ty, now.visit, token, slot_readonly, n, scope); }
            // A variable a format overload takes by a writable reference may
            // change: it marks no length any more (spec 5.2).
            let user = formatter_for(decay(raw).ty, token);
            if user.past > 0 && ctx.nodes[arg].tag == N_NAME && ctx.nodes[arg].symbol.past > 0 {
                let p = ctx.types[symbol_type(the_symbol(ctx.nodes[second_child(ctx.specializations[the_spec(user)].parameters)].symbol))];
                let marked = the_symbol(ctx.nodes[arg].symbol);
                if p.kind == T_REFERENCE && p.flags & 1 == 0 && ctx.symbols[marked].length_root.past > 0 {
                    ctx.symbols[marked].length_root = MaybeSymbol {};
                    if marked < now.loop_mark { now.held_revision++; }
                }
            }
            e = ctx.edges[e - 1].next.past;
        }
        if name == "str" { ctx.nodes[n].builtin = 21; return Value { ty: text_type() }; }
        if name == "print" { ctx.nodes[n].builtin = 20; } else { ctx.nodes[n].builtin = 22; }
        return Value {};
    }
    // bytes_of(a) (spec 12): the element region of an array or slice of
    // fixed-size elements as bytes, a view never writable.
    if !member && name == "bytes_of" && lookup(callee, scope, 3).past == 0 {
        if child_count(n) != 1 { error_at(token, str("bytes_of takes 1 argument(s), ", child_count(n), " given")); }
        let arg = the_node(first_child(n));
        let v = decay(check_expression(arg, scope, MaybeType {}));
        let element = element_type(v.ty);
        if element.past == 0 || ctx.types[the_type(element)].size_class != 0 { error_at(ctx.nodes[arg].token, "bytes_of takes an array or slice of fixed-size elements"); }
        ctx.nodes[n].builtin = 29;
        return Value { ty: slice_type(byte_type(), true), root: v.root, readonly: true, inexact: v.inexact, held: v.held };
    }
    // A function of the program's named copy takes what the builtin does not
    // (a slice), as an overload beside it would.
    var user_copy = false;
    if !member && name == "copy" && child_count(n) == 1 && lookup(callee, scope, 3).past > 0 {
        let given = decay(check_expression(the_node(first_child(n)), scope, MaybeType {})).ty;
        user_copy = ctx.types[given].kind == T_SLICE;
        if user_copy { ctx.nodes[n].flags |= 512; }
    }
    if !member && !user_copy && (name == "assert" || name == "abort" || name == "exit" || name == "copy" || name == "default") {
        if name == "default" {
            let t = first_child(callee); if t.past == 0 { error_at(token, "default requires a type argument"); }
            let ty = resolve_type(the_node(t), scope);
            if contains_index(ty) { error_at(token, "cannot zero-fill an index type"); }
            if !has_default_value(ty) { error_at(token, "this type has no default value: it holds a reference without a declared default"); }
            // The value a T has before anything is written to it, its
            // declared field defaults applied (spec 4.2): zeroes where it
            // declares none.
            if declares_defaults(ty) {
                let d = default_value_node(ty, token);
                ctx.nodes[n] = ctx.nodes[d];
                return check_expression(n, scope, some_type(ty));
            }
            ctx.nodes[n].builtin = 27; return Value { ty: ty };
        }
        if child_count(n) != 1 { error_at(token, "builtin takes one argument"); }
        let arg = the_node(first_child(n)); let raw = check_expression(arg, scope, MaybeType {}); let v = decay(raw);
        if name == "assert" { require_fit(arg, v, boolean_type()); ctx.nodes[n].builtin = 23; return Value {}; }
        if name == "copy" { if (v.place.past == 0 && ctx.types[raw.ty].kind != T_REFERENCE) || ctx.types[v.ty].kind == T_SLICE { error_at(ctx.nodes[arg].token, "copy requires an owned stored value or its reference"); } ctx.nodes[n].builtin = 26; var result = v; result.place = MaybeSymbol {}; result.readonly = false; return result; }
        if name == "exit" { require_fit(arg, v, default_integer()); ctx.nodes[n].builtin = 25; }
        else { if element_type(v.ty) != some_type(byte_type()) { error_at(token, "abort requires text"); } ctx.nodes[n].builtin = 24; }
        now.da_unreached = true;
        return Value { ty: bottom_type() };
    }
    if member {
        // Lower UFCS once to a normal call. The receiver stays first, so both
        // type checking and generated evaluation keep source argument order.
        let function = node(N_NAME, ctx.nodes[callee].token);
        ctx.nodes[function].ns = ctx.nodes[callee].ns;
        // A member call names a function value as a call by name does, and
        // is an error (spec 7.6).
        let named = lookup(function, scope, 0).past;
        if named > 0 && is_funval_symbol((named - 1) as SymbolId) { error_at(ctx.nodes[callee].token, str("type parameter ", name, " is bound to a function value, which is called as ", name, "(...), not as a member")); }
        ctx.nodes[function].first = ctx.nodes[callee].first; ctx.nodes[function].last = ctx.nodes[callee].last;
        ctx.edges.push(Edge { value: the_node(ctx.nodes[callee].a), next: ctx.nodes[n].first });
        let edge = MaybeEdge { ctx.edges.len as EdgeEnd };
        ctx.nodes[n].first = edge; if ctx.nodes[n].last.past == 0 { ctx.nodes[n].last = edge; }
        ctx.nodes[n].a = some_node(function);
        if array_method { ctx.nodes[n].flags |= 256; }
        return check_call(n, scope, expected);
    }
    // A call of a function value bound where it is written (spec 7.6),
    // unless an inner type parameter of its name hides it (spec 11.1).
    let bound = lookup(callee, scope, 0).past;
    if bound > 0 && is_funval_symbol((bound - 1) as SymbolId) { return check_funval_call(n, scope, (bound - 1) as SymbolId, expected); }
    if bound > 0 && ctx.symbols[bound - 1].kind == 1 && ctx.symbols[bound - 1].decl.past == 0 && ctx.symbols[bound - 1].scope != 0 && lookup(callee, scope, 2).past > 0 && is_funval_symbol(the_symbol(lookup(callee, scope, 2))) {
        let t = ctx.symbols[bound - 1].ty;
        error_at(ctx.nodes[callee].token, str("type parameter ", name, " is bound to ", if t.past > 0 { "a type" } else { "no type" }, ", not a function"));
    }
    let found = lookup(callee, scope, 3);
    if found.past == 0 && !member && name == "embed_file" { return check_embed(n, scope); }
    if found.past == 0 {
        // goose's builtins (src/builtins.h) that goose-goose lacks.
        for builtin in ["hardware_threads", "thread_spawn", "thread_spawn_contained", "thread_wait", "qput", "qget", "qpoll", "qlimit", "move_from", "to_bytes", "bytes_of", "from_bytes", "embed_shader", "embed_file", "src_file", "src_line", "index_of", "range_index", "check_length", "chunk", "chunk_at", "pop_n", "alloc_index", "alloc_ref", "free", "alloc_slice", "realloc_slice", "free_slice", "take", "replace", "resume", "result"] {
            if name == builtin && !member { error_at(ctx.nodes[callee].token, str("not supported by goose-goose yet: the builtin ", name)); }
        }
        error_at(ctx.nodes[callee].token, str("unknown function '", name, "'"));
    }
    let s = the_symbol(found);
    if ctx.symbols[s].scope != 0 && ctx.symbols[s].state != 2 { error_at(ctx.nodes[callee].token, "nested function called before its declaration is reached"); }
    detach_funvals(n, scope);
    return checked_call(n, scope, s);
}
// A call of a function, or of the overloads a name has, resolved and
// checked: its value.
recursive fn checked_call(n: NodeId, scope: ScopeId, s: SymbolId) -> Value {
    let concrete = resolve_overload(s, n, scope);
    if ctx.nodes[the_node(ctx.symbols[concrete].decl)].flags & 4 != 0 { error_at(ctx.nodes[n].token, str("thread_fn ", ctx.tokens[ctx.symbols[concrete].token].text, " is spawned with thread_spawn, not called")); }
    add_default_arguments(concrete, n, scope);
    let id = check_function(concrete, some_node(n), scope);
    if ctx.specializations[id].returns_never { now.da_unreached = true; }
    ctx.checked_calls.push(CheckedCall { node: n, scope: scope, callee: id, caller: now.checking_function, statement: now.statement });
    check_shrinks(id, n, scope);
    ctx.nodes[n].callee = some_spec(id);
    // It binds function values: its C passes their frames (c_call).
    if ctx.nodes[n].c.past > 0 { ctx.nodes[n].builtin = BUILTIN_FUNVAL_BINDING; }
    let spec = ctx.specializations[id];
    return Value { ty: the_type(spec.result), root: spec.result_root, readonly: spec.result_readonly, growshrink: spec.result_growshrink, inexact: spec.result_inexact, held: spec.result_root, fields: spec.result_fields };
}
// Function values (spec 7.6). A block literal's type is the literal's where
// it is written: a block checked again writes it again, as its nested
// functions are declared again. A named function's is its symbol's, whose
// overloads each call of the value resolves among.
fn literal_type(n: NodeId, scope: ScopeId) -> TypeId {
    return intern_type(Type { kind: T_FUNCTION, count: scope, flags: 1, decl: some_node(n), bytes: 8, scope: scope });
}
fn named_function_type(s: SymbolId) -> TypeId {
    return intern_type(Type { kind: T_FUNCTION, flags: 2, decl: ctx.symbols[s].decl, owner: some_symbol(s), bytes: 8, scope: ctx.symbols[s].scope });
}
fn is_funval_symbol(s: SymbolId) -> bool {
    let ty = ctx.symbols[s].ty;
    return ctx.symbols[s].kind == 2 && ty.past > 0 && ctx.types[the_type(ty)].kind == T_FUNCTION;
}
// The function value an argument is by its form: a block literal, the name
// of a function value bound where it is written, or a function's name that
// no variable hides; none for any other argument.
fn funval_argument(n: NodeId, scope: ScopeId) -> MaybeType {
    let x = ctx.nodes[n];
    if x.tag == N_FUNVAL { return some_type(literal_type(n, scope)); }
    if x.tag != N_NAME || x.first.past > 0 { return MaybeType {}; }
    let v = lookup(n, scope, 2).past;
    if v > 0 { return if is_funval_symbol((v - 1) as SymbolId) { ctx.symbols[v - 1].ty } else { MaybeType {} }; }
    let f = lookup(n, scope, 3).past;
    if f > 0 { return some_type(named_function_type((f - 1) as SymbolId)); }
    return MaybeType {};
}
// A call's last arguments that are function values move to its c, apart
// from the arguments, which the parameters and their defaults then take in
// order; they bind the generic parameters the arguments leave unbound
// (specialize_signature). Each is annotated with its type, and a name of a
// bound one with its env symbol, which the call passes on.
fn detach_funvals(n: NodeId, scope: ScopeId) {
    if ctx.nodes[n].c.past == 0 {
        var keep = 0; var k = 0;
        var e = ctx.nodes[n].first.past;
        while e > 0 {
            k++;
            if funval_argument(ctx.edges[e - 1].value, scope).past == 0 { keep = k; }
            e = ctx.edges[e - 1].next.past;
        }
        if keep == k { return; }
        let values = node(N_BLOCK, ctx.nodes[n].token);
        var last_kept = 0 as EdgeEnd;
        e = ctx.nodes[n].first.past;
        var kept = 0;
        while kept < keep && e > 0 { last_kept = e; e = ctx.edges[e - 1].next.past; kept++; }
        ctx.nodes[values].first = MaybeEdge { e }; ctx.nodes[values].last = ctx.nodes[n].last;
        if last_kept > 0 { ctx.edges[last_kept - 1].next = MaybeEdge {}; ctx.nodes[n].last = MaybeEdge { last_kept }; }
        else { ctx.nodes[n].first = MaybeEdge {}; ctx.nodes[n].last = MaybeEdge {}; }
        ctx.nodes[n].c = some_node(values);
    }
    var e = ctx.nodes[the_node(ctx.nodes[n].c)].first.past;
    while e > 0 {
        let v = ctx.edges[e - 1].value;
        let ty = funval_argument(v, scope);
        if ty.past == 0 { error_at(ctx.nodes[v].token, "a function value must be a function name or block literal"); }
        ctx.nodes[v].symbol = MaybeSymbol {};
        if ctx.nodes[v].tag == N_NAME {
            let bound = lookup(v, scope, 2).past;
            if bound > 0 { ctx.nodes[v].symbol = MaybeSymbol { bound }; }
            else {
                let f = the_symbol(ctx.types[the_type(ty)].owner);
                if ctx.symbols[f].scope != 0 && ctx.symbols[f].state != 2 { error_at(ctx.nodes[v].token, "nested function passed before its declaration is reached"); }
                ctx.nodes[v].symbol = some_symbol(f);
            }
        }
        annotate(v, Value { ty: the_type(ty) });
        e = ctx.edges[e - 1].next.past;
    }
}
fn funval_count(call: NodeId) -> i64 {
    let values = ctx.nodes[call].c;
    return if ctx.nodes[call].tag == N_CALL && values.past > 0 { child_count(the_node(values)) } else { 0 };
}
// The env symbols of a specialization's function values, in its generic
// parameters' order: each a hidden parameter, the frame its value's
// function reaches its variables through, named as the parameter (spec
// 7.6: wherever F is in scope it names the function value).
fn register_funvals(id: SpecId, bindings: ScopeId, scope: ScopeId) {
    var found: SymbolId[>..<] = [];
    var s = ctx.scopes[bindings].last;
    while s > 0 {
        let b = ctx.symbols[s - 1];
        if b.kind == 1 && b.ty.past > 0 && ctx.types[the_type(b.ty)].kind == T_FUNCTION { found.push((s - 1) as SymbolId); }
        s = b.earlier;
    }
    if found.len == 0 { return; }
    let list = node(N_BLOCK, ctx.symbols[ctx.specializations[id].symbol].token);
    var k = found.len;
    while k > 0 {
        k--;
        let b = ctx.symbols[found[k]];
        let env = add_symbol(Symbol { token: b.token, ns: MaybeToken {}, kind: 2, decl: MaybeNode {}, scope: scope, ty: b.ty, state: 2, flags: SYMBOL_FUNVAL });
        let name = node(N_NAME, b.token);
        ctx.nodes[name].symbol = some_symbol(env);
        child(list, name);
    }
    ctx.specializations[id].funvals = some_node(list);
}
// A call of a function value (spec 7.6). A named function's is a call of
// that name, its frame the env symbol's. A block's body runs as a function
// of its own, an instance: its parameters (the block's, or `it` for one
// argument) bound to the arguments, a fresh copy of its body checked here,
// its names resolving where the block is written, whose function's frame
// is its parent; its value is the call's, checked without the type the
// call's value goes to, but a constant, or a choice of constants, adapts
// there as one written there would.
recursive fn check_funval_call(n: NodeId, scope: ScopeId, env: SymbolId, expected: MaybeType) -> Value {
    let token = ctx.nodes[n].token;
    let bound = ctx.types[symbol_type(env)];
    if ctx.nodes[n].flags & 128 != 0 { error_at(token, "a function value call cannot itself take a trailing block"); }
    if bound.flags == 2 {
        detach_funvals(n, scope);
        if ctx.nodes[n].c.past > 0 { error_at(token, "not supported by goose-goose yet: function values passed to a function value"); }
        let v = checked_call(n, scope, the_symbol(bound.owner));
        ctx.nodes[n].builtin = BUILTIN_FUNVAL_CALL; ctx.nodes[n].symbol = some_symbol(env);
        return v;
    }
    let literal = the_node(bound.decl);
    let written_in = bound.scope;
    let params = the_node(ctx.nodes[literal].a);
    let explicit = child_count(params) > 0;
    let count = child_count(n);
    if first_child(the_node(ctx.nodes[n].a)).past > 0 { error_at(token, "a block takes no type arguments"); }
    if explicit && child_count(params) != count { error_at(token, str("this function value takes ", child_count(params), " argument(s), ", count, " given")); }
    if !explicit && count > 1 { error_at(token, "a block with multiple arguments needs named parameters (x, y => ...)"); }
    // The instance's parameters, each typed where the block writes a type
    // (resolved where it is written), or by its argument's natural type.
    let parameters = node(N_BLOCK, ctx.nodes[params].token);
    if explicit {
        var p = ctx.nodes[params].first.past;
        while p > 0 {
            let param = ctx.edges[p - 1].value;
            var q = ctx.nodes[params].first.past;
            while q > 0 && q != p { if same_name(ctx.nodes[ctx.edges[q - 1].value].token, ctx.nodes[param].token) { error_at(ctx.nodes[param].token, str("duplicate parameter ", ctx.tokens[ctx.nodes[param].token].text, " of a block")); } q = ctx.edges[q - 1].next.past; }
            child(parameters, clone_tree(param));
            p = ctx.edges[p - 1].next.past;
        }
    } else if count == 1 { child(parameters, node(N_PARAM, synthetic_token(TK_NAME, "it", ctx.nodes[literal].token, 0))); }
    var p = ctx.nodes[parameters].first.past; var a = ctx.nodes[n].first.past;
    while p > 0 && a > 0 {
        let param = ctx.edges[p - 1].value; let arg = ctx.edges[a - 1].value;
        var ty = MaybeType {};
        if ctx.nodes[param].a.past > 0 {
            block_parameter_sizes(the_node(ctx.nodes[param].a), parameters);
            ty = some_type(resolve_type(the_node(ctx.nodes[param].a), written_in));
        }
        let v = check_expression(arg, scope, ty);
        if ty.past == 0 {
            let k = ctx.types[decay(v).ty].kind;
            if v.ty == 0 || k == T_VOID || k == T_BOTTOM || k == T_FUNCTION { error_at(ctx.nodes[arg].token, "cannot infer a type for this argument"); }
            ty = some_type(natural_argument_type(v));
        }
        let t = the_type(ty);
        require_fit(arg, v, parameter_type(v, t));
        if ctx.types[t].size_class > 0 && v.place.past > 0 { error_at(ctx.nodes[arg].token, "nonfixed value parameter needs a fresh value or explicit copy"); }
        if ctx.types[t].size_class > 0 { ctx.carried.push(Carried { function: now.checking_function, statement: now.statement, token: ctx.nodes[arg].token }); }
        ctx.nodes[param].ty = ty;
        p = ctx.edges[p - 1].next.past; a = ctx.edges[a - 1].next.past;
    }
    // The instance: a function of its own, its symbol private, in the scope
    // the block is written in, whose function's frame is its parent.
    let at = ctx.nodes[literal].token;
    let decl = node(N_FUNCTION, synthetic_token(TK_NAME, "block", at, 0));
    let body = clone_tree(the_node(ctx.nodes[literal].b));
    ctx.nodes[decl].a = some_node(parameters); ctx.nodes[decl].c = some_node(body);
    let symbol = add_symbol(Symbol { token: ctx.nodes[decl].token, ns: MaybeToken {}, kind: 5, decl: some_node(decl), scope: written_in, state: 2 });
    let fscope = scope_new(some_scope(written_in), MaybeSpec {});
    if ctx.scopes[fscope].depth <= ctx.scopes[scope].depth { ctx.scopes[fscope].depth = ctx.scopes[scope].depth + 1; }
    ctx.specializations.push(Specialization { symbol: symbol, body: some_node(body), scope: fscope, result: MaybeType {}, state: 1, parameters: parameters, caller: now.checking_function, instance: true });
    let id = (ctx.specializations.len - 1) as SpecId;
    ctx.scopes[fscope].function = some_spec(id);
    // Its returns leave the named function the block is written in.
    let writer = ctx.scopes[written_in].function;
    if writer.past > 0 { ctx.specializations[id].funval_target = if ctx.specializations[the_spec(writer)].instance { ctx.specializations[the_spec(writer)].funval_target } else { writer }; }
    p = ctx.nodes[parameters].first.past; a = ctx.nodes[n].first.past;
    while p > 0 && a > 0 {
        let param = ctx.edges[p - 1].value;
        let s = register_symbol(ctx.nodes[param].token, MaybeToken {}, 2, some_node(param), fscope, ctx.nodes[param].flags);
        let ty = the_type(ctx.nodes[param].ty);
        ctx.symbols[s].ty = some_type(ty); ctx.symbols[s].state = 2;
        ctx.symbols[s].readonly = syntax_readonly(ctx.nodes[param].a, written_in);
        let argument = ctx.nodes[ctx.edges[a - 1].value];
        ctx.symbols[s].held = argument.held; ctx.symbols[s].fields = argument.fields;
        ctx.symbols[s].root = parameter_root(ty, value_of(ctx.edges[a - 1].value));
        if ctx.types[ty].kind != T_REFERENCE && ctx.types[ty].kind != T_SLICE && contains_view(ty) { ctx.symbols[s].fields = MaybeEdge {}; }
        ctx.symbols[s].growshrink = argument.growshrink;
        ctx.symbols[s].inexact = argument.inexact;
        if ctx.types[ty].kind == T_REFERENCE || ctx.types[ty].kind == T_SLICE { ctx.symbols[s].readonly = ctx.symbols[s].readonly || argument_readonly(ty, ctx.edges[a - 1].value); }
        ctx.nodes[param].symbol = some_symbol(s);
        p = ctx.edges[p - 1].next.past; a = ctx.edges[a - 1].next.past;
    }
    let previous = now.checking_function; let previous_loop = now.loop_depth; let previous_statement = now.statement; let previous_break = now.break_seen;
    now.checking_function = some_spec(id); now.loop_depth = 0; enter_check(id);
    let da_tracked_mark = now.da_tracked; let da_unreached_mark = now.da_unreached;
    let returns = da_enter_body();
    let tail_node = ctx.nodes[body].a;
    let adapts = tail_node.past > 0 && adapting_value(the_node(tail_node), fscope);
    let tail = check_expression(body, fscope, if adapts { expected } else { MaybeType {} });
    if tail_node.past > 0 { mark_received(the_node(tail_node)); }
    ctx.specializations[id].returns_never = !da_leave_body(returns, da_tracked_mark, da_unreached_mark);
    now.check_depth--; now.checking_function = previous; now.loop_depth = previous_loop; now.statement = previous_statement; now.break_seen = previous_break;
    var result = decay(tail);
    if result.ty == 0 || ctx.types[result.ty].kind == T_BOTTOM { result = Value { ty: void_type() }; }
    let view = ctx.types[result.ty].kind == T_SLICE || ctx.types[result.ty].kind == T_REFERENCE;
    // The block's parameters and locals end with it (spec 7.6), as a bare
    // block's do.
    let root = content_root(result).past;
    if contains_view(result.ty) && root > 0 && ctx.scopes[ctx.symbols[root - 1].scope].function == some_spec(id) { error_at(ctx.nodes[if tail_node.past > 0 { the_node(tail_node) } else { body }].token, "block result refers to a local or temporary that has ended"); }
    ctx.specializations[id].result = some_type(result.ty);
    ctx.specializations[id].result_root = content_root(result);
    ctx.specializations[id].result_readonly = view && result.readonly;
    ctx.specializations[id].result_growshrink = result.growshrink;
    ctx.specializations[id].result_inexact = result.inexact;
    ctx.specializations[id].result_fields = result.fields;
    ctx.specializations[id].return_seen = true;
    ctx.specializations[id].state = 2;
    ctx.specializations[id].revision = now.view_revision;
    ctx.checked_calls.push(CheckedCall { node: n, scope: scope, callee: id, caller: now.checking_function, statement: now.statement });
    check_shrinks(id, n, scope);
    ctx.nodes[n].callee = some_spec(id); ctx.nodes[n].builtin = BUILTIN_FUNVAL_CALL; ctx.nodes[n].symbol = some_symbol(env);
    let spec = ctx.specializations[id];
    var v = Value { ty: result.ty, root: spec.result_root, readonly: spec.result_readonly, growshrink: spec.result_growshrink, inexact: spec.result_inexact, held: spec.result_root, fields: spec.result_fields };
    // A constant adapts where the call's value goes, as written there.
    if adapts && tail.known { v.known = true; v.bits = tail.bits; v.complemented = tail.complemented; }
    return v;
}
// In a block's own parameter types its parameters' names mean the
// parameters, as in a function's (spec 3.3): no array size names one.
recursive fn block_parameter_sizes(t: NodeId, parameters: NodeId) {
    let x = ctx.nodes[t];
    if x.tag == N_TYPE_ARRAY && x.b.past > 0 && ctx.nodes[the_node(x.b)].tag != N_TYPE { block_size_names(the_node(x.b), parameters); }
    if x.a.past > 0 && x.tag != N_NAME { block_parameter_sizes(the_node(x.a), parameters); }
    var e = x.first.past;
    while e > 0 { block_parameter_sizes(ctx.edges[e - 1].value, parameters); e = ctx.edges[e - 1].next.past; }
}
recursive fn block_size_names(n: NodeId, parameters: NodeId) {
    let x = ctx.nodes[n];
    if x.tag == N_NAME && x.flags & 1 == 0 {
        var p = ctx.nodes[parameters].first.past;
        while p > 0 { if same_name(ctx.nodes[ctx.edges[p - 1].value].token, x.token) { error_at(x.token, str("array size ", ctx.tokens[x.token].text, " names a parameter, not a constant")); } p = ctx.edges[p - 1].next.past; }
    }
    if x.a.past > 0 { block_size_names(the_node(x.a), parameters); }
    if x.b.past > 0 { block_size_names(the_node(x.b), parameters); }
}
// A call whose value is built where an expression's goes, through
// parentheses, an if's branches and a block's value (CALL_RECEIVED).
recursive fn mark_received(n: NodeId) {
    let x = ctx.nodes[n];
    if x.tag == N_CALL { ctx.nodes[n].flags |= CALL_RECEIVED; return; }
    if x.tag == N_UNARY && ctx.tokens[x.token].text == "(" && x.a.past > 0 { mark_received(the_node(x.a)); }
    if x.tag == N_IF && x.c.past > 0 { mark_received(the_node(x.b)); mark_received(the_node(x.c)); }
    if x.tag == N_BLOCK && x.a.past > 0 { mark_received(the_node(x.a)); }
}
// A value that adapts to where it goes: a constant, an expression of
// literals, a choice of constants, null, or a function value's call, whose
// block's constant adapts as written there.
recursive fn adapting_value(n: NodeId, scope: ScopeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_FLOAT || x.tag == N_NULL || literals_alone(n) || constant_choice(n) { return true; }
    if x.tag == N_UNARY && x.a.past > 0 { return adapting_value(the_node(x.a), scope); }
    if x.tag == N_CALL && x.a.past > 0 && ctx.nodes[the_node(x.a)].tag == N_NAME {
        let named = lookup(the_node(x.a), scope, 0).past;
        return named > 0 && is_funval_symbol((named - 1) as SymbolId);
    }
    return x.tag == N_BINARY && x.a.past > 0 && x.b.past > 0 && adapting_value(the_node(x.a), scope) && adapting_value(the_node(x.b), scope);
}
// A return in a block (spec 7.6, 7.9) leaves the named function the block
// is written in, target, and every call in between: its value is that
// function's result, and a reference it gives may not be rooted in any of
// those calls, the block's own among them.
fn funval_return(n: NodeId, v: Value, target: SpecId, token: TokenId) {
    let spec = the_spec(now.checking_function);
    ctx.nodes[n].callee = some_spec(target);
    ctx.specializations[target].unwind_target = true;
    add_unwind(spec, target);
    let result = the_type(ctx.specializations[target].result);
    if tuple_nonfixed(result) { error_at(token, "not supported by goose-goose yet: a block's return of several results, one not fixed-size"); }
    // The calls the return leaves are those being checked above target.
    let root = content_root(received(v, result)).past;
    if contains_view(result) && root > 0 && ctx.symbols[root - 1].scope != 0 {
        let owner = ctx.scopes[ctx.symbols[root - 1].scope].function;
        var k = now.check_depth;
        if k > ctx.check_stack.len { k = ctx.check_stack.len; }
        while k > 0 {
            k--;
            let leaves = ctx.check_stack[k];
            if leaves == target { break; }
            if some_spec(leaves) == owner { error_at(token, str("returning a reference rooted in ", ctx.tokens[ctx.symbols[root - 1].token].text, ", which dies with the call of ", ctx.tokens[ctx.symbols[ctx.specializations[leaves].symbol].token].text, " that this return leaves")); }
        }
    }
}
// Definite assignment (spec 4.4). A local declared without a value is
// tracked: whether it is assigned on every path to where the checker is,
// and whether it may be on some. A branch saves every tracked local's
// state, a header first that says whether that point was reached and how
// many follow; where paths meet their states join: assigned where each
// path reached assigned it, maybe where one did. A loop's breaks and
// continues, a body's returns, join in states of their own.
struct DaState { assigned: bool, maybe: bool, count: i64 = 0 }
struct DaLoop { breaks: i64, continues: i64, early: bool }
fn da_put(i: i64, f: DaState) {
    if i >= 0 && i < ctx.da_saved.len { ctx.da_saved[i] = f; } else { ctx.da_saved.push(f); }
}
fn da_get(i: i64) -> DaState {
    if i >= 0 && i < ctx.da_saved.len { return ctx.da_saved[i]; }
    return DaState { assigned: false, maybe: false };
}
fn da_tracked_at(k: i64) -> MaybeSymbol {
    if k >= 0 && k < ctx.da_tracked.len { return some_symbol(ctx.da_tracked[k]); }
    return MaybeSymbol {};
}
// The current state, saved: where it is.
fn da_save() -> i64 {
    let at = now.da_top;
    let n = now.da_tracked;
    da_put(at, DaState { assigned: !now.da_unreached, maybe: false, count: n });
    for k in n {
        let s = da_tracked_at(k).past;
        da_put(at + 1 + k, if s > 0 { DaState { assigned: ctx.symbols[s - 1].assigned, maybe: ctx.symbols[s - 1].maybe } } else { DaState { assigned: false, maybe: false } });
    }
    now.da_top = at + 1 + n;
    return at;
}
// A state no path reaches, where others join.
fn da_nowhere() -> i64 {
    let at = da_save();
    da_clear(at);
    return at;
}
fn da_clear(at: i64) {
    let h = da_get(at);
    da_put(at, DaState { assigned: false, maybe: false, count: h.count });
    for k in h.count { da_put(at + 1 + k, DaState { assigned: true, maybe: false }); }
}
fn da_pop(at: i64) { now.da_top = at; }
fn da_set(s: SymbolId, assigned: bool, maybe: bool) {
    if ctx.symbols[s].assigned == assigned && ctx.symbols[s].maybe == maybe { return; }
    ctx.symbols[s].assigned = assigned; ctx.symbols[s].maybe = maybe;
    // A nested function called after this is checked again (recheck_nested).
    now.da_revision++;
}
// The current state becomes the saved one.
fn da_restore(at: i64) {
    let h = da_get(at);
    for k in h.count {
        let s = da_tracked_at(k).past;
        if s > 0 && k < now.da_tracked { let f = da_get(at + 1 + k); da_set((s - 1) as SymbolId, f.assigned, f.maybe); }
    }
    now.da_unreached = !h.assigned;
}
// The current state joins the saved one.
fn da_join(at: i64) {
    let h = da_get(at);
    let here = !now.da_unreached; let there = h.assigned;
    for k in h.count {
        let s = da_tracked_at(k).past;
        if s == 0 || k >= now.da_tracked { continue; }
        let f = da_get(at + 1 + k);
        let sym = ctx.symbols[s - 1];
        da_set((s - 1) as SymbolId, (!here || sym.assigned) && (!there || f.assigned), (here && sym.maybe) || (there && f.maybe));
    }
    now.da_unreached = !here && !there;
}
// The saved state joins the current one (a break's, a return's).
fn da_gather(at: i64) {
    let h = da_get(at);
    let here = !now.da_unreached; let there = h.assigned;
    for k in h.count {
        let s = da_tracked_at(k).past;
        let f = da_get(at + 1 + k);
        if s == 0 || k >= now.da_tracked { continue; }
        let sym = ctx.symbols[s - 1];
        da_put(at + 1 + k, DaState { assigned: (!here || sym.assigned) && (!there || f.assigned), maybe: (here && sym.maybe) || (there && f.maybe) });
    }
    da_put(at, DaState { assigned: here || there, maybe: false, count: h.count });
}
// Whether the current state is the saved one.
fn da_same(at: i64) -> bool {
    let h = da_get(at);
    if h.assigned == now.da_unreached { return false; }
    for k in h.count {
        let s = da_tracked_at(k).past;
        if s == 0 || k >= now.da_tracked { continue; }
        let f = da_get(at + 1 + k);
        if ctx.symbols[s - 1].assigned != f.assigned || ctx.symbols[s - 1].maybe != f.maybe { return false; }
    }
    return true;
}
// The current state into a saved place, of the size it was saved with.
fn da_store(at: i64) {
    let h = da_get(at);
    da_put(at, DaState { assigned: !now.da_unreached, maybe: false, count: h.count });
    for k in h.count {
        let s = da_tracked_at(k).past;
        if s > 0 { da_put(at + 1 + k, DaState { assigned: ctx.symbols[s - 1].assigned, maybe: ctx.symbols[s - 1].maybe }); }
    }
}
// A loop's turn ends: what the continues left joins its end, and the state
// at its head is widened by that; whether that changed it, so that the body
// is checked again from there (spec 4.4: an earlier iteration may have
// assigned a `let` declared outside the loop).
fn da_turn(entry: i64) -> bool {
    da_join(da_loop().continues);
    let h = da_get(entry);
    let here = !now.da_unreached; let there = h.assigned;
    var changed = here && !there;
    for k in h.count {
        let s = da_tracked_at(k).past;
        if s == 0 || k >= now.da_tracked { continue; }
        let f = da_get(entry + 1 + k);
        let sym = ctx.symbols[s - 1];
        let assigned = (!here || sym.assigned) && (!there || f.assigned);
        let maybe = (here && sym.maybe) || (there && f.maybe);
        if there && (assigned != f.assigned || maybe != f.maybe) { changed = true; }
        da_put(entry + 1 + k, DaState { assigned: assigned, maybe: maybe });
    }
    da_put(entry, DaState { assigned: here || there, maybe: false, count: h.count });
    return changed;
}
fn da_leave_loop() { now.da_loop_depth--; }
// Lets declared outside a recursive cycle that one of its members assigns,
// which every activation shares (spec 4.4, 7.8).
fn da_cycle_lets() {
    for k in now.da_tracked {
        let t = da_tracked_at(k).past;
        if t == 0 { continue; }
        let sym = ctx.symbols[t - 1];
        let owner = ctx.scopes[sym.scope].function;
        if sym.flags & 1 != 0 || sym.assigner.past == 0 || sym.assigner == owner { continue; }
        if ctx.specializations[the_spec(sym.assigner)].in_cycle && (owner.past == 0 || !ctx.specializations[the_spec(owner)].in_cycle) { error_at(sym.token, str("cannot assign to let ", ctx.tokens[sym.token].text, ", which may be assigned already: a recursive cycle assigns it, and its activations share it")); }
    }
}
// A local declared without a value starts unassigned.
fn da_track(s: SymbolId) {
    ctx.symbols[s].uninit = true; ctx.symbols[s].assigned = false; ctx.symbols[s].maybe = false;
    let k = now.da_tracked;
    if k >= 0 && k < ctx.da_tracked.len { ctx.da_tracked[k] = s; } else { ctx.da_tracked.push(s); }
    now.da_tracked++;
}
// A loop or a block being checked: where its breaks and continues join.
fn da_enter_loop(early: bool) -> i64 {
    let breaks = da_nowhere(); let continues = da_nowhere();
    let frame = DaLoop { breaks: breaks, continues: continues, early: early };
    let d = now.da_loop_depth;
    if d >= 0 && d < ctx.da_loops.len { ctx.da_loops[d] = frame; } else { ctx.da_loops.push(frame); }
    now.da_loop_depth++;
    return breaks;
}
fn da_loop() -> DaLoop {
    let d = now.da_loop_depth - 1;
    if d >= 0 && d < ctx.da_loops.len { return ctx.da_loops[d]; }
    return DaLoop { breaks: -1, continues: -1, early: false };
}
// A break leaves the innermost loop or block, a continue goes on to the
// innermost loop: each takes the state where it is there.
fn da_exit(is_break: bool) {
    var d = now.da_loop_depth - 1;
    while d >= 0 && d < ctx.da_loops.len {
        let frame = ctx.da_loops[d];
        if is_break { da_gather(frame.breaks); break; }
        if !frame.early { da_gather(frame.continues); break; }
        d--;
    }
    now.da_unreached = true;
}
// A body's check begins where its function's returns will join: it runs in
// the caller's state, from a reached point; its own locals end with it.
fn da_enter_body() -> i64 {
    let returns = da_nowhere();
    let d = now.check_depth - 1;
    if d >= 0 && d < ctx.check_stack.len { ctx.specializations[ctx.check_stack[d]].da_revision = now.da_revision; }
    while ctx.da_returns.len <= d { ctx.da_returns.push(-1); }
    if d >= 0 && d < ctx.da_returns.len { ctx.da_returns[d] = returns; }
    now.da_unreached = false;
    return returns;
}
// The body's end: its last state joins its returns', which is what a call
// of it leaves; whether it may return.
fn da_leave_body(returns: i64, tracked: i64, unreached: bool) -> bool {
    da_join(returns);
    let returns_ever = !now.da_unreached;
    da_pop(returns);
    now.da_tracked = tracked;
    now.da_unreached = unreached || !returns_ever;
    return returns_ever;
}
// A return joins the returns of the function it leaves: the one being
// checked, or for a return in a block the named function it leaves.
fn da_return(target: SpecId) {
    var d = now.check_depth - 1;
    if d >= ctx.check_stack.len { d = ctx.check_stack.len - 1; }
    while d >= 0 && ctx.check_stack[d] != target { d--; }
    if d >= 0 && d < ctx.da_returns.len && ctx.da_returns[d] >= 0 { da_gather(ctx.da_returns[d]); }
    now.da_unreached = true;
}
// The body of id is being checked, within those being checked: a stack
// that never shrinks, as no table of ctx does while the checker runs.
fn enter_check(id: SpecId) {
    let depth = now.check_depth;
    if depth >= 0 && depth < ctx.check_stack.len { ctx.check_stack[depth] = id; } else { ctx.check_stack.push(id); }
    now.check_depth++;
}
// Adds target to what a call of spec may unwind to; whether it was new.
fn add_unwind(spec: SpecId, target: SpecId) -> bool {
    var u = ctx.specializations[spec].unwinds;
    while u > 0 { if ctx.unwinds[u - 1].target == target { return false; } u = ctx.unwinds[u - 1].next; }
    ctx.unwinds.push(Unwind { target: target, next: ctx.specializations[spec].unwinds });
    ctx.specializations[spec].unwinds = ctx.unwinds.len as UnwindEnd;
    return true;
}
// What each call may unwind to: what its callee's calls may, but the
// function that catches it, through the calls in between.
fn settle_unwinds() {
    if ctx.unwinds.len == 0 { return; }
    var changed = true;
    while changed {
        changed = false;
        for call in ctx.checked_calls {
            let caller = ctx.scopes[call.scope].function;
            if caller.past == 0 { continue; }
            var u = ctx.specializations[call.callee].unwinds;
            while u > 0 {
                let t = ctx.unwinds[u - 1].target;
                if some_spec(t) != caller && add_unwind(the_spec(caller), t) { changed = true; }
                u = ctx.unwinds[u - 1].next;
            }
        }
    }
}
// `embed_file(path)` (spec 12): the bytes of a file, read now, relative to
// the file of the call, a view of static data. The path is a string
// literal, or a `let` or `const` global initialized with one. The value's
// bits are the file's place among ctx.embeds.
fn check_embed(n: NodeId, scope: ScopeId) -> Value {
    let token = ctx.nodes[n].token;
    let count = child_count(n);
    if count != 1 { error_at(token, str("embed_file takes 1 argument(s), ", count, " given")); }
    let arg = the_node(first_child(n));
    var literal = MaybeNode {};
    if ctx.nodes[arg].tag == N_STRING { literal = some_node(arg); }
    else if ctx.nodes[arg].tag == N_NAME {
        let s = lookup(arg, scope, 2).past;
        if s > 0 && ctx.symbols[s - 1].scope == 0 && ctx.symbols[s - 1].flags & 1 == 0 {
            let values = ctx.nodes[the_node(ctx.symbols[s - 1].decl)].b;
            if values.past > 0 && child_count(the_node(values)) == 1 {
                let value = the_node(first_child(the_node(values)));
                if ctx.nodes[value].tag == N_STRING { literal = some_node(value); }
            }
        }
    }
    if literal.past == 0 { error_at(ctx.nodes[arg].token, "embed_file takes a string literal, or a let or const global initialized with one"); }
    let text = ctx.tokens[ctx.nodes[the_node(literal)].token].text;
    let base = if is_absolute_source(text) { "" } else { directory(ctx.sources[ctx.tokens[token].file].path) };
    let path = normalized(str(base, text));
    var index = ctx.embeds.len;
    for e, i in ctx.embeds { if e.path == path { index = i; } }
    if index == ctx.embeds.len {
        let name = own_text(path);
        // Read apart: an extern given a growable array may shrink it, and no
        // table of ctx shrinks while the checker runs.
        var bytes: u8[>..] = [];
        if !read_file(name, bytes) { error_at(token, str("embed_file: cannot open ", text)); }
        ctx.embeds.push(Embed { path: name, data: own_text(bytes) });
    }
    ctx.nodes[n].builtin = 28;
    return Value { ty: slice_type(byte_type(), true), readonly: true, bits: index as u64 };
}
// Rendering a type (spec 3.7): each type it reaches, where the user has a
// `format(out, v)` for it, is rendered by that function, which is checked
// here; the others render structurally, their parts in turn.
// A user's format runs in the middle of the rendering: what it shrinks is
// checked as a call's shrinks are, against what the call holds (spec 3.7,
// 5.1); one taking its value by reference is checked as writable as the
// storage it is given, a read-only one where that is (spec 9.5).
recursive fn prepare_rendering(ty: TypeId, visit: i64, token: TokenId, readonly: bool, call: NodeId, scope: ScopeId) {
    let user = formatter_for(ty, token);
    if user.past > 0 {
        var id = the_spec(user);
        if readonly { id = read_only_formatter(id, ty, token); }
        ctx.checked_calls.push(CheckedCall { node: call, scope: scope, callee: id, caller: now.checking_function, statement: now.statement });
        check_shrinks(id, call, scope);
        // What it shrinks may not be what a rendered argument lies in or
        // refers into, nor the builder it renders into (spec 3.7).
        var e = ctx.specializations[id].shrinks.past;
        while e > 0 {
            let shrunk = some_symbol(ctx.shrinks[e - 1].root);
            var a = ctx.nodes[call].first.past;
            while a > 0 {
                let v = value_of(ctx.edges[a - 1].value);
                if v.root == shrunk || v.held == shrunk || v.place == shrunk { error_at(token, "a format overload shrinks what the rendering is walking"); }
                a = ctx.edges[a - 1].next.past;
            }
            e = ctx.shrinks[e - 1].next.past;
        }
        if ctx.specializations[id].shrinks_out && ctx.nodes[call].builtin == 22 {
            let builder = decay(value_of(the_node(first_child(call))));
            if builder.root.past > 0 { check_shrink(the_symbol(builder.root), byte_type(), scope, token, false, true, call, str("call ", ctx.tokens[ctx.symbols[ctx.specializations[id].symbol].token].text, ", which shrinks")); }
        }
        return;
    }
    if ctx.types[ty].view_visit == visit { return; }
    ctx.types[ty].view_visit = visit;
    let t = ctx.types[ty];
    if t.kind == T_REFERENCE || t.kind == T_SLICE { prepare_rendering(the_type(t.element), visit, token, t.flags & 1 != 0, call, scope); return; }
    if t.kind == T_ARRAY { prepare_rendering(the_type(t.element), visit, token, readonly, call, scope); return; }
    if t.kind != T_STRUCT { return; }
    var f = t.first.past;
    while f > 0 { prepare_rendering(ctx.fielddefs[f - 1].ty, visit, token, readonly || ctx.fielddefs[f - 1].flags & (2 | FIELD_CONST_TYPE) != 0, call, scope); f = ctx.fielddefs[f - 1].next.past; }
}
// The user's format of a type taking its value by a writable reference,
// given a read-only value: specialized for that, as a call with a read-only
// argument would be.
recursive fn read_only_formatter(id: SpecId, ty: TypeId, token: TokenId) -> SpecId {
    let symbol = ctx.specializations[id].symbol;
    let parameter = the_symbol(ctx.nodes[second_child(ctx.specializations[id].parameters)].symbol);
    let pt = ctx.types[symbol_type(parameter)];
    if pt.kind != T_REFERENCE || pt.flags & 1 != 0 { return id; }
    // A call of two arguments, an out and the value, both checked already.
    let scope = scope_new(some_scope(global_scope()), MaybeSpec {});
    let out_place = some_symbol(add_symbol(Symbol { token: token, ns: MaybeToken {}, kind: 4, decl: MaybeNode {}, scope: scope, ty: some_type(text_type()), state: 2 }));
    let value_place = some_symbol(add_symbol(Symbol { token: token, ns: MaybeToken {}, kind: 4, decl: MaybeNode {}, scope: scope, ty: some_type(ty), state: 2 }));
    let call = node(N_CALL, token);
    ctx.nodes[call].a = some_node(node(N_NAME, ctx.symbols[symbol].token));
    let out = node(N_NAME, token);
    ctx.nodes[out].ty = some_type(text_type()); ctx.nodes[out].place = out_place; ctx.nodes[out].root = out_place; ctx.nodes[out].checked = true;
    let value = node(N_NAME, token);
    ctx.nodes[value].ty = some_type(ty); ctx.nodes[value].place = value_place; ctx.nodes[value].root = value_place; ctx.nodes[value].readonly = true; ctx.nodes[value].checked = true;
    child(call, out); child(call, value);
    return check_function(symbol, some_node(call), scope);
}
// The spelling of a type a format overload's parameter may name, as its
// syntax is written; empty where none is.
fn rendered_name(ty: TypeId) -> const u8[:] {
    let t = ctx.types[ty];
    if t.kind == T_STRUCT { return ctx.tokens[ctx.nodes[the_node(t.decl)].token].text; }
    if t.kind == T_BOOL { return "bool"; }
    if t.kind == T_FLOAT { return if t.bytes == 4 { "f32" } else { "f64" }; }
    if t.kind == T_INTEGER && !is_index(ty) {
        let u = t.flags & INT_UNSIGNED != 0;
        if t.bytes == 1 { return if u { "u8" } else { "i8" }; }
        if t.bytes == 2 { return if u { "u16" } else { "i16" }; }
        if t.bytes == 4 { return if u { "u32" } else { "i32" }; }
        return if u { "u64" } else { "i64" };
    }
    return "";
}
// The user's `format(out: u8[>..]&, v: T)` for a type, T by value or by
// reference, in the namespace the type is declared in, then global (spec
// 3.7): its specialization, checked. A generic one whose value parameter
// is a pattern of the type's generic struct is not supported yet; one of a
// bare type variable changes no rendering.
recursive fn formatter_for(ty: TypeId, token: TokenId) -> MaybeSpec {
    let state = ctx.types[ty].format_state;
    if state == 2 { return ctx.types[ty].formatter; }
    if state != 0 { return MaybeSpec {}; }
    ctx.types[ty].format_state = 1;
    let t = ctx.types[ty];
    let name = rendered_name(ty);
    var ns = MaybeToken {};
    if t.kind == T_STRUCT { ns = ctx.nodes[the_node(t.decl)].ns; }
    let limit = ctx.symbols.len;
    var found = MaybeSymbol {};
    for pass in 2 {
        if pass == 0 && ns.past == 0 { continue; }
        for i in limit {
            let s = ctx.symbols[i];
            if s.kind != 3 || s.scope != 0 || ctx.tokens[s.token].text != "format" || s.decl.past == 0 { continue; }
            if pass == 0 && !same_namespace(s.ns, ns) { continue; }
            if pass == 1 && s.ns.past > 0 { continue; }
            let d = ctx.nodes[the_node(s.decl)];
            if d.tag != N_FUNCTION || child_count(the_node(d.a)) != 2 || d.flags & 2 != 0 { continue; }
            // The value parameter's type, through a reference.
            var core = ctx.nodes[second_child(the_node(d.a))].a;
            if core.past == 0 { continue; }
            if ctx.nodes[the_node(core)].tag == N_TYPE_REF { core = ctx.nodes[the_node(core)].a; }
            let c = ctx.nodes[the_node(core)];
            let plausible = (c.tag == N_TYPE && name.len > 0 && ctx.tokens[c.token].text == name) || (c.tag == N_TYPE_SLICE && t.kind == T_SLICE) || (c.tag == N_TYPE_ARRAY && t.kind == T_ARRAY);
            if !plausible { continue; }
            if d.first.past > 0 {
                if c.tag == N_TYPE && c.first.past > 0 && t.kind == T_STRUCT && t.template.past > 0 { error_at(token, "not supported by goose-goose yet: a generic format overload of a generic struct"); }
                continue;
            }
            let out_param = ctx.nodes[the_node(first_child(the_node(d.a)))].a;
            if out_param.past == 0 { continue; }
            let first = resolve_type(the_node(out_param), s.scope);
            let second = resolve_type(the_node(ctx.nodes[second_child(the_node(d.a))].a), s.scope);
            let out = ctx.types[first];
            if out.kind != T_REFERENCE || the_type(out.element) != text_type() { continue; }
            if second == ty || (ctx.types[second].kind == T_REFERENCE && the_type(ctx.types[second].element) == ty) { found = some_symbol(i as SymbolId); break; }
        }
        if found.past > 0 { break; }
    }
    if found.past == 0 { return MaybeSpec {}; }
    if ctx.nodes[the_node(ctx.symbols[the_symbol(found)].decl)].flags & 4 != 0 { error_at(token, "thread_fn format is spawned with thread_spawn, not called"); }
    // A format taking its value by value is given a copy (spec 3.7), which a
    // value not fixed-size is never given implicitly (spec 4.1).
    let taken = resolve_type(the_node(ctx.nodes[second_child(the_node(ctx.nodes[the_node(ctx.symbols[the_symbol(found)].decl)].a))].a), ctx.symbols[the_symbol(found)].scope);
    if ctx.types[taken].kind != T_REFERENCE && ctx.types[ty].size_class > 0 { error_at(token, str(rendered_name(ty), " is not fixed-size and is not copied implicitly into the format overload taking it by value")); }
    let id = check_function(the_symbol(found), MaybeNode {}, global_scope());
    ctx.types[ty].format_state = 2; ctx.types[ty].formatter = some_spec(id);
    return some_spec(id);
}
recursive fn check_function(symbol: SymbolId, call: MaybeNode, caller_scope: ScopeId) -> SpecId {
    let decl = the_node(ctx.symbols[symbol].decl);
    if ctx.nodes[decl].first.past > 0 { error_at(ctx.nodes[decl].token, "not supported by goose-goose yet: generic functions"); }
    if ctx.nodes[decl].flags & FN_REQUIRES != 0 { error_at(ctx.nodes[decl].token, "not supported by goose-goose yet: requires"); }
    let qualifiers = ctx.nodes[decl].flags & FN_UNSUPPORTED;
    if qualifiers != 0 {
        let word = if qualifiers & FN_TRUSTED != 0 { "trusted (linear handles)" } else if qualifiers & FN_CHECKFREE != 0 { "checkfree, which needs goose's bounds-check elimination" } else if qualifiers & FN_EXPORT != 0 { "export" } else { "coroutines" };
        error_at(ctx.nodes[decl].token, str("not supported by goose-goose yet: ", word));
    }
    let params = the_node(ctx.nodes[decl].a);
    // Where there is no call, its flags are of no argument.
    var arguments = MaybeEdge {}; var call_flags = 0;
    if call.past > 0 {
        let c = the_node(call);
        if child_count(params) != child_count(c) { error_at(ctx.nodes[c].token, "argument count mismatch"); }
        arguments = ctx.nodes[c].first; call_flags = ctx.nodes[c].flags;
    }
    var actual = arguments.past;
    var p = ctx.nodes[params].first.past;
    while p > 0 {
        let parameter = ctx.edges[p - 1].value;
        if ctx.nodes[parameter].a.past == 0 { error_at(ctx.nodes[parameter].token, "not supported by goose-goose yet: inferred parameter types"); }
        let expected = resolve_type(the_node(ctx.nodes[parameter].a), ctx.symbols[symbol].scope);
        // Only fixed-size values cross to C by value (spec 7.10).
        if ctx.nodes[decl].flags & 2 != 0 && ctx.types[expected].size_class != 0 { error_at(ctx.nodes[parameter].token, str("parameter ", ctx.tokens[ctx.nodes[parameter].token].text, " of an extern fn cannot cross to C: only fixed-size values cross by value")); }
        // A builder (`u8[>..]&`) reaches C as goose's gs_rref, which C grows
        // on goose's runtime's data stacks (goose.h): only the runtime's own
        // externs, which take goose-goose's, may have one.
        if ctx.nodes[decl].flags & 2 != 0 && ctx.types[expected].kind == T_REFERENCE && ctx.types[the_type(ctx.types[expected].element)].size_class > 0 {
            let symbol_name = ctx.tokens[the_token(if ctx.nodes[decl].foreign_name.past > 0 { ctx.nodes[decl].foreign_name } else { some_token(ctx.nodes[decl].token) })].text;
            if !runtime_extern(symbol_name) { error_at(ctx.nodes[parameter].token, "not supported by goose-goose yet: a resizable array's reference crossing to C, which C grows on goose's runtime's data stacks"); }
        }
        if actual > 0 {
            let arg = ctx.edges[actual - 1].value;
            let v = if call_flags & 512 != 0 || (actual == arguments.past && call_flags & 256 != 0) { value_of(arg) } else { check_expression(arg, caller_scope, some_type(expected)) };
            require_fit(arg, v, if ctx.nodes[decl].flags & 2 != 0 { expected } else { parameter_type(v, expected) });
            if ctx.types[expected].kind == T_REFERENCE && ctx.types[expected].flags & 1 == 0 && !v.readonly { let c = named_constant(arg); if c.past > 0 { ctx.symbols[the_symbol(c)].written = some_token(ctx.nodes[arg].token); } }
            // A C function's parameter has exactly its declared constness.
            if ctx.nodes[decl].flags & 2 != 0 { check_slot(v, expected, false, ctx.nodes[arg].token); }
            if ctx.types[expected].size_class > 0 && v.place.past > 0 { error_at(ctx.nodes[arg].token, "nonfixed value parameter needs a fresh value or explicit copy"); }
            if ctx.types[expected].size_class > 0 { ctx.carried.push(Carried { function: now.checking_function, statement: now.statement, token: ctx.nodes[arg].token }); }
            actual = ctx.edges[actual - 1].next.past;
        }
        p = ctx.edges[p - 1].next.past;
    }
    check_distinct(symbol, decl, call);
    // What each argument gives its parameter, which a specialization of the
    // function made for the same is to have (below), in ctx.given, which
    // nothing checked meanwhile overwrites.
    let given = given_by(symbol, params, arguments);
    // A provisional record closes recursion before the body is checked.
    // The function's own, in the order they were made.
    var next_spec = ctx.symbols[symbol].first_spec;
    // Of a function nested in none, the first one made for what this call
    // gives is found by its hash; it comes first, unless one being checked
    // was made before it, where the walk below starts.
    if symbol_function(symbol).past == 0 && call.past > 0 {
        let found = spec_lookup(symbol, given);
        let pending = pending_spec(symbol);
        if found.past > 0 && (pending.past == 0 || found.past < pending.past) { recheck_nested(the_spec(found)); spec_insert(the_spec(found)); return the_spec(found); }
        next_spec = pending.past as SpecEnd;
    }
    while next_spec > 0 {
        let i = next_spec - 1;
        next_spec = ctx.specializations[i].next_same;
        let existing = ctx.specializations[i];
        if existing.symbol == symbol {
            let same_id = i as SpecId;
            var same = true;
            var pe = ctx.nodes[existing.parameters].first.past;
            var k = 0;
            while pe > 0 && k < given && k < ctx.given.len && same {
                let ps = ctx.symbols[the_symbol(ctx.nodes[ctx.edges[pe - 1].value].symbol)];
                let g = ctx.given[k];
                if ps.growshrink != g.growshrink && !(existing.state == 1 && !g.growshrink) { same = false; }
                if g.kind == 1 || g.kind == 2 {
                    if ps.root != g.root { same = false; }
                    if g.kind == 2 && ps.readonly != g.readonly { same = false; }
                } else if g.kind == 3 && ps.held != g.held {
                    // A holder passed by value can contain longer-lived views
                    // than the body's conservative bound, including literals.
                    // Array references still retain their storage identity.
                    if existing.state != 1 || !root_outlives(g.held, ps.held) { same = false; }
                }
                pe = ctx.edges[pe - 1].next.past; k++;
            }
            if existing.state != 1 { if !same { continue; } recheck_nested(same_id); return same_id; }
            // Provenance from outside the recursion (roots no activation of
            // this function owns) makes a specialization of its own, whose
            // recursive calls give it that provenance again.
            if !same && given_outside(symbol, given) { continue; }
            if !same { error_at(ctx.nodes[the_node(call)].token, "not supported by goose-goose yet: recursive arguments broaden reference provenance"); }
            if ctx.nodes[decl].flags & 1 == 0 { error_at(ctx.nodes[decl].token, "recursive cycle requires recursive fn"); }
            var cycle = now.checking_function.past;
            while cycle > 0 {
                ctx.specializations[cycle - 1].in_cycle = true;
                let member = ctx.specializations[cycle - 1];
                let cycle_decl = the_node(ctx.symbols[member.symbol].decl);
                if ctx.nodes[cycle_decl].b.past == 0 && member.result.past > 0 && ctx.types[the_type(member.result)].kind == T_REFERENCE { error_at(ctx.nodes[cycle_decl].token, "a recursive cycle needs an explicit reference result type"); }
                if cycle - 1 == same_id { break; } cycle = member.caller.past;
            }
            da_cycle_lets();
            if existing.result.past == 0 { ctx.specializations[same_id].result = some_type(void_type()); }
            if contains_view(the_type(ctx.specializations[same_id].result)) {
                if !existing.return_seen { error_at(ctx.nodes[the_node(call)].token, "not supported by goose-goose yet: recursive reference result before a checked return"); }
                ctx.specializations[same_id].result_used = true;
            }
            return same_id;
        }
    }
    var result = MaybeType {};
    if ctx.nodes[decl].b.past > 0 {
        let results = the_node(ctx.nodes[decl].b);
        if child_count(results) > 1 {
            // Several results: a struct of them (tuple_type).
            if ctx.nodes[decl].flags & 2 != 0 { error_at(ctx.nodes[decl].token, "not supported by goose-goose yet: an extern function of several results"); }
            var types = MaybeTypeEdge {}; var last = 0 as TypeEdgeEnd;
            var e = ctx.nodes[results].first.past;
            while e > 0 {
                let t = resolve_type(ctx.edges[e - 1].value, ctx.symbols[symbol].scope);
                // An array on a data stack is built where the caller wants
                // it (tuple_type); a varint is no value goose-goose makes.
                if ctx.types[t].size_class != 0 && !stacked(t) { error_at(ctx.nodes[ctx.edges[e - 1].value].token, "not supported by goose-goose yet: several results, one of them a varint"); }
                ctx.type_edges.push(TypeEdge { value: t });
                let added = ctx.type_edges.len as TypeEdgeEnd;
                if last > 0 { ctx.type_edges[last - 1].next.past = added; } else { types.past = added; } last = added;
                e = ctx.edges[e - 1].next.past;
            }
            result = some_type(tuple_type(types, ctx.nodes[decl].token));
        } else { result = some_type(resolve_type(the_node(first_child(results)), ctx.symbols[symbol].scope)); }
    }
    let scope = scope_new(some_scope(ctx.symbols[symbol].scope), MaybeSpec {});
    if ctx.scopes[scope].depth <= ctx.scopes[caller_scope].depth { ctx.scopes[scope].depth = ctx.scopes[caller_scope].depth + 1; }
    let body = clone_part(ctx.nodes[decl].c);
    let specialized_params = clone_tree(params);
    ctx.specializations.push(Specialization { symbol: symbol, body: body, scope: scope, result: result, state: 1, parameters: specialized_params, caller: now.checking_function });
    let id = (ctx.specializations.len - 1) as SpecId;
    let added = ctx.specializations.len as SpecEnd;
    let last = ctx.symbols[symbol].last_spec;
    if last > 0 { ctx.specializations[last - 1].next_same = added; } else { ctx.symbols[symbol].first_spec = added; }
    ctx.symbols[symbol].last_spec = added;
    ctx.scopes[scope].function = some_spec(id);
    p = ctx.nodes[specialized_params].first.past; actual = arguments.past;
    while p > 0 {
        let param = ctx.edges[p - 1].value;
        let s = register_symbol(ctx.nodes[param].token, MaybeToken {}, 2, some_node(param), scope, ctx.nodes[param].flags);
        let ty = resolve_type(the_node(ctx.nodes[param].a), scope); ctx.symbols[s].ty = some_type(ty); ctx.symbols[s].state = 2;
        ctx.symbols[s].readonly = syntax_readonly(ctx.nodes[param].a, scope);
        // Checked with no call, a reference to a resizable array refers to
        // what the parameter is given, its own root (a shrink through it is
        // checked at each call).
        if actual == 0 && ctx.types[ty].kind == T_REFERENCE && ctx.types[the_type(ctx.types[ty].element)].kind == T_ARRAY && ctx.types[the_type(ctx.types[ty].element)].flags >= 3 { ctx.symbols[s].root = some_symbol(s); }
        if actual > 0 {
            let argument = ctx.nodes[ctx.edges[actual - 1].value];
            ctx.symbols[s].root = argument.root; ctx.symbols[s].held = argument.held; ctx.symbols[s].fields = argument.fields;
            ctx.symbols[s].root = parameter_root(ty, value_of(ctx.edges[actual - 1].value));
            // A by-value holder's fields may differ in another activation.
            if ctx.types[ty].kind != T_REFERENCE && ctx.types[ty].kind != T_SLICE && contains_view(ty) { ctx.symbols[s].fields = MaybeEdge {}; }
            ctx.symbols[s].growshrink = argument.growshrink;
            ctx.symbols[s].inexact = argument.inexact;
            if ctx.types[ty].kind == T_REFERENCE || ctx.types[ty].kind == T_SLICE { ctx.symbols[s].readonly = ctx.symbols[s].readonly || argument_readonly(ty, ctx.edges[actual - 1].value); }
            actual = ctx.edges[actual - 1].next.past;
        }
        ctx.nodes[param].symbol = some_symbol(s); p = ctx.edges[p - 1].next.past;
    }
    // The function values its generic parameters are bound to (spec 7.6).
    if ctx.symbols[symbol].kind == 5 && ctx.symbols[symbol].scope != 0 { register_funvals(id, ctx.symbols[symbol].scope, scope); }
    if ctx.nodes[decl].flags & 2 == 0 {
        let previous = now.checking_function; let previous_loop = now.loop_depth; let previous_statement = now.statement;
        now.checking_function = some_spec(id); now.loop_depth = 0; enter_check(id);
        let da_tracked_mark = now.da_tracked; let da_unreached_mark = now.da_unreached;
        let returns = da_enter_body();
        let content = the_node(body);
        let tail = check_expression(content, scope, result);
        if ctx.nodes[content].a.past > 0 { mark_received(the_node(ctx.nodes[content].a)); }
        if ctx.types[tail.ty].kind != T_BOTTOM { check_return(ctx.nodes[content].a, tail, id, ctx.nodes[decl].token); }
        ctx.specializations[id].returns_never = !da_leave_body(returns, da_tracked_mark, da_unreached_mark);
        now.check_depth--; now.checking_function = previous; now.loop_depth = previous_loop; now.statement = previous_statement;
        if has_distinct(decl) { now.visit++; distinct_stores(content, now.visit); }
    }
    if ctx.specializations[id].result.past == 0 { ctx.specializations[id].result = some_type(void_type()); }
    ctx.specializations[id].state = 2;
    ctx.specializations[id].revision = now.view_revision;
    if symbol_function(symbol).past == 0 { spec_insert(id); }
    return id;
}
// What a call's arguments give a function's parameters (check_function), in
// ctx.given from its start: whether each may view a grow-shrink array; for
// a reference or slice (kind 1, 2 where not const), where it points and
// whether it is read-only; for a holder by value (3), what it holds. The
// count of them.
struct Given { kind: i64, growshrink: bool, root: MaybeSymbol, readonly: bool, held: MaybeSymbol }
// Whether what a call gives a function's parameters (ctx.given) is rooted
// outside every activation of it: no root or holder is a symbol a
// specialization of the function owns.
fn given_outside(function: SymbolId, count: i64) -> bool {
    for k in count {
        if k >= ctx.given.len { break; }
        let g = ctx.given[k];
        for r in [g.root, g.held] {
            if r.past == 0 { continue; }
            var owner = ctx.scopes[ctx.symbols[the_symbol(r)].scope].function;
            var depth = 0;
            while owner.past > 0 && depth < 256 {
                let member = ctx.specializations[the_spec(owner)];
                if member.symbol == function { return false; }
                owner = ctx.scopes[ctx.symbols[member.symbol].scope].function;
                depth++;
            }
        }
    }
    return true;
}
fn given_by(symbol: SymbolId, params: NodeId, arguments: MaybeEdge) -> i64 {
    var count = 0;
    var p = ctx.nodes[params].first.past; var a = arguments.past;
    while p > 0 && a > 0 {
        let expected = resolve_type(the_node(ctx.nodes[ctx.edges[p - 1].value].a), ctx.symbols[symbol].scope);
        let arg = ctx.edges[a - 1].value;
        let v = value_of(arg);
        let k = ctx.types[expected].kind;
        var g = Given { kind: 0, growshrink: v.growshrink, root: MaybeSymbol {}, readonly: false, held: MaybeSymbol {} };
        if k == T_REFERENCE || k == T_SLICE {
            g.kind = if ctx.types[expected].flags & 1 == 0 { 2 } else { 1 };
            g.root = parameter_root(expected, v);
            g.readonly = argument_readonly(expected, arg);
        } else if contains_view(expected) { g.kind = 3; g.held = v.held; }
        if count >= 0 && count < ctx.given.len { ctx.given[count] = g; } else { ctx.given.push(g); }
        count++;
        p = ctx.edges[p - 1].next.past; a = ctx.edges[a - 1].next.past;
    }
    return count;
}
// The specializations of functions nested in none, by a hash of their
// function and of what their parameters were given (given_by's): a table
// of open addressing, each entry one past a specialization.
fn given_hash(symbol: SymbolId, count: i64) -> u64 {
    var h: u64 = (symbol as u64 + 1) * 1099511628211;
    for k in count {
        if k >= ctx.given.len { break; }
        let g = ctx.given[k];
        h = (h ^ (g.kind as! u64) ^ (if g.growshrink { 64 } else { 0 })) * 1099511628211;
        if g.kind == 1 || g.kind == 2 { h = (h ^ g.root.past) * 1099511628211; }
        if g.kind == 2 && g.readonly { h = (h ^ 128) * 1099511628211; }
        if g.kind == 3 { h = (h ^ g.held.past) * 1099511628211; }
    }
    return h;
}
// What a specialization's parameters were given, into ctx.given (as
// given_by does for a call's arguments): their count.
fn given_of(id: SpecId) -> i64 {
    var count = 0;
    var p = ctx.nodes[ctx.specializations[id].parameters].first.past;
    while p > 0 {
        let ps = ctx.symbols[the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol)];
        let t = the_type(ps.ty);
        var g = Given { kind: 0, growshrink: ps.growshrink, root: MaybeSymbol {}, readonly: false, held: MaybeSymbol {} };
        if ctx.types[t].kind == T_REFERENCE || ctx.types[t].kind == T_SLICE {
            g.kind = if ctx.types[t].flags & 1 == 0 { 2 } else { 1 };
            g.root = ps.root; g.readonly = ps.readonly;
        } else if contains_view(t) { g.kind = 3; g.held = ps.held; }
        if count >= 0 && count < ctx.given.len { ctx.given[count] = g; } else { ctx.given.push(g); }
        count++;
        p = ctx.edges[p - 1].next.past;
    }
    return count;
}
// Whether a specialization checked in full was made for exactly what
// ctx.given's first count say.
fn spec_given(id: SpecId, count: i64) -> bool {
    var p = ctx.nodes[ctx.specializations[id].parameters].first.past;
    var k = 0;
    while p > 0 {
        if k >= count || k >= ctx.given.len { return false; }
        let ps = ctx.symbols[the_symbol(ctx.nodes[ctx.edges[p - 1].value].symbol)];
        let g = ctx.given[k];
        if ps.growshrink != g.growshrink { return false; }
        if (g.kind == 1 || g.kind == 2) && ps.root != g.root { return false; }
        if g.kind == 2 && ps.readonly != g.readonly { return false; }
        if g.kind == 3 && ps.held != g.held { return false; }
        k++; p = ctx.edges[p - 1].next.past;
    }
    return k == count;
}
fn spec_lookup(symbol: SymbolId, count: i64) -> MaybeSpec {
    let size = ctx.spec_table.len;
    if size == 0 { return MaybeSpec {}; }
    var slot = (given_hash(symbol, count) % (size as u64)) as i64;
    while slot >= 0 && slot < ctx.spec_table.len && ctx.spec_table[slot] > 0 {
        let id = (ctx.spec_table[slot] - 1) as SpecId;
        if ctx.specializations[id].symbol == symbol && ctx.specializations[id].state == 2 && spec_given(id, count) { return some_spec(id); }
        slot = (slot + 1) % size;
    }
    return MaybeSpec {};
}
// Adds a specialization checked in full, unless one made before it for the
// same is there; ctx.given is overwritten.
fn spec_insert(id: SpecId) {
    if ctx.spec_table.len == 0 || 2 * (now.spec_table_count + 1) > ctx.spec_table.len { spec_rehash(); }
    let count = given_of(id);
    let symbol = ctx.specializations[id].symbol;
    let size = ctx.spec_table.len;
    if size == 0 { return; }
    var slot = (given_hash(symbol, count) % (size as u64)) as i64;
    while slot >= 0 && slot < ctx.spec_table.len && ctx.spec_table[slot] > 0 {
        let other = (ctx.spec_table[slot] - 1) as SpecId;
        if other == id || (ctx.specializations[other].symbol == symbol && spec_given(other, count) && other < id) { return; }
        slot = (slot + 1) % size;
    }
    if slot >= 0 && slot < ctx.spec_table.len { ctx.spec_table[slot] = (id + 1) as SpecEnd; now.spec_table_count++; }
}
// The table, twice as large, with every specialization checked in full of
// a function nested in none.
fn spec_rehash() {
    var size = if ctx.spec_table.len == 0 { 65536 } else { ctx.spec_table.len * 2 };
    while ctx.spec_table.len < size { ctx.spec_table.push(0 as SpecEnd); }
    for k in ctx.spec_table.len { ctx.spec_table[k] = 0 as SpecEnd; }
    now.spec_table_count = 0;
    for spec, i in ctx.specializations {
        if spec.state != 2 || spec.instance || symbol_function(spec.symbol).past > 0 { continue; }
        let count = given_of(i as SpecId);
        var slot = (given_hash(spec.symbol, count) % (ctx.spec_table.len as u64)) as i64;
        var placed = false;
        while !placed && slot >= 0 && slot < ctx.spec_table.len {
            let entry = ctx.spec_table[slot];
            if entry == 0 { ctx.spec_table[slot] = (i + 1) as SpecEnd; now.spec_table_count++; placed = true; }
            else if ctx.specializations[entry - 1].symbol == spec.symbol && spec_given((entry - 1) as SpecId, count) { placed = true; }
            else { slot = (slot + 1) % ctx.spec_table.len; }
        }
    }
}
// The first specialization of a function made that is being checked.
fn pending_spec(symbol: SymbolId) -> MaybeSpec {
    var first = MaybeSpec {};
    var d = now.check_depth;
    if d > ctx.check_stack.len { d = ctx.check_stack.len; }
    while d > 0 {
        d--;
        let id = ctx.check_stack[d];
        if ctx.specializations[id].symbol == symbol && ctx.specializations[id].state == 1 && (first.past == 0 || id + 1 < first.past) { first = some_spec(id); }
    }
    return first;
}
// `distinct` parameters (spec 7.1): each holds a reference or a slice; at a
// call, no other argument may reach what a distinct one does, by goose's
// roots, nor be, with it, a parameter of the calling function where
// neither is distinct (the obligation moves to that function's calls).
fn check_distinct(symbol: SymbolId, decl: NodeId, call: MaybeNode) {
    if !has_distinct(decl) { return; }
    let fname = ctx.tokens[ctx.nodes[decl].token].text;
    let params = the_node(ctx.nodes[decl].a);
    var q = ctx.nodes[params].first.past;
    while q > 0 {
        let param = ctx.edges[q - 1].value;
        if ctx.nodes[param].flags & PARAM_DISTINCT != 0 && ctx.nodes[param].a.past > 0 && !contains_view(resolve_type(the_node(ctx.nodes[param].a), ctx.symbols[symbol].scope)) { error_at(ctx.nodes[param].token, str("parameter ", ctx.tokens[ctx.nodes[param].token].text, " of ", fname, " is distinct, but its type holds no reference or slice")); }
        q = ctx.edges[q - 1].next.past;
    }
    if call.past == 0 { return; }
    var qi = ctx.nodes[params].first.past; var ai = ctx.nodes[the_node(call)].first.past;
    while qi > 0 && ai > 0 {
        let pi = ctx.edges[qi - 1].value;
        if ctx.nodes[pi].flags & PARAM_DISTINCT != 0 {
            var qj = ctx.nodes[params].first.past; var aj = ctx.nodes[the_node(call)].first.past;
            while qj > 0 && aj > 0 {
                let pj = ctx.edges[qj - 1].value;
                if qj != qi {
                    let a = ctx.edges[ai - 1].value; let b = ctx.edges[aj - 1].value;
                    let clash = str("parameter ", ctx.tokens[ctx.nodes[pi].token].text, " of ", fname, " is distinct, but this call may hand it the storage of ", ctx.tokens[ctx.nodes[pj].token].text, " too");
                    let caller_a = caller_parameter(a); let caller_b = caller_parameter(b);
                    if caller_a.past > 0 && caller_b.past > 0 && caller_a != caller_b && ctx.nodes[the_node(caller_a)].flags & PARAM_DISTINCT == 0 && ctx.nodes[the_node(caller_b)].flags & PARAM_DISTINCT == 0 { error_at(ctx.nodes[the_node(call)].token, str(clash, ": both arguments are parameters of the calling function, and neither is distinct")); }
                    let va = value_of(a); let vb = value_of(b);
                    let ra = storage_root(va); let rb = storage_root(vb);
                    if ra.past > 0 && rb.past > 0 {
                        if ra == rb { error_at(ctx.nodes[the_node(call)].token, clash); }
                        if va.inexact || vb.inexact { error_at(ctx.nodes[the_node(call)].token, "not supported by goose-goose yet: a distinct argument this checker cannot tell apart from another"); }
                    }
                }
                qj = ctx.edges[qj - 1].next.past; aj = ctx.edges[aj - 1].next.past;
            }
        }
        qi = ctx.edges[qi - 1].next.past; ai = ctx.edges[ai - 1].next.past;
    }
}
fn has_distinct(decl: NodeId) -> bool {
    var q = ctx.nodes[the_node(ctx.nodes[decl].a)].first.past;
    while q > 0 { if ctx.nodes[ctx.edges[q - 1].value].flags & PARAM_DISTINCT != 0 { return true; } q = ctx.edges[q - 1].next.past; }
    return false;
}
// The storage an argument reaches: a view's root, a holder's owner.
fn storage_root(v: Value) -> MaybeSymbol {
    let t = ctx.types[decay(v).ty];
    if t.kind == T_SLICE || ctx.types[v.ty].kind == T_REFERENCE { return v.root; }
    return v.held;
}
// The parameter node of the function being checked an argument names, by
// itself, or by `&` of it; none for any other argument.
fn caller_parameter(n: NodeId) -> MaybeNode {
    var x = ctx.nodes[n];
    if x.tag == N_UNARY && x.a.past > 0 && ctx.tokens[x.token].text == "&" { x = ctx.nodes[the_node(x.a)]; }
    if x.tag != N_NAME || x.symbol.past == 0 { return MaybeNode {}; }
    let s = ctx.symbols[the_symbol(x.symbol)];
    if s.scope == 0 || ctx.scopes[s.scope].function != now.checking_function || s.decl.past == 0 || ctx.nodes[the_node(s.decl)].tag != N_PARAM { return MaybeNode {}; }
    return s.decl;
}
// A function of distinct parameters stores no view meanwhile, nor do the
// functions it calls (spec 7.1: a store may make a distinct argument share
// storage with another), which this checker does not follow yet.
recursive fn distinct_stores(n: NodeId, visit: i64) {
    let x = ctx.nodes[n];
    if x.tag == N_FUNCTION { return; }
    let refuse = "not supported by goose-goose yet: a store of a view during a call of distinct parameters";
    if x.tag == N_ASSIGN && x.a.past > 0 && ctx.nodes[the_node(x.a)].ty.past > 0 && contains_view(decay(value_of(the_node(x.a))).ty) { error_at(x.token, refuse); }
    if x.tag == N_CALL && (x.builtin == 10 || x.builtin == 11) && x.ty.past > 0 && x.a.past > 0 && ctx.nodes[the_node(x.a)].a.past > 0 {
        let array = decay(value_of(the_node(ctx.nodes[the_node(x.a)].a))).ty;
        let element = element_type(array);
        if element.past > 0 && contains_view(the_type(element)) { error_at(x.token, refuse); }
    }
    if x.tag == N_CALL && x.callee.past > 0 {
        let callee = the_spec(x.callee);
        let body = ctx.specializations[callee].body;
        if ctx.specializations[callee].visit != visit && body.past > 0 && ctx.specializations[callee].state == 2 {
            ctx.specializations[callee].visit = visit;
            distinct_stores(the_node(body), visit);
        }
    }
    for sub in [x.a, x.b, x.c] { if sub.past > 0 { distinct_stores(the_node(sub), visit); } }
    var e = x.first.past;
    while e > 0 { distinct_stores(ctx.edges[e - 1].value, visit); e = ctx.edges[e - 1].next.past; }
}
// A nested function called again after what a variable views or holds has
// changed is checked again (spec 7.5): what it captures may view more.
recursive fn recheck_nested(id: SpecId) {
    let spec = ctx.specializations[id];
    // Or where a tracked local it may name is otherwise assigned (spec 4.4,
    // 7.5: whether it is assigned is part of what the call is checked for).
    let flow_stale = symbol_function(spec.symbol).past > 0 && spec.da_revision != now.da_revision;
    if ctx.symbols[spec.symbol].scope == 0 || (spec.revision == now.view_revision && !flow_stale) || spec.body.past == 0 { return; }
    let decl = the_node(ctx.symbols[spec.symbol].decl);
    if ctx.nodes[decl].flags & 2 != 0 { return; }
    ctx.specializations[id].revision = now.view_revision;
    let previous = now.checking_function; let previous_loop = now.loop_depth; let previous_statement = now.statement; let previous_mark = now.loop_mark;
    now.checking_function = some_spec(id); now.loop_depth = 0; enter_check(id); now.loop_mark = 0;
    let da_tracked_mark = now.da_tracked; let da_unreached_mark = now.da_unreached;
    let returns = da_enter_body();
    let content = the_node(spec.body);
    let tail = check_expression(content, spec.scope, spec.result);
    if ctx.types[tail.ty].kind != T_BOTTOM { check_return(ctx.nodes[content].a, tail, id, ctx.nodes[decl].token); }
    ctx.specializations[id].returns_never = !da_leave_body(returns, da_tracked_mark, da_unreached_mark);
    now.check_depth--; now.checking_function = previous; now.loop_depth = previous_loop; now.statement = previous_statement; now.loop_mark = previous_mark;
}
fn check_program() {
    for n in ctx.declarations {
        let d = ctx.nodes[n];
        if d.tag == N_EXTERN_BLOCK { error_at(d.token, "not supported by goose-goose yet: extern blocks"); }
        if d.tag == N_NS_ALIAS { error_at(d.token, "not supported by goose-goose yet: namespace aliases"); }
        // A global of a type and no initializer starts as its type's
        // default value (spec 11.1), taken in its place among the globals'.
        if d.tag == N_BIND && d.b.past == 0 && d.a.past > 0 && child_count(n) == 1 {
            let ty = resolve_type(the_node(d.a), global_scope());
            let name = ctx.tokens[ctx.nodes[the_node(first_child(n))].token].text;
            if !has_default_value(ty) { error_at(d.token, str("global ", name, " needs an initializer, since its type has no default value: it holds a non-optional reference with no declared default")); }
            if contains_index(ty) { error_at(d.token, str("global ", name, " needs an initializer, since its type has no default value: zero need not name an element of an index type's array")); }
            let values = node(N_BLOCK, d.token);
            child(values, default_value_node(ty, d.token));
            ctx.nodes[n].b = some_node(values);
        }
        if d.tag == N_BIND && ctx.nodes[n].b.past == 0 { error_at(d.token, "not supported by goose-goose yet: a global without an initializer"); }
    }
    initialization_order(0 as SourceId);
    for n in ctx.global_order { check_binding(n, global_scope()); }
    var main_symbol = MaybeSymbol {};
    for s, i in ctx.symbols { if s.scope == 0 && s.kind == 3 && s.ns.past == 0 && ctx.tokens[s.token].text == "main" { main_symbol = some_symbol(i as SymbolId); } }
    // A module without main checks as goose check checks it; only a
    // program's C needs main (generate_c). A root file that declares a main
    // in a namespace and none global is a program without its entry.
    if main_symbol.past > 0 { check_function(the_symbol(main_symbol), MaybeNode {}, global_scope()); }
    else {
        for n in ctx.declarations {
            if ctx.nodes[n].tag == N_FUNCTION && ctx.tokens[ctx.nodes[n].token].file == 0 && ctx.tokens[ctx.nodes[n].token].text == "main" { error_at(ctx.nodes[n].token, "program needs exactly one global fn main()"); }
        }
    }
    // Fully annotated, non-generic top-level bodies of the program's own
    // package are checked even unused, as goose checks them. Generic and
    // nested declarations remain demand-driven, and so do the standard
    // library's and the declared packages': what a program does not use of
    // them is never compiled, and goose has checked them where they are
    // used.
    let original_symbols = ctx.symbols.len;
    for i in original_symbols {
        let s = ctx.symbols[i];
        if s.scope != 0 || (s.kind != 1 && s.kind != 3) { continue; }
        if ctx.packages[ctx.sources[ctx.tokens[s.token].file].package].kind != PACKAGE_PROGRAM { continue; }
        let n = the_node(s.decl); let d = ctx.nodes[n];
        if d.tag == N_ALIAS { resolve_type(the_node(d.a), global_scope()); }
        if d.tag == N_ENUM { error_at(d.token, "not supported by goose-goose yet: enum type checking"); }
        if d.tag == N_STRUCT && ctx.nodes[the_node(d.a)].first.past == 0 { struct_type(n, global_scope()); }
        if s.kind == 3 && d.first.past == 0 && d.flags & 2 == 0 {
            var typed = true;
            var e = ctx.nodes[the_node(d.a)].first.past;
            while e > 0 { if ctx.nodes[ctx.edges[e - 1].value].a.past == 0 { typed = false; } e = ctx.edges[e - 1].next.past; }
            if typed { check_function(i as SymbolId, MaybeNode {}, global_scope()); }
        }
    }
    settle_held();
    // A named constant used as a literal keeps its value: no writable
    // reference may be bound to it (spec 3.1, 6.3).
    for s in ctx.symbols {
        if s.adapted && s.written.past > 0 { error_at(the_token(s.written), str(ctx.tokens[s.token].text, " is bound to a writable reference here, through which it may change, while a use as a literal relies on it keeping its initializer's value")); }
    }
    settle_unwinds();
    // Replay after bodies have closed, including recursive back edges whose
    // eventual shrink effects were not known on the first traversal.
    var changed = true;
    while changed {
        let before = now.effect_revision;
        for call in ctx.checked_calls {
            now.checking_function = ctx.scopes[call.scope].function;
            check_shrinks(call.callee, call.node, call.scope);
        }
        changed = now.effect_revision != before;
    }
    now.checking_function = MaybeSpec {};
    check_index_types();
    // A call is into a recursive cycle where its callee reaches its caller:
    // where both are in one strongly connected component of the calls.
    link_calls();
    var stack: SpecId[>..<] = [];
    var counter = 0;
    var components = 0;
    for spec, i in ctx.specializations { if ctx.specializations[i].scc_index < 0 { strong_connect(i as SpecId, stack, counter, components); } }
    for call in ctx.checked_calls {
        let caller = ctx.scopes[call.scope].function;
        var into_cycle = false;
        if call.caller.past > 0 && call.caller == caller { into_cycle = ctx.specializations[call.callee].scc == ctx.specializations[the_spec(caller)].scc; }
        else if call.caller.past > 0 { now.visit++; into_cycle = reaches_function(call.callee, the_spec(call.caller), now.visit); }
        // A result not fixed in size that lands in a temporary of the
        // statement, held across the call (spec 7.8).
        let result = ctx.specializations[call.callee].result;
        if into_cycle && result.past > 0 && ctx.types[the_type(result)].size_class > 0 && ctx.nodes[call.node].flags & CALL_RECEIVED == 0 && caller.past > 0 {
            let who = ctx.tokens[ctx.symbols[ctx.specializations[the_spec(caller)].symbol].token].text;
            let through = ctx.specializations[call.callee];
            if through.instance { error_at(ctx.nodes[call.node].token, str(who, " calls into its recursive cycle inside the block it calls here, whose non-fixed-size value would land in a temporary")); }
            error_at(ctx.nodes[call.node].token, str(who, " calls into its recursive cycle through ", ctx.tokens[ctx.symbols[through.symbol].token].text, ", whose non-fixed-size result would land in a temporary here"));
        }
        if into_cycle {
            for t in ctx.carried {
                if t.function == call.caller && t.statement == call.statement { error_at(ctx.nodes[call.node].token, "call into a recursive cycle while a nonfixed temporary of the same statement is live"); }
            }
        }
        if caller.past > 0 && ctx.specializations[call.callee].scc == ctx.specializations[the_spec(caller)].scc {
            for local in ctx.symbols {
                if local.kind == 2 && local.ty.past > 0 && ctx.scopes[local.scope].function == caller && ctx.types[the_type(local.ty)].size_class > 0 && scope_contains(local.scope, call.scope) { error_at(ctx.nodes[call.node].token, "call into a recursive cycle while nonfixed local is in scope"); }
            }
        }
    }
}
// What each variable holds, through the stores of other variables' values
// into it, as far as those reach (HeldEdge): a holder's owner only deepens.
fn settle_held() {
    var changed = true;
    while changed {
        changed = false;
        for e in ctx.held_edges {
            let source = ctx.symbols[e.from];
            let k = if source.ty.past > 0 { ctx.types[the_type(source.ty)].kind } else { T_VOID };
            let root = if k == T_SLICE || k == T_REFERENCE { source.root } else { source.held };
            let held = ctx.symbols[e.to].held;
            if root.past > 0 && (held.past == 0 || root_depth(root) > root_depth(held)) { ctx.symbols[e.to].held = root; changed = true; }
        }
    }
}
// The field that an index type's array is, or none where it is the global.
fn index_part(t: Type) -> MaybeField {
    if t.part.past == 0 { return MaybeField {}; }
    let found = find_field(symbol_type(the_symbol(t.owner)), the_token(t.part));
    if found.past == 0 { error_at(the_token(t.part), "an index type names a field that is not there"); }
    return found;
}
// An index is checked where it is made, which holds later because the array
// never gets shorter. A shrink is of a root and an element type here, so
// this also rejects shrinking a field beside the named one of its type.
fn check_index_types() {
    for t in ctx.types {
        if t.owner.past == 0 || t.kind != T_INTEGER { continue; }
        let token = ctx.symbols[the_symbol(t.owner)].token;
        let part = index_part(t);
        // A field an index type names is a root struct's (spec 3.11), its
        // own storage; an ordinary struct's tail lies in the struct's.
        if part.past > 0 && ctx.types[symbol_type(the_symbol(t.owner))].size_class != SIZE_ROOT { error_at(token, "a named array component must be a direct field of a global root owner"); }
        let array = ctx.types[if part.past > 0 { ctx.fielddefs[the_field(part)].ty } else { symbol_type(the_symbol(t.owner)) }];
        if array.kind != T_ARRAY || (array.flags != 0 && array.flags != 3) { error_at(token, "an index type needs a fixed-size or grow-only array"); }
        for s in ctx.shrinks {
            if some_symbol(s.root) == t.owner && some_type(s.element) == array.element { error_at(token, "an index type names an array that is shrunk"); }
        }
    }
}
recursive fn stable_array_path(n: NodeId) -> bool {
    let x = ctx.nodes[n];
    if x.tag == N_NAME { let s = the_symbol(x.symbol); return ctx.types[symbol_type(s)].kind != T_REFERENCE || ctx.symbols[s].flags & 1 == 0; }
    if x.tag == N_MEMBER { return ctx.types[the_type(x.ty)].kind != T_REFERENCE && stable_array_path(the_node(x.a)); }
    return false;
}
// Tarjan's strongly connected components of the call graph, whose edges
// are the checked calls, from the function of the call's scope.
recursive fn strong_connect(v: SpecId, stack: SpecId[>..<]&, counter: i64&, components: i64&) {
    ctx.specializations[v].scc_index = counter; ctx.specializations[v].scc_low = counter; counter++;
    stack.push(v); ctx.specializations[v].scc_on = true;
    var c = ctx.specializations[v].calls_from;
    while c > 0 {
        let w = ctx.checked_calls[c - 1].callee;
        c = ctx.checked_calls[c - 1].next_from;
        if ctx.specializations[w].scc_index < 0 {
            strong_connect(w, stack, counter, components);
            if ctx.specializations[w].scc_low < ctx.specializations[v].scc_low { ctx.specializations[v].scc_low = ctx.specializations[w].scc_low; }
        } else if ctx.specializations[w].scc_on && ctx.specializations[w].scc_index < ctx.specializations[v].scc_low { ctx.specializations[v].scc_low = ctx.specializations[w].scc_index; }
    }
    if ctx.specializations[v].scc_low == ctx.specializations[v].scc_index {
        loop {
            let w = stack.pop();
            ctx.specializations[w].scc_on = false; ctx.specializations[w].scc = components;
            if w == v { break; }
        }
        components++;
    }
}
recursive fn reaches_function(from: SpecId, target: SpecId, visit: i64) -> bool {
    if from == target { return true; }
    if ctx.specializations[from].visit == visit { return false; }
    ctx.specializations[from].visit = visit;
    var c = ctx.specializations[from].calls_from;
    while c > 0 {
        if reaches_function(ctx.checked_calls[c - 1].callee, target, visit) { return true; }
        c = ctx.checked_calls[c - 1].next_from;
    }
    return false;
}
// Each specialization's checked calls, chained from its calls_from.
fn link_calls() {
    for k in ctx.checked_calls.len {
        let caller = ctx.scopes[ctx.checked_calls[k].scope].function.past;
        if caller == 0 { continue; }
        ctx.checked_calls[k].next_from = ctx.specializations[caller - 1].calls_from;
        ctx.specializations[caller - 1].calls_from = (k + 1) as CallEnd;
    }
}
recursive fn initialization_order(file: SourceId) {
    if ctx.sources[file].visited { return; }
    ctx.sources[file].visited = true;
    for i in ctx.imports { if i.from == file { initialization_order(i.to); } }
    for n in ctx.declarations {
        if ctx.tokens[ctx.nodes[n].token].file == file && ctx.nodes[n].tag == N_BIND { ctx.global_order.push(n); }
    }
}
