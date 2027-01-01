// B2 corpus: comparisons. Each of == != < <= > >= at every width and
// signedness, as a boolean result (setcc after the register is zeroed)
// and as a branch (cmp or test and jcc), between two arguments, against
// constants at the edges of each type (0, which is a test, 1, the type's
// least and greatest values, and others an immediate does or does not
// hold), and between values computed in 32 bits whose bits above an 8- or
// 16-bit type are garbage, which compare at the type's own width. main runs
// the 8-bit functions over every pair of arguments, the others over edges
// and random arguments, and prints a checksum of each group.
// asm: lt_i8 le_i8 gt_i8 ge_i8 eq_i8 ne_i8 lt_u8 le_u8
// asm: gt_u8 ge_u8 eq_u8 ne_u8 lt_i16 le_i16 gt_i16 ge_i16
// asm: eq_i16 ne_i16 lt_u16 le_u16 gt_u16 ge_u16 eq_u16 ne_u16
// asm: lt_i32 le_i32 gt_i32 ge_i32 eq_i32 ne_i32 lt_u32 le_u32
// asm: gt_u32 ge_u32 eq_u32 ne_u32 lt_i64 le_i64 gt_i64 ge_i64
// asm: eq_i64 ne_i64 lt_u64 le_u64 gt_u64 ge_u64 eq_u64 ne_u64
// asm: br_lt_i8 br_le_i8 br_gt_i8 br_ge_i8 br_eq_i8 br_ne_i8 br_lt_u8 br_le_u8
// asm: br_gt_u8 br_ge_u8 br_eq_u8 br_ne_u8 br_lt_i16 br_le_i16 br_gt_i16 br_ge_i16
// asm: br_eq_i16 br_ne_i16 br_lt_u16 br_le_u16 br_gt_u16 br_ge_u16 br_eq_u16 br_ne_u16
// asm: br_lt_i32 br_le_i32 br_gt_i32 br_ge_i32 br_eq_i32 br_ne_i32 br_lt_u32 br_le_u32
// asm: br_gt_u32 br_ge_u32 br_eq_u32 br_ne_u32 br_lt_i64 br_le_i64 br_gt_i64 br_ge_i64
// asm: br_eq_i64 br_ne_i64 br_lt_u64 br_le_u64 br_gt_u64 br_ge_u64 br_eq_u64 br_ne_u64
// asm: k0_i8 bk0_i8 k1_i8 bk1_i8 k2_i8 bk2_i8 k3_i8 bk3_i8
// asm: k4_i8 bk4_i8 k5_i8 bk5_i8 k0_u8 bk0_u8 k1_u8 bk1_u8
// asm: k2_u8 bk2_u8 k3_u8 bk3_u8 k0_i16 bk0_i16 k1_i16 bk1_i16
// asm: k2_i16 bk2_i16 k3_i16 bk3_i16 k0_u16 bk0_u16 k1_u16 bk1_u16
// asm: k2_u16 bk2_u16 k3_u16 bk3_u16 k0_i32 bk0_i32 k1_i32 bk1_i32
// asm: k2_i32 bk2_i32 k3_i32 bk3_i32 k0_u32 bk0_u32 k1_u32 bk1_u32
// asm: k2_u32 bk2_u32 k3_u32 bk3_u32 k0_i64 bk0_i64 k1_i64 bk1_i64
// asm: k2_i64 bk2_i64 k3_i64 bk3_i64 k0_u64 bk0_u64 k1_u64 bk1_u64
// asm: k2_u64 bk2_u64 k3_u64 bk3_u64 sum_lt_i8 prod_ge_i8 neg_eq_i8 sum_lt_u8
// asm: prod_ge_u8 neg_eq_u8 sum_lt_i16 prod_ge_i16 neg_eq_i16 sum_lt_u16 prod_ge_u16 neg_eq_u16
// asm: mix b main next_random

