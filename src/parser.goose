// Recursive descent plus precedence climbing. Recursive activations own only
// fixed-size state; list cells and syntax nodes live in the outside arenas.
//
// The statement and declaration dispatch and the forms goose_in_goose did
// not parse are ported from hiss 6077184 (frontend/parser.goose; Apache-2.0,
// copyright Lemon4ksan): parse_one_stmt, parse_ctrl_stmt and
// parse_assign_or_expr_stmt (several targets), parse_defer_stmt,
// parse_const_for_stmt, parse_const_if_stmt, parse_const_assert_stmt,
// parse_struct_lit_fields (`..`), parse_match_pat_chain (several patterns),
// parse_for_binders (typed binders), parse_generic_params_range (`i64 N`),
// scan_fn_prefix and parse_extern_block, and parse_top_item's namespace
// alias, re-expressed over goose-goose's cursor, tokens and node table, as
// each function below says. Types, generic arguments, operator precedence
// and the qualifiers' order stay goose-goose's own: hiss keeps types as
// text, and is more permissive than goose in each (see the notes below).

fn here() -> TokenId { return now.cursor as TokenId; }
fn behind() -> TokenId { return (now.cursor as i64 - 1) as TokenId; }
fn at(s: const u8[:]) -> bool { ctx.tokens[here()].kind != TK_STRING && ctx.tokens[here()].text == s }
fn ahead(s: const u8[:]) -> bool {
    let next = now.cursor as i64 + 1;
    return next < now.parse_limit && ctx.tokens[next].kind != TK_STRING && ctx.tokens[next].text == s;
}
fn take(s: const u8[:]) -> bool {
    if at(s) { now.cursor++; return true; }
    return false;
}
fn expect(s: const u8[:]) -> TokenId {
    let t = here();
    if !take(s) { error_at(here(), str("expected '", s, "', got '", ctx.tokens[here()].text, "'")); }
    return t;
}
fn reserved(s: const u8[:]) -> bool {
    for word in ["fn", "thread_fn", "recursive", "extern", "export", "simd", "struct", "enum", "type", "import", "namespace", "let", "var", "const", "reusable", "if", "else", "while", "for", "in", "loop", "block", "guard", "match", "defer", "return", "break", "continue", "true", "false", "null", "self", "as", "pad"] {
        if s == word { return true; }
    }
    return false;
}
fn identifier() -> TokenId {
    let t = here();
    if ctx.tokens[t].kind != TK_NAME || reserved(ctx.tokens[t].text) { error_at(t, "expected identifier"); }
    now.cursor++;
    return t;
}
fn name_node(tag: i64) -> NodeId {
    var explicit = false;
    var ns = now.current_namespace;
    var t = here();
    if take("::") { ns = MaybeToken {}; explicit = true; t = identifier(); }
    else {
        t = identifier();
        if take("::") { ns = some_token(t); t = identifier(); explicit = true; }
    }
    let n = node(tag, t);
    ctx.nodes[n].ns = ns;
    if explicit { ctx.nodes[n].flags = 1; }
    return n;
}

fn close_angle() {
    if take(">") { return; }
    // Split an observed >> in place. The second character remains at cursor.
    if at(">>") {
        ctx.tokens[here()].text = ">";
        ctx.tokens[here()].column++;
        ctx.tokens[here()].offset++;
        return;
    }
    error_at(here(), "expected '>'");
}

