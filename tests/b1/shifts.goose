// B1 corpus: << and >> at every width and signedness. A count is masked to
// the width less one: by x86 for 32- and 64-bit shifts, by an explicit mask
// for 8- and 16-bit ones. >> is arithmetic for signed values and logical for
// unsigned ones. Counts are variables of several types, negative ones too,
// and constants on both sides of each mask boundary.
// asm: shl_i8 shr_i8 shlc_i8 shrc_i8 shln_i8 rot_i8
// asm: shl_u8 shr_u8 shlc_u8 shrc_u8 shln_u8 rot_u8
// asm: shl_i16 shr_i16 shlc_i16 shrc_i16 shln_i16 rot_i16
// asm: shl_u16 shr_u16 shlc_u16 shrc_u16 shln_u16 rot_u16
// asm: shl_i32 shr_i32 shlc_i32 shrc_i32 shln_i32 rot_i32
// asm: shl_u32 shr_u32 shlc_u32 shrc_u32 shln_u32 rot_u32
// asm: shl_i64 shr_i64 shlc_i64 shrc_i64 shln_i64 rot_i64
// asm: shl_u64 shr_u64 shlc_u64 shrc_u64 shln_u64 rot_u64
// asm: self_u32 self_i8 twice_u16 count4_u64 main next_random

fn shl_i8(a: i8, n: i64) -> i8 { return a << n; }
fn shr_i8(a: i8, n: i64) -> i8 { return a >> n; }
fn shlc_i8(a: i8) -> i8 { return (a << 1) ^ (a << 7) ^ (a << 8) ^ (a << 9); }
fn shrc_i8(a: i8) -> i8 { return (a >> 1) + (a >> 7) + (a >> 8) + (a >> 15); }
fn shln_i8(a: i8, n: i8) -> i8 { return (a << n) ^ (a >> n); }
fn rot_i8(a: i8, n: u8) -> i8 { return (a << n) | (a >> (8 - n)); }

fn shl_u8(a: u8, n: i64) -> u8 { return a << n; }
fn shr_u8(a: u8, n: i64) -> u8 { return a >> n; }
fn shlc_u8(a: u8) -> u8 { return (a << 1) ^ (a << 7) ^ (a << 8) ^ (a << 9); }
fn shrc_u8(a: u8) -> u8 { return (a >> 1) + (a >> 7) + (a >> 8) + (a >> 15); }
fn shln_u8(a: u8, n: u8) -> u8 { return (a << n) ^ (a >> n); }
fn rot_u8(a: u8, n: u8) -> u8 { return (a << n) | (a >> (8 - n)); }

fn shl_i16(a: i16, n: i64) -> i16 { return a << n; }
fn shr_i16(a: i16, n: i64) -> i16 { return a >> n; }
fn shlc_i16(a: i16) -> i16 { return (a << 1) ^ (a << 15) ^ (a << 16) ^ (a << 17); }
fn shrc_i16(a: i16) -> i16 { return (a >> 1) + (a >> 15) + (a >> 16) + (a >> 31); }
fn shln_i16(a: i16, n: i16) -> i16 { return (a << n) ^ (a >> n); }
fn rot_i16(a: i16, n: u16) -> i16 { return (a << n) | (a >> (16 - n)); }

fn shl_u16(a: u16, n: i64) -> u16 { return a << n; }
fn shr_u16(a: u16, n: i64) -> u16 { return a >> n; }
fn shlc_u16(a: u16) -> u16 { return (a << 1) ^ (a << 15) ^ (a << 16) ^ (a << 17); }
fn shrc_u16(a: u16) -> u16 { return (a >> 1) + (a >> 15) + (a >> 16) + (a >> 31); }
fn shln_u16(a: u16, n: u16) -> u16 { return (a << n) ^ (a >> n); }
fn rot_u16(a: u16, n: u16) -> u16 { return (a << n) | (a >> (16 - n)); }

fn shl_i32(a: i32, n: i64) -> i32 { return a << n; }
fn shr_i32(a: i32, n: i64) -> i32 { return a >> n; }
fn shlc_i32(a: i32) -> i32 { return (a << 1) ^ (a << 31) ^ (a << 32) ^ (a << 33); }
fn shrc_i32(a: i32) -> i32 { return (a >> 1) + (a >> 31) + (a >> 32) + (a >> 63); }
fn shln_i32(a: i32, n: i32) -> i32 { return (a << n) ^ (a >> n); }
fn rot_i32(a: i32, n: u32) -> i32 { return (a << n) | (a >> (32 - n)); }

