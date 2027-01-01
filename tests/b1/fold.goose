// B1 corpus: what src/optimize.goose computes before the backend sees a
// function, at every width. Constants folded as the C computes them: shifts
// by counts of the width and beyond (taken modulo the width, a negative
// count's low bits), the most negative value negated, products that wrap.
// Identities: x + 0, x * 1, x & -1, x | 0, x ^ 0, x * 0, x & 0, x - x,
// x ^ x, -(-x), ~~x, products by powers of two and by -1. Shifts of shifts
// by constants, below the width and to it and past it. Chains of + -, ^, &
// and | whose terms cancel, combine or fold into one constant, and
// conversions of conversions. main runs each function of 8-bit arguments
// over every argument, each of 16-bit ones over every value of the first,
// the rest over random arguments, and prints a checksum of each.
// asm: k_shl_u8 k_shr_i8 k_neg_i8 k_neg_i16 k_neg_i32 k_neg_i64 k_mul_u8 k_mul_i16 k_mul_i64 k_count
// asm: wide_u8 wide_i8 wide_u16 wide_i16 wide_u32 wide_i32 wide_u64 wide_i64
// asm: ss_u8 ss_i8 ss_u16 ss_i16 ss_u32 ss_i32 ss_u64 ss_i64
// asm: idn_u8 idn_i16 idn_u32 idn_i64 zero_i8 zero_u16 zero_i32 zero_u64
// asm: mulp_i8 mulp_u16 mulp_i32 mulp_u64
// asm: xor_u8 xor_i16 add_i8 add_u16 add_i32 add_u64 neg_i64 and_u8 or_i8 and_i32 or_u64
// asm: conv_u8 conv_i8 conv_mix conv_back mix main next_random

// Constants alone.
fn k_shl_u8() -> u8 { let x: u8 = 0x81; return x << 9; }
fn k_shr_i8() -> i8 { let x: i8 = -128; return x >> 15; }
fn k_neg_i8() -> i8 { let x: i8 = -128; return -x; }
fn k_neg_i16() -> i16 { let x: i16 = -32768; return -x; }
fn k_neg_i32() -> i32 { let x: i32 = -2147483648; return -x; }
fn k_neg_i64() -> i64 { let x: i64 = -9223372036854775808; return -x; }
fn k_mul_u8() -> u8 { let x: u8 = 255; return x * x; }
fn k_mul_i16() -> i16 { let x: i16 = -32768; let y: i16 = -1; return x * y; }
fn k_mul_i64() -> i64 { let x: i64 = -9223372036854775808; let y: i64 = 3; return x * y + x * x; }
fn k_count() -> u32 { let x: u32 = 0x80000001; let n: i8 = -1; let m: i64 = -31; return (x << n) ^ (x >> m); }

// A variable shifted by constants of the width and past it.
fn wide_u8(a: u8) -> u8 { return (a << 8) ^ (a >> 16) ^ (a << 255) ^ (a >> 9); }
fn wide_i8(a: i8) -> i8 { return (a >> 8) + (a >> 15) + (a << 17); }
fn wide_u16(a: u16) -> u16 { return (a << 16) ^ (a >> 31) ^ (a << 33); }
fn wide_i16(a: i16) -> i16 { return (a >> 16) - (a >> 47) + (a << 18); }
fn wide_u32(a: u32) -> u32 { return (a << 32) ^ (a >> 63) ^ (a << 65); }
fn wide_i32(a: i32) -> i32 { return (a >> 32) - (a >> 95); }
fn wide_u64(a: u64) -> u64 { return (a << 64) ^ (a >> 127) ^ (a << 129); }
fn wide_i64(a: i64) -> i64 { return (a >> 64) + (a >> 191) + (a << 128); }

// Shifts of shifts: one shift, zero, or the sign.
fn ss_u8(a: u8) -> u8 { return ((a << 3) << 5) ^ ((a >> 2) >> 3); }
fn ss_i8(a: i8) -> i8 { return ((a >> 3) >> 6) + ((a << 1) << 6); }
fn ss_u16(a: u16) -> u16 { return ((a >> 7) >> 8) ^ ((a << 9) << 7); }
fn ss_i16(a: i16) -> i16 { return ((a >> 9) >> 9) ^ ((a >> 1) >> 2); }
fn ss_u32(a: u32) -> u32 { return ((a << 20) << 12) ^ ((a >> 20) >> 11); }
fn ss_i32(a: i32) -> i32 { return ((a >> 20) >> 20) + ((a << 3) << 28); }
fn ss_u64(a: u64) -> u64 { return ((a >> 40) >> 24) ^ ((a << 30) << 33); }
fn ss_i64(a: i64) -> i64 { return ((a >> 40) >> 30) ^ ((a << 62) << 1); }