fn lt_i8(a: i8, b: i8) -> bool { return a < b; }
fn le_i8(a: i8, b: i8) -> bool { return a <= b; }
fn gt_i8(a: i8, b: i8) -> bool { return a > b; }
fn ge_i8(a: i8, b: i8) -> bool { return a >= b; }
fn eq_i8(a: i8, b: i8) -> bool { return a == b; }
fn ne_i8(a: i8, b: i8) -> bool { return a != b; }
fn lt_u8(a: u8, b: u8) -> bool { return a < b; }
fn le_u8(a: u8, b: u8) -> bool { return a <= b; }
fn gt_u8(a: u8, b: u8) -> bool { return a > b; }
fn ge_u8(a: u8, b: u8) -> bool { return a >= b; }
fn eq_u8(a: u8, b: u8) -> bool { return a == b; }
fn ne_u8(a: u8, b: u8) -> bool { return a != b; }
fn lt_i16(a: i16, b: i16) -> bool { return a < b; }
fn le_i16(a: i16, b: i16) -> bool { return a <= b; }
fn gt_i16(a: i16, b: i16) -> bool { return a > b; }
fn ge_i16(a: i16, b: i16) -> bool { return a >= b; }
fn eq_i16(a: i16, b: i16) -> bool { return a == b; }
fn ne_i16(a: i16, b: i16) -> bool { return a != b; }
fn lt_u16(a: u16, b: u16) -> bool { return a < b; }
fn le_u16(a: u16, b: u16) -> bool { return a <= b; }
fn gt_u16(a: u16, b: u16) -> bool { return a > b; }
fn ge_u16(a: u16, b: u16) -> bool { return a >= b; }
fn eq_u16(a: u16, b: u16) -> bool { return a == b; }
fn ne_u16(a: u16, b: u16) -> bool { return a != b; }
fn lt_i32(a: i32, b: i32) -> bool { return a < b; }
fn le_i32(a: i32, b: i32) -> bool { return a <= b; }
fn gt_i32(a: i32, b: i32) -> bool { return a > b; }
fn ge_i32(a: i32, b: i32) -> bool { return a >= b; }
fn eq_i32(a: i32, b: i32) -> bool { return a == b; }
fn ne_i32(a: i32, b: i32) -> bool { return a != b; }
fn lt_u32(a: u32, b: u32) -> bool { return a < b; }
fn le_u32(a: u32, b: u32) -> bool { return a <= b; }
fn gt_u32(a: u32, b: u32) -> bool { return a > b; }
fn ge_u32(a: u32, b: u32) -> bool { return a >= b; }
fn eq_u32(a: u32, b: u32) -> bool { return a == b; }
fn ne_u32(a: u32, b: u32) -> bool { return a != b; }
fn lt_i64(a: i64, b: i64) -> bool { return a < b; }
fn le_i64(a: i64, b: i64) -> bool { return a <= b; }
fn gt_i64(a: i64, b: i64) -> bool { return a > b; }
fn ge_i64(a: i64, b: i64) -> bool { return a >= b; }
fn eq_i64(a: i64, b: i64) -> bool { return a == b; }
fn ne_i64(a: i64, b: i64) -> bool { return a != b; }
fn lt_u64(a: u64, b: u64) -> bool { return a < b; }
fn le_u64(a: u64, b: u64) -> bool { return a <= b; }
fn gt_u64(a: u64, b: u64) -> bool { return a > b; }
fn ge_u64(a: u64, b: u64) -> bool { return a >= b; }
fn eq_u64(a: u64, b: u64) -> bool { return a == b; }
fn ne_u64(a: u64, b: u64) -> bool { return a != b; }
fn br_lt_i8(a: i8, b: i8) -> u32 { if a < b { return 7; } return 9; }
fn br_le_i8(a: i8, b: i8) -> u32 { if a <= b { return 7; } return 9; }
fn br_gt_i8(a: i8, b: i8) -> u32 { if a > b { return 7; } return 9; }
fn br_ge_i8(a: i8, b: i8) -> u32 { if a >= b { return 7; } return 9; }
fn br_eq_i8(a: i8, b: i8) -> u32 { if a == b { return 7; } return 9; }
fn br_ne_i8(a: i8, b: i8) -> u32 { if a != b { return 7; } return 9; }
fn br_lt_u8(a: u8, b: u8) -> u32 { if a < b { return 7; } return 9; }
fn br_le_u8(a: u8, b: u8) -> u32 { if a <= b { return 7; } return 9; }
fn br_gt_u8(a: u8, b: u8) -> u32 { if a > b { return 7; } return 9; }
fn br_ge_u8(a: u8, b: u8) -> u32 { if a >= b { return 7; } return 9; }
fn br_eq_u8(a: u8, b: u8) -> u32 { if a == b { return 7; } return 9; }
fn br_ne_u8(a: u8, b: u8) -> u32 { if a != b { return 7; } return 9; }
fn br_lt_i16(a: i16, b: i16) -> u32 { if a < b { return 7; } return 9; }
fn br_le_i16(a: i16, b: i16) -> u32 { if a <= b { return 7; } return 9; }
fn br_gt_i16(a: i16, b: i16) -> u32 { if a > b { return 7; } return 9; }
fn br_ge_i16(a: i16, b: i16) -> u32 { if a >= b { return 7; } return 9; }
fn br_eq_i16(a: i16, b: i16) -> u32 { if a == b { return 7; } return 9; }
fn br_ne_i16(a: i16, b: i16) -> u32 { if a != b { return 7; } return 9; }
fn br_lt_u16(a: u16, b: u16) -> u32 { if a < b { return 7; } return 9; }
fn br_le_u16(a: u16, b: u16) -> u32 { if a <= b { return 7; } return 9; }
fn br_gt_u16(a: u16, b: u16) -> u32 { if a > b { return 7; } return 9; }
fn br_ge_u16(a: u16, b: u16) -> u32 { if a >= b { return 7; } return 9; }
fn br_eq_u16(a: u16, b: u16) -> u32 { if a == b { return 7; } return 9; }
fn br_ne_u16(a: u16, b: u16) -> u32 { if a != b { return 7; } return 9; }
fn br_lt_i32(a: i32, b: i32) -> u32 { if a < b { return 7; } return 9; }
fn br_le_i32(a: i32, b: i32) -> u32 { if a <= b { return 7; } return 9; }
fn br_gt_i32(a: i32, b: i32) -> u32 { if a > b { return 7; } return 9; }
fn br_ge_i32(a: i32, b: i32) -> u32 { if a >= b { return 7; } return 9; }
fn br_eq_i32(a: i32, b: i32) -> u32 { if a == b { return 7; } return 9; }
fn br_ne_i32(a: i32, b: i32) -> u32 { if a != b { return 7; } return 9; }
fn br_lt_u32(a: u32, b: u32) -> u32 { if a < b { return 7; } return 9; }
fn br_le_u32(a: u32, b: u32) -> u32 { if a <= b { return 7; } return 9; }
fn br_gt_u32(a: u32, b: u32) -> u32 { if a > b { return 7; } return 9; }
fn br_ge_u32(a: u32, b: u32) -> u32 { if a >= b { return 7; } return 9; }
fn br_eq_u32(a: u32, b: u32) -> u32 { if a == b { return 7; } return 9; }
fn br_ne_u32(a: u32, b: u32) -> u32 { if a != b { return 7; } return 9; }
fn br_lt_i64(a: i64, b: i64) -> u32 { if a < b { return 7; } return 9; }
fn br_le_i64(a: i64, b: i64) -> u32 { if a <= b { return 7; } return 9; }
fn br_gt_i64(a: i64, b: i64) -> u32 { if a > b { return 7; } return 9; }
fn br_ge_i64(a: i64, b: i64) -> u32 { if a >= b { return 7; } return 9; }
fn br_eq_i64(a: i64, b: i64) -> u32 { if a == b { return 7; } return 9; }
fn br_ne_i64(a: i64, b: i64) -> u32 { if a != b { return 7; } return 9; }
fn br_lt_u64(a: u64, b: u64) -> u32 { if a < b { return 7; } return 9; }
fn br_le_u64(a: u64, b: u64) -> u32 { if a <= b { return 7; } return 9; }
fn br_gt_u64(a: u64, b: u64) -> u32 { if a > b { return 7; } return 9; }
fn br_ge_u64(a: u64, b: u64) -> u32 { if a >= b { return 7; } return 9; }
fn br_eq_u64(a: u64, b: u64) -> u32 { if a == b { return 7; } return 9; }
fn br_ne_u64(a: u64, b: u64) -> u32 { if a != b { return 7; } return 9; }
fn k0_i8(a: i8) -> bool { return a < 0 || a >= 0; }
fn bk0_i8(a: i8) -> u32 { if a < 0 { return 1; } if 0 >= a { return 2; } return 3; }
fn k1_i8(a: i8) -> bool { return a <= 1 || a == 1; }
fn bk1_i8(a: i8) -> u32 { if a <= 1 { return 1; } if 1 == a { return 2; } return 3; }
fn k2_i8(a: i8) -> bool { return a > -1 || a != -1; }
fn bk2_i8(a: i8) -> u32 { if a > -1 { return 1; } if -1 != a { return 2; } return 3; }
fn k3_i8(a: i8) -> bool { return a >= 100 || a < 100; }
fn bk3_i8(a: i8) -> u32 { if a >= 100 { return 1; } if 100 < a { return 2; } return 3; }
fn k4_i8(a: i8) -> bool { return a == -128 || a <= -128; }
fn bk4_i8(a: i8) -> u32 { if a == -128 { return 1; } if -128 <= a { return 2; } return 3; }
fn k5_i8(a: i8) -> bool { return a != 127 || a > 127; }
fn bk5_i8(a: i8) -> u32 { if a != 127 { return 1; } if 127 > a { return 2; } return 3; }
fn k0_u8(a: u8) -> bool { return a < 0 || a >= 0; }
fn bk0_u8(a: u8) -> u32 { if a < 0 { return 1; } if 0 >= a { return 2; } return 3; }
fn k1_u8(a: u8) -> bool { return a <= 1 || a == 1; }
fn bk1_u8(a: u8) -> u32 { if a <= 1 { return 1; } if 1 == a { return 2; } return 3; }
fn k2_u8(a: u8) -> bool { return a > 200 || a != 200; }
fn bk2_u8(a: u8) -> u32 { if a > 200 { return 1; } if 200 != a { return 2; } return 3; }
fn k3_u8(a: u8) -> bool { return a >= 255 || a < 255; }
fn bk3_u8(a: u8) -> u32 { if a >= 255 { return 1; } if 255 < a { return 2; } return 3; }
fn k0_i16(a: i16) -> bool { return a < 0 || a >= 0; }
fn bk0_i16(a: i16) -> u32 { if a < 0 { return 1; } if 0 >= a { return 2; } return 3; }
fn k1_i16(a: i16) -> bool { return a <= -1 || a == -1; }
fn bk1_i16(a: i16) -> u32 { if a <= -1 { return 1; } if -1 == a { return 2; } return 3; }
fn k2_i16(a: i16) -> bool { return a > 1000 || a != 1000; }
fn bk2_i16(a: i16) -> u32 { if a > 1000 { return 1; } if 1000 != a { return 2; } return 3; }
fn k3_i16(a: i16) -> bool { return a >= -32768 || a < -32768; }
fn bk3_i16(a: i16) -> u32 { if a >= -32768 { return 1; } if -32768 < a { return 2; } return 3; }
fn k0_u16(a: u16) -> bool { return a < 0 || a >= 0; }
fn bk0_u16(a: u16) -> u32 { if a < 0 { return 1; } if 0 >= a { return 2; } return 3; }
fn k1_u16(a: u16) -> bool { return a <= 1 || a == 1; }
fn bk1_u16(a: u16) -> u32 { if a <= 1 { return 1; } if 1 == a { return 2; } return 3; }
fn k2_u16(a: u16) -> bool { return a > 40000 || a != 40000; }
fn bk2_u16(a: u16) -> u32 { if a > 40000 { return 1; } if 40000 != a { return 2; } return 3; }
fn k3_u16(a: u16) -> bool { return a >= 65535 || a < 65535; }
fn bk3_u16(a: u16) -> u32 { if a >= 65535 { return 1; } if 65535 < a { return 2; } return 3; }
fn k0_i32(a: i32) -> bool { return a < 0 || a >= 0; }
fn bk0_i32(a: i32) -> u32 { if a < 0 { return 1; } if 0 >= a { return 2; } return 3; }
fn k1_i32(a: i32) -> bool { return a <= -1 || a == -1; }
fn bk1_i32(a: i32) -> u32 { if a <= -1 { return 1; } if -1 == a { return 2; } return 3; }
fn k2_i32(a: i32) -> bool { return a > 100000 || a != 100000; }
fn bk2_i32(a: i32) -> u32 { if a > 100000 { return 1; } if 100000 != a { return 2; } return 3; }
fn k3_i32(a: i32) -> bool { return a >= -2147483648 || a < -2147483648; }
fn bk3_i32(a: i32) -> u32 { if a >= -2147483648 { return 1; } if -2147483648 < a { return 2; } return 3; }
fn k0_u32(a: u32) -> bool { return a < 0 || a >= 0; }
fn bk0_u32(a: u32) -> u32 { if a < 0 { return 1; } if 0 >= a { return 2; } return 3; }
fn k1_u32(a: u32) -> bool { return a <= 1 || a == 1; }
fn bk1_u32(a: u32) -> u32 { if a <= 1 { return 1; } if 1 == a { return 2; } return 3; }
fn k2_u32(a: u32) -> bool { return a > 3000000000 || a != 3000000000; }
fn bk2_u32(a: u32) -> u32 { if a > 3000000000 { return 1; } if 3000000000 != a { return 2; } return 3; }
fn k3_u32(a: u32) -> bool { return a >= 4294967295 || a < 4294967295; }
fn bk3_u32(a: u32) -> u32 { if a >= 4294967295 { return 1; } if 4294967295 < a { return 2; } return 3; }
fn k0_i64(a: i64) -> bool { return a < 0 || a >= 0; }
fn bk0_i64(a: i64) -> u32 { if a < 0 { return 1; } if 0 >= a { return 2; } return 3; }
fn k1_i64(a: i64) -> bool { return a <= -1 || a == -1; }
fn bk1_i64(a: i64) -> u32 { if a <= -1 { return 1; } if -1 == a { return 2; } return 3; }
fn k2_i64(a: i64) -> bool { return a > 5000000000 || a != 5000000000; }
fn bk2_i64(a: i64) -> u32 { if a > 5000000000 { return 1; } if 5000000000 != a { return 2; } return 3; }
fn k3_i64(a: i64) -> bool { return a >= -9223372036854775808 || a < -9223372036854775808; }
fn bk3_i64(a: i64) -> u32 { if a >= -9223372036854775808 { return 1; } if -9223372036854775808 < a { return 2; } return 3; }
fn k0_u64(a: u64) -> bool { return a < 0 || a >= 0; }
fn bk0_u64(a: u64) -> u32 { if a < 0 { return 1; } if 0 >= a { return 2; } return 3; }
fn k1_u64(a: u64) -> bool { return a <= 1 || a == 1; }
fn bk1_u64(a: u64) -> u32 { if a <= 1 { return 1; } if 1 == a { return 2; } return 3; }
fn k2_u64(a: u64) -> bool { return a > 9223372036854775808 || a != 9223372036854775808; }
fn bk2_u64(a: u64) -> u32 { if a > 9223372036854775808 { return 1; } if 9223372036854775808 != a { return 2; } return 3; }
fn k3_u64(a: u64) -> bool { return a >= 18446744073709551615 || a < 18446744073709551615; }
fn bk3_u64(a: u64) -> u32 { if a >= 18446744073709551615 { return 1; } if 18446744073709551615 < a { return 2; } return 3; }
fn sum_lt_i8(a: i8, b: i8, c: i8) -> bool { return a + b < c; }
fn prod_ge_i8(a: i8, b: i8) -> u32 { if a * b >= a - b { return 5; } return 6; }
fn neg_eq_i8(a: i8, b: i8) -> bool { return -a == b + 1; }
fn sum_lt_u8(a: u8, b: u8, c: u8) -> bool { return a + b < c; }
fn prod_ge_u8(a: u8, b: u8) -> u32 { if a * b >= a - b { return 5; } return 6; }
fn neg_eq_u8(a: u8, b: u8) -> bool { return ~a == b + 1; }
fn sum_lt_i16(a: i16, b: i16, c: i16) -> bool { return a + b < c; }
fn prod_ge_i16(a: i16, b: i16) -> u32 { if a * b >= a - b { return 5; } return 6; }
fn neg_eq_i16(a: i16, b: i16) -> bool { return -a == b + 1; }
fn sum_lt_u16(a: u16, b: u16, c: u16) -> bool { return a + b < c; }
fn prod_ge_u16(a: u16, b: u16) -> u32 { if a * b >= a - b { return 5; } return 6; }
fn neg_eq_u16(a: u16, b: u16) -> bool { return ~a == b + 1; }

