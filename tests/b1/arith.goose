// B1 corpus: +, - and * at every width and signedness, and unary - on the
// signed ones. Each wraps at its type's width; the edge values sit on both
// sides of every wrap.
// asm: add_i8 sub_i8 mul_i8 neg_i8 lin_i8 rsub_i8
// asm: add_u8 sub_u8 mul_u8 lin_u8 rsub_u8
// asm: add_i16 sub_i16 mul_i16 neg_i16 lin_i16 rsub_i16
// asm: add_u16 sub_u16 mul_u16 lin_u16 rsub_u16
// asm: add_i32 sub_i32 mul_i32 neg_i32 lin_i32 rsub_i32
// asm: add_u32 sub_u32 mul_u32 lin_u32 rsub_u32
// asm: add_i64 sub_i64 mul_i64 neg_i64 lin_i64 rsub_i64 big_i64
// asm: add_u64 sub_u64 mul_u64 lin_u64 rsub_u64 big_u64 main next_random

fn add_i8(a: i8, b: i8) -> i8 { return a + b; }
fn sub_i8(a: i8, b: i8) -> i8 { return a - b; }
fn mul_i8(a: i8, b: i8) -> i8 { return a * b; }
fn neg_i8(a: i8) -> i8 { return -a; }
fn lin_i8(a: i8) -> i8 { return 3 * a - 7; }
fn rsub_i8(a: i8) -> i8 { return -100 - a; }

fn add_u8(a: u8, b: u8) -> u8 { return a + b; }
fn sub_u8(a: u8, b: u8) -> u8 { return a - b; }
fn mul_u8(a: u8, b: u8) -> u8 { return a * b; }
fn lin_u8(a: u8) -> u8 { return 3 * a - 7; }
fn rsub_u8(a: u8) -> u8 { return 200 - a; }

fn add_i16(a: i16, b: i16) -> i16 { return a + b; }
fn sub_i16(a: i16, b: i16) -> i16 { return a - b; }
fn mul_i16(a: i16, b: i16) -> i16 { return a * b; }
fn neg_i16(a: i16) -> i16 { return -a; }
fn lin_i16(a: i16) -> i16 { return 300 * a - 7; }
fn rsub_i16(a: i16) -> i16 { return -30000 - a; }

fn add_u16(a: u16, b: u16) -> u16 { return a + b; }
fn sub_u16(a: u16, b: u16) -> u16 { return a - b; }
fn mul_u16(a: u16, b: u16) -> u16 { return a * b; }
fn lin_u16(a: u16) -> u16 { return 300 * a - 7; }
fn rsub_u16(a: u16) -> u16 { return 60000 - a; }

fn add_i32(a: i32, b: i32) -> i32 { return a + b; }
fn sub_i32(a: i32, b: i32) -> i32 { return a - b; }
fn mul_i32(a: i32, b: i32) -> i32 { return a * b; }
fn neg_i32(a: i32) -> i32 { return -a; }
fn lin_i32(a: i32) -> i32 { return 100000 * a - 2147483647; }
fn rsub_i32(a: i32) -> i32 { return -2147483648 - a; }

fn add_u32(a: u32, b: u32) -> u32 { return a + b; }
fn sub_u32(a: u32, b: u32) -> u32 { return a - b; }
fn mul_u32(a: u32, b: u32) -> u32 { return a * b; }
fn lin_u32(a: u32) -> u32 { return 2654435761 * a - 4294967295; }
fn rsub_u32(a: u32) -> u32 { return 3000000000 - a; }

fn add_i64(a: i64, b: i64) -> i64 { return a + b; }
fn sub_i64(a: i64, b: i64) -> i64 { return a - b; }
fn mul_i64(a: i64, b: i64) -> i64 { return a * b; }
fn neg_i64(a: i64) -> i64 { return -a; }
fn lin_i64(a: i64) -> i64 { return 1000003 * a - 2147483648; }
fn rsub_i64(a: i64) -> i64 { return -9223372036854775808 - a; }
fn big_i64(a: i64) -> i64 { return a * 6364136223846793005 + 1442695040888963407; }

fn add_u64(a: u64, b: u64) -> u64 { return a + b; }
fn sub_u64(a: u64, b: u64) -> u64 { return a - b; }
fn mul_u64(a: u64, b: u64) -> u64 { return a * b; }
fn lin_u64(a: u64) -> u64 { return 2147483648 * a - 1; }
fn rsub_u64(a: u64) -> u64 { return 18446744073709551615 - a; }
fn big_u64(a: u64) -> u64 { return a * 11400714819323198485 + 4294967296; }

// Left in C: a global's state is memory.
var seed: u64 = 0x9E3779B97F4A7C15;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}

