// Several results, some of them not fixed-size (spec 7.1): each such
// result is built where it goes, the storage of the name a binding gives
// it, the destination its caller gave (forwarded), or an array of its own
// (a value takes the first result, a statement discards them all). Results
// returned from locals, literals, calls and str; a struct element type, a
// variable array; bound by let and var, in parentheses, in loops, by a
// nested function, by the function's own result; forwarded as they are, with
// an adaptation and through recursion.
struct Tlv { tag: u8, off: i64, end: i64 }

fn split2(s: const u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    if s.len == 0 { return out, false; }
    out.append(s);
    out.push('!');
    return out, true;
}
fn children(buf: const u8[:]) -> Tlv[>..], bool {
    var out: Tlv[>..] = [];
    var p = 0;
    while p + 2 <= buf.len {
        out.push(Tlv { tag: buf[p], off: p + 2, end: p + 2 + buf[p + 1] });
        p = p + 2 + buf[p + 1];
    }
    if p != buf.len { out.clear(); return out, false; }
    return out, true;
}
// The nonfixed result forwarded, and bound again and returned.
fn children_of(buf: const u8[:], tag: u8) -> Tlv[>..], bool {
    var out, ok = children(buf);
    if !ok { return out, false; }
    var kept: Tlv[>..] = [];
    for t in out { if t.tag == tag { kept.push(t); } }
    return kept, kept.len > 0;
}
fn forward(s: const u8[:]) -> u8[>..], bool { return split2(s); }
// A fixed result first, then nonfixed ones, built from calls and literals.
fn three(n: i64) -> i64, u8[>..], i32[>..] {
    var xs: i32[>..] = [];
    for i in n { xs.push(i as i32 * 3); }
    return n * 2, str("n=", n), xs;
}
fn empty_pair() -> u8[>..], u8[>..] { return [], "ab"; }
fn main() {
    let a, ok = split2("hi");
    print(a, " ", ok);
    let b, ok2 = split2("");
    print(b.len, " ", ok2);
    var c, okc = split2("x");
    c.push('?');
    print(c, " ", okc);
    let kids, good = children([1, 0, 2, 1, 7, 1, 0]);
    print(kids.len, " ", good);
    for k in kids { print(k.tag, " ", k.off, " ", k.end); }
    let some, any = children_of([1, 0, 2, 1, 7, 1, 0], 1);
    print(some.len, " ", any);
    let f, okf = forward("fw");
    print(f, " ", okf);
    let d, s, xs = three(4);
    print(d, " ", s, " ", xs.len, " ", xs[3]);
    let e1, e2 = empty_pair();
    print(e1.len, " ", e2);
    // A value takes the first result; a statement discards them all.
    let first = split2("v");
    print(first);
    print(split2("w"));
    split2("discarded");
    var total = 0;
    for i in 3 {
        let piece, fine = split2("loop");
        if fine { total += piece.len; }
    }
    print(total);
    more();
}
// The name that receives a result is the function's own result.
fn only(s: const u8[:]) -> u8[>..] {
    let out, ok = split2(s);
    if !ok { return "none"; }
    return out;
}
fn tagged(s: const u8[:]) -> u8[>..] {
    let out, ok = (split2(s));
    return out;
}
// Forwarding with an adaptation of a fixed result.
fn counted(s: const u8[:]) -> u8[>..], i32 {
    var out: u8[>..] = [];
    out.append(s);
    return out, s.len as i32;
}
fn widened(s: const u8[:]) -> u8[>..], i64 { return counted(s); }
// A variable array among the results.
fn var_pair(n: i64) -> u8[], i64 {
    var b: u8[>..] = [];
    for i in n { b.push('a' + i as u8); }
    return b, n;
}
recursive fn countdown(n: i64) -> u8[>..], i64 {
    if n == 0 {
        var one: u8[>..] = [];
        one.push('.');
        return one, 0;
    }
    return countdown(n - 1);
}
fn total_len(s: const u8[:]) -> i64 { return s.len; }
fn more() {
    print(only("abc"), " ", only(""));
    print(tagged("t"));
    let w, n = widened("wide");
    print(w, " ", n);
    let v, m = var_pair(5);
    print(v, " ", m, " ", v.len);
    let d, k = countdown(5);
    print(d, " ", k);
    // Nested functions with such results, reading an outer local.
    let prefix = "pre";
    fn joined(s: const u8[:]) -> u8[>..], i64 {
        var out: u8[>..] = [];
        out.append(prefix);
        out.append(s);
        return out, out.len;
    }
    let j, jl = joined("fix");
    print(j, " ", jl);
    // The first result as a value.
    print(split2("abc").len, " ", total_len(split2("xy")));
    var acc: u8[>..] = [];
    for i in 4 {
        let piece, fine = split2("ab");
        if fine && i % 2 == 0 { acc.push(piece[0]); acc.push(piece[2]); }
    }
    print(acc);
    var more, okm = split2("m");
    more.push('+');
    let again, oka = split2(more);
    print(again, " ", okm && oka);
}
