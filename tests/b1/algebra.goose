// B1 corpus: smaller rewrites of optimize.goose and choices of the
// backend. A sum's term subtracted only where its negated coefficient is
// cheaper (1, a power of two, 3, 5, 9), and added with a coefficient imul
// takes either way; constants of nested sums, ^, & and | folded together;
// x * y + c * x as x * (y + c) where y + c is a value already computed,
// and not where it is not; ^ of the sign bit as + of it, into another
// register by lea; a conversion that a register of another conversion of
// the same value holds already; and an operand that is shifted right
// first, the shift's extension doubling as the copy. A 64-bit value
// shifted right and masked to bits below 32, computed in 32 bits, at the
// edge where it can be and past it; a mask a right shift makes redundant;
// (z + c) << k as (z << k) + (c << k); a signed 8- or 16-bit value shifted
// right for a conversion to 64 bits, extended to 64 first; one value that
// several readers extend, extended once; -(a * b + a) as a * ~b; 7b in a
// sum as 8b - b. main runs each over every 8-bit
// argument, the 16-bit ones over every value, the rest over random
// arguments, and prints a checksum of each group.
// asm: coef_u32 coef_i64 coef_neg sub_two nest_add nest_xor nest_and nest_or
// asm: fac_vars fac_plus fac_minus fac_none sign_u8 sign_i16 sign_u32 sign_keep
// asm: conv_reuse conv_two shl_shr_u8 shl_shr_i16 low_byte low_edge low_past
// asm: low_add kept_u32 kept_u8 shl_add wide_i8 wide_i16 once_i8 neg_fac
// asm: sum7 shared mix main next_random

// Coefficients: 2654435761 is -1640531535 at 32 bits, which imul takes
// either way; -1 and -4 are cheaper subtracted.
fn coef_u32(a: u32) -> u32 { return 2654435761 * a - 4294967295; }
fn coef_i64(a: i64, b: i64) -> i64 { return a * -1000003 + b * 7; }
fn coef_neg(a: u32, b: u32) -> u32 { return b - a * 4; }
fn sub_two(a: i32, b: i32, c: i32) -> i32 { return a - b - c * 3; }
// Constants of nested operations folded.
fn nest_add(a: u16) -> u16 { let b = a + 100; let c = b * 3; return (c + 7) + 9; }
fn nest_xor(a: u64) -> u64 { let b = (a ^ 0xff) ^ 0xff00; return (b ^ 0xff0000) + 1; }
fn nest_and(a: i32) -> i32 { let b = a + 1; return (b & 0xfff0) & 0x7ff; }
fn nest_or(a: u8) -> u8 { let b = a * 3; return (b | 0x81) | 0x18; }
// Factored: x * x - x with x = a + 1 is (a + 1) * a; x * y + x with
// y + 1 computed; x * y - 2 * x with y - 2 not computed stays.
fn fac_vars(a: i32) -> i32 { var x = a + 1; var y: i32 = x * x; return y - x; }
fn fac_plus(a: u64, b: u64) -> u64 { let y = b + 1; let p = a * b; return (p + a) ^ y; }
fn fac_minus(a: i16, b: i16) -> i16 { let y = b - 1; return (a * b - a) * y; }
fn fac_none(a: u32, b: u32) -> u32 { return a * b - 2 * a; }
// ^ of the sign bit, as lea where the value is read after or the result
// goes to rax.
fn sign_u8(a: u8) -> u8 { return a ^ 128; }
fn sign_i16(a: i16) -> i16 { return a ^ -32768; }
fn sign_u32(a: u32) -> u32 { return a ^ 2147483648; }
fn sign_keep(a: i32) -> i32 { let s = a ^ -2147483648; return s * a; }
// One value converted twice: the second reads the first's register.
fn conv_reuse(a: i64) -> u64 { let b = a as! i8; let c = b as! u16; let d = c as! i32; return (d as! u64) + (b as! u64); }
fn conv_two(a: u16) -> u64 { let w: u32 = a; let x: u64 = a; let y: u64 = w; return y * x; }
// << and >> of one 8- or 16-bit value: the >> extends into the result's
// register, the << is done in place.
fn shl_shr_u8(a: u8, n: u8) -> u8 { return (a << n) ^ (a >> n); }
fn shl_shr_i16(a: i16, n: i16) -> i16 { return (a >> n) - (a << n); }

