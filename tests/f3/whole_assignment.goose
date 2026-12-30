// A whole resizable array assigned (spec 4.4): emptied, then its new
// contents built in its place, from a call, a literal, a copy, a string, a
// slice of another array, a fixed array, a result of several; an exit in
// the value leaves it empty; in loops, and into the function's own result.
fn letters(n: i64) -> u8[>..] {
    var out: u8[>..] = [];
    for i in n { out.push('a' + i as u8); }
    return out;
}
fn split2(s: const u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    out.append(s);
    out.push('!');
    return out, s.len > 0;
}
fn rebuilt(n: i64) -> u8[>..] {
    var out: u8[>..] = [];
    out.append("old");
    out = letters(n);
    out.push('.');
    return out;
}
fn emptied(stop: bool) -> i64 {
    var xs: i64[>..<] = [10, 20, 30];
    loop {
        xs = [1, if stop { break; } else { 2 }];
        break;
    }
    return xs.len;
}
fn early(stop: bool) -> i64 {
    var xs: i64[>..] = [10, 20, 30];
    for round in 2 {
        xs = [1, 2, if round == 0 && stop { continue; } else { 3 }];
    }
    return xs.len;
}
fn main() {
    var x: u8[>..] = [];
    x.append("abc");
    x = letters(5);
    print(x);
    x = "literal";
    print(x);
    let other: u8[>..] = letters(3);
    x = copy(other);
    x.push('+');
    print(x, " ", other);
    x = other[1..];
    print(x);
    let fixed: u8[4] = ['w', 'x', 'y', 'z'];
    x = fixed;
    print(x);
    x = [];
    print(x.len);
    var ok = false;
    x, ok = split2("pair");
    print(x, " ", ok);
    x, ok = split2(x);
    print(x, " ", ok);
    x = split2("first");
    print(x);
    print(rebuilt(4));
    print(emptied(true), " ", emptied(false), " ", early(true), " ", early(false));
    var gs: i64[>..<] = [1, 2, 3];
    var total = 0;
    for i in 4 {
        gs = [i, i * 10];
        gs.push(i * 100);
        total += gs[0] + gs[1] + gs[2] + gs.len;
    }
    print(total, " ", gs);
}
