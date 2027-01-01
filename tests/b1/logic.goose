// B1 corpus: & | ^ ~ over one value and constants, which optimize.goose
// computes bit by bit: each bit of such an expression is 0, 1, the value's
// bit or its inverse, so the whole is (a & m) ^ n, of at most two
// instructions, whatever its depth. Eight shapes at every width and
// signedness, with constants on both sides of the sign bit; an expression
// of two values, which is not one; and masks of the low 8, 16 and 32 bits
// written as movzx and mov into another register. main runs the 8- and
// 16-bit ones over every argument and the rest over random ones, and
// prints a checksum of each group.
// asm: t1_u8 t2_u8 t3_u8 t4_u8 t5_u8 t6_u8 t7_u8 t8_u8 two_u8 t1_i8 t2_i8
// asm: t3_i8 t4_i8 t5_i8 t6_i8 t7_i8 t8_i8 two_i8 t1_u16 t2_u16 t3_u16 t4_u16
// asm: t5_u16 t6_u16 t7_u16 t8_u16 two_u16 low_u16 t1_i16 t2_i16 t3_i16
// asm: t4_i16 t5_i16 t6_i16 t7_i16 t8_i16 two_i16 low_i16 t1_u32 t2_u32
// asm: t3_u32 t4_u32 t5_u32 t6_u32 t7_u32 t8_u32 two_u32 low_u32 t1_i32
// asm: t2_i32 t3_i32 t4_i32 t5_i32 t6_i32 t7_i32 t8_i32 two_i32 low_i32
// asm: t1_u64 t2_u64 t3_u64 t4_u64 t5_u64 t6_u64 t7_u64 t8_u64 two_u64
// asm: low_u64 low32_u64 t1_i64 t2_i64 t3_i64 t4_i64 t5_i64 t6_i64 t7_i64
// asm: t8_i64 two_i64 low_i64 low32_i64 mix main next_random