fn index_type_syntax(base: NodeId) -> NodeId {
    let n = node(N_TYPE_INDEX, here());
    ctx.nodes[n].flags = if at("in") { INT_INDEX } else { INT_BOUND };
    now.cursor++;
    // `u32 in? a`, an index that may be none (spec 3.11).
    if ctx.nodes[n].flags == INT_INDEX && take("?") { ctx.nodes[n].flags |= INDEX_OPTIONAL; }
    ctx.nodes[n].a = some_node(base); ctx.nodes[n].b = some_node(name_node(N_NAME));
    if take(".") { ctx.nodes[n].c = some_node(node(N_NAME, identifier())); }
    return n;
}
// A for binder's type, which `in` ends: `for i: u8 in 0..256` names no
// index type.
recursive fn binder_type() -> NodeId {
    let spelling = ctx.tokens[here()].text;
    if (spelling == "u8" || spelling == "u16" || spelling == "u32" || spelling == "u64") && ahead("in") { return name_node(N_TYPE); }
    return parse_type();
}
// A `const for` or `const if` fragment of a match's arms or a struct
// literal's initializers (spec 6.5), which goose-goose does not compile
// yet: its header up to its braces, and those, skipped; an else's too. Its
// node, of the fragment's tag, says where it was.
fn skip_fragment() -> NodeId {
    let t = here();
    now.cursor++;
    let n = node(if at("for") { N_CONST_FOR } else { N_CONST_IF }, t);
    loop {
        while !at("{") { if ctx.tokens[here()].kind == TK_END { error_at(t, "expected '{'"); } now.cursor++; }
        skip_braces();
        if !take("else") { break; }
        if at("const") { now.cursor++; }
    }
    return n;
}
fn skip_braces() {
    let t = expect("{");
    var depth = 1;
    while depth > 0 {
        if ctx.tokens[here()].kind == TK_END { error_at(t, "expected '}'"); }
        if at("{") { depth++; } else if at("}") { depth--; }
        now.cursor++;
    }
}
recursive fn parse_type() -> NodeId {
    // `linear T` (spec 5.5) parses; goose-goose refuses it where it resolves.
    let linear = at("linear") && !ahead(",") && !ahead(">") && !ahead(")") && !ahead("=") && !ahead(";") && !ahead("{");
    if linear { now.cursor++; }
    let n = parse_type_after_linear();
    if linear { ctx.nodes[n].flags |= TYPE_LINEAR; }
    return n;
}
recursive fn parse_type_after_linear() -> NodeId {
    let qualified = take("const");
    var applied = false;
    var n = if take("(") { let inner = parse_type(); expect(")"); inner }
    else if take("fn") {
        let function = node(N_TYPE, behind());
        if take("(") {
            if !at(")") {
                loop { child(function, parse_type()); if !take(",") || at(")") { break; } }
            }
            expect(")");
            if take("->") {
                let r = node(N_BLOCK, here());
                ctx.nodes[function].b = some_node(r);
                if take("(") {
                    loop { child(r, parse_type()); if !take(",") || at(")") { break; } }
                    expect(")");
                } else { child(r, parse_type()); }
            }
        }
        function
    } else {
        let named = name_node(N_TYPE);
        let spelling = ctx.tokens[ctx.nodes[named].token].text;
        let unsigned = spelling == "u8" || spelling == "u16" || spelling == "u32" || spelling == "u64";
        // An index or bound type takes no postfix.
        if unsigned && (at("in") || at("upto")) { return index_type_syntax(named); }
        let primitive = spelling == "bool" || spelling == "varint" || spelling == "i8" || spelling == "i16" || spelling == "i32" || spelling == "i64" || unsigned || spelling == "f32" || spelling == "f64";
        if !primitive && take("<") { parse_type_args(named); }
        named
    };
    loop {
        let t = here();
        var outer = n;
        if take("[") {
            if take(":") { outer = node(N_TYPE_SLICE, t); }
            else {
                outer = node(N_TYPE_ARRAY, t);
                if at("]") { ctx.nodes[outer].flags = 1; }
                else if take(">") {
                    expect(".."); ctx.nodes[outer].flags = 3;
                    if take("<") { ctx.nodes[outer].flags = 4; }
                } else if take("..") {
                    ctx.nodes[outer].flags = 2;
                    if !at("]") { ctx.nodes[outer].b = some_node(expression(0, true, false)); }
                } else if (at("u8") || at("u16") || at("u32") || at("u64") || at("varint")) && ahead("]") {
                    ctx.nodes[outer].flags = 1;
                    ctx.nodes[outer].b = some_node(node(N_TYPE, identifier()));
                } else {
                    if (at("i8") || at("i16") || at("i32") || at("i64")) && ahead("]") { error_at(here(), "array length storage must be unsigned"); }
                    ctx.nodes[outer].b = some_node(expression(0, true, false));
                }
            }
            expect("]");
        } else if take("&") {
            outer = node(N_TYPE_REF, t);
            if take("<") {
                ctx.nodes[outer].b = some_node(node(N_TYPE, identifier()));
                if take("in") { ctx.nodes[outer].c = some_node(name_node(N_NAME)); }
                close_angle();
            }
        } else if take("?") {
            if ctx.nodes[n].tag == N_TYPE_OPTIONAL { error_at(t, "type is already optional"); }
            outer = node(N_TYPE_OPTIONAL, t);
        }
        else if take("..") { outer = node(N_TYPE_MODE, t); }
        else if take(".") { outer = node(N_TYPE_MEMBER, identifier()); }
        else { break; }
        ctx.nodes[outer].a = some_node(n);
        n = outer;
        if qualified && !applied && (ctx.nodes[n].tag == N_TYPE_REF || ctx.nodes[n].tag == N_TYPE_SLICE) {
            ctx.nodes[n].flags |= 16; applied = true;
        }
    }
    if qualified && !applied { ctx.nodes[n].flags |= 16; }
    return n;
}
recursive fn parse_type_args(n: NodeId) {
    if at(">") || at(">>") { error_at(here(), "empty type argument list"); }
    loop { child(n, parse_type()); if !take(",") || at(">") || at(">>") { break; } }
    close_angle();
}
fn generic_ahead() -> bool {
    if !at("<") { return false; }
    let limit = now.parse_limit;
    var p = now.cursor as i64;
    var depth = 0;
    var brackets = 0;
    while p < limit {
        let s = ctx.tokens[p].text;
        // Only what a type argument list holds (hiss: is_generic_arg_tok and
        // find_generic_call_gt): names, numbers for array lengths, and the
        // punctuation of types; `>>` closes two lists, never one. So
        // `n < 8 && (x >> k) != 0` is a comparison.
        let kind = ctx.tokens[p].kind;
        if kind == TK_STRING || !(kind == TK_NAME || kind == TK_INT || s == "<" || s == ">" || s == ">>" || s == "," || s == "::" || s == ":" || s == ".." || s == "." || s == "?" || s == "&" || s == "-" || s == "->" || s == "(" || s == ")" || s == "[" || s == "]") { return false; }
        if s == "[" { brackets++; }
        if s == "]" { brackets--; }
        if brackets == 0 {
            if s == "<" { depth++; }
            if s == ">" { depth--; }
            if s == ">>" { if depth < 2 { return false; } depth -= 2; }
        }
        if depth <= 0 {
            if p + 1 >= limit { return false; }
            let after = ctx.tokens[p + 1].text;
            if after == "(" || after == "{" { return true; }
            return after == "." && p + 3 < limit && ctx.tokens[p + 2].kind == TK_NAME && ctx.tokens[p + 3].text == "{";
        }
        if s == ";" || s == "=" || s == "}" { return false; }
        p++;
    }
    return false;
}
fn precedence(s: const u8[:]) -> i64 {
    if s == "||" { return 1; }
    if s == "&&" { return 2; }
    if s == "==" || s == "!=" || s == ".==" || s == ".!=" { return 3; }
    if s == "<" || s == "<=" || s == ">" || s == ">=" { return 4; }
    if s == "|" { return 5; }
    if s == "^" { return 6; }
    if s == "&" { return 7; }
    if s == "<<" || s == ">>" { return 8; }
    if s == "+" || s == "-" { return 9; }
    if s == "*" || s == "/" || s == "%" { return 10; }
    return 0;
}
fn block_like(n: NodeId) -> bool {
    let t = ctx.nodes[n].tag;
    return t == N_BLOCK || t == N_IF || t == N_WHILE || t == N_FOR || t == N_LOOP || t == N_EARLY || t == N_MATCH;
}
fn ended(n: NodeId) -> bool {
    let t = ctx.nodes[n].tag;
    return t == N_BLOCK || t == N_IF || t == N_WHILE || t == N_FOR || t == N_LOOP || t == N_EARLY || t == N_MATCH || t == N_FUNCTION || t == N_FUNVAL || (t == N_CALL && ctx.nodes[n].flags & 128 != 0);
}