fn main() {
    let e_i8: i8[10] = [-128, -127, -2, -1, 0, 1, 2, 63, 126, 127];
    for a in e_i8 {
        print("i8 ", a, ": ", neg_i8(a), " ", lin_i8(a), " ", rsub_i8(a));
        for b in e_i8 { print("i8 ", a, " ", b, ": ", add_i8(a, b), " ", sub_i8(a, b), " ", mul_i8(a, b)); }
    }
    let e_u8: u8[8] = [0, 1, 2, 127, 128, 129, 254, 255];
    for a in e_u8 {
        print("u8 ", a, ": ", lin_u8(a), " ", rsub_u8(a));
        for b in e_u8 { print("u8 ", a, " ", b, ": ", add_u8(a, b), " ", sub_u8(a, b), " ", mul_u8(a, b)); }
    }
    let e_i16: i16[12] = [-32768, -32767, -256, -129, -128, -1, 0, 1, 127, 128, 32766, 32767];
    for a in e_i16 {
        print("i16 ", a, ": ", neg_i16(a), " ", lin_i16(a), " ", rsub_i16(a));
        for b in e_i16 { print("i16 ", a, " ", b, ": ", add_i16(a, b), " ", sub_i16(a, b), " ", mul_i16(a, b)); }
    }
    let e_u16: u16[8] = [0, 1, 255, 256, 32767, 32768, 65534, 65535];
    for a in e_u16 {
        print("u16 ", a, ": ", lin_u16(a), " ", rsub_u16(a));
        for b in e_u16 { print("u16 ", a, " ", b, ": ", add_u16(a, b), " ", sub_u16(a, b), " ", mul_u16(a, b)); }
    }
    let e_i32: i32[10] = [-2147483648, -2147483647, -65536, -1, 0, 1, 65535, 65536, 2147483646, 2147483647];
    for a in e_i32 {
        print("i32 ", a, ": ", neg_i32(a), " ", lin_i32(a), " ", rsub_i32(a));
        for b in e_i32 { print("i32 ", a, " ", b, ": ", add_i32(a, b), " ", sub_i32(a, b), " ", mul_i32(a, b)); }
    }
    let e_u32: u32[8] = [0, 1, 65535, 65536, 2147483647, 2147483648, 4294967294, 4294967295];
    for a in e_u32 {
        print("u32 ", a, ": ", lin_u32(a), " ", rsub_u32(a));
        for b in e_u32 { print("u32 ", a, " ", b, ": ", add_u32(a, b), " ", sub_u32(a, b), " ", mul_u32(a, b)); }
    }
    let e_i64: i64[14] = [-9223372036854775808, -9223372036854775807, -4294967296, -2147483649, -2147483648, -1, 0, 1, 2147483647, 2147483648, 4294967295, 4294967296, 9223372036854775806, 9223372036854775807];
    for a in e_i64 {
        print("i64 ", a, ": ", neg_i64(a), " ", lin_i64(a), " ", rsub_i64(a), " ", big_i64(a));
        for b in e_i64 { print("i64 ", a, " ", b, ": ", add_i64(a, b), " ", sub_i64(a, b), " ", mul_i64(a, b)); }
    }
    let e_u64: u64[10] = [0, 1, 2147483647, 2147483648, 4294967295, 4294967296, 9223372036854775807, 9223372036854775808, 18446744073709551614, 18446744073709551615];
    for a in e_u64 {
        print("u64 ", a, ": ", lin_u64(a), " ", rsub_u64(a), " ", big_u64(a));
        for b in e_u64 { print("u64 ", a, " ", b, ": ", add_u64(a, b), " ", sub_u64(a, b), " ", mul_u64(a, b)); }
    }
    for i in 0..300 {
        let r = next_random(); let s = next_random();
        print("r8 ", add_i8(r as! i8, s as! i8), " ", sub_i8(r as! i8, s as! i8), " ", mul_i8(r as! i8, s as! i8), " ", neg_i8(r as! i8), " ", add_u8(r as! u8, s as! u8), " ", sub_u8(r as! u8, s as! u8), " ", mul_u8(r as! u8, s as! u8));
        print("r16 ", add_i16(r as! i16, s as! i16), " ", sub_i16(r as! i16, s as! i16), " ", mul_i16(r as! i16, s as! i16), " ", neg_i16(r as! i16), " ", add_u16(r as! u16, s as! u16), " ", sub_u16(r as! u16, s as! u16), " ", mul_u16(r as! u16, s as! u16));
        print("r32 ", add_i32(r as! i32, s as! i32), " ", sub_i32(r as! i32, s as! i32), " ", mul_i32(r as! i32, s as! i32), " ", neg_i32(r as! i32), " ", add_u32(r as! u32, s as! u32), " ", sub_u32(r as! u32, s as! u32), " ", mul_u32(r as! u32, s as! u32));
        print("r64 ", add_i64(r as! i64, s as! i64), " ", sub_i64(r as! i64, s as! i64), " ", mul_i64(r as! i64, s as! i64), " ", neg_i64(r as! i64), " ", add_u64(r, s), " ", sub_u64(r, s), " ", mul_u64(r, s), " ", big_u64(r), " ", big_i64(s as! i64));
    }
}
