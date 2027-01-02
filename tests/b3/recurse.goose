// B2.2 corpus: recursion. A function calling itself once and twice (fib,
// its argument masked so that random arguments end), Ackermann's function
// at small sizes, two functions calling each other, a recursive gcd and
// digit sum, a recursion whose depth carries values across each call (in
// the registers the callee saves), and one of many parameters, some on the
// stack. main runs each over edges and random arguments and prints a
// checksum.
// asm: fib ack is_even is_odd gcd digits power deep wide mix main
// asm: next_random

recursive fn fib(k: u32) -> u64 { let n = k & 15; if n < 2 { return n as u64; } return fib(n - 1) + fib(n - 2); }
recursive fn ack(m: u32, n: u32) -> u32 {
    let a = m & 3; let b = n & 3;
    if a == 0 { return b + 1; }
    if b == 0 { return ack(a - 1, 1); }
    return ack(a - 1, ack(a, b - 1) & 3);
}
recursive fn is_even(n: u32) -> bool { let k = n & 31; if k == 0 { return true; } return is_odd(k - 1); }
recursive fn is_odd(n: u32) -> bool { let k = n & 31; if k == 0 { return false; } return is_even(k - 1); }
recursive fn gcd(a: u64, b: u64) -> u64 { if b == 0 { return a; } return gcd(b, a % b); }
recursive fn digits(n: u64) -> u64 { if n < 10 { return n; } return n % 10 + digits(n / 10); }
recursive fn power(b: u64, e: u32) -> u64 {
    let k = e & 63;
    if k == 0 { return 1; }
    let h = power(b, k >> 1);
    if k & 1 == 1 { return h * h * b; }
    return h * h;
}
// Values computed before the call and read after it.
recursive fn deep(a: u32, b: u32, n: u32) -> u32 {
    let k = n & 7;
    if k == 0 { return a ^ b; }
    let p = a * 3 + 1; let q = b ^ (a >> 3); let r = a + b;
    let s = deep(q, p, k - 1);
    return s + p + q + r;
}
recursive fn wide(a: u32, b: u32, c: u32, d: u32, e: u32, f: u32, g: u32, n: u32) -> u32 {
    let k = n & 7;
    if k == 0 { return a + b + c + d + e + f + g; }
    return wide(b, c, d, e, f, g, a ^ k, k - 1) * 3 + g;
}

var seed: u64 = 0x9E3779B97F4A7C15;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h: u64 = 0;
    let edges: u64[8] = [0, 1, 2, 7, 15, 100, 0x80000000, 0xffffffffffffffff];
    for e in edges {
        for f in edges {
            let x = e as! u32; let y = f as! u32;
            h = mix(h, fib(x)); h = mix(h, ack(x, y) as u64);
            if is_even(x) { h = mix(h, 1); }
            if is_odd(y) { h = mix(h, 2); }
            h = mix(h, gcd(e, f)); h = mix(h, digits(e)); h = mix(h, power(e, y));
            h = mix(h, deep(x, y, x ^ y) as u64); h = mix(h, wide(x, y, 1, 2, 3, 4, 5, y) as u64);
        }
    }
    for k in 0..2000 {
        let e = next_random(); let f = next_random();
        let x = e as! u32; let y = f as! u32;
        h = mix(h, fib(x)); h = mix(h, ack(x, y) as u64);
        if is_even(x) { h = mix(h, 1); }
        if is_odd(y) { h = mix(h, 2); }
        h = mix(h, gcd(e, f)); h = mix(h, digits(e)); h = mix(h, power(e, y));
        h = mix(h, deep(x, y, x ^ y) as u64); h = mix(h, wide(x, y, 1, 2, 3, 4, 5, y) as u64);
    }
    print("recurse ", h);
}