recursive fn expression(minimum: i64, constructs: bool, statement: bool) -> NodeId {
    now.parse_depth++;
    if now.parse_depth > 256 { error_at(here(), "syntax nesting exceeds 256 levels"); }
    var left = primary(constructs);
    // A block-like expression is a whole one, as goose parses it: nothing
    // follows it in the expression it begins (no operator, member, index,
    // call or `as`), and none is an operand (block_like).
    let whole = block_like(left);
    loop {
        if (statement && ended(left)) || whole { break; }
        let t = here();
        if take("(") {
            let n = node(N_CALL, t);
            ctx.nodes[n].a = some_node(left);
            if !at(")") {
                loop { child(n, expression(0, true, false)); if !take(",") || at(")") { break; } }
            }
            expect(")");
            left = n;
            if constructs && at("{") { child(n, function_value()); ctx.nodes[n].flags |= 128; }
        } else if take(".") {
            let n = node(N_MEMBER, identifier()); ctx.nodes[n].a = some_node(left); left = n;
        } else if take("[") {
            let n = node(N_INDEX, t);
            ctx.nodes[n].a = some_node(left);
            if take("^") { ctx.nodes[n].flags |= 1; }
            if !at("..") { ctx.nodes[n].b = some_node(expression(0, true, false)); }
            if take("..") {
                ctx.nodes[n].tag = N_SLICE;
                if take("^") { ctx.nodes[n].flags |= 2; }
                if !at("]") { ctx.nodes[n].c = some_node(expression(0, true, false)); }
            }
            expect("]"); left = n;
        } else if take("as") {
            let n = node(N_CAST, t);
            ctx.nodes[n].a = some_node(left);
            if take("!") { ctx.nodes[n].flags = 1; }
            ctx.nodes[n].b = some_node(parse_type()); left = n;
        } else if (ctx.nodes[left].tag == N_NAME || ctx.nodes[left].tag == N_MEMBER) && generic_ahead() {
            expect("<"); parse_type_args(left);
        } else if constructs && at("{") && (ctx.nodes[left].tag == N_NAME || ctx.nodes[left].tag == N_MEMBER) {
            let n = node(N_CONSTRUCT, expect("{")); ctx.nodes[n].a = some_node(left);
            var style = 0;
            if !at("}") {
                loop {
                    // `..` last: the fields not written take their
                    // defaults (hiss: parse_struct_lit_fields, its rest flag).
                    if take("..") { ctx.nodes[n].flags |= CONSTRUCT_REST; break; }
                    if at("const") && (ahead("for") || ahead("if")) {
                        skip_fragment(); ctx.nodes[n].flags |= CONSTRUCT_FRAGMENT;
                        if !take(",") || at("}") { break; }
                        continue;
                    }
                    let item = node(N_INIT, here());
                    if ctx.tokens[here()].kind == TK_NAME && ahead(":") {
                        if style == 2 { error_at(here(), "cannot mix named and positional fields"); }
                        style = 1; ctx.nodes[item].flags = 1; identifier(); expect(":");
                    } else {
                        if style == 1 { error_at(here(), "cannot mix named and positional fields"); }
                        style = 2;
                    }
                    ctx.nodes[item].a = some_node(expression(0, true, false)); child(n, item);
                    if !take(",") || at("}") { break; }
                }
            }
            expect("}"); left = n;
        } else {
            let rank = precedence(ctx.tokens[here()].text);
            if rank == 0 || rank < minimum { break; }
            now.cursor++;
            now.parse_operand = true;
            let right = expression(rank + 1, constructs, false);
            let n = node(N_BINARY, t); ctx.nodes[n].a = some_node(left); ctx.nodes[n].b = some_node(right); left = n;
        }
    }
    now.parse_depth--;
    return left;
}
recursive fn primary(constructs: bool) -> NodeId {
    let t = here();
    let k = ctx.tokens[t].kind;
    // An operand of an operator is no block-like expression.
    let operand = now.parse_operand;
    now.parse_operand = false;
    if operand && (at("{") || at("if") || at("while") || at("loop") || at("block") || at("for") || at("match") || ((at("simd") || at("par")) && (ahead("for") || ahead("simd")))) { error_at(t, str("expression expected, found '", ctx.tokens[t].text, "'")); }
    if take("-") || take("!") || take("~") || take("&") {
        now.parse_operand = true;
        let n = node(N_UNARY, t); ctx.nodes[n].a = some_node(expression(11, constructs, false)); return n;
    }
    if take("(") {
        // A grouping node prevents a block-ended operand from ending its
        // surrounding statement: (if c { 1 } else { 2 }) + 3.
        let n = node(N_UNARY, t); ctx.nodes[n].a = some_node(expression(0, true, false)); expect(")"); return n;
    }
    if at("{") { return parse_block(); }
    if take("if") {
        let n = node(N_IF, t); ctx.nodes[n].a = some_node(expression(0, false, false)); ctx.nodes[n].b = some_node(parse_block());
        if take("else") { if at("if") { ctx.nodes[n].c = some_node(primary(false)); } else { ctx.nodes[n].c = some_node(parse_block()); } }
        return n;
    }
    if take("while") {
        let n = node(N_WHILE, t); ctx.nodes[n].a = some_node(expression(0, false, false)); ctx.nodes[n].b = some_node(parse_block()); return n;
    }
    if take("loop") || take("block") {
        var tag = N_LOOP; if ctx.tokens[t].text == "block" { tag = N_EARLY; }
        let n = node(tag, t); ctx.nodes[n].a = some_node(parse_block()); return n;
    }
    // `simd for`, `par for` and `par simd for` (spec 11.3) parse; goose-goose
    // refuses them where it checks them.
    var parallel = false;
    if at("simd") && ahead("for") { now.cursor++; parallel = true; }
    else if at("par") && (ahead("for") || ahead("simd")) { now.cursor++; take("simd"); parallel = true; }
    if take("for") {
        let n = node(N_FOR, t);
        if parallel { ctx.nodes[n].flags |= FOR_PARALLEL; }
        if take("&") { ctx.nodes[n].flags |= 1; }
        // A binder may name its type (hiss: parse_for_binders' typed form).
        let binder = node(N_NAME, identifier());
        ctx.nodes[n].a = some_node(binder);
        if take(":") { ctx.nodes[binder].a = some_node(binder_type()); ctx.nodes[n].flags |= FOR_TYPED; }
        if take(",") {
            let index = node(N_NAME, identifier());
            if take(":") { ctx.nodes[index].a = some_node(binder_type()); ctx.nodes[n].flags |= FOR_TYPED; }
            child(n, index);
        }
        expect("in"); ctx.nodes[n].b = some_node(expression(0, false, false));
        if take("..") {
            let r = node(N_RANGE, behind()); ctx.nodes[r].a = ctx.nodes[n].b; ctx.nodes[r].b = some_node(expression(0, false, false)); ctx.nodes[n].b = some_node(r);
        }
        ctx.nodes[n].c = some_node(parse_block()); return n;
    }
    if take("return") || take("break") || take("continue") {
        var tag = N_RETURN;
        if ctx.tokens[t].text == "break" { tag = N_BREAK; }
        if ctx.tokens[t].text == "continue" { tag = N_CONTINUE; }
        let n = node(tag, t);
        if tag != N_CONTINUE && !at(";") && !at("}") && !long_distance() {
            loop { child(n, expression(0, true, false)); if !take(",") { break; } }
        }
        if tag == N_RETURN && long_distance() { now.cursor++; ctx.nodes[n].a = some_node(name_node(N_NAME)); }
        return n;
    }
    if take("match") {
        let n = node(N_MATCH, t); ctx.nodes[n].a = some_node(expression(0, false, false)); expect("{");
        while !at("}") {
            if at("const") && (ahead("for") || ahead("if")) { child(n, skip_fragment()); if !take(",") { break; } continue; }
            let arm = node(N_ARM, here());
            ctx.nodes[arm].a = some_node(match_pattern(arm));
            // Several patterns, `1, 2 => ...` (hiss: parse_match_pat_chain):
            // the first in a, the others in the arm's list.
            while take(",") { child(arm, match_pattern(arm)); }
            expect("=>"); ctx.nodes[arm].c = some_node(expression(0, true, false)); child(n, arm);
            if !take(",") { break; }
        }
        expect("}"); return n;
    }
    if take("[") {
        let n = node(N_ARRAY, t);
        if take("..") { ctx.nodes[n].tag = N_LIMITED; ctx.nodes[n].a = some_node(expression(0, true, false)); }
        else if !at("]") {
            let first = expression(0, true, false);
            if take(";") { ctx.nodes[n].tag = N_FILL; ctx.nodes[n].a = some_node(first); ctx.nodes[n].b = some_node(expression(0, true, false)); }
            else {
                child(n, first);
                while take(",") && !at("]") { child(n, expression(0, true, false)); }
            }
        }
        expect("]"); return n;
    }
    if take("true") || take("false") { return node(N_BOOL, t); }
    if take("null") { return node(N_NULL, t); }
    if take("self") { return node(N_SELF, t); }
    if k == TK_INT { now.cursor++; return node(N_INT, t); }
    if k == TK_FLOAT { now.cursor++; return node(N_FLOAT, t); }
    if k == TK_STRING { now.cursor++; return node(N_STRING, t); }
    if k == TK_NAME || at("::") { return name_node(N_NAME); }
    error_at(t, "expected expression");
    return primary(constructs);
}

