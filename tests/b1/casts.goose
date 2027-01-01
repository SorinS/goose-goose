// B1 corpus: conversions between every pair of integer types with as!,
// the implicit ones (a binding, an operand, a result wider than its value),
// and literals converted to each width. A value is kept sign- or zero-
// extended to 64 bits for its type, so a conversion is either nothing or
// one extension of the low bits.
// asm: c_i8_u8 c_i8_i16 c_i8_u16 c_i8_i32 c_i8_u32 c_i8_i64 c_i8_u64 c_u8_i8
// asm: c_u8_i16 c_u8_u16 c_u8_i32 c_u8_u32 c_u8_i64 c_u8_u64 c_i16_i8 c_i16_u8
// asm: c_i16_u16 c_i16_i32 c_i16_u32 c_i16_i64 c_i16_u64 c_u16_i8 c_u16_u8 c_u16_i16
// asm: c_u16_i32 c_u16_u32 c_u16_i64 c_u16_u64 c_i32_i8 c_i32_u8 c_i32_i16 c_i32_u16
// asm: c_i32_u32 c_i32_i64 c_i32_u64 c_u32_i8 c_u32_u8 c_u32_i16 c_u32_u16 c_u32_i32
// asm: c_u32_i64 c_u32_u64 c_i64_i8 c_i64_u8 c_i64_i16 c_i64_u16 c_i64_i32 c_i64_u32
// asm: c_i64_u64 c_u64_i8 c_u64_u8 c_u64_i16 c_u64_u16 c_u64_i32 c_u64_u32 c_u64_i64
// asm: imp_u8_u64 imp_i8_i64 imp_u16_i32 imp_u32_i64 imp_i32_i64 mixed_u8_u32 mixed_i8_i64 mixed_u16_i64
// asm: narrow_mix lit_u16 lit_i8 lit_u64 lit_i32 wrap_u8_i64 wrap_i32_u8
// asm: chain main next_random

