// Named initializers out of declaration order (spec 4.2), where nothing
// of a reversed pair, or a default between them, has an effect, a runtime
// check or a nonlocal exit: literals, constants, reads, references,
// operations that cannot fail. They are evaluated in declaration order.
struct P { a: i64, b: i64 }
struct Q { x: i64, mid: i64 = 7, y: u8, z: bool }
struct Owner { first: i64[>..]&, second: i64[>..]& }
const K = 40;
fn main() {
    let n = 5;
    let p = P { b: n, a: 1 };
    let q = Q { z: n > 3, y: 2, x: K };
    let r = Q { y: 9, x: n & 3, z: true, mid: ~K };
    var one: i64[>..] = [];
    var two: i64[>..] = [];
    var o = Owner { second: two, first: one };
    o.first.push(7);
    o.second.push(9);
    print(p.a, " ", p.b, " ", q.x, " ", q.mid, " ", q.y, " ", q.z, " ", r.x, " ", r.mid, " ", one, " ", two);
}
