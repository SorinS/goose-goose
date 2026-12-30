// A view's life ends at its last use (spec 5.1, 5.2): an array may shrink
// once nothing reads a view of it again, where the view's block goes on,
// after a return or a break that leaves the loop around the shrink, and in
// a loop whose next turn does not read it; a call that shrinks may be the
// value returned.
fn first_then_pop(a: i64[>..<]&) -> i64 {
    let s = a[0..2];
    let first = s[0];
    a.pop();
    return first + a.len;
}
fn decode(data: const u8[:]) -> u8[>..] {
    var result: u8[>..] = [];
    var dict: (const u8[:])[>..] = [];
    var pos = 0;
    while pos < data.len {
        let start = result.len;
        if data[pos] == 0 {
            result.clear();
            break
        }
        result.push(data[pos]);
        dict.push(result[start..start + 1]);
        pos += 1;
    }
    return result;
}
fn emptied(out: u8[>..]&) -> bool {
    out.clear();
    return out.len == 0;
}
fn reset(out: u8[>..]&) -> bool { return emptied(out); }
fn main() {
    var a: i64[>..<] = [5, 6, 7];
    let popped = first_then_pop(a);
    print(popped, " ", a);
    var g: u8[>..] = [];
    g.append("abc");
    let view = g[1..];
    print(view);
    g.clear();
    g.append("xy");
    print(g, " ", decode([65, 66, 0, 67]), " ", decode([65, 66]));
    var w: u8[>..] = [];
    w.append("full");
    let was = reset(w);
    print(was, " ", w.len);
    var total = 0;
    var b: i64[>..<] = [1, 2, 3, 4];
    while b.len > 0 {
        let top = b[b.len - 1..];
        total += top[0];
        b.pop();
    }
    print(total);
}
