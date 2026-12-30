// Limited arrays of a static capacity, `T[..k]` (spec 3.3, 5.3): fixed-size,
// a length field and k slots inline (spec C.2). Built from literals, fills,
// strings, other arrays and slices, their capacity checked; grown and shrunk
// in place by push, append, resize, clear and pop, anywhere; read through
// `len`, `cap`, indexing, slicing, `for`, `==` and print; fields of structs,
// elements of arrays, parameters and results.
struct Curve { nl: i64, p: u32[..6], tx: u32[..6][3], hint: u8[..4] = [] }
struct Point { x: u32[..6], y: u32[..6] }

fn zero(c: const Curve&) -> u32[..6] {
    var r: u32[..6] = [];
    r.resize(c.nl, 0);
    return r;
}
fn limbs(c: const Curve&, v: const u32[:]) -> u32[..6] {
    var r = zero(c);
    for i in v.len { r[i] = v[i]; }
    return r;
}
fn grow(xs: u32[..6]&, v: u32) -> i64 { xs.push(v); return xs.len; }
fn total(xs: const u32[:]) -> u64 { var t: u64 = 0; for x in xs { t += x; } return t; }
fn narrow(xs: u32[..3]) -> i64 { return xs.len; }

fn main() {
    var xs: u32[..6] = [];
    print(xs.len, " ", xs.cap);
    xs.push(5); xs.push(6);
    let r = xs.push(7);
    print(xs, " ", xs.len, " ", xs[1], " ", r);
    print(xs.pop(), " ", xs, " ", grow(xs, 9), " ", xs);
    xs.append([10, 11]);
    print(xs, " ", total(xs), " ", xs[1..3], " ", xs[..].len);
    xs.resize(2);
    print(xs);
    xs.resize(5, 4);
    print(xs);
    xs.clear();
    print(xs.len, " ", xs);
    let c = Curve { nl: 3, p: [1, 2, 3], tx: [[1], [2, 2], []] };
    print(c, " ", zero(c), " ", limbs(c, [8, 9]));
    print(c.tx[1], " ", c.tx[1].len, " ", c.tx[2].len, " ", c.hint.len, " ", c.tx[1][1]);
    let p = Point { x: zero(c), y: limbs(c, [1, 2, 3]) };
    print(p.x == p.y, " ", p.y == limbs(c, [1, 2, 3]), " ", p.x[..] == [0 as u32, 0, 0]);
    var copied: u32[..6] = p.y;
    copied[0] = 100;
    print(copied, " ", p.y);
    let from_slice: u8[..8] = "abc";
    let fill: u16[..5] = [7; 3];
    print(from_slice, " ", from_slice.len, " ", fill, " ", narrow([1, 2]));
    var wide: u32[..6] = [1, 2, 3, 4];
    let small: u32[..3] = [5, 6];
    wide = small;
    print(wide, " ", wide.len);
    for v, i in limbs(c, [4, 5, 6]) { print(i, ":", v); }
    var bytes: u8[..4] = [];
    bytes.append("hi");
    bytes.push('!');
    print(bytes, " ", bytes.len);
    let d = default<Curve>();
    print(d.p.len, " ", d.tx[0].len, " ", d);
}
