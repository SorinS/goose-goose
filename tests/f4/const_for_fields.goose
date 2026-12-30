// const for over fields<T> (spec 6.5): a copy of the body for each field of
// a struct, the name a string, the accessor in member accesses of that
// struct alone (goose 55c1b442's read type binding, a third, goose v2026.6
// does not take); a global's .len and .cap where
// its declaration fixes them (spec 3.3); a string literal making a fixed
// byte array of its length.
struct Point { x: i64, y: i64, tag: u8 }
struct Box<T> { value: T, count: i64 }

const table = [10, 20, 30, 40];
let typed: i64[3] = [1, 2, 3];
let room: i64[..6] = [1];
let name = "goose";
let copied = typed;
var slots = [0, 0];

fn visit<T, F>(value: T&) {
    const for <N, A> in fields<T> { F(N, value.A); }
}
fn total(p: Point) -> i64 {
    var sum: i64 = 0;
    const for <N, A> in fields<Point> { sum += p.A; }
    return sum;
}
fn sized(xs: i64[table.len]) -> i64 { var s = 0; for x in xs { s += x; } return s; }

fn main() {
    var p = Point { x: 3, y: 4, tag: 5 };
    const for <N, A> in fields<Point> { print(N, " = ", p.A); }
    const for <N, A> in fields<Point> { p.A += 1; }
    print(p.x, " ", p.y, " ", p.tag, " ", total(p));
    visit(p) { n, v => print("visit ", n, " ", v); };
    let b = Box<bool> { value: true, count: 2 };
    const for <N, A> in fields<Box<bool>> { print(N, ": ", b.A); }
    let a: i64[typed.len] = [7, 8, 9];
    var c: i64[..table.len + room.cap] = [];
    c.push(1);
    let d: u8[name.len] = "geese";
    let e: i64[copied.len + slots.len] = [0; 5];
    print(a, " ", c.cap, " ", d, " ", e.len, " ", sized(table));
}