fn c_i8_u8(a: i8) -> u8 { let w = a as! u8; return w; }
fn c_i8_i16(a: i8) -> i16 { let w = a as! i16; return w; }
fn c_i8_u16(a: i8) -> u16 { let w = a as! u16; return w; }
fn c_i8_i32(a: i8) -> i32 { let w = a as! i32; return w; }
fn c_i8_u32(a: i8) -> u32 { let w = a as! u32; return w; }
fn c_i8_i64(a: i8) -> i64 { let w = a as! i64; return w; }
fn c_i8_u64(a: i8) -> u64 { let w = a as! u64; return w; }
fn c_u8_i8(a: u8) -> i8 { let w = a as! i8; return w; }
fn c_u8_i16(a: u8) -> i16 { let w = a as! i16; return w; }
fn c_u8_u16(a: u8) -> u16 { let w = a as! u16; return w; }
fn c_u8_i32(a: u8) -> i32 { let w = a as! i32; return w; }
fn c_u8_u32(a: u8) -> u32 { let w = a as! u32; return w; }
fn c_u8_i64(a: u8) -> i64 { let w = a as! i64; return w; }
fn c_u8_u64(a: u8) -> u64 { let w = a as! u64; return w; }
fn c_i16_i8(a: i16) -> i8 { let w = a as! i8; return w; }
fn c_i16_u8(a: i16) -> u8 { let w = a as! u8; return w; }
fn c_i16_u16(a: i16) -> u16 { let w = a as! u16; return w; }
fn c_i16_i32(a: i16) -> i32 { let w = a as! i32; return w; }
fn c_i16_u32(a: i16) -> u32 { let w = a as! u32; return w; }
fn c_i16_i64(a: i16) -> i64 { let w = a as! i64; return w; }
fn c_i16_u64(a: i16) -> u64 { let w = a as! u64; return w; }
fn c_u16_i8(a: u16) -> i8 { let w = a as! i8; return w; }
fn c_u16_u8(a: u16) -> u8 { let w = a as! u8; return w; }
fn c_u16_i16(a: u16) -> i16 { let w = a as! i16; return w; }
fn c_u16_i32(a: u16) -> i32 { let w = a as! i32; return w; }
fn c_u16_u32(a: u16) -> u32 { let w = a as! u32; return w; }
fn c_u16_i64(a: u16) -> i64 { let w = a as! i64; return w; }
fn c_u16_u64(a: u16) -> u64 { let w = a as! u64; return w; }
fn c_i32_i8(a: i32) -> i8 { let w = a as! i8; return w; }
fn c_i32_u8(a: i32) -> u8 { let w = a as! u8; return w; }
fn c_i32_i16(a: i32) -> i16 { let w = a as! i16; return w; }
fn c_i32_u16(a: i32) -> u16 { let w = a as! u16; return w; }
fn c_i32_u32(a: i32) -> u32 { let w = a as! u32; return w; }
fn c_i32_i64(a: i32) -> i64 { let w = a as! i64; return w; }
fn c_i32_u64(a: i32) -> u64 { let w = a as! u64; return w; }
fn c_u32_i8(a: u32) -> i8 { let w = a as! i8; return w; }
fn c_u32_u8(a: u32) -> u8 { let w = a as! u8; return w; }
fn c_u32_i16(a: u32) -> i16 { let w = a as! i16; return w; }
fn c_u32_u16(a: u32) -> u16 { let w = a as! u16; return w; }
fn c_u32_i32(a: u32) -> i32 { let w = a as! i32; return w; }
fn c_u32_i64(a: u32) -> i64 { let w = a as! i64; return w; }
fn c_u32_u64(a: u32) -> u64 { let w = a as! u64; return w; }
fn c_i64_i8(a: i64) -> i8 { let w = a as! i8; return w; }
fn c_i64_u8(a: i64) -> u8 { let w = a as! u8; return w; }
fn c_i64_i16(a: i64) -> i16 { let w = a as! i16; return w; }
fn c_i64_u16(a: i64) -> u16 { let w = a as! u16; return w; }
fn c_i64_i32(a: i64) -> i32 { let w = a as! i32; return w; }
fn c_i64_u32(a: i64) -> u32 { let w = a as! u32; return w; }
fn c_i64_u64(a: i64) -> u64 { let w = a as! u64; return w; }
fn c_u64_i8(a: u64) -> i8 { let w = a as! i8; return w; }
fn c_u64_u8(a: u64) -> u8 { let w = a as! u8; return w; }
fn c_u64_i16(a: u64) -> i16 { let w = a as! i16; return w; }
fn c_u64_u16(a: u64) -> u16 { let w = a as! u16; return w; }
fn c_u64_i32(a: u64) -> i32 { let w = a as! i32; return w; }
fn c_u64_u32(a: u64) -> u32 { let w = a as! u32; return w; }
fn c_u64_i64(a: u64) -> i64 { let w = a as! i64; return w; }

fn imp_u8_u64(a: u8) -> u64 { return a; }
fn imp_i8_i64(a: i8) -> i64 { let w: i64 = a; return w; }
fn imp_u16_i32(a: u16) -> i32 { return a; }
fn imp_u32_i64(a: u32) -> i64 { let w: i64 = a; return w - 1; }
fn imp_i32_i64(a: i32) -> i64 { var w: i64 = a; return w * 3; }
fn mixed_u8_u32(a: u8, b: u32) -> u32 { return a + b; }
fn mixed_i8_i64(a: i8, b: i64) -> i64 { return a * b; }
fn mixed_u16_i64(a: u16, b: i64) -> i64 { return b - a; }
fn narrow_mix(a: u64, b: i16) -> i8 { return (a as! i8) + (b as! i8); }
fn lit_u16(a: u16) -> u16 { return a + 65535; }
fn lit_i8(a: i8) -> i8 { return a - -128; }
fn lit_u64(a: u64) -> u64 { return a ^ 18446744073709551615; }
fn lit_i32(a: i32) -> i32 { return a ^ -2147483648; }
fn wrap_u8_i64(a: u8) -> i64 { let w = (a - 1) as i64; return w; }
fn wrap_i32_u8(a: i32, b: i32) -> u8 { return (a * b) as! u8; }
fn chain(a: i64) -> u64 { let b = a as! i8; let c = b as! u16; let d = c as! i32; return (d as! u64) + (b as! u64); }