// Bits below 32 of a 64-bit value: computed in 32 bits.
fn low_byte(a: u64) -> u64 { return (a * 2654435761) >> 24 & 255; }
fn low_edge(a: u64) -> u64 { return (a * 40503 + 7) >> 16 & 65535; }
fn low_past(a: u64) -> u64 { return (a * 40503) >> 16 & 131071; }
fn low_add(a: u64, b: u64) -> u64 { return ((a ^ b) - (a << 3)) >> 8 & 0xffff; }
// A mask that a right shift makes redundant.
fn kept_u32(a: u32) -> u32 { return (a >> 20) & 4095; }
fn kept_u8(a: u8, b: u8) -> u8 { return ((a + b) >> 5) & 7; }
// (z + c) << k.
fn shl_add(a: i32, b: i32) -> i32 { return (a * b + 3) << 2; }
// Shifted right for a conversion to 64 bits.
fn wide_i8(a: i8, b: i8) -> i64 { let s = (a + b) >> 2; return s; }
fn wide_i16(a: i16) -> u64 { let s = (a * 3) >> 5; return s as! u64; }
// -(a * b + a) is a * ~b; 7b beside another term is 8b - b; a term read
// elsewhere keeps its constant.
fn neg_fac(a: i32, b: i32) -> i32 { return -(a * b + a); }
fn sum7(a: u64, b: u64) -> u64 { return a * 17 + b * 7; }
fn shared(a: u16) -> u16 { let t = a + 1; let u = t * t; return (u ^ t) - t; }
// Extended once for several readers.
fn once_i8(a: i8) -> i64 { let b = a ^ 0x55; let x: i64 = b; let y: i64 = b >> 1; let z: i64 = b >> 3; return x + y - z; }

var seed: u64 = 0xCBBB9D5DC1059ED8;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h8: u64 = 0; var h16: u64 = 0; var h: u64 = 0;
    for i in 0..256 {
        h8 = mix(h8, nest_or(i as! u8)); h8 = mix(h8, sign_u8(i as! u8)); h8 = mix(h8, once_i8(i as! i8) as! u64);
        for n in 0..256 {
            h8 = mix(h8, shl_shr_u8(i as! u8, n as! u8)); h8 = mix(h8, kept_u8(i as! u8, n as! u8)); h8 = mix(h8, wide_i8(i as! i8, n as! i8) as! u64);
        }
    }
    for i in 0..65536 {
        h16 = mix(h16, nest_add(i as! u16)); h16 = mix(h16, sign_i16(i as! i16) as! u64); h16 = mix(h16, conv_two(i as! u16));
        h16 = mix(h16, fac_minus(i as! i16, (i * 31) as! i16) as! u64); h16 = mix(h16, shl_shr_i16(i as! i16, (i >> 4) as! i16) as! u64);
        h16 = mix(h16, wide_i16(i as! i16)); h16 = mix(h16, shared(i as! u16));
    }
    for k in 0..20000 {
        let r = next_random(); let q = next_random(); let s = next_random();
        h = mix(h, coef_u32(r as! u32)); h = mix(h, coef_i64(r as! i64, q as! i64) as! u64); h = mix(h, coef_neg(r as! u32, q as! u32));
        h = mix(h, sub_two(r as! i32, q as! i32, s as! i32) as! u64); h = mix(h, nest_xor(r)); h = mix(h, nest_and(r as! i32) as! u64);
        h = mix(h, fac_vars(r as! i32) as! u64); h = mix(h, fac_plus(r, q)); h = mix(h, fac_none(r as! u32, q as! u32));
        h = mix(h, sign_u32(r as! u32)); h = mix(h, sign_keep(r as! i32) as! u64); h = mix(h, conv_reuse(r as! i64));
        h = mix(h, low_byte(r)); h = mix(h, low_edge(r)); h = mix(h, low_past(r)); h = mix(h, low_add(r, q));
        h = mix(h, kept_u32(r as! u32)); h = mix(h, shl_add(r as! i32, q as! i32) as! u64);
        h = mix(h, neg_fac(r as! i32, q as! i32) as! u64); h = mix(h, sum7(r, q));
    }
    print("8-bit ", h8, " 16-bit ", h16, " wide ", h);
}