var seed: u64 = 0x6A09E667F3BCC908;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }
fn b(v: bool) -> u64 { if v { return 1; } return 0; }

fn main() {
    var h: u64 = 0;
    for i in 0..256 {
        for j in 0..256 {
            let ai8 = i as! i8; let bi8 = j as! i8;
            h = mix(h, b(lt_i8(ai8, bi8)));
            h = mix(h, br_lt_i8(ai8, bi8) as u64);
            h = mix(h, b(le_i8(ai8, bi8)));
            h = mix(h, br_le_i8(ai8, bi8) as u64);
            h = mix(h, b(gt_i8(ai8, bi8)));
            h = mix(h, br_gt_i8(ai8, bi8) as u64);
            h = mix(h, b(ge_i8(ai8, bi8)));
            h = mix(h, br_ge_i8(ai8, bi8) as u64);
            h = mix(h, b(eq_i8(ai8, bi8)));
            h = mix(h, br_eq_i8(ai8, bi8) as u64);
            h = mix(h, b(ne_i8(ai8, bi8)));
            h = mix(h, br_ne_i8(ai8, bi8) as u64);
            h = mix(h, b(sum_lt_i8(ai8, bi8, (i ^ j) as! i8)));
            h = mix(h, b(neg_eq_i8(ai8, bi8)));
            h = mix(h, prod_ge_i8(ai8, bi8) as u64);
            let au8 = i as! u8; let bu8 = j as! u8;
            h = mix(h, b(lt_u8(au8, bu8)));
            h = mix(h, br_lt_u8(au8, bu8) as u64);
            h = mix(h, b(le_u8(au8, bu8)));
            h = mix(h, br_le_u8(au8, bu8) as u64);
            h = mix(h, b(gt_u8(au8, bu8)));
            h = mix(h, br_gt_u8(au8, bu8) as u64);
            h = mix(h, b(ge_u8(au8, bu8)));
            h = mix(h, br_ge_u8(au8, bu8) as u64);
            h = mix(h, b(eq_u8(au8, bu8)));
            h = mix(h, br_eq_u8(au8, bu8) as u64);
            h = mix(h, b(ne_u8(au8, bu8)));
            h = mix(h, br_ne_u8(au8, bu8) as u64);
            h = mix(h, b(sum_lt_u8(au8, bu8, (i ^ j) as! u8)));
            h = mix(h, b(neg_eq_u8(au8, bu8)));
            h = mix(h, prod_ge_u8(au8, bu8) as u64);
        }
        let ci8 = i as! i8;
        h = mix(h, b(k0_i8(ci8))); h = mix(h, bk0_i8(ci8) as u64);
        h = mix(h, b(k1_i8(ci8))); h = mix(h, bk1_i8(ci8) as u64);
        h = mix(h, b(k2_i8(ci8))); h = mix(h, bk2_i8(ci8) as u64);
        h = mix(h, b(k3_i8(ci8))); h = mix(h, bk3_i8(ci8) as u64);
        h = mix(h, b(k4_i8(ci8))); h = mix(h, bk4_i8(ci8) as u64);
        h = mix(h, b(k5_i8(ci8))); h = mix(h, bk5_i8(ci8) as u64);
        let cu8 = i as! u8;
        h = mix(h, b(k0_u8(cu8))); h = mix(h, bk0_u8(cu8) as u64);
        h = mix(h, b(k1_u8(cu8))); h = mix(h, bk1_u8(cu8) as u64);
        h = mix(h, b(k2_u8(cu8))); h = mix(h, bk2_u8(cu8) as u64);
        h = mix(h, b(k3_u8(cu8))); h = mix(h, bk3_u8(cu8) as u64);
    }
    print("8-bit ", h);
    h = 0;
    let edges: u64[12] = [0, 1, 2, 0x7f, 0x80, 0xff, 0x7fff, 0x8000, 0xffff, 0x7fffffff, 0x80000000, 0xffffffffffffffff];
    for e in edges {
        for f in edges {
            h = mix(h, b(lt_i16(e as! i16, f as! i16)));
            h = mix(h, br_lt_i16(e as! i16, f as! i16) as u64);
            h = mix(h, b(le_i16(e as! i16, f as! i16)));
            h = mix(h, br_le_i16(e as! i16, f as! i16) as u64);
            h = mix(h, b(gt_i16(e as! i16, f as! i16)));
            h = mix(h, br_gt_i16(e as! i16, f as! i16) as u64);
            h = mix(h, b(ge_i16(e as! i16, f as! i16)));
            h = mix(h, br_ge_i16(e as! i16, f as! i16) as u64);
            h = mix(h, b(eq_i16(e as! i16, f as! i16)));
            h = mix(h, br_eq_i16(e as! i16, f as! i16) as u64);
            h = mix(h, b(ne_i16(e as! i16, f as! i16)));
            h = mix(h, br_ne_i16(e as! i16, f as! i16) as u64);
            h = mix(h, b(lt_u16(e as! u16, f as! u16)));
            h = mix(h, br_lt_u16(e as! u16, f as! u16) as u64);
            h = mix(h, b(le_u16(e as! u16, f as! u16)));
            h = mix(h, br_le_u16(e as! u16, f as! u16) as u64);
            h = mix(h, b(gt_u16(e as! u16, f as! u16)));
            h = mix(h, br_gt_u16(e as! u16, f as! u16) as u64);
            h = mix(h, b(ge_u16(e as! u16, f as! u16)));
            h = mix(h, br_ge_u16(e as! u16, f as! u16) as u64);
            h = mix(h, b(eq_u16(e as! u16, f as! u16)));
            h = mix(h, br_eq_u16(e as! u16, f as! u16) as u64);
            h = mix(h, b(ne_u16(e as! u16, f as! u16)));
            h = mix(h, br_ne_u16(e as! u16, f as! u16) as u64);
            h = mix(h, b(lt_i32(e as! i32, f as! i32)));
            h = mix(h, br_lt_i32(e as! i32, f as! i32) as u64);
            h = mix(h, b(le_i32(e as! i32, f as! i32)));
            h = mix(h, br_le_i32(e as! i32, f as! i32) as u64);
            h = mix(h, b(gt_i32(e as! i32, f as! i32)));
            h = mix(h, br_gt_i32(e as! i32, f as! i32) as u64);
            h = mix(h, b(ge_i32(e as! i32, f as! i32)));
            h = mix(h, br_ge_i32(e as! i32, f as! i32) as u64);
            h = mix(h, b(eq_i32(e as! i32, f as! i32)));
            h = mix(h, br_eq_i32(e as! i32, f as! i32) as u64);
            h = mix(h, b(ne_i32(e as! i32, f as! i32)));
            h = mix(h, br_ne_i32(e as! i32, f as! i32) as u64);
            h = mix(h, b(lt_u32(e as! u32, f as! u32)));
            h = mix(h, br_lt_u32(e as! u32, f as! u32) as u64);
            h = mix(h, b(le_u32(e as! u32, f as! u32)));
            h = mix(h, br_le_u32(e as! u32, f as! u32) as u64);
            h = mix(h, b(gt_u32(e as! u32, f as! u32)));
            h = mix(h, br_gt_u32(e as! u32, f as! u32) as u64);
            h = mix(h, b(ge_u32(e as! u32, f as! u32)));
            h = mix(h, br_ge_u32(e as! u32, f as! u32) as u64);
            h = mix(h, b(eq_u32(e as! u32, f as! u32)));
            h = mix(h, br_eq_u32(e as! u32, f as! u32) as u64);
            h = mix(h, b(ne_u32(e as! u32, f as! u32)));
            h = mix(h, br_ne_u32(e as! u32, f as! u32) as u64);
            h = mix(h, b(lt_i64(e as! i64, f as! i64)));
            h = mix(h, br_lt_i64(e as! i64, f as! i64) as u64);
            h = mix(h, b(le_i64(e as! i64, f as! i64)));
            h = mix(h, br_le_i64(e as! i64, f as! i64) as u64);
            h = mix(h, b(gt_i64(e as! i64, f as! i64)));
            h = mix(h, br_gt_i64(e as! i64, f as! i64) as u64);
            h = mix(h, b(ge_i64(e as! i64, f as! i64)));
            h = mix(h, br_ge_i64(e as! i64, f as! i64) as u64);
            h = mix(h, b(eq_i64(e as! i64, f as! i64)));
            h = mix(h, br_eq_i64(e as! i64, f as! i64) as u64);
            h = mix(h, b(ne_i64(e as! i64, f as! i64)));
            h = mix(h, br_ne_i64(e as! i64, f as! i64) as u64);
            h = mix(h, b(lt_u64(e as! u64, f as! u64)));
            h = mix(h, br_lt_u64(e as! u64, f as! u64) as u64);
            h = mix(h, b(le_u64(e as! u64, f as! u64)));
            h = mix(h, br_le_u64(e as! u64, f as! u64) as u64);
            h = mix(h, b(gt_u64(e as! u64, f as! u64)));
            h = mix(h, br_gt_u64(e as! u64, f as! u64) as u64);
            h = mix(h, b(ge_u64(e as! u64, f as! u64)));
            h = mix(h, br_ge_u64(e as! u64, f as! u64) as u64);
            h = mix(h, b(eq_u64(e as! u64, f as! u64)));
            h = mix(h, br_eq_u64(e as! u64, f as! u64) as u64);
            h = mix(h, b(ne_u64(e as! u64, f as! u64)));
            h = mix(h, br_ne_u64(e as! u64, f as! u64) as u64);
            h = mix(h, b(sum_lt_i16(e as! i16, f as! i16, (e ^ f) as! i16))); h = mix(h, prod_ge_i16(e as! i16, f as! i16) as u64); h = mix(h, b(neg_eq_i16(e as! i16, f as! i16)));
            h = mix(h, b(sum_lt_u16(e as! u16, f as! u16, (e ^ f) as! u16))); h = mix(h, prod_ge_u16(e as! u16, f as! u16) as u64); h = mix(h, b(neg_eq_u16(e as! u16, f as! u16)));
        }
        h = mix(h, b(k0_i16(e as! i16))); h = mix(h, bk0_i16(e as! i16) as u64);
        h = mix(h, b(k1_i16(e as! i16))); h = mix(h, bk1_i16(e as! i16) as u64);
        h = mix(h, b(k2_i16(e as! i16))); h = mix(h, bk2_i16(e as! i16) as u64);
        h = mix(h, b(k3_i16(e as! i16))); h = mix(h, bk3_i16(e as! i16) as u64);
        h = mix(h, b(k0_u16(e as! u16))); h = mix(h, bk0_u16(e as! u16) as u64);
        h = mix(h, b(k1_u16(e as! u16))); h = mix(h, bk1_u16(e as! u16) as u64);
        h = mix(h, b(k2_u16(e as! u16))); h = mix(h, bk2_u16(e as! u16) as u64);
        h = mix(h, b(k3_u16(e as! u16))); h = mix(h, bk3_u16(e as! u16) as u64);
        h = mix(h, b(k0_i32(e as! i32))); h = mix(h, bk0_i32(e as! i32) as u64);
        h = mix(h, b(k1_i32(e as! i32))); h = mix(h, bk1_i32(e as! i32) as u64);
        h = mix(h, b(k2_i32(e as! i32))); h = mix(h, bk2_i32(e as! i32) as u64);
        h = mix(h, b(k3_i32(e as! i32))); h = mix(h, bk3_i32(e as! i32) as u64);
        h = mix(h, b(k0_u32(e as! u32))); h = mix(h, bk0_u32(e as! u32) as u64);
        h = mix(h, b(k1_u32(e as! u32))); h = mix(h, bk1_u32(e as! u32) as u64);
        h = mix(h, b(k2_u32(e as! u32))); h = mix(h, bk2_u32(e as! u32) as u64);
        h = mix(h, b(k3_u32(e as! u32))); h = mix(h, bk3_u32(e as! u32) as u64);
        h = mix(h, b(k0_i64(e as! i64))); h = mix(h, bk0_i64(e as! i64) as u64);
        h = mix(h, b(k1_i64(e as! i64))); h = mix(h, bk1_i64(e as! i64) as u64);
        h = mix(h, b(k2_i64(e as! i64))); h = mix(h, bk2_i64(e as! i64) as u64);
        h = mix(h, b(k3_i64(e as! i64))); h = mix(h, bk3_i64(e as! i64) as u64);
        h = mix(h, b(k0_u64(e as! u64))); h = mix(h, bk0_u64(e as! u64) as u64);
        h = mix(h, b(k1_u64(e as! u64))); h = mix(h, bk1_u64(e as! u64) as u64);
        h = mix(h, b(k2_u64(e as! u64))); h = mix(h, bk2_u64(e as! u64) as u64);
        h = mix(h, b(k3_u64(e as! u64))); h = mix(h, bk3_u64(e as! u64) as u64);
    }
    print("edges ", h);
    h = 0;
    for n in 0..20000 {
        let r = next_random(); let q = if n % 3 == 0 { r } else { next_random() };
        h = mix(h, b(lt_i16(r as! i16, q as! i16)));
        h = mix(h, br_lt_i16(r as! i16, q as! i16) as u64);
        h = mix(h, b(le_i16(r as! i16, q as! i16)));
        h = mix(h, br_le_i16(r as! i16, q as! i16) as u64);
        h = mix(h, b(gt_i16(r as! i16, q as! i16)));
        h = mix(h, br_gt_i16(r as! i16, q as! i16) as u64);
        h = mix(h, b(ge_i16(r as! i16, q as! i16)));
        h = mix(h, br_ge_i16(r as! i16, q as! i16) as u64);
        h = mix(h, b(eq_i16(r as! i16, q as! i16)));
        h = mix(h, br_eq_i16(r as! i16, q as! i16) as u64);
        h = mix(h, b(ne_i16(r as! i16, q as! i16)));
        h = mix(h, br_ne_i16(r as! i16, q as! i16) as u64);
        h = mix(h, b(k0_i16(r as! i16))); h = mix(h, bk0_i16(q as! i16) as u64);
        h = mix(h, b(k1_i16(r as! i16))); h = mix(h, bk1_i16(q as! i16) as u64);
        h = mix(h, b(k2_i16(r as! i16))); h = mix(h, bk2_i16(q as! i16) as u64);
        h = mix(h, b(k3_i16(r as! i16))); h = mix(h, bk3_i16(q as! i16) as u64);
        h = mix(h, b(lt_u16(r as! u16, q as! u16)));
        h = mix(h, br_lt_u16(r as! u16, q as! u16) as u64);
        h = mix(h, b(le_u16(r as! u16, q as! u16)));
        h = mix(h, br_le_u16(r as! u16, q as! u16) as u64);
        h = mix(h, b(gt_u16(r as! u16, q as! u16)));
        h = mix(h, br_gt_u16(r as! u16, q as! u16) as u64);
        h = mix(h, b(ge_u16(r as! u16, q as! u16)));
        h = mix(h, br_ge_u16(r as! u16, q as! u16) as u64);
        h = mix(h, b(eq_u16(r as! u16, q as! u16)));
        h = mix(h, br_eq_u16(r as! u16, q as! u16) as u64);
        h = mix(h, b(ne_u16(r as! u16, q as! u16)));
        h = mix(h, br_ne_u16(r as! u16, q as! u16) as u64);
        h = mix(h, b(k0_u16(r as! u16))); h = mix(h, bk0_u16(q as! u16) as u64);
        h = mix(h, b(k1_u16(r as! u16))); h = mix(h, bk1_u16(q as! u16) as u64);
        h = mix(h, b(k2_u16(r as! u16))); h = mix(h, bk2_u16(q as! u16) as u64);
        h = mix(h, b(k3_u16(r as! u16))); h = mix(h, bk3_u16(q as! u16) as u64);
        h = mix(h, b(lt_i32(r as! i32, q as! i32)));
        h = mix(h, br_lt_i32(r as! i32, q as! i32) as u64);
        h = mix(h, b(le_i32(r as! i32, q as! i32)));
        h = mix(h, br_le_i32(r as! i32, q as! i32) as u64);
        h = mix(h, b(gt_i32(r as! i32, q as! i32)));
        h = mix(h, br_gt_i32(r as! i32, q as! i32) as u64);
        h = mix(h, b(ge_i32(r as! i32, q as! i32)));
        h = mix(h, br_ge_i32(r as! i32, q as! i32) as u64);
        h = mix(h, b(eq_i32(r as! i32, q as! i32)));
        h = mix(h, br_eq_i32(r as! i32, q as! i32) as u64);
        h = mix(h, b(ne_i32(r as! i32, q as! i32)));
        h = mix(h, br_ne_i32(r as! i32, q as! i32) as u64);
        h = mix(h, b(k0_i32(r as! i32))); h = mix(h, bk0_i32(q as! i32) as u64);
        h = mix(h, b(k1_i32(r as! i32))); h = mix(h, bk1_i32(q as! i32) as u64);
        h = mix(h, b(k2_i32(r as! i32))); h = mix(h, bk2_i32(q as! i32) as u64);
        h = mix(h, b(k3_i32(r as! i32))); h = mix(h, bk3_i32(q as! i32) as u64);
        h = mix(h, b(lt_u32(r as! u32, q as! u32)));
        h = mix(h, br_lt_u32(r as! u32, q as! u32) as u64);
        h = mix(h, b(le_u32(r as! u32, q as! u32)));
        h = mix(h, br_le_u32(r as! u32, q as! u32) as u64);
        h = mix(h, b(gt_u32(r as! u32, q as! u32)));
        h = mix(h, br_gt_u32(r as! u32, q as! u32) as u64);
        h = mix(h, b(ge_u32(r as! u32, q as! u32)));
        h = mix(h, br_ge_u32(r as! u32, q as! u32) as u64);
        h = mix(h, b(eq_u32(r as! u32, q as! u32)));
        h = mix(h, br_eq_u32(r as! u32, q as! u32) as u64);
        h = mix(h, b(ne_u32(r as! u32, q as! u32)));
        h = mix(h, br_ne_u32(r as! u32, q as! u32) as u64);
        h = mix(h, b(k0_u32(r as! u32))); h = mix(h, bk0_u32(q as! u32) as u64);
        h = mix(h, b(k1_u32(r as! u32))); h = mix(h, bk1_u32(q as! u32) as u64);
        h = mix(h, b(k2_u32(r as! u32))); h = mix(h, bk2_u32(q as! u32) as u64);
        h = mix(h, b(k3_u32(r as! u32))); h = mix(h, bk3_u32(q as! u32) as u64);
        h = mix(h, b(lt_i64(r as! i64, q as! i64)));
        h = mix(h, br_lt_i64(r as! i64, q as! i64) as u64);
        h = mix(h, b(le_i64(r as! i64, q as! i64)));
        h = mix(h, br_le_i64(r as! i64, q as! i64) as u64);
        h = mix(h, b(gt_i64(r as! i64, q as! i64)));
        h = mix(h, br_gt_i64(r as! i64, q as! i64) as u64);
        h = mix(h, b(ge_i64(r as! i64, q as! i64)));
        h = mix(h, br_ge_i64(r as! i64, q as! i64) as u64);
        h = mix(h, b(eq_i64(r as! i64, q as! i64)));
        h = mix(h, br_eq_i64(r as! i64, q as! i64) as u64);
        h = mix(h, b(ne_i64(r as! i64, q as! i64)));
        h = mix(h, br_ne_i64(r as! i64, q as! i64) as u64);
        h = mix(h, b(k0_i64(r as! i64))); h = mix(h, bk0_i64(q as! i64) as u64);
        h = mix(h, b(k1_i64(r as! i64))); h = mix(h, bk1_i64(q as! i64) as u64);
        h = mix(h, b(k2_i64(r as! i64))); h = mix(h, bk2_i64(q as! i64) as u64);
        h = mix(h, b(k3_i64(r as! i64))); h = mix(h, bk3_i64(q as! i64) as u64);
        h = mix(h, b(lt_u64(r as! u64, q as! u64)));
        h = mix(h, br_lt_u64(r as! u64, q as! u64) as u64);
        h = mix(h, b(le_u64(r as! u64, q as! u64)));
        h = mix(h, br_le_u64(r as! u64, q as! u64) as u64);
        h = mix(h, b(gt_u64(r as! u64, q as! u64)));
        h = mix(h, br_gt_u64(r as! u64, q as! u64) as u64);
        h = mix(h, b(ge_u64(r as! u64, q as! u64)));
        h = mix(h, br_ge_u64(r as! u64, q as! u64) as u64);
        h = mix(h, b(eq_u64(r as! u64, q as! u64)));
        h = mix(h, br_eq_u64(r as! u64, q as! u64) as u64);
        h = mix(h, b(ne_u64(r as! u64, q as! u64)));
        h = mix(h, br_ne_u64(r as! u64, q as! u64) as u64);
        h = mix(h, b(k0_u64(r as! u64))); h = mix(h, bk0_u64(q as! u64) as u64);
        h = mix(h, b(k1_u64(r as! u64))); h = mix(h, bk1_u64(q as! u64) as u64);
        h = mix(h, b(k2_u64(r as! u64))); h = mix(h, bk2_u64(q as! u64) as u64);
        h = mix(h, b(k3_u64(r as! u64))); h = mix(h, bk3_u64(q as! u64) as u64);
    }
    print("random ", h);
}