// One pattern of a match arm (hiss: parse_match_pat_item): a variant, its
// binder and `&` (`Circle c`, `Circle &c`), or a value or range of them.
recursive fn match_pattern(arm: NodeId) -> NodeId {
    if ctx.tokens[here()].kind == TK_NAME && !at("true") && !at("false") && !at("null") {
        let name = name_node(N_NAME);
        if take("&") { ctx.nodes[arm].flags = 1; }
        if ctx.tokens[here()].kind == TK_NAME { ctx.nodes[arm].b = some_node(node(N_NAME, identifier())); }
        return name;
    }
    var pattern = expression(5, false, false);
    if take("..") {
        let r = node(N_RANGE, behind()); ctx.nodes[r].a = some_node(pattern); ctx.nodes[r].b = some_node(expression(5, false, false)); pattern = r;
    }
    return pattern;
}
recursive fn function_value() -> NodeId {
    let n = node(N_FUNVAL, expect("{"));
    let params = node(N_BLOCK, here()); ctx.nodes[n].a = some_node(params);
    let limit = now.parse_limit;
    var p = now.cursor as i64;
    while p < limit && ctx.tokens[p].text != "=>" && ctx.tokens[p].text != ";" && ctx.tokens[p].text != "}" && ctx.tokens[p].text != "{" { p++; }
    if p < limit && ctx.tokens[p].text == "=>" {
        loop {
            let param = node(N_PARAM, here());
            if take("var") { ctx.nodes[param].flags = 1; }
            ctx.nodes[param].token = identifier();
            if take(":") { ctx.nodes[param].a = some_node(parse_type()); }
            child(params, param);
            if !take(",") { break; }
        }
        expect("=>");
    }
    ctx.nodes[n].b = some_node(block_contents(ctx.nodes[n].token));
    return n;
}
// `from` is not reserved: `return e from f` is the long-distance return
// only where a function's name follows it (`return from.bits` is not).
fn long_distance() -> bool {
    if !at("from") { return false; }
    now.cursor++;
    let t = ctx.tokens[here()];
    now.cursor--;
    return t.text == "::" || (t.kind == TK_NAME && !reserved(t.text));
}
// Whether the next token is of a kind, and whether the one after a string
// is s: `extern "lib" {` begins an extern block.
fn ahead_kind(kind: i64) -> bool {
    now.cursor++;
    let found = ctx.tokens[here()].kind == kind;
    now.cursor--;
    return found;
}
fn after_string_is(s: const u8[:]) -> bool {
    now.cursor++;
    let found = ahead(s);
    now.cursor--;
    return found;
}
fn assignment_op(s: const u8[:]) -> bool {
    for op in ["=", ".=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>=", "++", "--"] { if s == op { return true; } }
    return false;
}
recursive fn binding() -> NodeId {
    let n = node(N_BIND, here());
    if take("reusable") { ctx.nodes[n].flags |= 4; if take("[") { expect("]"); ctx.nodes[n].flags |= 8; } }
    if take("var") { ctx.nodes[n].flags |= 1; }
    else if take("const") { ctx.nodes[n].flags |= 2; }
    else { expect("let"); }
    loop { child(n, name_node(N_NAME)); if !take(",") { break; } }
    // A qualified name decides the namespace of the declaration and of the
    // names inside it (spec 11.1; hiss: parse_decl_name's namespace).
    let old_namespace = now.current_namespace;
    let first = ctx.nodes[the_node(first_child(n))];
    if first.flags & 1 != 0 { now.current_namespace = first.ns; }
    if take(":") { ctx.nodes[n].a = some_node(parse_type()); }
    if take("=") || take(".=") {
        if ctx.tokens[behind()].text == ".=" { ctx.nodes[n].flags |= 16; }
        let values = node(N_BLOCK, here()); ctx.nodes[n].b = some_node(values);
        loop { let value = expression(0, true, false); ctx.nodes[value].standalone = true; child(values, value); if !take(",") { break; } }
    }
    now.current_namespace = old_namespace;
    expect(";"); return n;
}
// A block's statements and its value (hiss: parse_block_range and
// parse_one_stmt): declarations; guard, which takes the rest of the block;
// defer; a nested function; the `const` forms; else an assignment or an
// expression. The last expression with no `;` is the block's value.
recursive fn block_contents(t: TokenId) -> NodeId {
    let n = node(N_BLOCK, t);
    while !at("}") {
        if take(";") { continue; }
        if at("const") && (ahead("for") || ahead("if")) { child(n, const_statement()); continue; }
        if at("const") && ahead("assert") && !after_name_is("=") && !after_name_is(":") { child(n, const_assert()); continue; }
        if at("let") || at("var") || at("const") || at("reusable") { child(n, binding()); continue; }
        if function_ahead() { child(n, function_decl(true, false)); continue; }
        if at("guard") { guard_statement(n); return n; }
        if at("defer") { child(n, defer_statement()); continue; }
        if statement(n) { break; }
    }
    expect("}"); return n;
}
// Whether the token two ahead is s (after a `const assert`, `=` or `:`
// makes `assert` a constant's name).
fn after_name_is(s: const u8[:]) -> bool {
    now.cursor++;
    let found = ahead(s);
    now.cursor--;
    return found;
}
// An assignment, of one target or several (hiss:
// parse_assign_or_expr_stmt, its multi-target flag), or an expression;
// true where it is the block's value.
recursive fn statement(n: NodeId) -> bool {
    let e = expression(0, true, true);
    if at(",") {
        // `x, xs[i] = f();`: the call first, then each target in order;
        // only `=` takes several (spec 7.1).
        let m = node(N_MULTI_ASSIGN, ctx.nodes[e].token);
        child(m, e);
        while take(",") { child(m, expression(0, true, false)); }
        if !at("=") { error_at(here(), "several targets take only `=`"); }
        now.cursor++;
        ctx.nodes[m].a = some_node(expression(0, true, false));
        expect(";"); child(n, m);
        return false;
    }
    if assignment_op(ctx.tokens[here()].text) {
        let a = node(N_ASSIGN, here()); now.cursor++; ctx.nodes[a].a = some_node(e);
        if ctx.tokens[ctx.nodes[a].token].text != "++" && ctx.tokens[ctx.nodes[a].token].text != "--" { ctx.nodes[a].b = some_node(expression(0, true, false)); ctx.nodes[the_node(ctx.nodes[a].b)].standalone = true; }
        expect(";"); child(n, a);
        return false;
    }
    if take(";") { let s = node(N_EXPR_STMT, ctx.nodes[e].token); ctx.nodes[s].a = some_node(e); ctx.nodes[e].standalone = true; child(n, s); return false; }
    if at("}") { ctx.nodes[n].a = some_node(e); return true; }
    if ended(e) { child(n, e); return false; }
    error_at(here(), "expected ';' after statement");
    return false;
}
// `defer { ... }` or `defer statement` (hiss: parse_defer_stmt), its body a
// block in a.
recursive fn defer_statement() -> NodeId {
    let d = node(N_DEFER, here()); now.cursor++;
    if at("{") { ctx.nodes[d].a = some_node(parse_block()); take(";"); return d; }
    let body = node(N_BLOCK, here());
    statement(body);
    ctx.nodes[d].a = some_node(body);
    return d;
}
// `const for <N, ...> in source { ... }` and `const if c { ... } else ...`
// (hiss: parse_const_for_stmt, parse_const_if_stmt). A const for's binders
// are in its list, its source in b (`[c1, c2]`, or a name with type
// arguments: fields<T>, variants<T>, types<...>) and its body in c; a const
// if is an N_IF of N_CONST_IF's tag, its else a block or another.
recursive fn const_statement() -> NodeId {
    let t = here(); now.cursor++;
    if take("for") {
        let n = node(N_CONST_FOR, t);
        expect("<");
        loop { child(n, node(N_NAME, identifier())); if !take(",") || at(">") { break; } }
        close_angle();
        expect("in");
        ctx.nodes[n].b = some_node(expression(0, false, false));
        ctx.nodes[n].c = some_node(parse_block());
        return n;
    }
    expect("if");
    let n = node(N_CONST_IF, t);
    ctx.nodes[n].a = some_node(const_condition());
    ctx.nodes[n].b = some_node(parse_block());
    if take("else") {
        if at("if") { error_at(here(), "a plain `else if` follows a `const if`: write `else const if`"); }
        if at("const") && ahead("if") { ctx.nodes[n].c = some_node(const_statement()); }
        else { ctx.nodes[n].c = some_node(parse_block()); }
    }
    return n;
}
// A const if's or const assert's condition (spec 6.5): `!`, `&&`, `||` and
// parentheses over comparisons of constants and the queries
// has_default<A>, same<T, U> and holds_linear<T>, whose names are names
// elsewhere and whose type arguments take no call.
recursive fn const_condition() -> NodeId {
    var left = const_conjunction();
    while at("||") { let n = node(N_BINARY, here()); now.cursor++; ctx.nodes[n].a = some_node(left); ctx.nodes[n].b = some_node(const_conjunction()); left = n; }
    return left;
}
recursive fn const_conjunction() -> NodeId {
    var left = const_operand();
    while at("&&") { let n = node(N_BINARY, here()); now.cursor++; ctx.nodes[n].a = some_node(left); ctx.nodes[n].b = some_node(const_operand()); left = n; }
    return left;
}
recursive fn const_operand() -> NodeId {
    if at("!") { let n = node(N_UNARY, here()); now.cursor++; ctx.nodes[n].a = some_node(const_operand()); return n; }
    if at("(") { let n = node(N_UNARY, here()); now.cursor++; ctx.nodes[n].a = some_node(const_condition()); expect(")"); return n; }
    if (at("has_default") || at("same") || at("holds_linear")) && ahead("<") {
        let q = name_node(N_NAME); expect("<"); parse_type_args(q); return q;
    }
    return expression(3, false, false);
}
// `const assert c, "message";` (hiss: parse_const_assert_stmt).
recursive fn const_assert() -> NodeId {
    let n = node(N_CONST_ASSERT, here()); now.cursor++; now.cursor++;
    ctx.nodes[n].a = some_node(const_condition());
    expect(",");
    if ctx.tokens[here()].kind != TK_STRING { error_at(here(), "expected the assertion's message, a string"); }
    ctx.nodes[n].b = some_node(node(N_STRING, here())); now.cursor++;
    expect(";");
    return n;
}
recursive fn parse_block() -> NodeId { let t = expect("{"); return block_contents(t); }
// `guard c; rest` is `if c { rest }` and `guard c else { s } rest` is
// `if c { rest } else { s }`, rest being the rest of block n, '}' included:
// the if stands where the guard did, as n's value where rest has one.
recursive fn guard_statement(n: NodeId) {
    let g = node(N_IF, here()); now.cursor++;
    ctx.nodes[g].a = some_node(expression(0, false, false));
    if take("else") { ctx.nodes[g].c = some_node(parse_block()); } else { expect(";"); }
    let rest = block_contents(ctx.nodes[g].token);
    ctx.nodes[g].b = some_node(rest);
    if ctx.nodes[rest].a.past > 0 { ctx.nodes[n].a = some_node(g); } else { child(n, g); }
}

