// Parameters and results are generic over constness (spec 9.5): a `u8[:]`
// or `T&` parameter takes a read-only argument too, that specialization
// read-only, and the result is read-only where a return is; a writable
// argument still writes through. A loop may shrink an array other than the
// one its slice views.
struct P { x: i64 }
fn first(s: u8[:]) -> u8 { return s[0]; }
fn total(s: u8[:]) -> i64 { var t = 0; for c in s { t += c; } return t; }
fn bump(s: u8[:]) { s[0] = s[0] + 1; }
fn rest(s: u8[:]) -> u8[:] { return s[1..]; }
fn get(p: P&) -> i64 { return p.x; }
fn set(p: P&, v: i64) { p.x = v; }
const ORIGIN = P { x: 7 };

fn main() {
    let lit: const u8[:] = "hello";
    var buf: u8[3] = [1, 2, 3];
    print(first(lit), " ", first("abc"), " ", first(buf), " ", total(lit), " ", total(buf));
    bump(buf);
    print(buf, " ", rest(lit), " ", rest(buf), " ", total(rest("xyz")));
    var p = P { x: 1 };
    set(p, 5);
    print(get(p), " ", get(ORIGIN));
    var a: i64[>..<] = [1, 2, 3];
    var b: i64[>..<] = [4, 5, 6];
    for x in a[..] { b.pop(); print(x, " ", b.len); }
}