var seed: u64 = 0x94D049BB133111EB;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}

fn main() {
    let e_i8: i8[6] = [-128, -127, -1, 0, 1, 127];
    for a in e_i8 { print("i8 ", a, ": ", c_i8_u8(a), " ", c_i8_i16(a), " ", c_i8_u16(a), " ", c_i8_i32(a), " ", c_i8_u32(a), " ", c_i8_i64(a), " ", c_i8_u64(a)); }
    let e_u8: u8[5] = [0, 1, 127, 128, 255];
    for a in e_u8 { print("u8 ", a, ": ", c_u8_i8(a), " ", c_u8_i16(a), " ", c_u8_u16(a), " ", c_u8_i32(a), " ", c_u8_u32(a), " ", c_u8_i64(a), " ", c_u8_u64(a)); }
    let e_i16: i16[12] = [-32768, -32767, -129, -128, -1, 0, 1, 127, 128, 255, 256, 32767];
    for a in e_i16 { print("i16 ", a, ": ", c_i16_i8(a), " ", c_i16_u8(a), " ", c_i16_u16(a), " ", c_i16_i32(a), " ", c_i16_u32(a), " ", c_i16_i64(a), " ", c_i16_u64(a)); }
    let e_u16: u16[9] = [0, 1, 127, 128, 255, 256, 32767, 32768, 65535];
    for a in e_u16 { print("u16 ", a, ": ", c_u16_i8(a), " ", c_u16_u8(a), " ", c_u16_i16(a), " ", c_u16_i32(a), " ", c_u16_u32(a), " ", c_u16_i64(a), " ", c_u16_u64(a)); }
    let e_i32: i32[11] = [-2147483648, -32769, -32768, -129, -1, 0, 1, 255, 65535, 65536, 2147483647];
    for a in e_i32 { print("i32 ", a, ": ", c_i32_i8(a), " ", c_i32_u8(a), " ", c_i32_i16(a), " ", c_i32_u16(a), " ", c_i32_u32(a), " ", c_i32_i64(a), " ", c_i32_u64(a)); }
    let e_u32: u32[10] = [0, 1, 255, 256, 32768, 65535, 65536, 2147483647, 2147483648, 4294967295];
    for a in e_u32 { print("u32 ", a, ": ", c_u32_i8(a), " ", c_u32_u8(a), " ", c_u32_i16(a), " ", c_u32_u16(a), " ", c_u32_i32(a), " ", c_u32_i64(a), " ", c_u32_u64(a)); }
    let e_i64: i64[15] = [-9223372036854775808, -4294967297, -2147483649, -2147483648, -65536, -1, 0, 1, 255, 65535, 2147483647, 2147483648, 4294967295, 4294967296, 9223372036854775807];
    for a in e_i64 { print("i64 ", a, ": ", c_i64_i8(a), " ", c_i64_u8(a), " ", c_i64_i16(a), " ", c_i64_u16(a), " ", c_i64_i32(a), " ", c_i64_u32(a), " ", c_i64_u64(a)); }
    let e_u64: u64[11] = [0, 1, 255, 65535, 2147483647, 2147483648, 4294967295, 4294967296, 9223372036854775807, 9223372036854775808, 18446744073709551615];
    for a in e_u64 { print("u64 ", a, ": ", c_u64_i8(a), " ", c_u64_u8(a), " ", c_u64_i16(a), " ", c_u64_u16(a), " ", c_u64_i32(a), " ", c_u64_u32(a), " ", c_u64_i64(a)); }
    for a in e_u8 { print("u8 ", a, ": ", imp_u8_u64(a), " ", wrap_u8_i64(a), " ", mixed_u8_u32(a, 4294967040)); }
    for a in e_i8 { print("i8 ", a, ": ", imp_i8_i64(a), " ", lit_i8(a), " ", mixed_i8_i64(a, -3)); }
    for a in e_u16 { print("u16 ", a, ": ", imp_u16_i32(a), " ", lit_u16(a), " ", mixed_u16_i64(a, -1)); }
    for a in e_u32 { print("u32 ", a, ": ", imp_u32_i64(a)); }
    for a in e_i32 { print("i32 ", a, ": ", imp_i32_i64(a), " ", lit_i32(a), " ", wrap_i32_u8(a, 7)); }
    for a in e_i64 { print("i64 ", a, ": ", chain(a)); }
    for a in e_u64 { print("u64 ", a, ": ", lit_u64(a), " ", narrow_mix(a, -2)); }
    for i in 0..300 {
        let r = next_random();
        print("r i8 ", c_i8_u8(r as! i8), " ", c_i8_i16(r as! i8), " ", c_i8_u16(r as! i8), " ", c_i8_i32(r as! i8), " ", c_i8_u32(r as! i8), " ", c_i8_i64(r as! i8), " ", c_i8_u64(r as! i8));
        print("r u8 ", c_u8_i8(r as! u8), " ", c_u8_i16(r as! u8), " ", c_u8_u16(r as! u8), " ", c_u8_i32(r as! u8), " ", c_u8_u32(r as! u8), " ", c_u8_i64(r as! u8), " ", c_u8_u64(r as! u8));
        print("r i16 ", c_i16_i8(r as! i16), " ", c_i16_u8(r as! i16), " ", c_i16_u16(r as! i16), " ", c_i16_i32(r as! i16), " ", c_i16_u32(r as! i16), " ", c_i16_i64(r as! i16), " ", c_i16_u64(r as! i16));
        print("r u16 ", c_u16_i8(r as! u16), " ", c_u16_u8(r as! u16), " ", c_u16_i16(r as! u16), " ", c_u16_i32(r as! u16), " ", c_u16_u32(r as! u16), " ", c_u16_i64(r as! u16), " ", c_u16_u64(r as! u16));
        print("r i32 ", c_i32_i8(r as! i32), " ", c_i32_u8(r as! i32), " ", c_i32_i16(r as! i32), " ", c_i32_u16(r as! i32), " ", c_i32_u32(r as! i32), " ", c_i32_i64(r as! i32), " ", c_i32_u64(r as! i32));
        print("r u32 ", c_u32_i8(r as! u32), " ", c_u32_u8(r as! u32), " ", c_u32_i16(r as! u32), " ", c_u32_u16(r as! u32), " ", c_u32_i32(r as! u32), " ", c_u32_i64(r as! u32), " ", c_u32_u64(r as! u32));
        print("r i64 ", c_i64_i8(r as! i64), " ", c_i64_u8(r as! i64), " ", c_i64_i16(r as! i64), " ", c_i64_u16(r as! i64), " ", c_i64_i32(r as! i64), " ", c_i64_u32(r as! i64), " ", c_i64_u64(r as! i64));
        print("r u64 ", c_u64_i8(r), " ", c_u64_u8(r), " ", c_u64_i16(r), " ", c_u64_u16(r), " ", c_u64_i32(r), " ", c_u64_u32(r), " ", c_u64_i64(r));
        print("r x ", imp_u8_u64(r as! u8), " ", imp_i8_i64(r as! i8), " ", imp_u16_i32(r as! u16), " ", imp_u32_i64(r as! u32), " ", imp_i32_i64(r as! i32), " ", mixed_u8_u32(r as! u8, (r >> 8) as! u32), " ", mixed_i8_i64(r as! i8, (r >> 8) as! i64), " ", mixed_u16_i64(r as! u16, (r >> 16) as! i64), " ", narrow_mix(r, (r >> 32) as! i16), " ", wrap_u8_i64(r as! u8), " ", wrap_i32_u8(r as! i32, (r >> 32) as! i32), " ", chain(r as! i64));
    }
}