fn t1_u8(a: u8) -> u8 { return (a & 90) | (192 ^ (a | 15)); }
fn t2_u8(a: u8) -> u8 { return (a & 90) ^ (~a | 192); }
fn t3_u8(a: u8) -> u8 { return (~a & 90) | (a ^ 192); }
fn t4_u8(a: u8) -> u8 { return ~(a ^ 90) & ~(a | 192); }
fn t5_u8(a: u8) -> u8 { return ((a | 90) & 192) ^ ((a & 15) | 90); }
fn t6_u8(a: u8) -> u8 { return ~~a ^ (a & 90) ^ a; }
fn t7_u8(a: u8) -> u8 { return (a ^ 90) & (a ^ 192) & (~a | 15); }
fn t8_u8(a: u8) -> u8 { return (a | 90) ^ (a | 192) ^ (a & 15); }
fn two_u8(a: u8, b: u8) -> u8 { return (a & 90) ^ (b | 192) ^ (~a & b); }
fn t1_i8(a: i8) -> i8 { return (a & 90) | (-64 ^ (a | 15)); }
fn t2_i8(a: i8) -> i8 { return (a & 90) ^ (~a | -64); }
fn t3_i8(a: i8) -> i8 { return (~a & 90) | (a ^ -64); }
fn t4_i8(a: i8) -> i8 { return ~(a ^ 90) & ~(a | -64); }
fn t5_i8(a: i8) -> i8 { return ((a | 90) & -64) ^ ((a & 15) | 90); }
fn t6_i8(a: i8) -> i8 { return ~~a ^ (a & 90) ^ a; }
fn t7_i8(a: i8) -> i8 { return (a ^ 90) & (a ^ -64) & (~a | 15); }
fn t8_i8(a: i8) -> i8 { return (a | 90) ^ (a | -64) ^ (a & 15); }
fn two_i8(a: i8, b: i8) -> i8 { return (a & 90) ^ (b | -64) ^ (~a & b); }
fn t1_u16(a: u16) -> u16 { return (a & 32752) | (32769 ^ (a | 255)); }
fn t2_u16(a: u16) -> u16 { return (a & 32752) ^ (~a | 32769); }
fn t3_u16(a: u16) -> u16 { return (~a & 32752) | (a ^ 32769); }
fn t4_u16(a: u16) -> u16 { return ~(a ^ 32752) & ~(a | 32769); }
fn t5_u16(a: u16) -> u16 { return ((a | 32752) & 32769) ^ ((a & 255) | 32752); }
fn t6_u16(a: u16) -> u16 { return ~~a ^ (a & 32752) ^ a; }
fn t7_u16(a: u16) -> u16 { return (a ^ 32752) & (a ^ 32769) & (~a | 255); }
fn t8_u16(a: u16) -> u16 { return (a | 32752) ^ (a | 32769) ^ (a & 255); }
fn two_u16(a: u16, b: u16) -> u16 { return (a & 32752) ^ (b | 32769) ^ (~a & b); }
fn low_u16(a: u16) -> u16 { let m = a & 255; let k = a & 65535; return (m ^ a) + k; }
fn t1_i16(a: i16) -> i16 { return (a & 32752) | (-32767 ^ (a | 255)); }
fn t2_i16(a: i16) -> i16 { return (a & 32752) ^ (~a | -32767); }
fn t3_i16(a: i16) -> i16 { return (~a & 32752) | (a ^ -32767); }
fn t4_i16(a: i16) -> i16 { return ~(a ^ 32752) & ~(a | -32767); }
fn t5_i16(a: i16) -> i16 { return ((a | 32752) & -32767) ^ ((a & 255) | 32752); }
fn t6_i16(a: i16) -> i16 { return ~~a ^ (a & 32752) ^ a; }
fn t7_i16(a: i16) -> i16 { return (a ^ 32752) & (a ^ -32767) & (~a | 255); }
fn t8_i16(a: i16) -> i16 { return (a | 32752) ^ (a | -32767) ^ (a & 255); }
fn two_i16(a: i16, b: i16) -> i16 { return (a & 32752) ^ (b | -32767) ^ (~a & b); }
fn low_i16(a: i16) -> i16 { let m = a & 255; let k = a & -1; return (m ^ a) + k; }
fn t1_u32(a: u32) -> u32 { return (a & 2147483392) | (2147483649 ^ (a | 4294901760)); }
fn t2_u32(a: u32) -> u32 { return (a & 2147483392) ^ (~a | 2147483649); }
fn t3_u32(a: u32) -> u32 { return (~a & 2147483392) | (a ^ 2147483649); }
fn t4_u32(a: u32) -> u32 { return ~(a ^ 2147483392) & ~(a | 2147483649); }
fn t5_u32(a: u32) -> u32 { return ((a | 2147483392) & 2147483649) ^ ((a & 4294901760) | 2147483392); }
fn t6_u32(a: u32) -> u32 { return ~~a ^ (a & 2147483392) ^ a; }
fn t7_u32(a: u32) -> u32 { return (a ^ 2147483392) & (a ^ 2147483649) & (~a | 4294901760); }
fn t8_u32(a: u32) -> u32 { return (a | 2147483392) ^ (a | 2147483649) ^ (a & 4294901760); }
fn two_u32(a: u32, b: u32) -> u32 { return (a & 2147483392) ^ (b | 2147483649) ^ (~a & b); }
fn low_u32(a: u32) -> u32 { let m = a & 255; let k = a & 65535; return (m ^ a) + k; }
fn t1_i32(a: i32) -> i32 { return (a & 2147483392) | (-2147483647 ^ (a | -65536)); }
fn t2_i32(a: i32) -> i32 { return (a & 2147483392) ^ (~a | -2147483647); }
fn t3_i32(a: i32) -> i32 { return (~a & 2147483392) | (a ^ -2147483647); }
fn t4_i32(a: i32) -> i32 { return ~(a ^ 2147483392) & ~(a | -2147483647); }
fn t5_i32(a: i32) -> i32 { return ((a | 2147483392) & -2147483647) ^ ((a & -65536) | 2147483392); }
fn t6_i32(a: i32) -> i32 { return ~~a ^ (a & 2147483392) ^ a; }
fn t7_i32(a: i32) -> i32 { return (a ^ 2147483392) & (a ^ -2147483647) & (~a | -65536); }
fn t8_i32(a: i32) -> i32 { return (a | 2147483392) ^ (a | -2147483647) ^ (a & -65536); }
fn two_i32(a: i32, b: i32) -> i32 { return (a & 2147483392) ^ (b | -2147483647) ^ (~a & b); }
fn low_i32(a: i32) -> i32 { let m = a & 255; let k = a & 65535; return (m ^ a) + k; }
fn t1_u64(a: u64) -> u64 { return (a & 1311768467463790320) | (9223372036854775809 ^ (a | 18446744069414584320)); }
fn t2_u64(a: u64) -> u64 { return (a & 1311768467463790320) ^ (~a | 9223372036854775809); }
fn t3_u64(a: u64) -> u64 { return (~a & 1311768467463790320) | (a ^ 9223372036854775809); }
fn t4_u64(a: u64) -> u64 { return ~(a ^ 1311768467463790320) & ~(a | 9223372036854775809); }
fn t5_u64(a: u64) -> u64 { return ((a | 1311768467463790320) & 9223372036854775809) ^ ((a & 18446744069414584320) | 1311768467463790320); }
fn t6_u64(a: u64) -> u64 { return ~~a ^ (a & 1311768467463790320) ^ a; }
fn t7_u64(a: u64) -> u64 { return (a ^ 1311768467463790320) & (a ^ 9223372036854775809) & (~a | 18446744069414584320); }
fn t8_u64(a: u64) -> u64 { return (a | 1311768467463790320) ^ (a | 9223372036854775809) ^ (a & 18446744069414584320); }
fn two_u64(a: u64, b: u64) -> u64 { return (a & 1311768467463790320) ^ (b | 9223372036854775809) ^ (~a & b); }
fn low_u64(a: u64) -> u64 { let m = a & 255; let k = a & 65535; return (m ^ a) + k; }
fn low32_u64(a: u64) -> u64 { let m = a & 4294967295; return m ^ (a >> 7); }
fn t1_i64(a: i64) -> i64 { return (a & 1311768467463790320) | (-9223372036854775807 ^ (a | -4294967296)); }
fn t2_i64(a: i64) -> i64 { return (a & 1311768467463790320) ^ (~a | -9223372036854775807); }
fn t3_i64(a: i64) -> i64 { return (~a & 1311768467463790320) | (a ^ -9223372036854775807); }
fn t4_i64(a: i64) -> i64 { return ~(a ^ 1311768467463790320) & ~(a | -9223372036854775807); }
fn t5_i64(a: i64) -> i64 { return ((a | 1311768467463790320) & -9223372036854775807) ^ ((a & -4294967296) | 1311768467463790320); }
fn t6_i64(a: i64) -> i64 { return ~~a ^ (a & 1311768467463790320) ^ a; }
fn t7_i64(a: i64) -> i64 { return (a ^ 1311768467463790320) & (a ^ -9223372036854775807) & (~a | -4294967296); }
fn t8_i64(a: i64) -> i64 { return (a | 1311768467463790320) ^ (a | -9223372036854775807) ^ (a & -4294967296); }
fn two_i64(a: i64, b: i64) -> i64 { return (a & 1311768467463790320) ^ (b | -9223372036854775807) ^ (~a & b); }
fn low_i64(a: i64) -> i64 { let m = a & 255; let k = a & 65535; return (m ^ a) + k; }
fn low32_i64(a: i64) -> i64 { let m = a & 4294967295; return m ^ (a >> 7); }

