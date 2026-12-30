// Generic function signatures are resolved before body specialization. The
// generated function's lexical scope contains concrete type bindings; clones
// are cached by the template and type arguments, without changing the template.
recursive fn unresolved_type(part: MaybeNode, scope: ScopeId) -> bool {
    if part.past == 0 { return false; }
    let n = the_node(part); let x = ctx.nodes[n];
    if x.tag == N_TYPE && builtin_type(ctx.tokens[x.token].text).past == 0 {
        let s = lookup(n, scope, 1).past;
        if s > 0 && ctx.symbols[s - 1].decl.past == 0 && ctx.symbols[s - 1].ty.past == 0 { return true; }
    }
    if unresolved_type(x.a, scope) || unresolved_type(x.b, scope) { return true; }
    var e = x.first.past;
    while e > 0 { if unresolved_type(some_node(ctx.edges[e - 1].value), scope) { return true; } e = ctx.edges[e - 1].next.past; }
    return false;
}

fn natural_argument_type(value: Value) -> TypeId {
    if value.place.past > 0 && ctx.types[value.ty].size_class > 0 { return reference_type(value.ty, value.readonly); }
    return value.ty;
}
// What a type refers to, if it is a reference, or itself.
fn referent(ty: TypeId) -> TypeId {
    if ctx.types[ty].kind == T_REFERENCE { return the_type(ctx.types[ty].element); }
    return ty;
}

recursive fn infer_type_pattern(pattern: NodeId, actual: TypeId, scope: ScopeId) {
    let p = ctx.nodes[pattern];
    if p.tag == N_TYPE {
        let s = lookup(pattern, scope, 1).past;
        if s == 0 { return; }
        if ctx.symbols[s - 1].decl.past == 0 {
            if ctx.symbols[s - 1].ty.past == 0 { ctx.symbols[s - 1].ty = some_type(actual); }
            return;
        }
        let ty = referent(actual);
        if ctx.types[ty].kind == T_STRUCT && ctx.types[ty].template == ctx.symbols[s - 1].decl {
            var pe = p.first.past; var ae = ctx.types[ty].arguments.past;
            while pe > 0 && ae > 0 {
                infer_type_pattern(ctx.edges[pe - 1].value, ctx.type_edges[ae - 1].value, scope);
                pe = ctx.edges[pe - 1].next.past; ae = ctx.type_edges[ae - 1].next.past;
            }
        }
        return;
    }
    if p.tag == N_TYPE_REF { infer_type_pattern(the_node(p.a), referent(actual), scope); return; }
    if p.tag == N_TYPE_ARRAY || p.tag == N_TYPE_SLICE {
        let element = element_type(actual);
        if element.past > 0 { infer_type_pattern(the_node(p.a), the_type(element), scope); }
    }
}