// Identities, and what cancels to zero.
fn idn_u8(a: u8, b: u8) -> u8 { return (a + 0) * 1 + (b & 255) - (b | 0) + (a ^ 0) - a; }
fn idn_i16(a: i16) -> i16 { return -(-a) + ~(~a) - a; }
fn idn_u32(a: u32, b: u32) -> u32 { return (a * 1) ^ (b - b) ^ (a & 4294967295) ^ a ^ (b ^ 0); }
fn idn_i64(a: i64) -> i64 { return (a | 0) - (a & -1) + a * 1; }
fn zero_i8(a: i8) -> i8 { return a * 0 + (a & 0) + (a ^ a) + (a - a); }
fn zero_u16(a: u16, b: u16) -> u16 { return (a - a) | (b ^ b) | (a & 0) | (b * 0); }
fn zero_i32(a: i32) -> i32 { return (a + 1) - (a + 1); }
fn zero_u64(a: u64, b: u64) -> u64 { return (a ^ b) ^ (b ^ a); }

// Products by powers of two (-128 is one at i8) and by -1.
fn mulp_i8(a: i8) -> i8 { return a * 64 + a * -1 + a * -128; }
fn mulp_u16(a: u16) -> u16 { return a * 32768 ^ a * 65535 ^ a * 2; }
fn mulp_i32(a: i32) -> i32 { return a * -2147483648 - a * -1 + a * 4; }
fn mulp_u64(a: u64) -> u64 { return a * 9223372036854775808 + a * 18446744073709551615 + a * 1024; }

// Chains: terms that cancel, combine and fold.
fn xor_u8(a: u8, b: u8) -> u8 { return a ^ b ^ 0x0f ^ a ^ 0xf0; }
fn xor_i16(a: i16, b: i16) -> i16 { return (a ^ 7) ^ (b ^ a) ^ (b ^ -8); }
fn add_i8(a: i8, b: i8) -> i8 { return a + b - a + b + b - 7 + 100; }
fn add_u16(a: u16, b: u16) -> u16 { return a + a + a + a - b + 65535; }
fn add_i32(a: i32, b: i32) -> i32 { return a - b - a - b - 2147483647 - 1; }
fn add_u64(a: u64, b: u64) -> u64 { return a + b + a + b + a + b + a + b + 9; }
fn neg_i64(a: i64, b: i64) -> i64 { return 5 - a - b - a; }
fn and_u8(a: u8, b: u8) -> u8 { return a & 0xf0 & b & 0x3c & a; }
fn or_i8(a: i8) -> i8 { return a | 3 | a | -128; }
fn and_i32(a: i32, b: i32) -> i32 { return (a & b) & (b & -1) & (a & 2147483647); }
fn or_u64(a: u64, b: u64) -> u64 { return a | b | 0 | a | 1; }

// Conversions of conversions.
fn conv_u8(a: u8) -> u8 { let w: u32 = a; let x = w as! u16; return x as! u8; }
fn conv_i8(a: i8) -> i64 { let w: i16 = a; let x: i32 = w; return x; }
fn conv_mix(a: i8) -> u64 { let w = a as! u16; let x: u64 = w; return x; }
fn conv_back(a: u64) -> u32 { let w = a as! u16; let x: u32 = w; let y: u64 = x; return y as! u32; }