fn shl_u32(a: u32, n: i64) -> u32 { return a << n; }
fn shr_u32(a: u32, n: i64) -> u32 { return a >> n; }
fn shlc_u32(a: u32) -> u32 { return (a << 1) ^ (a << 31) ^ (a << 32) ^ (a << 33); }
fn shrc_u32(a: u32) -> u32 { return (a >> 1) + (a >> 31) + (a >> 32) + (a >> 63); }
fn shln_u32(a: u32, n: u32) -> u32 { return (a << n) ^ (a >> n); }
fn rot_u32(a: u32, n: u32) -> u32 { return (a << n) | (a >> (32 - n)); }

fn shl_i64(a: i64, n: i64) -> i64 { return a << n; }
fn shr_i64(a: i64, n: i64) -> i64 { return a >> n; }
fn shlc_i64(a: i64) -> i64 { return (a << 1) ^ (a << 63) ^ (a << 64) ^ (a << 65); }
fn shrc_i64(a: i64) -> i64 { return (a >> 1) + (a >> 63) + (a >> 64) + (a >> 127); }
fn shln_i64(a: i64, n: i8) -> i64 { return (a << n) ^ (a >> n); }
fn rot_i64(a: i64, n: u64) -> i64 { return (a << n) | (a >> (64 - n)); }

fn shl_u64(a: u64, n: i64) -> u64 { return a << n; }
fn shr_u64(a: u64, n: i64) -> u64 { return a >> n; }
fn shlc_u64(a: u64) -> u64 { return (a << 1) ^ (a << 63) ^ (a << 64) ^ (a << 65); }
fn shrc_u64(a: u64) -> u64 { return (a >> 1) + (a >> 63) + (a >> 64) + (a >> 127); }
fn shln_u64(a: u64, n: u32) -> u64 { return (a << n) ^ (a >> n); }
fn rot_u64(a: u64, n: u64) -> u64 { return (a << n) | (a >> (64 - n)); }

// A value shifted by itself, a count used twice, and a count that arrives
// in rcx (the fourth argument) while another shift needs %cl.
fn self_u32(a: u32) -> u32 { return a << a; }
fn self_i8(a: i8) -> i8 { return (a >> a) - (a << a); }
fn twice_u16(a: u16, n: u16) -> u16 { let b = a << n; return (b >> n) ^ b; }
fn count4_u64(a: u64, b: u64, c: u64, n: u64, m: u64) -> u64 { return (a << m) ^ (b >> n) ^ (c << n) ^ n; }

var seed: u64 = 0xD1B54A32D192ED03;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}

