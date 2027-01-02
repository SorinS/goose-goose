// B2 corpus: loop kernels, of two kinds on purpose. Loops with a true
// loop-carried dependence, which no closed form, unrolling or
// vectorization shortens: hashes over the counter (FNV, a multiply-
// rotate, xorshift steps), popcount by clearing the lowest bit, binary
// GCD, a bit-by-bit CRC, an integer square root by bits, a bounded
// Collatz count, bit reversal, the bits of a parity. And counting or
// summing loops a C compiler may compute in closed form, unroll or
// vectorize: the sum of a range, of its squares, a count of multiples, a
// constant trip count. Every trip count that depends on an argument is
// kept small. main runs each over edges and random arguments and prints a
// checksum.
// asm: fnv_n mulrot_n xorshift_n popcount gcd crc_bits isqrt collatz
// asm: reverse_bits parity_loop sum_range sum_squares count_mult const_trip
// asm: rotate_acc mix main next_random

fn fnv_n(h: u64, n: u32) -> u64 { var x = h; for i in 0..(n & 31) { x = (x ^ (i as u64)) * 0x100000001b3; } return x; }
fn mulrot_n(h: u32, n: u32) -> u32 { var x = h; for i in 0..(n & 31) { x = x * 0x9e3779b1 + i; x = (x << 13) | (x >> 19); } return x; }
fn xorshift_n(s: u64, n: u8) -> u64 { var x = s | 1; for i in 0..(n & 15) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; } return x; }
fn popcount(v: u64) -> u32 { var x = v; var c: u32 = 0; while x != 0 { x &= x - 1; c += 1; } return c; }
fn gcd(a: u32, b: u32) -> u32 {
    var u = a; var v = b;
    if u == 0 { return v; }
    if v == 0 { return u; }
    var shift: u32 = 0;
    while (u | v) & 1 == 0 { u = u >> 1; v = v >> 1; shift += 1; }
    while u & 1 == 0 { u = u >> 1; }
    loop {
        while v & 1 == 0 { v = v >> 1; }
        if u > v { let t = v; v = u; u = t; }
        v = v - u;
        if v == 0 { break; }
    }
    return u << shift;
}
fn crc_bits(c: u32, b: u8) -> u32 { let w: u32 = b; var x: u32 = c ^ w; var k: u32 = 0; while k < 8 { x = (x >> 1) ^ ((x & 1) * 0xedb88320); k += 1; } return x; }
fn isqrt(v: u32) -> u32 {
    var r: u32 = 0; var bit: u32 = 0x40000000; var n = v;
    while bit > n { bit = bit >> 2; }
    while bit != 0 {
        if n >= r + bit { n = n - (r + bit); r = (r >> 1) + bit; } else { r = r >> 1; }
        bit = bit >> 2;
    }
    return r;
}
fn collatz(v: u32) -> u32 { var x = v; var n: u32 = 0; while x > 1 && n < 60 { if x & 1 == 1 { x = 3 * x + 1; } else { x = x >> 1; } n += 1; } return n * 1000 + (x & 255); }
fn reverse_bits(v: u32) -> u32 { var x = v; var r: u32 = 0; for i in 0..32 { r = (r << 1) | (x & 1); x = x >> 1; } return r; }
fn parity_loop(v: u64) -> u32 { var x = v; var p: u32 = 0; while x != 0 { p ^= (x & 1) as! u32; x = x >> 1; } return p; }
fn sum_range(n: u32) -> u32 { var s: u32 = 0; for i in 0..(n & 1023) { s = s + i; } return s; }
fn sum_squares(n: u32) -> u64 { var s: u64 = 0; for i in 0..(n & 255) { s = s + (i as u64) * (i as u64); } return s; }
fn count_mult(n: u32, k: u32) -> u32 { var c: u32 = 0; for i in 0..(n & 255) { if (i & (k | 1)) == 0 { c += 1; } } return c; }
fn const_trip(a: u32) -> u32 { var s = a; for i in 0..16 { s = s * 31 + (i as u32); } return s; }
fn rotate_acc(a: u64, n: u32) -> u64 { var x = a; for i in 0..(n & 31) { x = ((x << 7) | (x >> 57)) ^ (i as u64); } return x; }

var seed: u64 = 0x9B05688C2B3E6C1F;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h: u64 = 0;
    let edges: u64[11] = [0, 1, 2, 3, 6, 27, 255, 0x7fffffff, 0x80000000, 0xffffffff, 0xffffffffffffffff];
    for e in edges {
        for f in edges {
            let a = e as! u32; let b = f as! u32;
            h = mix(h, fnv_n(e, b)); h = mix(h, mulrot_n(a, b) as u64); h = mix(h, xorshift_n(e, f as! u8)); h = mix(h, popcount(e) as u64);
            h = mix(h, gcd(a, b) as u64); h = mix(h, crc_bits(a, f as! u8) as u64); h = mix(h, isqrt(a) as u64); h = mix(h, collatz(a) as u64);
            h = mix(h, reverse_bits(a) as u64); h = mix(h, parity_loop(e) as u64); h = mix(h, sum_range(a) as u64); h = mix(h, sum_squares(a));
            h = mix(h, count_mult(a, b) as u64); h = mix(h, const_trip(a) as u64); h = mix(h, rotate_acc(e, b) as u64);
        }
    }
    for k in 0..10000 {
        let e = next_random(); let f = next_random();
        let a = e as! u32; let b = f as! u32;
        h = mix(h, fnv_n(e, b)); h = mix(h, mulrot_n(a, b) as u64); h = mix(h, xorshift_n(e, f as! u8)); h = mix(h, popcount(e) as u64);
        h = mix(h, gcd(a, b) as u64); h = mix(h, crc_bits(a, f as! u8) as u64); h = mix(h, isqrt(a) as u64); h = mix(h, collatz(a) as u64);
        h = mix(h, reverse_bits(a) as u64); h = mix(h, parity_loop(e) as u64); h = mix(h, sum_range(a) as u64); h = mix(h, sum_squares(a));
        h = mix(h, count_mult(a, b) as u64); h = mix(h, const_trip(a) as u64); h = mix(h, rotate_acc(e, b) as u64);
    }
    print("kernels ", h);
}