// The function a call of `symbol` means: itself, or for a generic one its
// instance. None if it cannot be one, which only a probing caller is told.
recursive fn specialize_signature(symbol: SymbolId, call: NodeId, caller_scope: ScopeId, probing: bool) -> MaybeSymbol {
    let original = ctx.symbols[symbol]; let decl = ctx.nodes[the_node(original.decl)];
    let call_token = ctx.nodes[call].token;
    var generic = decl.first.past > 0;
    var p = ctx.nodes[the_node(decl.a)].first.past;
    while p > 0 { if ctx.nodes[ctx.edges[p - 1].value].a.past == 0 { generic = true; } p = ctx.edges[p - 1].next.past; }
    let written = ctx.nodes[the_node(ctx.nodes[call].a)].first;
    if generic && decl.flags & 2 != 0 { error_at(decl.token, "extern functions must be fully typed and non-generic"); }
    let values = funval_count(call);
    if !generic {
        if written.past > 0 { if probing { return MaybeSymbol {}; } error_at(call_token, "non-generic function takes no type arguments"); }
        if values > 0 { if probing { return MaybeSymbol {}; } error_at(call_token, str(values, " function value(s) for 0 unbound generic parameter(s)")); }
        return some_symbol(symbol);
    }
    if !arity_fits(the_node(decl.a), call) { if probing { return MaybeSymbol {}; } error_at(call_token, "argument count mismatch"); }
    let bindings = scope_new(some_scope(original.scope), ctx.scopes[original.scope].function);
    let first_binding = ctx.symbols.len;
    var g = decl.first.past; var supplied = written.past;
    while g > 0 {
        let parameter = ctx.nodes[ctx.edges[g - 1].value];
        if parameter.flags & GENERIC_LITERAL != 0 { error_at(parameter.token, "not supported by goose-goose yet: literal parameters"); }
        if parameter.a.past > 0 { if probing { return MaybeSymbol {}; } error_at(parameter.token, "not supported by goose-goose yet: constrained function type parameters"); }
        let s = register_symbol(parameter.token, MaybeToken {}, 1, MaybeNode {}, bindings, 0);
        if supplied > 0 { ctx.symbols[s].ty = some_type(resolve_type(ctx.edges[supplied - 1].value, caller_scope)); supplied = ctx.edges[supplied - 1].next.past; }
        g = ctx.edges[g - 1].next.past;
    }
    let generics_end = ctx.symbols.len;
    if supplied > 0 { if probing { return MaybeSymbol {}; } error_at(call_token, "too many type arguments"); }
    let specialized = clone_tree(the_node(original.decl));
    ctx.nodes[specialized].first = MaybeEdge {}; ctx.nodes[specialized].last = MaybeEdge {};
    let parameters = ctx.nodes[the_node(ctx.nodes[specialized].a)].first;
    p = parameters.past;
    while p > 0 {
        let param = ctx.edges[p - 1].value;
        if ctx.nodes[param].a.past == 0 {
            register_symbol(ctx.nodes[param].token, MaybeToken {}, 1, MaybeNode {}, bindings, 0);
            let pattern = node(N_TYPE, ctx.nodes[param].token); ctx.nodes[param].a = some_node(pattern);
        }
        p = ctx.edges[p - 1].next.past;
    }
    let last_binding = ctx.symbols.len;
    // Read each argument once. Explicitly supplied type arguments can give
    // empty array literals and branch expressions their destination type.
    let arguments = ctx.nodes[call].first; let call_flags = ctx.nodes[call].flags;
    p = parameters.past; var a = arguments.past;
    while p > 0 && a > 0 {
        let param = ctx.nodes[ctx.edges[p - 1].value]; let arg = ctx.edges[a - 1].value;
        var expected = MaybeType {};
        if !unresolved_type(param.a, bindings) { expected = some_type(resolve_type(the_node(param.a), bindings)); }
        if call_flags & 512 == 0 && !(a == arguments.past && call_flags & 256 != 0) { check_expression(arg, caller_scope, expected); }
        p = ctx.edges[p - 1].next.past; a = ctx.edges[a - 1].next.past;
    }
    ctx.nodes[call].flags |= 512;
    // Nonliteral values constrain a shared type before adaptable literals do.
    for pass in 2 {
        p = parameters.past; a = arguments.past;
        while p > 0 && a > 0 {
            let value = value_of(ctx.edges[a - 1].value);
            if (pass == 1) == value.known { infer_type_pattern(the_node(ctx.nodes[ctx.edges[p - 1].value].a), natural_argument_type(value), bindings); }
            p = ctx.edges[p - 1].next.past; a = ctx.edges[a - 1].next.past;
        }
    }
    // The generic parameters the arguments leave unbound take the call's
    // function values, in order (spec 7.6).
    var unbound = 0;
    for i in first_binding..generics_end { if ctx.symbols[i].scope == bindings && ctx.symbols[i].kind == 1 && ctx.symbols[i].ty.past == 0 { unbound++; } }
    if values > 0 {
        if unbound != values { if probing { return MaybeSymbol {}; } error_at(call_token, str(values, " function value(s) for ", unbound, " unbound generic parameter(s)")); }
        var f = ctx.nodes[the_node(ctx.nodes[call].c)].first.past;
        for i in first_binding..generics_end {
            if ctx.symbols[i].scope != bindings || ctx.symbols[i].kind != 1 || ctx.symbols[i].ty.past > 0 || f == 0 { continue; }
            ctx.symbols[i].ty = ctx.nodes[ctx.edges[f - 1].value].ty;
            f = ctx.edges[f - 1].next.past;
        }
    }
    // The types found are the instance's key, in the bindings' order.
    var key = MaybeTypeEdge {}; var last = 0 as TypeEdgeEnd;
    for i in first_binding..last_binding {
        let s = ctx.symbols[i];
        if s.scope != bindings || s.kind != 1 { continue; }
        if s.ty.past == 0 { if probing { return MaybeSymbol {}; } error_at(call_token, str("cannot infer type parameter '", ctx.tokens[s.token].text, "'")); }
        ctx.type_edges.push(TypeEdge { value: the_type(s.ty) });
        let added = ctx.type_edges.len as TypeEdgeEnd;
        if last > 0 { ctx.type_edges[last - 1].next.past = added; } else { key.past = added; } last = added;
    }
    for instance in ctx.function_instances {
        if instance.template == symbol && same_type_arguments(instance.arguments, key) { return some_symbol(instance.symbol); }
    }
    // Kind 5 is private: name lookup must keep finding the original template,
    // including recursive calls that instantiate another type combination.
    let concrete = register_symbol(original.token, original.ns, 5, some_node(specialized), bindings, original.flags);
    ctx.symbols[concrete].state = 2; ctx.symbols[concrete].capture_limit = original.capture_limit;
    ctx.function_instances.push(FunctionInstance { template: symbol, arguments: key, symbol: concrete });
    return some_symbol(concrete);
}

