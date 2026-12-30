// F5: a resizable array passed by value (spec 7.2, C.3) is built on a
// data stack of its own, which the callee is given with it and grows it
// on: its pushes land after its elements (goose-goose grew it on a stack
// of the callee's own, where its elements were not, and read zeros).
fn make(n: i64) -> u32[>..] {
    var b: u32[>..] = [];
    for i in n { b.push(i as! u32); }
    return b;
}

fn take(b: u32[>..]) -> i64 {
    var c = b;
    c.push(9);
    c.push(10);
    return c[3] * 100 + c[4] + c.len * 10000;
}

// Grown, then a copy passed on by value to another that grows it again.
fn twice(b: u32[>..]) -> i64 {
    b.push(7);
    return take(copy(b)) + b.len * 1000000;
}

// A nested function grows the parameter through its frame.
fn nested(b: u32[>..]) -> i64 {
    fn more() { b.push(5); }
    more();
    more();
    var s: i64 = 0;
    for x in b { s = s * 10 + x; }
    return s;
}

fn total(b: u64[>..<], extra: u64) -> u64 {
    b.push(extra);
    b.pop();
    b.push(extra * 2);
    var s: u64 = 0;
    for x in b { s += x; }
    return s;
}

fn main() {
    print(take(make(3)));
    print(twice(make(2)));
    print(nested(make(3)));
    var src: u64[>..<] = [1, 2, 3];
    print(total(copy(src), 10), " ", src.len);
    print(take([4, 5, 6]));
}
