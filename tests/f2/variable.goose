// Variable arrays (spec 3.3): `T[]`, a u32 length, and `T[u8]` to `T[u64]`
// and `T[varint]`, their sizes chosen when they are built and never changed.
// A value of one is its header, its elements on a data stack (spec C.3):
// locals and globals, by-value parameters and results, built from literals,
// strings, calls and copies, each length checked against its field's range.
fn make(n: i64) -> u8[] {
    var out: u8[>..] = [];
    for i in n { out.push(i as u8); }
    return out;
}
fn total(a: u8[]) -> i64 { var t = 0; for x in a { t += x; } return t; }
fn sum(xs: const u32[:]) -> i64 { var t = 0; for x in xs { t += x; } return t; }
fn words() -> u32[u16] { return [1, 2, 3]; }
fn pick(c: bool) -> u8[] { if c { return "yes"; } return make(2); }
let G: u16[] = [7, 8, 9];

fn main() {
    let s: u8[] = "copied";
    print(s, " ", s.len);
    let q: u8[u8] = make(255);
    let r: u8[u16] = make(256);
    print(q.len, " ", r.len, " ", r[255], " ", q[254]);
    print(total(make(4)), " ", total([1, 2, 3]), " ", total(copy(q)), " ", total(pick(false)));
    let w = words();
    print(w, " ", sum(w), " ", w.len, " ", w[2], " ", pick(true));
    let v: u32[varint] = [5, 6];
    print(v, " ", v != w, " ", v == w, " ", v[1..]);
    print(G, " ", G.len, " ", G[0]);
    let c = copy(w);
    print(c, " ", c[1..], " ", c == w);
    for x, i in v { print(i, "=", x); }
}
