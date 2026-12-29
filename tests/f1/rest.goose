// A struct literal ending in `..` (spec 4.2): each field not written takes
// its declared default, else its type's default value: 0, 0.0, false, a
// fixed array of default values, a struct of its own defaults, an empty
// slice. default<T>() applies declared field defaults too: goose-goose
// used to zero them.
struct S { a: i64 = 5, b: i64 }
struct T { s: S, c: bool = true, d: f64, e: u16[3], xs: const u8[:] }
struct P { x: i32, y: i32 }
struct Q { p: P = P { x: 1, y: 2 }, ps: P[2], k: u16 = 7 }

fn make(k: u16) -> Q { return Q { k: k, .. }; }

fn main() {
    let x = default<S>();
    let y = default<T>();
    print(x.a, " ", x.b, " ", y.s.a, " ", y.c, " ", y.d, " ", y.e[2], " ", y.xs.len);
    let t = T { c: false, .. };
    print(t.s.a, " ", t.c, " ", t.e[0], " ", t.xs.len);
    let q = make(9);
    print(q.p.x, " ", q.ps[1].y, " ", q.k);
    let r = Q { .. };
    print(r.p.y, " ", r.k);
    let s2 = S { b: 3, .. };
    let s3 = S { 1, .. };
    print(s2.a, " ", s2.b, " ", s3.a, " ", s3.b);
    let qs = default<Q[2]>();
    print(qs[1].p.x, " ", qs[0].k);
}