var seed: u64 = 0x2545F4914F6CDD1D;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    print("constants ", k_shl_u8(), " ", k_shr_i8(), " ", k_neg_i8(), " ", k_neg_i16(), " ", k_neg_i32(), " ", k_neg_i64(), " ", k_mul_u8(), " ", k_mul_i16(), " ", k_mul_i64(), " ", k_count());
    // Every 8-bit argument, and every pair of them.
    var h8: u64 = 0;
    for i in 0..256 {
        let u = i as! u8; let s = i as! i8;
        h8 = mix(h8, wide_u8(u)); h8 = mix(h8, wide_i8(s) as! u64); h8 = mix(h8, ss_u8(u)); h8 = mix(h8, ss_i8(s) as! u64);
        h8 = mix(h8, zero_i8(s) as! u64); h8 = mix(h8, mulp_i8(s) as! u64); h8 = mix(h8, or_i8(s) as! u64);
        h8 = mix(h8, conv_u8(u)); h8 = mix(h8, conv_i8(s) as! u64); h8 = mix(h8, conv_mix(s));
        for j in 0..256 {
            let v = j as! u8; let t = j as! i8;
            h8 = mix(h8, idn_u8(u, v)); h8 = mix(h8, xor_u8(u, v)); h8 = mix(h8, add_i8(s, t) as! u64); h8 = mix(h8, and_u8(u, v));
        }
    }
    print("8-bit ", h8);
    // Every 16-bit first argument, the second from a few.
    var h16: u64 = 0;
    let seconds: u16[6] = [0, 1, 255, 32768, 43981, 65535];
    for i in 0..65536 {
        let u = i as! u16; let s = i as! i16;
        h16 = mix(h16, wide_u16(u)); h16 = mix(h16, wide_i16(s) as! u64); h16 = mix(h16, ss_u16(u)); h16 = mix(h16, ss_i16(s) as! u64);
        h16 = mix(h16, idn_i16(s) as! u64); h16 = mix(h16, mulp_u16(u));
        for v in seconds {
            h16 = mix(h16, zero_u16(u, v)); h16 = mix(h16, xor_i16(s, v as! i16) as! u64); h16 = mix(h16, add_u16(u, v));
        }
    }
    print("16-bit ", h16);
    // Random arguments for the rest, and the edges.
    var h: u64 = 0;
    let edges: u64[8] = [0, 1, 0x7fffffff, 0x80000000, 0xffffffff, 0x7fffffffffffffff, 0x8000000000000000, 0xffffffffffffffff];
    for e in edges {
        h = mix(h, wide_u32(e as! u32)); h = mix(h, wide_i32(e as! i32) as! u64); h = mix(h, wide_u64(e)); h = mix(h, wide_i64(e as! i64) as! u64);
        h = mix(h, ss_u32(e as! u32)); h = mix(h, ss_i32(e as! i32) as! u64); h = mix(h, ss_u64(e)); h = mix(h, ss_i64(e as! i64) as! u64);
        h = mix(h, idn_u32(e as! u32, 3)); h = mix(h, idn_i64(e as! i64) as! u64); h = mix(h, zero_i32(e as! i32) as! u64); h = mix(h, zero_u64(e, 5));
        h = mix(h, mulp_i32(e as! i32) as! u64); h = mix(h, mulp_u64(e)); h = mix(h, add_i32(e as! i32, 9) as! u64); h = mix(h, add_u64(e, 2));
        h = mix(h, neg_i64(e as! i64, 7) as! u64); h = mix(h, and_i32(e as! i32, -1) as! u64); h = mix(h, or_u64(e, 6)); h = mix(h, conv_back(e));
    }
    for k in 0..2000 {
        let r = next_random(); let q = next_random();
        h = mix(h, wide_u32(r as! u32)); h = mix(h, wide_i32(r as! i32) as! u64); h = mix(h, wide_u64(r)); h = mix(h, wide_i64(r as! i64) as! u64);
        h = mix(h, ss_u32(r as! u32)); h = mix(h, ss_i32(r as! i32) as! u64); h = mix(h, ss_u64(r)); h = mix(h, ss_i64(r as! i64) as! u64);
        h = mix(h, idn_u32(r as! u32, q as! u32)); h = mix(h, idn_i64(r as! i64) as! u64); h = mix(h, zero_i32(r as! i32) as! u64); h = mix(h, zero_u64(r, q));
        h = mix(h, mulp_i32(r as! i32) as! u64); h = mix(h, mulp_u64(r)); h = mix(h, add_i32(r as! i32, q as! i32) as! u64); h = mix(h, add_u64(r, q));
        h = mix(h, neg_i64(r as! i64, q as! i64) as! u64); h = mix(h, and_i32(r as! i32, q as! i32) as! u64); h = mix(h, or_u64(r, q)); h = mix(h, conv_back(r));
    }
    print("wide ", h);
}
