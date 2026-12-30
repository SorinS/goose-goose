// Definite assignment (spec 4.4): a local declared without a value is
// assigned on every path before it is read, and a `let` once: in each
// branch, at a loop's breaks, at a block's breaks and its end, in a nested
// function or a block called once, in each turn of a loop that declares it.
fn die(why: const u8[:]) { abort(why); }
fn once<F>() { F(); }
fn one(a: i64) -> i64 { a }

fn branches(c: bool) -> i64 {
    let x: i64;
    if c { x = 1; } else { x = 2; }
    return x;
}
fn looped() -> i64 {
    var n: i64;
    var i = 0;
    loop {
        n = i * 3;
        if n > 10 { break; }
        i++;
    }
    return n;
}
fn counted(k: i64) -> i64 {
    var last: i64 = -1;
    var seen: i64;
    seen = 0;
    for i in k { if i % 3 == 0 { last = i; } seen += 1; }
    return last * 100 + seen;
}
fn exits(c: i64) -> i64 {
    var n: i64;
    block {
        if c == 0 { let a = 1; n = a; break; }
        n = 3;
    }
    return n;
}
fn never_returns(c: bool) -> i64 {
    var x: i64;
    if c { x = 7; } else { die("never"); }
    return x;
}
fn by_nested(c: bool) -> i64 {
    var n: i64;
    fn setn(d: bool) { if d { n = 5; } else { n = 6; } }
    setn(c);
    return n;
}
fn by_block(c: bool) -> i64 {
    let x: i64;
    once() { if c { x = 10; } else { x = 20; } };
    return x;
}
fn in_turns(k: i64) -> i64 {
    var sum = 0;
    for i in k {
        let y: i64;
        if i % 2 == 0 { y = i; } else { y = 0; }
        sum += y;
    }
    return sum;
}
fn in_argument() -> i64 {
    let x: i64;
    let s = one(block { x = 42; 1 });
    return x + s;
}
fn conditions(a: bool, b: bool) -> i64 {
    var r: i64;
    if a && b { r = 1; } else if a || b { r = 2; } else { r = 3; }
    return r;
}
fn main() {
    print(branches(true), " ", branches(false));
    print(looped(), " ", counted(7));
    print(exits(0), " ", exits(1));
    print(never_returns(true));
    print(by_nested(true), " ", by_nested(false));
    print(by_block(true), " ", by_block(false));
    print(in_turns(6), " ", in_argument());
    print(conditions(true, true), " ", conditions(false, true), " ", conditions(false, false));
}
