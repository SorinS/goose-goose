// Several results (spec 7.1): `-> A, B` declares them, `return a, b` gives
// them, `let a, b = f();` and `x, y[i] = f();` receive them in order (the
// call first, then each target), a value takes the first, a statement
// discards them all, and `return f()` forwards them, each adapted to its
// declared type. Results of any fixed size: integers, booleans, structs,
// slices, fixed and limited arrays.
struct Tlv { tag: u8, off: i64, end: i64 }

fn divmod(a: u64, b: u64) -> u64, u64 { return a / b, a % b; }
fn mul_wide(a: u64, b: u64) -> u64, u64 {
    let al = a & 0xffffffff; let ah = a >> 32;
    let bl = b & 0xffffffff; let bh = b >> 32;
    let ll = al * bl; let lh = al * bh; let hl = ah * bl; let hh = ah * bh;
    let mid = (ll >> 32) + (lh & 0xffffffff) + (hl & 0xffffffff);
    return hh + (lh >> 32) + (hl >> 32) + (mid >> 32), (mid << 32) | (ll & 0xffffffff);
}
fn parse_digit(s: const u8[:], i: i64) -> i64, bool {
    if i >= s.len || s[i] < '0' || s[i] > '9' { return 0, false; }
    return s[i] - '0', true;
}
fn read(buf: const u8[:], at: i64) -> Tlv, bool {
    let t = Tlv { tag: 0, off: at, end: at };
    if at + 2 > buf.len { return t, false; }
    return Tlv { tag: buf[at], off: at + 2, end: at + 2 + buf[at + 1] }, true;
}
fn split_once(s: const u8[:], sep: u8) -> const u8[:], const u8[:], bool {
    for c, i in s { if c == sep { return s[..i], s[i + 1..], true; } }
    return s, "", false;
}
fn halves(x: u32) -> u16[2], u32[..3] { return [(x >> 16) as u16, x as u16], [x, x + 1]; }
fn narrow() -> i32, u8 { return -5, 200; }
fn widened() -> i64, u16 { return narrow(); }
fn same() -> u64, u64 { return divmod(17, 5); }
fn inferred(n: i64) { return n * 2, n > 0; }
fn span(a: i64) -> i64, i64 { return a, a + 3; }
fn count() -> i64 { var n = 0; for k in 3 { let q, r = divmod(10 + k as u64, 3); n += (q + r) as i64; } return n; }
var calls = 0;
fn noisy() -> i64, i64 { calls++; return calls, calls * 10; }

fn main() {
    let q, r = divmod(17, 5);
    print(q, " ", r);
    let hi, lo = mul_wide(0xffffffffffffffff, 0xffffffffffffffff);
    print(hi, " ", lo);
    var d, ok = parse_digit("x7", 1);
    d += 1;
    print(d, " ", ok, " ", parse_digit("x7", 0));
    let t, found = read([7, 3, 1, 2, 3], 0);
    print(t, " ", found, " ", read([1], 0));
    let a, b, split = split_once("key=value", '=');
    print(a, " ", b, " ", split);
    let h, w = halves(0x12345678);
    print(h, " ", w, " ", w.len);
    let n, m = widened();
    print(n, " ", m, " ", same(), " ", inferred(4));
    let x, positive = inferred(-1);
    print(x, " ", positive, " ", count());
    var xs: u64[3] = [0, 0, 0];
    var tl = Tlv { tag: 0, off: 0, end: 0 };
    xs[1], xs[2] = divmod(23, 4);
    tl.off, tl.end = span(9);
    print(xs, " ", tl);
    let s1, s2 = 1, 2;
    print(s1 + s2, " ", divmod(9, 4) + 1);
    noisy();
    let first = noisy();
    let c1, c2 = noisy();
    print(first, " ", c1, " ", c2, " ", calls);
}
