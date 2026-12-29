// Default parameter values (spec 7.1): a call may leave out trailing
// parameters that declare one. Each is evaluated at the call, after the
// written arguments, in parameter order, in the declaration's scope, and
// adapts to its parameter's type as an argument does.
let SCALE: i64 = 3;
var counter = 0;

fn next() -> i64 { counter++; return counter; }
fn scaled(a: i64, b: i64 = 2, c: i64 = SCALE) -> i64 { return a * b + c; }
fn pick(x: u8, by: u8 = 10) -> u8 { return x + by; }
fn twice<T>(x: T, by: T = 2) -> T { return x * by; }
fn note(s: const u8[:], n: i64 = -1) { print(s, " ", n); }
fn order(a: i64, b: i64 = next(), c: i64 = next()) -> i64 { return a * 100 + b * 10 + c; }
fn add(a: i64, b: i64 = 1) -> i64 { return a + b; }

struct Point { x: i32, y: i32 }
fn shifted(p: Point, by: Point = Point { x: 1, y: -1 }) -> Point { return Point { x: p.x + by.x, y: p.y + by.y }; }

fn main() {
    print(scaled(1), " ", scaled(1, 5), " ", scaled(1, 5, 7));
    print(pick(1), " ", pick(1, 2));
    print(twice(21), " ", twice(1.25, 2.0), " ", twice(3 as u8), " ", twice(4, 3));
    note("a");
    note("b", 4);
    // The written argument first, then the defaults in order: 1, 2, 3.
    print(order(next()));
    print(order(7, 8));
    // Through UFCS, the receiver first.
    let n: i64 = 41;
    print(n.add(), " ", n.add(2));
    let p = shifted(Point { x: 5, y: 5 });
    print(p.x, " ", p.y);
    fn local(v: i64, w: i64 = SCALE * 2) -> i64 { return v - w; }
    print(local(10), " ", local(10, 1));
}