fn main() {
    let counts: i64[20] = [0, 1, 2, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, -1, -8, -9223372036854775808, 9223372036854775807];
    let e_i8: i8[5] = [-128, -1, 1, 77, 127];
    let e_u8: u8[4] = [1, 128, 181, 255];
    for n in counts {
        for a in e_i8 { print("i8 ", a, " ", n, ": ", shl_i8(a, n), " ", shr_i8(a, n), " ", shln_i8(a, n as! i8), " ", rot_i8(a, n as! u8)); }
        for a in e_u8 { print("u8 ", a, " ", n, ": ", shl_u8(a, n), " ", shr_u8(a, n), " ", shln_u8(a, n as! u8), " ", rot_u8(a, n as! u8)); }
    }
    for a in e_i8 { print("i8 ", a, ": ", shlc_i8(a), " ", shrc_i8(a), " ", self_i8(a)); }
    for a in e_u8 { print("u8 ", a, ": ", shlc_u8(a), " ", shrc_u8(a)); }
    let e_i16: i16[5] = [-32768, -1, 1, 12345, 32767];
    let e_u16: u16[4] = [1, 32768, 43981, 65535];
    for n in counts {
        for a in e_i16 { print("i16 ", a, " ", n, ": ", shl_i16(a, n), " ", shr_i16(a, n), " ", shln_i16(a, n as! i16), " ", rot_i16(a, n as! u16)); }
        for a in e_u16 { print("u16 ", a, " ", n, ": ", shl_u16(a, n), " ", shr_u16(a, n), " ", shln_u16(a, n as! u16), " ", rot_u16(a, n as! u16), " ", twice_u16(a, n as! u16)); }
    }
    for a in e_i16 { print("i16 ", a, ": ", shlc_i16(a), " ", shrc_i16(a)); }
    for a in e_u16 { print("u16 ", a, ": ", shlc_u16(a), " ", shrc_u16(a)); }
    let e_i32: i32[5] = [-2147483648, -1, 1, 305419896, 2147483647];
    let e_u32: u32[4] = [1, 2147483648, 2882400001, 4294967295];
    for n in counts {
        for a in e_i32 { print("i32 ", a, " ", n, ": ", shl_i32(a, n), " ", shr_i32(a, n), " ", shln_i32(a, n as! i32), " ", rot_i32(a, n as! u32)); }
        for a in e_u32 { print("u32 ", a, " ", n, ": ", shl_u32(a, n), " ", shr_u32(a, n), " ", shln_u32(a, n as! u32), " ", rot_u32(a, n as! u32), " ", self_u32(n as! u32)); }
    }
    for a in e_i32 { print("i32 ", a, ": ", shlc_i32(a), " ", shrc_i32(a)); }
    for a in e_u32 { print("u32 ", a, ": ", shlc_u32(a), " ", shrc_u32(a), " ", self_u32(a)); }
    let e_i64: i64[5] = [-9223372036854775808, -1, 1, 81985529216486895, 9223372036854775807];
    let e_u64: u64[4] = [1, 9223372036854775808, 12379813738877118345, 18446744073709551615];
    for n in counts {
        for a in e_i64 { print("i64 ", a, " ", n, ": ", shl_i64(a, n), " ", shr_i64(a, n), " ", shln_i64(a, n as! i8), " ", rot_i64(a, n as! u64)); }
        for a in e_u64 { print("u64 ", a, " ", n, ": ", shl_u64(a, n), " ", shr_u64(a, n), " ", shln_u64(a, n as! u32), " ", rot_u64(a, n as! u64), " ", count4_u64(a, a ^ 255, a + 1, n as! u64, (n + 1) as! u64)); }
    }
    for a in e_i64 { print("i64 ", a, ": ", shlc_i64(a), " ", shrc_i64(a)); }
    for a in e_u64 { print("u64 ", a, ": ", shlc_u64(a), " ", shrc_u64(a)); }
    for i in 0..300 {
        let r = next_random(); let s = next_random();
        let n = s as! i64;
        print("r8 ", shl_i8(r as! i8, n), " ", shr_i8(r as! i8, n), " ", shln_i8(r as! i8, s as! i8), " ", rot_i8(r as! i8, s as! u8), " ", shl_u8(r as! u8, n), " ", shr_u8(r as! u8, n), " ", shln_u8(r as! u8, s as! u8), " ", rot_u8(r as! u8, s as! u8), " ", self_i8(r as! i8));
        print("r16 ", shl_i16(r as! i16, n), " ", shr_i16(r as! i16, n), " ", shln_i16(r as! i16, s as! i16), " ", rot_i16(r as! i16, s as! u16), " ", shl_u16(r as! u16, n), " ", shr_u16(r as! u16, n), " ", shln_u16(r as! u16, s as! u16), " ", rot_u16(r as! u16, s as! u16), " ", twice_u16(r as! u16, s as! u16));
        print("r32 ", shl_i32(r as! i32, n), " ", shr_i32(r as! i32, n), " ", shln_i32(r as! i32, s as! i32), " ", rot_i32(r as! i32, s as! u32), " ", shl_u32(r as! u32, n), " ", shr_u32(r as! u32, n), " ", shln_u32(r as! u32, s as! u32), " ", rot_u32(r as! u32, s as! u32), " ", self_u32(r as! u32));
        print("r64 ", shl_i64(r as! i64, n), " ", shr_i64(r as! i64, n), " ", shln_i64(r as! i64, s as! i8), " ", rot_i64(r as! i64, s), " ", shl_u64(r, n), " ", shr_u64(r, n), " ", shln_u64(r, s as! u32), " ", rot_u64(r, s), " ", count4_u64(r, s, r ^ s, s >> 3, s >> 9));
    }
}
