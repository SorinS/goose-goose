// B1 corpus: &, |, ^ and ~ at every width and signedness, with variables
// and with constants that need an immediate of each kind. wnot_* widen a ~
// of an 8- or 16-bit value, which C would compute in int.
// asm: and_i8 or_i8 xor_i8 not_i8 mask_i8
// asm: and_u8 or_u8 xor_u8 not_u8 mask_u8
// asm: and_i16 or_i16 xor_i16 not_i16 mask_i16
// asm: and_u16 or_u16 xor_u16 not_u16 mask_u16
// asm: and_i32 or_i32 xor_i32 not_i32 mask_i32
// asm: and_u32 or_u32 xor_u32 not_u32 mask_u32
// asm: and_i64 or_i64 xor_i64 not_i64 mask_i64 wide_i64
// asm: and_u64 or_u64 xor_u64 not_u64 mask_u64 wide_u64 andnot_u64
// asm: wnot_i8 wnot_u8 wnot_i16 wnot_u16 wnot_mix main next_random

fn and_i8(a: i8, b: i8) -> i8 { return a & b; }
fn or_i8(a: i8, b: i8) -> i8 { return a | b; }
fn xor_i8(a: i8, b: i8) -> i8 { return a ^ b; }
fn not_i8(a: i8) -> i8 { return ~a; }
fn mask_i8(a: i8) -> i8 { return (a & 0x5a) | -64 ^ (a | 15); }

fn and_u8(a: u8, b: u8) -> u8 { return a & b; }
fn or_u8(a: u8, b: u8) -> u8 { return a | b; }
fn xor_u8(a: u8, b: u8) -> u8 { return a ^ b; }
fn not_u8(a: u8) -> u8 { return ~a; }
fn mask_u8(a: u8) -> u8 { return (a & 0xf0) ^ (~a | 0x81); }

fn and_i16(a: i16, b: i16) -> i16 { return a & b; }
fn or_i16(a: i16, b: i16) -> i16 { return a | b; }
fn xor_i16(a: i16, b: i16) -> i16 { return a ^ b; }
fn not_i16(a: i16) -> i16 { return ~a; }
fn mask_i16(a: i16) -> i16 { return (a & 0x7ff0) | (-32768 ^ a); }

fn and_u16(a: u16, b: u16) -> u16 { return a & b; }
fn or_u16(a: u16, b: u16) -> u16 { return a | b; }
fn xor_u16(a: u16, b: u16) -> u16 { return a ^ b; }
fn not_u16(a: u16) -> u16 { return ~a; }
fn mask_u16(a: u16) -> u16 { return (~a & 0xff00) | (a ^ 0x8001); }

fn wnot_i8(a: i8) -> i32 { return (~a) as i32; }
fn wnot_u8(a: u8) -> u32 { return (~a) as u32; }
fn wnot_i16(a: i16) -> i64 { return (~a) as i64; }
fn wnot_u16(a: u16) -> u64 { return (~a) as u64; }
fn wnot_mix(a: u8, b: u16, c: u32) -> u32 { return (~a) as u32 + (~b) as u32 ^ c; }

fn and_i32(a: i32, b: i32) -> i32 { return a & b; }
fn or_i32(a: i32, b: i32) -> i32 { return a | b; }
fn xor_i32(a: i32, b: i32) -> i32 { return a ^ b; }
fn not_i32(a: i32) -> i32 { return ~a; }
fn mask_i32(a: i32) -> i32 { return (a & 0x7fffff00) ^ (-2147483648 | a); }

fn and_u32(a: u32, b: u32) -> u32 { return a & b; }
fn or_u32(a: u32, b: u32) -> u32 { return a | b; }
fn xor_u32(a: u32, b: u32) -> u32 { return a ^ b; }
fn not_u32(a: u32) -> u32 { return ~a; }
fn mask_u32(a: u32) -> u32 { return (a & 0xffff0000) ^ (a | 0x80000001); }

fn and_i64(a: i64, b: i64) -> i64 { return a & b; }
fn or_i64(a: i64, b: i64) -> i64 { return a | b; }
fn xor_i64(a: i64, b: i64) -> i64 { return a ^ b; }
fn not_i64(a: i64) -> i64 { return ~a; }
fn mask_i64(a: i64) -> i64 { return (a & 0x7fffffff) ^ (a | -2147483648); }
fn wide_i64(a: i64) -> i64 { return (a & 0x123456789abcdef) | (a ^ -81985529216486896); }

fn and_u64(a: u64, b: u64) -> u64 { return a & b; }
fn or_u64(a: u64, b: u64) -> u64 { return a | b; }
fn xor_u64(a: u64, b: u64) -> u64 { return a ^ b; }
fn not_u64(a: u64) -> u64 { return ~a; }
fn mask_u64(a: u64) -> u64 { return (a & 0xffffffff) ^ (a | 0x80000000); }
fn wide_u64(a: u64) -> u64 { return (a & 0xffffffff00000000) | (a ^ 0x8000000000000001); }
fn andnot_u64(a: u64, b: u64) -> u64 { return a & ~b; }

var seed: u64 = 0x2545F4914F6CDD1D;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}