var seed: u64 = 0x1F83D9ABFB41BD6B;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h8: u64 = 0; var h16: u64 = 0; var h: u64 = 0;
    for i in 0..65536 {
        if i < 256 { h8 = mix(h8, t1_u8(i as! u8)); }
        if i < 256 { h8 = mix(h8, t2_u8(i as! u8)); }
        if i < 256 { h8 = mix(h8, t3_u8(i as! u8)); }
        if i < 256 { h8 = mix(h8, t4_u8(i as! u8)); }
        if i < 256 { h8 = mix(h8, t5_u8(i as! u8)); }
        if i < 256 { h8 = mix(h8, t6_u8(i as! u8)); }
        if i < 256 { h8 = mix(h8, t7_u8(i as! u8)); }
        if i < 256 { h8 = mix(h8, t8_u8(i as! u8)); }
        h8 = mix(h8, two_u8(i as! u8, (i >> 8) as! u8));
        if i < 256 { h8 = mix(h8, t1_i8(i as! i8) as! u64); }
        if i < 256 { h8 = mix(h8, t2_i8(i as! i8) as! u64); }
        if i < 256 { h8 = mix(h8, t3_i8(i as! i8) as! u64); }
        if i < 256 { h8 = mix(h8, t4_i8(i as! i8) as! u64); }
        if i < 256 { h8 = mix(h8, t5_i8(i as! i8) as! u64); }
        if i < 256 { h8 = mix(h8, t6_i8(i as! i8) as! u64); }
        if i < 256 { h8 = mix(h8, t7_i8(i as! i8) as! u64); }
        if i < 256 { h8 = mix(h8, t8_i8(i as! i8) as! u64); }
        h8 = mix(h8, two_i8(i as! i8, (i >> 8) as! i8) as! u64);
        h16 = mix(h16, t1_u16(i as! u16));
        h16 = mix(h16, t2_u16(i as! u16));
        h16 = mix(h16, t3_u16(i as! u16));
        h16 = mix(h16, t4_u16(i as! u16));
        h16 = mix(h16, t5_u16(i as! u16));
        h16 = mix(h16, t6_u16(i as! u16));
        h16 = mix(h16, t7_u16(i as! u16));
        h16 = mix(h16, t8_u16(i as! u16));
        h16 = mix(h16, two_u16(i as! u16, (i * 7919) as! u16));
        h16 = mix(h16, low_u16(i as! u16));
        h16 = mix(h16, t1_i16(i as! i16) as! u64);
        h16 = mix(h16, t2_i16(i as! i16) as! u64);
        h16 = mix(h16, t3_i16(i as! i16) as! u64);
        h16 = mix(h16, t4_i16(i as! i16) as! u64);
        h16 = mix(h16, t5_i16(i as! i16) as! u64);
        h16 = mix(h16, t6_i16(i as! i16) as! u64);
        h16 = mix(h16, t7_i16(i as! i16) as! u64);
        h16 = mix(h16, t8_i16(i as! i16) as! u64);
        h16 = mix(h16, two_i16(i as! i16, (i * 7919) as! i16) as! u64);
        h16 = mix(h16, low_i16(i as! i16) as! u64);
    }
    for k in 0..4000 {
        let r = next_random(); let q = next_random();
        h = mix(h, t1_u32(r as! u32));
        h = mix(h, t2_u32(r as! u32));
        h = mix(h, t3_u32(r as! u32));
        h = mix(h, t4_u32(r as! u32));
        h = mix(h, t5_u32(r as! u32));
        h = mix(h, t6_u32(r as! u32));
        h = mix(h, t7_u32(r as! u32));
        h = mix(h, t8_u32(r as! u32));
        h = mix(h, two_u32(r as! u32, q as! u32));
        h = mix(h, low_u32(r as! u32));
        h = mix(h, t1_i32(r as! i32) as! u64);
        h = mix(h, t2_i32(r as! i32) as! u64);
        h = mix(h, t3_i32(r as! i32) as! u64);
        h = mix(h, t4_i32(r as! i32) as! u64);
        h = mix(h, t5_i32(r as! i32) as! u64);
        h = mix(h, t6_i32(r as! i32) as! u64);
        h = mix(h, t7_i32(r as! i32) as! u64);
        h = mix(h, t8_i32(r as! i32) as! u64);
        h = mix(h, two_i32(r as! i32, q as! i32) as! u64);
        h = mix(h, low_i32(r as! i32) as! u64);
        h = mix(h, t1_u64(r));
        h = mix(h, t2_u64(r));
        h = mix(h, t3_u64(r));
        h = mix(h, t4_u64(r));
        h = mix(h, t5_u64(r));
        h = mix(h, t6_u64(r));
        h = mix(h, t7_u64(r));
        h = mix(h, t8_u64(r));
        h = mix(h, two_u64(r, q));
        h = mix(h, low_u64(r));
        h = mix(h, low32_u64(r));
        h = mix(h, t1_i64(r as! i64) as! u64);
        h = mix(h, t2_i64(r as! i64) as! u64);
        h = mix(h, t3_i64(r as! i64) as! u64);
        h = mix(h, t4_i64(r as! i64) as! u64);
        h = mix(h, t5_i64(r as! i64) as! u64);
        h = mix(h, t6_i64(r as! i64) as! u64);
        h = mix(h, t7_i64(r as! i64) as! u64);
        h = mix(h, t8_i64(r as! i64) as! u64);
        h = mix(h, two_i64(r as! i64, q as! i64) as! u64);
        h = mix(h, low_i64(r as! i64) as! u64);
        h = mix(h, low32_i64(r as! i64) as! u64);
    }
    print("8-bit ", h8, " 16-bit ", h16, " wide ", h);
}
