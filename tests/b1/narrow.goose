// B1 corpus: 8- and 16-bit values in 32-bit registers, whose bits above
// their width are whatever an operation left there, and the places that
// read those bits: a right shift (by constants and by variable counts), a
// conversion to a wider type (16, 32 and 64 bits, from each signedness), a
// 32-bit result. Values that need no extension (a product, a sum, a
// negation, a shifted-left value) are returned and converted; one value
// is extended once for several readers; masks and right shifts leave bits
// known zero or alike, so that the conversion after them needs nothing;
// and a narrow view of a wider argument is extended while the argument is
// still read. main runs the 8-bit functions over every argument (pairs
// too), the 16-bit ones over every value of the first, and the rest over
// random arguments and edges, and prints a checksum of each group.
// asm: sum_shr_u8 sum_shr_i8 sum_shr_u16 sum_shr_i16 var_shr_u8 var_shr_i8 var_shr_u16 var_shr_i16
// asm: mul_u8_u64 mul_i8_i64 neg_i8_i32 not_u8_u32 shl_u16_u64 add_i16_i64 sub_u16_i32 neg_i16_u32
// asm: once_u8 once_i16 mask_i8_i32 masked_u16_u64 shifted_u8_u32 shifted_i16_i64
// asm: view_u32 view_i64 low_u8 low_i16 sext_u32 zext_i32 chain_u8
// asm: chain_i16 ret_u8 ret_i16 back_u8 mix main next_random

// A sum's bits above its width are garbage; the shift reads them.
fn sum_shr_u8(a: u8, b: u8) -> u8 { return (a + b) >> 3; }
fn sum_shr_i8(a: i8, b: i8) -> i8 { return (a + b) >> 5; }
fn sum_shr_u16(a: u16, b: u16) -> u16 { return (a * b) >> 9; }
fn sum_shr_i16(a: i16, b: i16) -> i16 { return (a - b) >> 12; }
fn var_shr_u8(a: u8, n: u8) -> u8 { return (a * 3) >> n; }
fn var_shr_i8(a: i8, n: i32) -> i8 { return (-a) >> n; }
fn var_shr_u16(a: u16, n: u64) -> u16 { return (a << 1) >> n; }
fn var_shr_i16(a: i16, n: i16) -> i16 { return (a + 1000) >> n; }

// Conversions of values computed in 32 bits.
fn mul_u8_u64(a: u8, b: u8) -> u64 { let p = a * b; return p; }
fn mul_i8_i64(a: i8, b: i8) -> i64 { let p = a * b; return p; }
fn neg_i8_i32(a: i8) -> i32 { let n = -a; return n; }
fn not_u8_u32(a: u8) -> u32 { let n = ~a; return n; }
fn shl_u16_u64(a: u16, n: u16) -> u64 { let s = a << n; return s; }
fn add_i16_i64(a: i16, b: i16) -> i64 { let s = a + b; return s; }
fn sub_u16_i32(a: u16, b: u16) -> i32 { let s = a - b; return s; }
fn neg_i16_u32(a: i16) -> u32 { return (-a) as! u32; }

// One value read by several readers that need it extended, and by some
// that do not.
fn once_u8(a: u8) -> u32 { let b = a + 1; let s: u32 = b >> 1; let t: u32 = b >> 6; let w: u32 = b; let m: u32 = b * 5; return s + t + w + m; }
fn once_i16(a: i16) -> i64 { let b = a ^ 0x1234; let s: i64 = b >> 2; let t: i64 = b >> 11; let w: i64 = b; return s - t + w; }

// Masks and right shifts that leave the bits above known.
fn mask_i8_i32(a: i8) -> i32 { let m = a & 0x7f; return m; }
fn masked_u16_u64(a: u16, b: u16) -> u64 { let m = (a + b) & 0x0ff0; return m; }
fn shifted_u8_u32(a: u8) -> u32 { let s = a >> 2; return s; }
fn shifted_i16_i64(a: i16) -> i64 { let s = a >> 4; return s; }

// A narrow view of an argument, extended while the argument is read later.
fn view_u32(a: u32) -> u32 { let b = a as! u8; let s: u32 = b >> 1; return s + a; }
fn view_i64(a: i64) -> i64 { let b = a as! i16; let s: i64 = b >> 3; return s ^ a; }
fn low_u8(a: u64) -> u64 { let b = a as! u8; return b; }
fn low_i16(a: u32) -> i32 { let b = a as! i16; return b; }