// Whether a call's arguments fit a function's parameters: as many, or
// fewer where each parameter left out has a default (spec 7.1).
fn arity_fits(params: NodeId, call: NodeId) -> bool {
    let written = child_count(call);
    var count = 0;
    var p = ctx.nodes[params].first.past;
    while p > 0 {
        if count >= written && ctx.nodes[ctx.edges[p - 1].value].b.past == 0 { return false; }
        count++; p = ctx.edges[p - 1].next.past;
    }
    return written <= count;
}
// The defaults of the parameters a call leaves out, as arguments after the
// written ones: each a copy of its default, checked in the declaration's
// scope (it names what the declaration could, never the caller's locals)
// as an argument of its parameter's type. The written arguments are
// checked first, in the caller's scope, as check_function would.
recursive fn add_default_arguments(concrete: SymbolId, call: NodeId, caller_scope: ScopeId) {
    let decl = ctx.nodes[the_node(ctx.symbols[concrete].decl)];
    let params = the_node(decl.a);
    let written = child_count(call);
    if written >= child_count(params) { return; }
    let scope = ctx.symbols[concrete].scope;
    let call_flags = ctx.nodes[call].flags;
    var p = ctx.nodes[params].first.past;
    var a = ctx.nodes[call].first.past;
    var index = 0;
    while p > 0 {
        let param = ctx.nodes[ctx.edges[p - 1].value];
        if param.a.past == 0 { error_at(param.token, "not supported by goose-goose yet: inferred parameter types"); }
        let expected = resolve_type(the_node(param.a), scope);
        let edge = a;
        if index < written && edge > 0 {
            let arg = ctx.edges[edge - 1].value;
            if call_flags & 512 == 0 && !(edge == ctx.nodes[call].first.past && call_flags & 256 != 0) { check_expression(arg, caller_scope, some_type(expected)); }
            a = ctx.edges[edge - 1].next.past;
        } else if index >= written {
            let declared = ctx.edges[p - 1].value;
            if ctx.nodes[declared].flags & PARAM_EXPANDING != 0 { error_at(ctx.nodes[call].token, str("the default of parameter ", ctx.tokens[param.token].text, " of ", ctx.tokens[decl.token].text, " leads to a call that takes it again")); }
            let value = clone_tree(the_node(param.b));
            default_names(value, decl.token, param.token, params, scope);
            child(call, value);
            ctx.nodes[declared].flags |= PARAM_EXPANDING;
            check_expression(value, scope, some_type(expected));
            // Checked where it is declared, never again in the caller's scope.
            ctx.nodes[value].checked = true;
            ctx.nodes[declared].flags &= ~PARAM_EXPANDING;
        }
        index++; p = ctx.edges[p - 1].next.past;
    }
    ctx.nodes[call].flags |= 512;
}
// What a default may name, as goose's rules have it (spec 7.1): what a
// top-level declaration could. A name that means something else where the
// function is declared is an error, rather than the global of that name: a
// parameter of the function, a type parameter (a type, not a value), and
// around a nested function a variable or a nested function.
recursive fn default_names(n: NodeId, function: TokenId, param: TokenId, params: NodeId, scope: ScopeId) {
    let x = ctx.nodes[n];
    if x.tag == N_FUNVAL { return; }
    // A member call looks for a function, which a function value of the
    // name is, hiding a global function of it (spec 7.1, 7.6).
    if x.tag == N_CALL && x.a.past > 0 && ctx.nodes[the_node(x.a)].tag == N_MEMBER {
        let named = node(N_NAME, ctx.nodes[the_node(x.a)].token);
        let ty = lookup(named, scope, 1).past;
        if ty > 0 && ctx.symbols[ty - 1].decl.past == 0 && ctx.symbols[ty - 1].scope != 0 && ctx.symbols[ty - 1].ty.past > 0 && ctx.types[the_type(ctx.symbols[ty - 1].ty)].kind == T_FUNCTION {
            error_at(ctx.nodes[named].token, str("the default of parameter ", ctx.tokens[param].text, " of ", ctx.tokens[function].text, " names function value ", ctx.tokens[ctx.nodes[named].token].text));
        }
    }
    if x.tag == N_NAME && x.flags & 1 == 0 {
        let what = str("the default of parameter ", ctx.tokens[param].text, " of ", ctx.tokens[function].text, " names ");
        var e = ctx.nodes[params].first.past;
        while e > 0 {
            if same_name(ctx.nodes[ctx.edges[e - 1].value].token, x.token) { error_at(x.token, str(what, "parameter ", ctx.tokens[x.token].text, ", which a default cannot: it names what a top-level declaration would")); }
            e = ctx.edges[e - 1].next.past;
        }
        let ty = lookup(n, scope, 1).past;
        if ty > 0 && ctx.symbols[ty - 1].decl.past == 0 && ctx.symbols[ty - 1].scope != 0 {
            let bound = ctx.symbols[ty - 1].ty.past;
            error_at(x.token, str("type parameter ", ctx.tokens[x.token].text, " is bound to ", if bound > 0 { "a type" } else { "no value" }, ", not a value"));
        }
        let found = lookup(n, scope, 0).past;
        if found > 0 && ctx.symbols[found - 1].scope != 0 && (ctx.symbols[found - 1].kind == 2 || ctx.symbols[found - 1].kind == 3) {
            let kind = if ctx.symbols[found - 1].kind == 3 { "a nested function" } else { "a local where it is declared" };
            error_at(x.token, str(what, ctx.tokens[x.token].text, ", ", kind, ", which a default cannot: it names what a top-level declaration would"));
        }
    }
    if x.a.past > 0 { default_names(the_node(x.a), function, param, params, scope); }
    if x.b.past > 0 { default_names(the_node(x.b), function, param, params, scope); }
    if x.c.past > 0 { default_names(the_node(x.c), function, param, params, scope); }
    var e = x.first.past;
    while e > 0 { default_names(ctx.edges[e - 1].value, function, param, params, scope); e = ctx.edges[e - 1].next.past; }
}
fn overload_member(candidate: SymbolId, selected: SymbolId) -> bool {
    let a = ctx.symbols[candidate]; let b = ctx.symbols[selected];
    return a.kind == 3 && a.scope == b.scope && same_name(a.token, b.token) && (a.scope != 0 || same_namespace(a.ns, b.ns));
}
recursive fn resolve_overload(selected: SymbolId, call: NodeId, scope: ScopeId) -> SymbolId {
    // The overloads are the selected symbol's scope's, walked by its chain.
    let limit = ctx.symbols.len;
    var count = 0;
    let home = ctx.symbols[selected].scope;
    var c = first_named(home, ctx.symbols[selected].token);
    while c > 0 { if overload_member((c - 1) as SymbolId, selected) { count++; } c = next_named(home, (c - 1) as SymbolId); }
    if count == 1 { return the_symbol(specialize_signature(selected, call, scope, false)); }
    let arguments = ctx.nodes[call].first; let call_flags = ctx.nodes[call].flags;
    var e = arguments.past;
    while e > 0 {
        if call_flags & 512 == 0 && !(e == arguments.past && call_flags & 256 != 0) { check_expression(ctx.edges[e - 1].value, scope, MaybeType {}); }
        e = ctx.edges[e - 1].next.past;
    }
    ctx.nodes[call].flags |= 512;
    var best = MaybeSymbol {}; var best_tier = 3; var ambiguous = false;
    var next = first_named(home, ctx.symbols[selected].token);
    while next > 0 {
        let candidate = (next - 1) as SymbolId;
        next = next_named(home, candidate);
        if candidate >= limit || !overload_member(candidate, selected) { continue; }
        let original = ctx.nodes[the_node(ctx.symbols[candidate].decl)];
        if !arity_fits(the_node(original.a), call) { continue; }
        let found = specialize_signature(candidate, call, scope, true);
        if found.past == 0 { continue; }
        let concrete = the_symbol(found);
        let decl = ctx.nodes[the_node(ctx.symbols[concrete].decl)];
        var tier = 0; if concrete != candidate { tier = 1; }
        var matches = true;
        var p = ctx.nodes[the_node(decl.a)].first.past; e = arguments.past;
        while p > 0 && e > 0 {
            let actual = value_of(ctx.edges[e - 1].value);
            let expected = resolve_type(the_node(ctx.nodes[ctx.edges[p - 1].value].a), ctx.symbols[concrete].scope);
            if !fits(actual, if decl.flags & 2 != 0 { expected } else { parameter_type(actual, expected) }) { matches = false; }
            else {
                let want = ctx.types[expected];
                // A reference given for its pointee's type is that type exactly.
                let exact = actual.ty == expected || decay(actual).ty == expected || (want.kind == T_REFERENCE && some_type(decay(actual).ty) == want.element && actual.place.past > 0);
                if !exact { tier = 2; }
            }
            p = ctx.edges[p - 1].next.past; e = ctx.edges[e - 1].next.past;
        }
        if matches {
            if tier < best_tier { best = found; best_tier = tier; ambiguous = false; }
            else if tier == best_tier { ambiguous = true; }
        }
    }
    if best.past == 0 { error_at(ctx.nodes[call].token, "no overload matches the arguments"); }
    if ambiguous { error_at(ctx.nodes[call].token, "ambiguous overload: several candidates have the same matching tier"); }
    return the_symbol(best);
}