fn main() {
    let e_i8: i8[8] = [-128, -127, -1, 0, 1, 15, 90, 127];
    for a in e_i8 {
        print("i8 ", a, ": ", not_i8(a), " ", mask_i8(a), " ", wnot_i8(a));
        for b in e_i8 { print("i8 ", a, " ", b, ": ", and_i8(a, b), " ", or_i8(a, b), " ", xor_i8(a, b)); }
    }
    let e_u8: u8[8] = [0, 1, 15, 127, 128, 129, 240, 255];
    for a in e_u8 {
        print("u8 ", a, ": ", not_u8(a), " ", mask_u8(a), " ", wnot_u8(a));
        for b in e_u8 { print("u8 ", a, " ", b, ": ", and_u8(a, b), " ", or_u8(a, b), " ", xor_u8(a, b)); }
    }
    let e_i16: i16[8] = [-32768, -32767, -256, -1, 0, 1, 255, 32767];
    for a in e_i16 {
        print("i16 ", a, ": ", not_i16(a), " ", mask_i16(a), " ", wnot_i16(a));
        for b in e_i16 { print("i16 ", a, " ", b, ": ", and_i16(a, b), " ", or_i16(a, b), " ", xor_i16(a, b)); }
    }
    let e_u16: u16[8] = [0, 1, 255, 256, 32767, 32768, 65280, 65535];
    for a in e_u16 {
        print("u16 ", a, ": ", not_u16(a), " ", mask_u16(a), " ", wnot_u16(a));
        for b in e_u16 { print("u16 ", a, " ", b, ": ", and_u16(a, b), " ", or_u16(a, b), " ", xor_u16(a, b)); }
    }
    for a in e_u8 { for b in e_u16 { print("mix ", a, " ", b, ": ", wnot_mix(a, b, 0x5a5a5a5a)); } }
    let e_i32: i32[8] = [-2147483648, -2147483647, -65536, -1, 0, 1, 65535, 2147483647];
    for a in e_i32 {
        print("i32 ", a, ": ", not_i32(a), " ", mask_i32(a));
        for b in e_i32 { print("i32 ", a, " ", b, ": ", and_i32(a, b), " ", or_i32(a, b), " ", xor_i32(a, b)); }
    }
    let e_u32: u32[8] = [0, 1, 65535, 65536, 2147483647, 2147483648, 4294901760, 4294967295];
    for a in e_u32 {
        print("u32 ", a, ": ", not_u32(a), " ", mask_u32(a));
        for b in e_u32 { print("u32 ", a, " ", b, ": ", and_u32(a, b), " ", or_u32(a, b), " ", xor_u32(a, b)); }
    }
    let e_i64: i64[10] = [-9223372036854775808, -9223372036854775807, -4294967296, -2147483648, -1, 0, 1, 2147483647, 4294967296, 9223372036854775807];
    for a in e_i64 {
        print("i64 ", a, ": ", not_i64(a), " ", mask_i64(a), " ", wide_i64(a));
        for b in e_i64 { print("i64 ", a, " ", b, ": ", and_i64(a, b), " ", or_i64(a, b), " ", xor_i64(a, b)); }
    }
    let e_u64: u64[10] = [0, 1, 2147483647, 2147483648, 4294967295, 4294967296, 9223372036854775807, 9223372036854775808, 18446744069414584320, 18446744073709551615];
    for a in e_u64 {
        print("u64 ", a, ": ", not_u64(a), " ", mask_u64(a), " ", wide_u64(a));
        for b in e_u64 { print("u64 ", a, " ", b, ": ", and_u64(a, b), " ", or_u64(a, b), " ", xor_u64(a, b), " ", andnot_u64(a, b)); }
    }
    for i in 0..300 {
        let r = next_random(); let s = next_random();
        print("r8 ", and_i8(r as! i8, s as! i8), " ", or_i8(r as! i8, s as! i8), " ", xor_i8(r as! i8, s as! i8), " ", not_i8(r as! i8), " ", mask_i8(s as! i8), " ", and_u8(r as! u8, s as! u8), " ", or_u8(r as! u8, s as! u8), " ", xor_u8(r as! u8, s as! u8), " ", not_u8(r as! u8), " ", mask_u8(s as! u8));
        print("r16 ", and_i16(r as! i16, s as! i16), " ", or_i16(r as! i16, s as! i16), " ", xor_i16(r as! i16, s as! i16), " ", not_i16(r as! i16), " ", mask_i16(s as! i16), " ", and_u16(r as! u16, s as! u16), " ", or_u16(r as! u16, s as! u16), " ", xor_u16(r as! u16, s as! u16), " ", not_u16(r as! u16), " ", mask_u16(s as! u16));
        print("r32 ", and_i32(r as! i32, s as! i32), " ", or_i32(r as! i32, s as! i32), " ", xor_i32(r as! i32, s as! i32), " ", not_i32(r as! i32), " ", mask_i32(s as! i32), " ", and_u32(r as! u32, s as! u32), " ", or_u32(r as! u32, s as! u32), " ", xor_u32(r as! u32, s as! u32), " ", not_u32(r as! u32), " ", mask_u32(s as! u32));
        print("r64 ", and_i64(r as! i64, s as! i64), " ", or_i64(r as! i64, s as! i64), " ", xor_i64(r as! i64, s as! i64), " ", not_i64(r as! i64), " ", mask_i64(s as! i64), " ", wide_i64(r as! i64), " ", and_u64(r, s), " ", or_u64(r, s), " ", xor_u64(r, s), " ", not_u64(r), " ", mask_u64(s), " ", wide_u64(r), " ", andnot_u64(r, s));
    }
}