// 32-bit values widened, from arguments whose upper halves are anything.
fn sext_u32(a: i32, b: i32) -> u64 { let s = a ^ b; let w: i64 = s; return w as! u64; }
fn zext_i32(a: u32) -> i64 { let w: i64 = a; return w + 1; }

// Chains of narrow operations, converted at the end.
fn chain_u8(a: u8, b: u8) -> u32 { let x = (a + b) * 7 - (a ^ b); let s: u32 = x >> 1; return s; }
fn chain_i16(a: i16, b: i16) -> i64 { let x = (a * b + 3) << 2; let s: i64 = x >> 2; return s; }

// Narrow results, unextended, and a narrow value converted back.
fn ret_u8(a: u8, b: u8) -> u8 { return a * b + 1; }
fn ret_i16(a: i16) -> i16 { return -a - 7; }
fn back_u8(a: u16) -> u16 { let b = a as! u8; let c = b * 3; return c; }

var seed: u64 = 0x9E3779B97F4A7C15;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h8: u64 = 0;
    for i in 0..256 {
        let u = i as! u8; let s = i as! i8;
        h8 = mix(h8, neg_i8_i32(s) as! u64); h8 = mix(h8, not_u8_u32(u)); h8 = mix(h8, once_u8(u)); h8 = mix(h8, mask_i8_i32(s) as! u64);
        h8 = mix(h8, shifted_u8_u32(u));
        for j in 0..256 {
            let v = j as! u8; let t = j as! i8;
            h8 = mix(h8, sum_shr_u8(u, v)); h8 = mix(h8, sum_shr_i8(s, t) as! u64); h8 = mix(h8, var_shr_u8(u, v)); h8 = mix(h8, var_shr_i8(s, j as! i32) as! u64);
            h8 = mix(h8, mul_u8_u64(u, v)); h8 = mix(h8, mul_i8_i64(s, t) as! u64); h8 = mix(h8, chain_u8(u, v)); h8 = mix(h8, ret_u8(u, v));
        }
    }
    print("8-bit ", h8);
    var h16: u64 = 0;
    let seconds: u16[7] = [0, 1, 7, 255, 32768, 43981, 65535];
    for i in 0..65536 {
        let u = i as! u16; let s = i as! i16;
        h16 = mix(h16, neg_i16_u32(s)); h16 = mix(h16, once_i16(s) as! u64); h16 = mix(h16, shifted_i16_i64(s) as! u64); h16 = mix(h16, ret_i16(s) as! u64);
        h16 = mix(h16, back_u8(u));
        for v in seconds {
            let t = v as! i16;
            h16 = mix(h16, sum_shr_u16(u, v)); h16 = mix(h16, sum_shr_i16(s, t) as! u64); h16 = mix(h16, var_shr_u16(u, v)); h16 = mix(h16, var_shr_i16(s, t) as! u64);
            h16 = mix(h16, shl_u16_u64(u, v)); h16 = mix(h16, add_i16_i64(s, t) as! u64); h16 = mix(h16, sub_u16_i32(u, v) as! u64); h16 = mix(h16, masked_u16_u64(u, v));
            h16 = mix(h16, chain_i16(s, t) as! u64);
        }
    }
    print("16-bit ", h16);
    var h: u64 = 0;
    let edges: u64[8] = [0, 1, 0x7f, 0x80ff, 0x7fffffff, 0x80000000, 0xffffffff, 0xffffffffffffffff];
    for e in edges {
        h = mix(h, view_u32(e as! u32)); h = mix(h, view_i64(e as! i64) as! u64); h = mix(h, low_u8(e)); h = mix(h, low_i16(e as! u32) as! u64);
        h = mix(h, sext_u32(e as! i32, 5)); h = mix(h, zext_i32(e as! u32) as! u64);
    }
    for k in 0..5000 {
        let r = next_random(); let q = next_random();
        h = mix(h, view_u32(r as! u32)); h = mix(h, view_i64(r as! i64) as! u64); h = mix(h, low_u8(r)); h = mix(h, low_i16(r as! u32) as! u64);
        h = mix(h, sext_u32(r as! i32, q as! i32)); h = mix(h, zext_i32(r as! u32) as! u64);
    }
    print("wide ", h);
}