recursive fn generics(n: NodeId) {
    if !take("<") { return; }
    loop {
        // `i64 N`, a literal parameter (spec 7.7; hiss:
        // parse_generic_params_range's const form).
        var literal = false;
        if at("i64") && ctx.tokens[here()].kind == TK_NAME { now.cursor++; if ctx.tokens[here()].kind == TK_NAME && !at(",") { literal = true; } else { now.cursor--; } }
        let g = node(N_GENERIC, identifier());
        if literal { ctx.nodes[g].flags |= GENERIC_LITERAL; }
        if take(":") { ctx.nodes[g].a = some_node(parse_type()); }
        child(n, g);
        if !take(",") || at(">") || at(">>") { break; }
    }
    close_angle();
}
// Whether a function declaration starts here: its qualifiers, in goose's
// order (deprecated and its message; checkfree and trusted; export or
// extern and its symbol; checkfree and trusted; simd, inline, recursive,
// coro, pure), then `fn` or `thread_fn`. They are names elsewhere, so
// `inline = 1;` is a statement.
fn function_ahead() -> bool {
    var p = now.cursor as i64;
    let limit = now.parse_limit;
    for word in ["deprecated", "checkfree", "trusted", "checkfree", "export", "extern", "checkfree", "trusted", "checkfree", "simd", "inline", "recursive", "coro", "pure"] {
        if p < limit && ctx.tokens[p].kind == TK_NAME && ctx.tokens[p].text == word {
            p++;
            if (word == "deprecated" || word == "export" || word == "extern") && p < limit && ctx.tokens[p].kind == TK_STRING { p++; }
        }
    }
    return p < limit && ctx.tokens[p].kind == TK_NAME && (ctx.tokens[p].text == "fn" || ctx.tokens[p].text == "thread_fn");
}
fn function_qualifiers(flags: i64) -> i64 {
    var result = flags;
    loop {
        let t = here();
        if take("checkfree") { if result & FN_CHECKFREE != 0 { error_at(t, "checkfree repeated in a function declaration"); } result |= FN_CHECKFREE; }
        else if take("trusted") { if result & FN_TRUSTED != 0 { error_at(t, "trusted repeated in a function declaration"); } result |= FN_TRUSTED; }
        else { return result; }
    }
    return result;
}
recursive fn function_decl(nested: bool, member: bool) -> NodeId {
    // A function of an extern block is extern without the word.
    var flags = if member { 2 } else { 0 };
    var foreign_name = MaybeToken {};
    let t = here();
    // The qualifiers and goose's rules for them. Some change nothing
    // goose-goose compiles; the others are checked where the function is
    // (FN_UNSUPPORTED).
    if take("deprecated") { flags |= FN_DEPRECATED; if ctx.tokens[here()].kind == TK_STRING { now.cursor++; } }
    flags = function_qualifiers(flags);
    if take("export") {
        flags |= FN_EXPORT;
        if nested { error_at(t, "export fn must be declared at top level"); }
        if ctx.tokens[here()].kind == TK_STRING { now.cursor++; }
    }
    if take("extern") {
        if flags & FN_EXPORT != 0 { error_at(t, "export fn cannot be extern"); }
        if nested { error_at(t, "extern fn must be declared at top level"); }
        flags |= 2;
        if ctx.tokens[here()].kind == TK_STRING { foreign_name = some_token(here()); now.cursor++; }
    }
    flags = function_qualifiers(flags);
    let external = flags & 2 != 0;
    if flags & FN_CHECKFREE != 0 && external { error_at(t, "extern fn cannot be checkfree: it has no body to check"); }
    if flags & FN_TRUSTED != 0 && external { error_at(t, "extern fn cannot be trusted: its linear parameters and results are C's to account for already"); }
    if take("simd") {
        if external { error_at(t, "extern fn cannot be simd: it has no body to compile"); }
        flags |= FN_SIMD;
    }
    if take("inline") {
        if external { error_at(t, "extern fn cannot be inline: it has no body to copy"); }
        if flags & FN_EXPORT != 0 { error_at(t, "export fn cannot be inline: its C wrapper calls it"); }
        if flags & FN_SIMD != 0 { error_at(t, "simd fn cannot be inline: its callers would run the baseline only"); }
        flags |= FN_INLINE;
    }
    if take("recursive") {
        if flags & FN_INLINE != 0 { error_at(t, "recursive fn cannot be inline"); }
        flags |= 1;
    }
    if take("coro") {
        if flags & 1 != 0 { error_at(t, "coro fn cannot be recursive: its frame holds its whole call tree"); }
        if external { error_at(t, "extern fn cannot be a coro fn: it has no body to suspend"); }
        if flags & FN_EXPORT != 0 { error_at(t, "export fn cannot be a coro fn: C has no frame to resume it with"); }
        if flags & FN_INLINE != 0 { error_at(t, "coro fn cannot be inline: what a resume runs is its body already"); }
        if flags & FN_SIMD != 0 { error_at(t, "coro fn cannot be simd"); }
        if flags & FN_TRUSTED != 0 { error_at(t, "coro fn cannot be trusted"); }
        if nested { error_at(t, "coro fn must be declared at top level"); }
        flags |= FN_CORO;
    }
    if at("pure") && ahead("fn") {
        if !external { error_at(here(), "pure is for extern fn declarations: a Goose function's effects are inferred from its body"); }
        now.cursor++; flags |= FN_PURE;
    }
    if at("thread_fn") {
        if flags & FN_INLINE != 0 { error_at(t, "thread_fn cannot be inline"); }
        if nested { error_at(t, "thread_fn must be declared at top level"); }
    }
    if take("thread_fn") { flags |= 4; } else { expect("fn"); }
    let n = name_node(N_FUNCTION);
    if nested && ctx.nodes[n].flags & 1 != 0 { error_at(ctx.nodes[n].token, "a nested function cannot name a namespace"); }
    ctx.nodes[n].flags = flags; ctx.nodes[n].foreign_name = foreign_name;
    let old_namespace = now.current_namespace; now.current_namespace = ctx.nodes[n].ns;
    generics(n);
    let params = node(N_BLOCK, expect("(")); ctx.nodes[n].a = some_node(params);
    if !at(")") {
        loop {
            var mutable = false; if take("var") { mutable = true; }
            let p = node(N_PARAM, identifier());
            if mutable { ctx.nodes[p].flags = 1; }
            if take(":") {
                // `distinct T` (spec 7.1) parses; goose-goose refuses it.
                if at("distinct") && !ahead(",") && !ahead(")") && !ahead("=") { now.cursor++; ctx.nodes[p].flags |= PARAM_DISTINCT; }
                ctx.nodes[p].a = some_node(parse_type());
            } else if flags & FN_CORO != 0 {
                error_at(ctx.nodes[p].token, str("coro fn parameter ", ctx.tokens[ctx.nodes[p].token].text, " needs a type: the parameters are the fields of the coroutine's frame"));
            }
            // A default value: a call may leave the trailing ones out.
            if take("=") {
                if ctx.nodes[p].a.past == 0 { error_at(behind(), "a parameter with a default has a type"); }
                if flags & 4 != 0 { error_at(ctx.nodes[p].token, str("thread_fn parameter ", ctx.tokens[ctx.nodes[p].token].text, " cannot have a default: thread_spawn passes every argument")); }
                ctx.nodes[p].b = some_node(expression(0, true, false));
            } else if ctx.nodes[params].first.past > 0 && ctx.nodes[ctx.edges[the_edge(ctx.nodes[params].last)].value].b.past > 0 {
                error_at(ctx.nodes[p].token, "a parameter after one with a default needs a default");
            }
            child(params, p);
            if !take(",") || at(")") { break; }
        }
    }
    expect(")");
    if take("->") {
        let results = node(N_BLOCK, here()); ctx.nodes[n].b = some_node(results);
        loop { child(results, parse_type()); if !take(",") { break; } }
    }
    // A coro fn's `yield T` and `resume T`, and `requires c` (spec 7.16,
    // 7.17), parse; goose-goose refuses both kinds of function.
    if flags & FN_CORO != 0 && take("yield") { parse_type(); }
    if flags & FN_CORO != 0 && take("resume") { parse_type(); }
    if at("requires") && flags & 2 == 0 { now.cursor++; expression(0, false, false); ctx.nodes[n].flags |= FN_REQUIRES; }
    if flags & 2 != 0 {
        if take("=") && ctx.tokens[here()].kind == TK_STRING { ctx.nodes[n].foreign_name = some_token(here()); now.cursor++; }
        expect(";");
    } else if flags & FN_CORO != 0 {
        // A coroutine's body, which goose-goose does not compile, is
        // skipped to its closing brace rather than parsed (its yields).
        expect("{");
        var depth = 1;
        while depth > 0 {
            if ctx.tokens[here()].kind == TK_END { error_at(here(), "expected '}'"); }
            if at("{") { depth++; } else if at("}") { depth--; }
            now.cursor++;
        }
    } else { ctx.nodes[n].c = some_node(parse_block()); }
    now.current_namespace = old_namespace;
    return n;
}
// `extern "library" { fn ...; }` (hiss: parse_extern_block), its functions
// in its list, each extern and named by its library.
recursive fn extern_block() -> NodeId {
    let n = node(N_EXTERN_BLOCK, here()); now.cursor++;
    ctx.nodes[n].foreign_name = some_token(here()); now.cursor++;
    expect("{");
    while !at("}") {
        if take(";") { continue; }
        if at("extern") { error_at(here(), "a declaration in an extern block is written without extern: the block's extern covers it"); }
        child(n, function_decl(false, true));
    }
    expect("}");
    return n;
}
recursive fn fields(n: NodeId) {
    expect("{");
    while !at("}") {
        if take("pad") {
            let p = node(N_PAD, behind());
            if ctx.tokens[here()].kind == TK_INT { ctx.nodes[p].a = some_node(node(N_INT, here())); now.cursor++; }
            child(n, p);
        } else {
            var flags = 0;
            if take("let") { flags = 1; } else if take("const") { flags = 2; }
            let f = node(N_FIELD, identifier()); ctx.nodes[f].flags = flags;
            expect(":"); ctx.nodes[f].a = some_node(parse_type());
            if take("=") { ctx.nodes[f].b = some_node(expression(0, true, false)); }
            child(n, f);
        }
        if !take(",") { break; }
    }
    expect("}");
}
// A file's declarations (hiss: parse_module and parse_top_item): its
// namespace, or a namespace alias; imports; functions and extern blocks;
// structs and enums; type aliases; globals.
fn parse(file: SourceId) {
    now.cursor = ctx.sources[file].first; now.parse_limit = ctx.sources[file].limit; now.current_namespace = MaybeToken {};
    var had_namespace = false;
    var had_declaration = false;
    while ctx.tokens[here()].kind != TK_END {
        if take(";") { continue; }
        if take("namespace") {
            // `namespace m = other;`, an alias of this file's (spec 11.1).
            if ahead("=") {
                let n = node(N_NS_ALIAS, identifier()); expect("=");
                ctx.nodes[n].a = some_node(node(N_NAME, identifier())); expect(";");
                ctx.declarations.push(n); continue;
            }
            if had_namespace || had_declaration { error_at(here(), "namespace must precede declarations and occur once"); }
            now.current_namespace = some_token(identifier()); had_namespace = true; ctx.sources[file].file_namespace = now.current_namespace; expect(";"); continue;
        }
        if take("import") {
            let n = node(N_IMPORT, behind());
            if take(".") { ctx.nodes[n].flags = 1; }
            loop { child(n, node(N_NAME, identifier())); if !take(".") { break; } }
            // `import name from "source";` declares a package (one name).
            if ctx.nodes[n].flags == 0 && child_count(n) == 1 && at("from") {
                now.cursor++;
                if ctx.tokens[here()].kind != TK_STRING { error_at(here(), "expected the package's source, a string, after `from`"); }
                ctx.nodes[n].flags = IMPORT_SOURCED; ctx.nodes[n].foreign_name = some_token(here()); now.cursor++;
            }
            expect(";"); ctx.declarations.push(n); continue;
        }
        had_declaration = true;
        if at("extern") && ahead_kind(TK_STRING) && after_string_is("{") { ctx.declarations.push(extern_block()); }
        else if function_ahead() { ctx.declarations.push(function_decl(false, false)); }
        else if at("struct") || at("enum") || (at("root") && ahead("struct")) {
            let root = take("root");
            var tag = N_ENUM; if !take("enum") { expect("struct"); tag = N_STRUCT; }
            let n = name_node(tag); if root { ctx.nodes[n].flags |= NODE_ROOT; }
            let old = now.current_namespace; now.current_namespace = ctx.nodes[n].ns;
            let gen = node(N_BLOCK, here()); ctx.nodes[n].a = some_node(gen); generics(gen);
            if tag == N_STRUCT { fields(n); }
            else {
                expect("{");
                while !at("}") {
                    let v = node(N_VARIANT, identifier());
                    if at("{") { fields(v); }
                    child(n, v);
                    if !take(",") { break; }
                }
                expect("}");
            }
            now.current_namespace = old; ctx.declarations.push(n);
        } else if take("type") {
            let n = name_node(N_ALIAS); expect("="); ctx.nodes[n].a = some_node(parse_type()); expect(";"); ctx.declarations.push(n);
        } else if at("let") || at("var") || at("const") || at("reusable") {
            // Without an initializer, only a var with its type (spec D).
            let n = binding();
            if ctx.nodes[n].b.past == 0 && (ctx.nodes[n].flags & 1 == 0 || ctx.nodes[n].a.past == 0) { error_at(ctx.nodes[n].token, "global declarations require an initializer"); }
            ctx.declarations.push(n);
        }
        else { error_at(here(), "expected top-level declaration"); }
    }
}
