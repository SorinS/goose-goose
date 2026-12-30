// F5: structs with a resizable tail (spec 3.4: an ordinary struct owns at
// most one resizable, on its tail), as goose-crypto's bignum has them:
// goose's frame object (spec C.2), the fixed fields and then the tail's
// header, held where a fixed value is, the tail's elements on a data
// stack. Built in place, bound by reference unless copied, copied flat
// (fields and elements, never the elements' address), passed and returned
// by value with the stack, grown through a reference, assigned whole.
struct BigInt { neg: bool, mag: u32[>..] }

// A frame object whose tail is a frame object (spec C.2: nesting
// composes).
struct Tagged { tag: u8, count: i64, v: BigInt }

var counter = BigInt { neg: false, mag: [] };

fn zero() -> BigInt { BigInt { neg: false, mag: [] } }

fn big(v: i64) -> BigInt {
    var r = BigInt { neg: v < 0, mag: [] };
    var x: u64 = if v < 0 { 0 - (v as! u64) } else { v as! u64 };
    while x > 0 { r.mag.push(x as! u32); x = x >> 32; }
    return r;
}

fn trim(m: u32[>..]&) {
    while m.len > 0 && m[m.len - 1] == 0 { m.pop(); }
}

fn sum(m: const u32[:]) -> u64 {
    var s: u64 = 0;
    for x in m { s += x; }
    return s;
}

// Untyped: bound by reference (spec 4.1), copied explicitly.
fn negated(a) -> BigInt {
    var r = copy(a);
    r.neg = !a.neg && a.mag.len > 0;
    return r;
}

fn add_small(x: BigInt&, v: u32) {
    var carry: u64 = v;
    for i in x.mag.len {
        let t = x.mag[i] + carry;
        x.mag[i] = t as! u32;
        carry = t >> 32;
    }
    if carry > 0 { x.mag.push(carry as! u32); }
}

fn limbs(a: const BigInt&) -> const u32[:] { a.mag[..] }

// By value: the callee owns it and grows it on the stack it came on.
fn owned_len(b: BigInt) -> i64 {
    b.mag.push(1);
    b.mag.push(2);
    return b.mag.len * 100 + b.mag[b.mag.len - 1];
}

// Two results that are not fixed-size, and one beside a bool.
fn divmod_small(a: const BigInt&, d: u32) -> BigInt, BigInt {
    var q = zero();
    var r = zero();
    var rem: u64 = 0;
    var i = a.mag.len;
    while i > 0 {
        i--;
        let cur = (rem << 32) | a.mag[i];
        q.mag.push((cur / d) as! u32);
        rem = cur % d;
    }
    // q's limbs came most significant first.
    var j = 0;
    var k = q.mag.len - 1;
    while j < k { let t = q.mag[j]; q.mag[j] = q.mag[k]; q.mag[k] = t; j++; k--; }
    trim(q.mag);
    if rem > 0 { r.mag.push(rem as! u32); }
    return q, r;
}

fn parse_small(s: const u8[:]) -> BigInt, bool {
    var r = zero();
    var v: u64 = 0;
    for c in s {
        if c < '0' || c > '9' { return zero(), false; }
        v = v * 10 + (c - '0');
    }
    if v > 0 { r.mag.push(v as! u32); }
    return r, true;
}

// Returns one of two locals: the value is copied into the result.
fn pick(flag: bool) -> BigInt {
    var a = big(11);
    var b = big(22);
    if flag { return a; }
    return b;
}

fn format(out: u8[>..]&, v: const BigInt&) {
    if v.neg { out.append("-"); }
    out.append("0x");
    if v.mag.len == 0 { out.append("0"); }
    var i = v.mag.len;
    while i > 0 { i--; format_hex(out, v.mag[i]); }
}

fn format_hex(out: u8[>..]&, x: u32) {
    var k = 8;
    while k > 0 {
        k--;
        let d = (x >> (k * 4)) & 15;
        out.push(if d < 10 { ('0' + d) as u8 } else { ('a' + d - 10) as u8 });
    }
}

fn tagged(t: u8, v: i64) -> Tagged {
    var r = Tagged { tag: t, count: 0, v: big(v) };
    r.count = r.v.mag.len;
    return r;
}

fn main() {
    // Built in place; a field written; the tail grown.
    var a = big(5000000000);
    a.mag.push(7);
    print(a.neg, " ", a.mag.len, " ", sum(a.mag));
    // An unannotated binding borrows; copy() copies flat.
    let alias = a;
    var c = copy(a);
    c.mag.push(9);
    c.neg = true;
    print(alias.mag.len, " ", c.mag.len, " ", a.neg, " ", c.neg);
    // Through a reference, and an untyped parameter.
    add_small(a, 4294967295);
    let n = negated(a);
    print(n.neg, " ", sum(limbs(n)), " ", n.mag == a.mag);
    // By value, from a call or a copy; the source is untouched.
    print(owned_len(big(3)), " ", owned_len(copy(a)), " ", a.mag.len);
    // Several results.
    let m = big(1000003);
    let q, r = divmod_small(m, 10);
    print(sum(q.mag), " ", sum(r.mag));
    let p, ok = parse_small("12345");
    let bad, ok2 = parse_small("12x");
    print(sum(p.mag), " ", ok, " ", bad.mag.len, " ", ok2);
    // Whole assignment, from a call and from a copy of another.
    var z = big(1);
    z = big(77);
    print(sum(z.mag));
    z = negated(c);
    print(z.neg, " ", z.mag.len);
    a = copy(z);
    a.mag.push(1);
    print(a.mag.len, " ", z.mag.len);
    print(sum(pick(true).mag), " ", sum(pick(false).mag));
    // A user's format.
    print(big(255), " ", negated(big(4096)), " ", zero());
    // A frame object inside another.
    var t = tagged(3, 12345678901);
    t.v.mag.push(5);
    print(t.tag, " ", t.count, " ", t.v.mag.len, " ", t.v);
    let t2 = copy(t);
    t.v.mag.pop();
    print(t2.v.mag.len, " ", t.v.mag.len);
    // A global one.
    counter.mag.push(41);
    add_small(counter, 1);
    print(counter);
}
