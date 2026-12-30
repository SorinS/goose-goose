// Function values (spec 7.6): a block literal or a function's name passed
// to a generic parameter, which each call of the value runs: the block's
// body as a function of its own, its names resolving where it is written.
import std;

fn apply<F>(n: i64) -> i64 { F(n) }
fn each<F>(k: i64) { for i in k { F(i); } }
fn each_via<F>(k: i64) { each(k, F); print("each_via done"); }
fn both<F>(a: i64, b: i64) -> i64 { F(a) * 100 + F(b) }
recursive fn countdown<F>(k: i64) {
    if k > 0 { countdown(k - 1, F); }
    F(k);
}
fn pair<F>(a: i64, b: i64) -> i64 { F(a, b) }
fn each_step<F>(n: i64, step: i64 = 2) { var i = 0; while i < n { F(i); i += step; } }
fn show(x: i64) { print("show ", x); }
fn shout(x: i64, mark: u8 = '!') { print("shout ", x, " ", mark); }

// A return in a block leaves the named function the block is written in,
// through the calls in between.
fn find_first(xs: i64[:], limit: i64) -> i64 {
    each(xs.len) { if xs[it] > limit { return xs[it]; } };
    return -1;
}
fn find() -> i64 {
    apply(4) { x => apply(3) { y => if x + y == 7 { return x * y; } 0 } };
    -1
}
fn first_even(xs: i64[:]) -> i64& {
    each(xs.len) { if xs[it] % 2 == 0 { return xs[it]; } };
    return xs[0];
}
// A nested function passed as a value, writing what it captures.
fn sum_to(n: i64) -> i64 {
    var acc = 0;
    fn add(v: i64) { acc += v; }
    each(n + 1, add);
    return acc;
}
// A block given an array not fixed in size, by reference.
fn words<F>(text: const u8[:]) {
    var w: u8[>..] = [];
    for c in text { if c == ' ' { F(w); w.clear(); } else { w.push(c); } }
    F(w);
}
// A block's value not fixed in size, built where the call's value goes.
fn shout_all<F>(n: i64) -> u8[>..] { var out: u8[>..] = []; for i in n { out.append(F(i)); } return out; }
fn main() {
    let base = 100;
    print(apply(4) { it * 2 });
    print(apply(4) { x => x + base });
    print(apply(4) { let k = it + 1; fn g() -> i64 { base + k } g() });
    print(both(3, 4) { it * it });
    print(apply(4) { x => apply(3) { y => x * 10 + y } });
    each_via(3) { print("v ", it); };
    countdown(3) { print("cd ", it); };
    print(pair(6, 7) { a, b => a * b });
    print(pair(6, 7) { a: i64, b: i64 => a - b });
    each_step(5) { print("step ", it); };
    each(3, show);
    each(2, shout);
    let xs = [5, 8, 13, 21];
    print(find_first(xs, 9), " ", find_first(xs, 100));
    print(find());
    var ys = [3, 7, 4, 9];
    let e: i64& = first_even(ys);
    e = 40;
    print(ys[2]);
    print(sum_to(10));
    var count = 0;
    words("the quick brown fox") { w => count += w.len; print(w); };
    print(count);
    print(apply(5) { var acc = 0; fn add(n: i64) { acc += n; } add(it); add(it * 2); acc });
    print(apply(4) { var x => fn bump() { x += 1; } bump(); x });
    print(shout_all(3) { str("<", it, ">") });
    // std's functions of function values, and a member call of one.
    var hex: u8[>..] = [];
    format_uint(hex, 48879, 16);
    print(hex);
    let zs: u32[4] = [0, 0, 0, 0];
    print(zs.all() { it == 0 }, " ", xs.any() { it > 20 }, " ", xs.count() { it % 2 == 1 });
}
