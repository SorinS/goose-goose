// A `block` with a value that no break leaves gives its value (spec 6.4):
// bound, as an argument, an operand and in a loop, with breaks of loops
// inside and a continue of the loop around. A literal shift compared with
// a value adapts to its type (spec 6.1).
fn twice(n: i64) -> i64 { return n * 2; }
fn main() {
    let a = block { let t = 20; t + 1 };
    let b = twice(block { var s = 0; for i in 10 { if i == 4 { break; } s += i; } s });
    var m: u64 = 0;
    let k = 63;
    m |= 1 << k;
    print(a, " ", b, " ", m == (1 << k), " ", m != (1 << (k - 1)), " ", 10 + (block { 5 }));
    var total = 0;
    for i in 5 {
        let part = block { if i == 2 { continue; } i * 100 };
        total += part;
    }
    print(total);
}
