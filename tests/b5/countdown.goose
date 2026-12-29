// B2.4 corpus: loops that never read their binding count their trips down
// to 0 (hi - lo in 64 bits), each turn's test the flags of the decrement:
// a u8 count that may be 0, an i16 range that may be empty or reversed, u32
// and i64 ranges, a u64 count; a break, a continue and a return in the
// body; one loop in another; a call in the body (the count kept across
// it); a constant count too long to unroll; an index out of bounds in such
// a loop, its panic in the C's order. And one that reads its binding, for
// contrast (counted up). main prints a checksum; difftest's (d) calls each
// with random arguments.
// asm: repeat_u8 range_i16 range_u32 range_i64 repeat_u64 until skip first_hit
// asm: nested spin calls big_const walk_oob reads mix main

fn repeat_u8(n: u8, x: u32) -> u32 { var h = x; for i in 0..n { h = h * 31 + 7; } return h; }
fn range_i16(lo: i16, hi: i16, x: u32) -> u32 {
    var h = x;
    for i in (lo >> 8)..(hi >> 8) { h = (h ^ (h >> 3)) + 1; }
    return h;
}
fn range_u32(lo: u32, hi: u32, x: u64) -> u64 {
    var h = x;
    for i in (lo & 1023)..(hi & 1023) { h = h * 0x9e3779b97f4a7c15 + 1; }
    return h;
}
fn range_i64(lo: i64, hi: i64) -> u64 {
    var h: u64 = 5;
    for i in (lo >> 56)..(hi >> 56) { h = (h << 5) ^ (h >> 2) ^ 0x2545f491; }
    return h;
}
fn repeat_u64(n: u64, x: u64) -> u64 { var h = x; for i in 0..(n & 255) { h = h ^ (h >> 7) ^ (h << 9); } return h; }
fn until(n: u8, x: u32) -> u32 {
    var h = x;
    for i in 0..n { h = h * 5 + 1; if h & 15 == 0 { break; } }
    return h;
}
fn skip(n: u8, x: u32) -> u32 {
    var h = x; var c: u32 = 0;
    for i in 0..n { h = h * 5 + 1; if h & 1 == 0 { continue; } c += 1; }
    return c ^ h;
}
fn first_hit(n: u8, x: u32) -> u32 {
    var h = x;
    for i in 0..n { h = h * 7 + 3; if h & 31 == 1 { return h; } }
    return 0;
}
fn nested(a: u8, b: u8) -> u32 {
    var h: u32 = 1;
    for i in 0..(a & 15) { for j in 0..(b & 15) { h = h * 3 + 1; } h ^= 0x55; }
    return h;
}
recursive fn spin(x: u64, k: u8) -> u64 { if k == 0 { return x; } return spin(x * 3 + 1, k - 1) ^ 1; }
fn calls(n: u8, x: u64) -> u64 { var h = x; for i in 0..(n & 31) { h = spin(h, 3) + 1; } return h; }
fn big_const(x: u32) -> u32 { var h = x; for i in 0..40 { h = h * 33 + 5; } return h; }
fn walk_oob(t: u32[8]&, n: u8, k0: i64) -> u32 {
    var k = k0 & 15; var s: u32 = 0;
    for i in 0..(n & 7) { s = s * 3 + t[k]; k += 1; }
    return s;
}
fn reads(n: u8) -> u32 { var s: u32 = 0; for i in 0..n { s = s * 3 + (i as u32); } return s; }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var t: u32[8] = [0; 8];
    var seed: u64 = 0x3f84d5b5b5470917;
    var h: u64 = 0;
    for n in 0..2000 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        let a = (seed >> 24) as! u32; let b = (seed >> 40) as! u8;
        t[n & 7] = a;
        h = mix(h, repeat_u8(b, a)); h = mix(h, range_i16((seed >> 3) as! i16, (seed >> 19) as! i16, a));
        h = mix(h, range_u32(a, (seed >> 7) as! u32, seed)); h = mix(h, range_i64(seed as! i64, (seed << 7) as! i64));
        h = mix(h, repeat_u64(seed >> 9, seed)); h = mix(h, until(b, a)); h = mix(h, skip(b, a)); h = mix(h, first_hit(b, a));
        h = mix(h, nested(b, (seed >> 50) as! u8)); h = mix(h, calls(b, seed)); h = mix(h, big_const(a));
        h = mix(h, walk_oob(t, b, 0)); h = mix(h, reads(b));
    }
    print("countdown ", h);
}
