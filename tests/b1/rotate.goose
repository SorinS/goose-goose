// B1 corpus: rotates, which optimize.goose makes of shifts and the backend
// writes as rol and ror: at every width, (a << k) | (a >> (w - k)) for each
// constant k from 0 to the width, the same with ^ and + and mirrored for a
// few, and with variable counts of several types rotated left and right,
// (w - n), (0 - n) and (2w - n) as the second count. And what is not a
// rotate: ^ with a variable count (a count that is a multiple of the width
// gives 0, not a), and signed values, whose >> brings in copies of the
// sign. main runs the 8-bit ones over every value and every count from 0
// to 255, the 16-bit ones over every value and 24 counts, the rest over
// random values and counts, and prints a checksum of each group.
// asm: k0_u8 k1_u8 k2_u8 k3_u8 k4_u8 k5_u8 k6_u8 k7_u8 k8_u8 x1_u8 p1_u8
// asm: m1_u8 x4_u8 p4_u8 m4_u8 x7_u8 p7_u8 m7_u8 rol_u8_u8 ror_u8_u8
// asm: rol_u8_i32 ror_u8_i32 rol_u8_u64 ror_u8_u64 neg_u8 twice_u8 xv_u8
// asm: sk_i8 sv_i8 k0_u16 k1_u16 k2_u16 k3_u16 k4_u16 k5_u16 k6_u16 k7_u16
// asm: k8_u16 k9_u16 k10_u16 k11_u16 k12_u16 k13_u16 k14_u16 k15_u16 k16_u16
// asm: x1_u16 p1_u16 m1_u16 x8_u16 p8_u16 m8_u16 x15_u16 p15_u16 m15_u16
// asm: rol_u16_u8 ror_u16_u8 rol_u16_i32 ror_u16_i32 rol_u16_u64 ror_u16_u64
// asm: neg_u16 twice_u16 xv_u16 sk_i16 sv_i16 k0_u32 k1_u32 k2_u32 k3_u32
// asm: k4_u32 k5_u32 k6_u32 k7_u32 k8_u32 k9_u32 k10_u32 k11_u32 k12_u32
// asm: k13_u32 k14_u32 k15_u32 k16_u32 k17_u32 k18_u32 k19_u32 k20_u32
// asm: k21_u32 k22_u32 k23_u32 k24_u32 k25_u32 k26_u32 k27_u32 k28_u32
// asm: k29_u32 k30_u32 k31_u32 k32_u32 x1_u32 p1_u32 m1_u32 x16_u32 p16_u32
// asm: m16_u32 x31_u32 p31_u32 m31_u32 rol_u32_u8 ror_u32_u8 rol_u32_i32
// asm: ror_u32_i32 rol_u32_u64 ror_u32_u64 neg_u32 twice_u32 xv_u32 sk_i32
// asm: sv_i32 k0_u64 k1_u64 k2_u64 k3_u64 k4_u64 k5_u64 k6_u64 k7_u64 k8_u64
// asm: k9_u64 k10_u64 k11_u64 k12_u64 k13_u64 k14_u64 k15_u64 k16_u64 k17_u64
// asm: k18_u64 k19_u64 k20_u64 k21_u64 k22_u64 k23_u64 k24_u64 k25_u64
// asm: k26_u64 k27_u64 k28_u64 k29_u64 k30_u64 k31_u64 k32_u64 k33_u64
// asm: k34_u64 k35_u64 k36_u64 k37_u64 k38_u64 k39_u64 k40_u64 k41_u64
// asm: k42_u64 k43_u64 k44_u64 k45_u64 k46_u64 k47_u64 k48_u64 k49_u64
// asm: k50_u64 k51_u64 k52_u64 k53_u64 k54_u64 k55_u64 k56_u64 k57_u64
// asm: k58_u64 k59_u64 k60_u64 k61_u64 k62_u64 k63_u64 k64_u64 x1_u64 p1_u64
// asm: m1_u64 x32_u64 p32_u64 m32_u64 x63_u64 p63_u64 m63_u64 rol_u64_u8
// asm: ror_u64_u8 rol_u64_i32 ror_u64_i32 rol_u64_u64 ror_u64_u64 neg_u64
// asm: twice_u64 xv_u64 sk_i64 sv_i64 mix main next_random

fn k0_u8(a: u8) -> u8 { return (a << 0) | (a >> 8); }
fn k1_u8(a: u8) -> u8 { return (a << 1) | (a >> 7); }
fn k2_u8(a: u8) -> u8 { return (a << 2) | (a >> 6); }
fn k3_u8(a: u8) -> u8 { return (a << 3) | (a >> 5); }
fn k4_u8(a: u8) -> u8 { return (a << 4) | (a >> 4); }
fn k5_u8(a: u8) -> u8 { return (a << 5) | (a >> 3); }
fn k6_u8(a: u8) -> u8 { return (a << 6) | (a >> 2); }
fn k7_u8(a: u8) -> u8 { return (a << 7) | (a >> 1); }
fn k8_u8(a: u8) -> u8 { return (a << 8) | (a >> 0); }
fn x1_u8(a: u8) -> u8 { return (a << 1) ^ (a >> 7); }
fn p1_u8(a: u8) -> u8 { return (a << 1) + (a >> 7); }
fn m1_u8(a: u8) -> u8 { return (a >> 1) | (a << 7); }
fn x4_u8(a: u8) -> u8 { return (a << 4) ^ (a >> 4); }
fn p4_u8(a: u8) -> u8 { return (a << 4) + (a >> 4); }
fn m4_u8(a: u8) -> u8 { return (a >> 4) | (a << 4); }
fn x7_u8(a: u8) -> u8 { return (a << 7) ^ (a >> 1); }
fn p7_u8(a: u8) -> u8 { return (a << 7) + (a >> 1); }
fn m7_u8(a: u8) -> u8 { return (a >> 7) | (a << 1); }
fn rol_u8_u8(a: u8, n: u8) -> u8 { return (a << n) | (a >> (8 - n)); }
fn ror_u8_u8(a: u8, n: u8) -> u8 { return (a >> n) | (a << (8 - n)); }
fn rol_u8_i32(a: u8, n: i32) -> u8 { return (a << n) | (a >> (8 - n)); }
fn ror_u8_i32(a: u8, n: i32) -> u8 { return (a >> n) | (a << (8 - n)); }
fn rol_u8_u64(a: u8, n: u64) -> u8 { return (a << n) | (a >> (8 - n)); }
fn ror_u8_u64(a: u8, n: u64) -> u8 { return (a >> n) | (a << (8 - n)); }
fn neg_u8(a: u8, n: u32) -> u8 { return (a << n) | (a >> (0 - n)); }
fn twice_u8(a: u8, n: u8) -> u8 { return (a << n) | (a >> (16 - n)); }
fn xv_u8(a: u8, n: u8) -> u8 { return (a << n) ^ (a >> (8 - n)); }
fn sk_i8(a: i8) -> i8 { return (a << 3) | (a >> 5); }
fn sv_i8(a: i8, n: u8) -> i8 { return (a << n) | (a >> (8 - n)); }
fn k0_u16(a: u16) -> u16 { return (a << 0) | (a >> 16); }
fn k1_u16(a: u16) -> u16 { return (a << 1) | (a >> 15); }
fn k2_u16(a: u16) -> u16 { return (a << 2) | (a >> 14); }
fn k3_u16(a: u16) -> u16 { return (a << 3) | (a >> 13); }
fn k4_u16(a: u16) -> u16 { return (a << 4) | (a >> 12); }
fn k5_u16(a: u16) -> u16 { return (a << 5) | (a >> 11); }
fn k6_u16(a: u16) -> u16 { return (a << 6) | (a >> 10); }
fn k7_u16(a: u16) -> u16 { return (a << 7) | (a >> 9); }
fn k8_u16(a: u16) -> u16 { return (a << 8) | (a >> 8); }
fn k9_u16(a: u16) -> u16 { return (a << 9) | (a >> 7); }
fn k10_u16(a: u16) -> u16 { return (a << 10) | (a >> 6); }
fn k11_u16(a: u16) -> u16 { return (a << 11) | (a >> 5); }
fn k12_u16(a: u16) -> u16 { return (a << 12) | (a >> 4); }
fn k13_u16(a: u16) -> u16 { return (a << 13) | (a >> 3); }
fn k14_u16(a: u16) -> u16 { return (a << 14) | (a >> 2); }
fn k15_u16(a: u16) -> u16 { return (a << 15) | (a >> 1); }
fn k16_u16(a: u16) -> u16 { return (a << 16) | (a >> 0); }
fn x1_u16(a: u16) -> u16 { return (a << 1) ^ (a >> 15); }
fn p1_u16(a: u16) -> u16 { return (a << 1) + (a >> 15); }
fn m1_u16(a: u16) -> u16 { return (a >> 1) | (a << 15); }
fn x8_u16(a: u16) -> u16 { return (a << 8) ^ (a >> 8); }
fn p8_u16(a: u16) -> u16 { return (a << 8) + (a >> 8); }
fn m8_u16(a: u16) -> u16 { return (a >> 8) | (a << 8); }
fn x15_u16(a: u16) -> u16 { return (a << 15) ^ (a >> 1); }
fn p15_u16(a: u16) -> u16 { return (a << 15) + (a >> 1); }
fn m15_u16(a: u16) -> u16 { return (a >> 15) | (a << 1); }
fn rol_u16_u8(a: u16, n: u8) -> u16 { return (a << n) | (a >> (16 - n)); }
fn ror_u16_u8(a: u16, n: u8) -> u16 { return (a >> n) | (a << (16 - n)); }
fn rol_u16_i32(a: u16, n: i32) -> u16 { return (a << n) | (a >> (16 - n)); }
fn ror_u16_i32(a: u16, n: i32) -> u16 { return (a >> n) | (a << (16 - n)); }
fn rol_u16_u64(a: u16, n: u64) -> u16 { return (a << n) | (a >> (16 - n)); }
fn ror_u16_u64(a: u16, n: u64) -> u16 { return (a >> n) | (a << (16 - n)); }
fn neg_u16(a: u16, n: u32) -> u16 { return (a << n) | (a >> (0 - n)); }
fn twice_u16(a: u16, n: u8) -> u16 { return (a << n) | (a >> (32 - n)); }
fn xv_u16(a: u16, n: u8) -> u16 { return (a << n) ^ (a >> (16 - n)); }
fn sk_i16(a: i16) -> i16 { return (a << 3) | (a >> 13); }
fn sv_i16(a: i16, n: u8) -> i16 { return (a << n) | (a >> (16 - n)); }
fn k0_u32(a: u32) -> u32 { return (a << 0) | (a >> 32); }
fn k1_u32(a: u32) -> u32 { return (a << 1) | (a >> 31); }
fn k2_u32(a: u32) -> u32 { return (a << 2) | (a >> 30); }
fn k3_u32(a: u32) -> u32 { return (a << 3) | (a >> 29); }
fn k4_u32(a: u32) -> u32 { return (a << 4) | (a >> 28); }
fn k5_u32(a: u32) -> u32 { return (a << 5) | (a >> 27); }
fn k6_u32(a: u32) -> u32 { return (a << 6) | (a >> 26); }
fn k7_u32(a: u32) -> u32 { return (a << 7) | (a >> 25); }
fn k8_u32(a: u32) -> u32 { return (a << 8) | (a >> 24); }
fn k9_u32(a: u32) -> u32 { return (a << 9) | (a >> 23); }
fn k10_u32(a: u32) -> u32 { return (a << 10) | (a >> 22); }
fn k11_u32(a: u32) -> u32 { return (a << 11) | (a >> 21); }
fn k12_u32(a: u32) -> u32 { return (a << 12) | (a >> 20); }
fn k13_u32(a: u32) -> u32 { return (a << 13) | (a >> 19); }
fn k14_u32(a: u32) -> u32 { return (a << 14) | (a >> 18); }
fn k15_u32(a: u32) -> u32 { return (a << 15) | (a >> 17); }
fn k16_u32(a: u32) -> u32 { return (a << 16) | (a >> 16); }
fn k17_u32(a: u32) -> u32 { return (a << 17) | (a >> 15); }
fn k18_u32(a: u32) -> u32 { return (a << 18) | (a >> 14); }
fn k19_u32(a: u32) -> u32 { return (a << 19) | (a >> 13); }
fn k20_u32(a: u32) -> u32 { return (a << 20) | (a >> 12); }
fn k21_u32(a: u32) -> u32 { return (a << 21) | (a >> 11); }
fn k22_u32(a: u32) -> u32 { return (a << 22) | (a >> 10); }
fn k23_u32(a: u32) -> u32 { return (a << 23) | (a >> 9); }
fn k24_u32(a: u32) -> u32 { return (a << 24) | (a >> 8); }
fn k25_u32(a: u32) -> u32 { return (a << 25) | (a >> 7); }
fn k26_u32(a: u32) -> u32 { return (a << 26) | (a >> 6); }
fn k27_u32(a: u32) -> u32 { return (a << 27) | (a >> 5); }
fn k28_u32(a: u32) -> u32 { return (a << 28) | (a >> 4); }
fn k29_u32(a: u32) -> u32 { return (a << 29) | (a >> 3); }
fn k30_u32(a: u32) -> u32 { return (a << 30) | (a >> 2); }
fn k31_u32(a: u32) -> u32 { return (a << 31) | (a >> 1); }
fn k32_u32(a: u32) -> u32 { return (a << 32) | (a >> 0); }
fn x1_u32(a: u32) -> u32 { return (a << 1) ^ (a >> 31); }
fn p1_u32(a: u32) -> u32 { return (a << 1) + (a >> 31); }
fn m1_u32(a: u32) -> u32 { return (a >> 1) | (a << 31); }
fn x16_u32(a: u32) -> u32 { return (a << 16) ^ (a >> 16); }
fn p16_u32(a: u32) -> u32 { return (a << 16) + (a >> 16); }
fn m16_u32(a: u32) -> u32 { return (a >> 16) | (a << 16); }
fn x31_u32(a: u32) -> u32 { return (a << 31) ^ (a >> 1); }
fn p31_u32(a: u32) -> u32 { return (a << 31) + (a >> 1); }
fn m31_u32(a: u32) -> u32 { return (a >> 31) | (a << 1); }
fn rol_u32_u8(a: u32, n: u8) -> u32 { return (a << n) | (a >> (32 - n)); }
fn ror_u32_u8(a: u32, n: u8) -> u32 { return (a >> n) | (a << (32 - n)); }
fn rol_u32_i32(a: u32, n: i32) -> u32 { return (a << n) | (a >> (32 - n)); }
fn ror_u32_i32(a: u32, n: i32) -> u32 { return (a >> n) | (a << (32 - n)); }
fn rol_u32_u64(a: u32, n: u64) -> u32 { return (a << n) | (a >> (32 - n)); }
fn ror_u32_u64(a: u32, n: u64) -> u32 { return (a >> n) | (a << (32 - n)); }
fn neg_u32(a: u32, n: u32) -> u32 { return (a << n) | (a >> (0 - n)); }
fn twice_u32(a: u32, n: u8) -> u32 { return (a << n) | (a >> (64 - n)); }
fn xv_u32(a: u32, n: u8) -> u32 { return (a << n) ^ (a >> (32 - n)); }
fn sk_i32(a: i32) -> i32 { return (a << 3) | (a >> 29); }
fn sv_i32(a: i32, n: u8) -> i32 { return (a << n) | (a >> (32 - n)); }
fn k0_u64(a: u64) -> u64 { return (a << 0) | (a >> 64); }
fn k1_u64(a: u64) -> u64 { return (a << 1) | (a >> 63); }
fn k2_u64(a: u64) -> u64 { return (a << 2) | (a >> 62); }
fn k3_u64(a: u64) -> u64 { return (a << 3) | (a >> 61); }
fn k4_u64(a: u64) -> u64 { return (a << 4) | (a >> 60); }
fn k5_u64(a: u64) -> u64 { return (a << 5) | (a >> 59); }
fn k6_u64(a: u64) -> u64 { return (a << 6) | (a >> 58); }
fn k7_u64(a: u64) -> u64 { return (a << 7) | (a >> 57); }
fn k8_u64(a: u64) -> u64 { return (a << 8) | (a >> 56); }
fn k9_u64(a: u64) -> u64 { return (a << 9) | (a >> 55); }
fn k10_u64(a: u64) -> u64 { return (a << 10) | (a >> 54); }
fn k11_u64(a: u64) -> u64 { return (a << 11) | (a >> 53); }
fn k12_u64(a: u64) -> u64 { return (a << 12) | (a >> 52); }
fn k13_u64(a: u64) -> u64 { return (a << 13) | (a >> 51); }
fn k14_u64(a: u64) -> u64 { return (a << 14) | (a >> 50); }
fn k15_u64(a: u64) -> u64 { return (a << 15) | (a >> 49); }
fn k16_u64(a: u64) -> u64 { return (a << 16) | (a >> 48); }
fn k17_u64(a: u64) -> u64 { return (a << 17) | (a >> 47); }
fn k18_u64(a: u64) -> u64 { return (a << 18) | (a >> 46); }
fn k19_u64(a: u64) -> u64 { return (a << 19) | (a >> 45); }
fn k20_u64(a: u64) -> u64 { return (a << 20) | (a >> 44); }
fn k21_u64(a: u64) -> u64 { return (a << 21) | (a >> 43); }
fn k22_u64(a: u64) -> u64 { return (a << 22) | (a >> 42); }
fn k23_u64(a: u64) -> u64 { return (a << 23) | (a >> 41); }
fn k24_u64(a: u64) -> u64 { return (a << 24) | (a >> 40); }
fn k25_u64(a: u64) -> u64 { return (a << 25) | (a >> 39); }
fn k26_u64(a: u64) -> u64 { return (a << 26) | (a >> 38); }
fn k27_u64(a: u64) -> u64 { return (a << 27) | (a >> 37); }
fn k28_u64(a: u64) -> u64 { return (a << 28) | (a >> 36); }
fn k29_u64(a: u64) -> u64 { return (a << 29) | (a >> 35); }
fn k30_u64(a: u64) -> u64 { return (a << 30) | (a >> 34); }
fn k31_u64(a: u64) -> u64 { return (a << 31) | (a >> 33); }
fn k32_u64(a: u64) -> u64 { return (a << 32) | (a >> 32); }
fn k33_u64(a: u64) -> u64 { return (a << 33) | (a >> 31); }
fn k34_u64(a: u64) -> u64 { return (a << 34) | (a >> 30); }
fn k35_u64(a: u64) -> u64 { return (a << 35) | (a >> 29); }
fn k36_u64(a: u64) -> u64 { return (a << 36) | (a >> 28); }
fn k37_u64(a: u64) -> u64 { return (a << 37) | (a >> 27); }
fn k38_u64(a: u64) -> u64 { return (a << 38) | (a >> 26); }
fn k39_u64(a: u64) -> u64 { return (a << 39) | (a >> 25); }
fn k40_u64(a: u64) -> u64 { return (a << 40) | (a >> 24); }
fn k41_u64(a: u64) -> u64 { return (a << 41) | (a >> 23); }
fn k42_u64(a: u64) -> u64 { return (a << 42) | (a >> 22); }
fn k43_u64(a: u64) -> u64 { return (a << 43) | (a >> 21); }
fn k44_u64(a: u64) -> u64 { return (a << 44) | (a >> 20); }
fn k45_u64(a: u64) -> u64 { return (a << 45) | (a >> 19); }
fn k46_u64(a: u64) -> u64 { return (a << 46) | (a >> 18); }
fn k47_u64(a: u64) -> u64 { return (a << 47) | (a >> 17); }
fn k48_u64(a: u64) -> u64 { return (a << 48) | (a >> 16); }
fn k49_u64(a: u64) -> u64 { return (a << 49) | (a >> 15); }
fn k50_u64(a: u64) -> u64 { return (a << 50) | (a >> 14); }
fn k51_u64(a: u64) -> u64 { return (a << 51) | (a >> 13); }
fn k52_u64(a: u64) -> u64 { return (a << 52) | (a >> 12); }
fn k53_u64(a: u64) -> u64 { return (a << 53) | (a >> 11); }
fn k54_u64(a: u64) -> u64 { return (a << 54) | (a >> 10); }
fn k55_u64(a: u64) -> u64 { return (a << 55) | (a >> 9); }
fn k56_u64(a: u64) -> u64 { return (a << 56) | (a >> 8); }
fn k57_u64(a: u64) -> u64 { return (a << 57) | (a >> 7); }
fn k58_u64(a: u64) -> u64 { return (a << 58) | (a >> 6); }
fn k59_u64(a: u64) -> u64 { return (a << 59) | (a >> 5); }
fn k60_u64(a: u64) -> u64 { return (a << 60) | (a >> 4); }
fn k61_u64(a: u64) -> u64 { return (a << 61) | (a >> 3); }
fn k62_u64(a: u64) -> u64 { return (a << 62) | (a >> 2); }
fn k63_u64(a: u64) -> u64 { return (a << 63) | (a >> 1); }
fn k64_u64(a: u64) -> u64 { return (a << 64) | (a >> 0); }
fn x1_u64(a: u64) -> u64 { return (a << 1) ^ (a >> 63); }
fn p1_u64(a: u64) -> u64 { return (a << 1) + (a >> 63); }
fn m1_u64(a: u64) -> u64 { return (a >> 1) | (a << 63); }
fn x32_u64(a: u64) -> u64 { return (a << 32) ^ (a >> 32); }
fn p32_u64(a: u64) -> u64 { return (a << 32) + (a >> 32); }
fn m32_u64(a: u64) -> u64 { return (a >> 32) | (a << 32); }
fn x63_u64(a: u64) -> u64 { return (a << 63) ^ (a >> 1); }
fn p63_u64(a: u64) -> u64 { return (a << 63) + (a >> 1); }
fn m63_u64(a: u64) -> u64 { return (a >> 63) | (a << 1); }
fn rol_u64_u8(a: u64, n: u8) -> u64 { return (a << n) | (a >> (64 - n)); }
fn ror_u64_u8(a: u64, n: u8) -> u64 { return (a >> n) | (a << (64 - n)); }
fn rol_u64_i32(a: u64, n: i32) -> u64 { return (a << n) | (a >> (64 - n)); }
fn ror_u64_i32(a: u64, n: i32) -> u64 { return (a >> n) | (a << (64 - n)); }
fn rol_u64_u64(a: u64, n: u64) -> u64 { return (a << n) | (a >> (64 - n)); }
fn ror_u64_u64(a: u64, n: u64) -> u64 { return (a >> n) | (a << (64 - n)); }
fn neg_u64(a: u64, n: u32) -> u64 { return (a << n) | (a >> (0 - n)); }
fn twice_u64(a: u64, n: u8) -> u64 { return (a << n) | (a >> (128 - n)); }
fn xv_u64(a: u64, n: u8) -> u64 { return (a << n) ^ (a >> (64 - n)); }
fn sk_i64(a: i64) -> i64 { return (a << 3) | (a >> 61); }
fn sv_i64(a: i64, n: u8) -> i64 { return (a << n) | (a >> (64 - n)); }

var seed: u64 = 0xBB67AE8584CAA73B;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h8: u64 = 0;
    var h16: u64 = 0;
    var h32: u64 = 0;
    var h64: u64 = 0;
    for i in 0..256 {
        h8 = mix(h8, k0_u8(i as! u8));
        h8 = mix(h8, k1_u8(i as! u8));
        h8 = mix(h8, k2_u8(i as! u8));
        h8 = mix(h8, k3_u8(i as! u8));
        h8 = mix(h8, k4_u8(i as! u8));
        h8 = mix(h8, k5_u8(i as! u8));
        h8 = mix(h8, k6_u8(i as! u8));
        h8 = mix(h8, k7_u8(i as! u8));
        h8 = mix(h8, k8_u8(i as! u8));
        h8 = mix(h8, x1_u8(i as! u8));
        h8 = mix(h8, p1_u8(i as! u8));
        h8 = mix(h8, m1_u8(i as! u8));
        h8 = mix(h8, x4_u8(i as! u8));
        h8 = mix(h8, p4_u8(i as! u8));
        h8 = mix(h8, m4_u8(i as! u8));
        h8 = mix(h8, x7_u8(i as! u8));
        h8 = mix(h8, p7_u8(i as! u8));
        h8 = mix(h8, m7_u8(i as! u8));
        h8 = mix(h8, sk_i8(i as! i8) as! u64);
        for c in 0..256 {
            h8 = mix(h8, rol_u8_u8(i as! u8, c as! u8));
            h8 = mix(h8, ror_u8_u8(i as! u8, c as! u8));
            h8 = mix(h8, rol_u8_i32(i as! u8, c as! i32));
            h8 = mix(h8, ror_u8_i32(i as! u8, c as! i32));
            h8 = mix(h8, rol_u8_u64(i as! u8, c as! u64));
            h8 = mix(h8, ror_u8_u64(i as! u8, c as! u64));
            h8 = mix(h8, neg_u8(i as! u8, c as! u32));
            h8 = mix(h8, twice_u8(i as! u8, c as! u8));
            h8 = mix(h8, xv_u8(i as! u8, c as! u8));
            h8 = mix(h8, sv_i8(i as! i8, c as! u8) as! u64);
        }
    }
    print("8-bit ", h8);
    let counts: i64[24] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 31, 32, 33, 255, -1, -16];
    for i in 0..65536 {
        h16 = mix(h16, k0_u16(i as! u16));
        h16 = mix(h16, k1_u16(i as! u16));
        h16 = mix(h16, k2_u16(i as! u16));
        h16 = mix(h16, k3_u16(i as! u16));
        h16 = mix(h16, k4_u16(i as! u16));
        h16 = mix(h16, k5_u16(i as! u16));
        h16 = mix(h16, k6_u16(i as! u16));
        h16 = mix(h16, k7_u16(i as! u16));
        h16 = mix(h16, k8_u16(i as! u16));
        h16 = mix(h16, k9_u16(i as! u16));
        h16 = mix(h16, k10_u16(i as! u16));
        h16 = mix(h16, k11_u16(i as! u16));
        h16 = mix(h16, k12_u16(i as! u16));
        h16 = mix(h16, k13_u16(i as! u16));
        h16 = mix(h16, k14_u16(i as! u16));
        h16 = mix(h16, k15_u16(i as! u16));
        h16 = mix(h16, k16_u16(i as! u16));
        h16 = mix(h16, x1_u16(i as! u16));
        h16 = mix(h16, p1_u16(i as! u16));
        h16 = mix(h16, m1_u16(i as! u16));
        h16 = mix(h16, x8_u16(i as! u16));
        h16 = mix(h16, p8_u16(i as! u16));
        h16 = mix(h16, m8_u16(i as! u16));
        h16 = mix(h16, x15_u16(i as! u16));
        h16 = mix(h16, p15_u16(i as! u16));
        h16 = mix(h16, m15_u16(i as! u16));
        h16 = mix(h16, sk_i16(i as! i16) as! u64);
        for c in counts {
            h16 = mix(h16, rol_u16_u8(i as! u16, c as! u8));
            h16 = mix(h16, ror_u16_u8(i as! u16, c as! u8));
            h16 = mix(h16, rol_u16_i32(i as! u16, c as! i32));
            h16 = mix(h16, ror_u16_i32(i as! u16, c as! i32));
            h16 = mix(h16, rol_u16_u64(i as! u16, c as! u64));
            h16 = mix(h16, ror_u16_u64(i as! u16, c as! u64));
            h16 = mix(h16, neg_u16(i as! u16, c as! u32));
            h16 = mix(h16, twice_u16(i as! u16, c as! u8));
            h16 = mix(h16, xv_u16(i as! u16, c as! u8));
            h16 = mix(h16, sv_i16(i as! i16, c as! u8) as! u64);
        }
    }
    print("16-bit ", h16);
    for k in 0..4000 {
        let r = next_random(); let c = next_random() as! i64;
        h32 = mix(h32, k0_u32(r as! u32));
        h32 = mix(h32, k1_u32(r as! u32));
        h32 = mix(h32, k2_u32(r as! u32));
        h32 = mix(h32, k3_u32(r as! u32));
        h32 = mix(h32, k4_u32(r as! u32));
        h32 = mix(h32, k5_u32(r as! u32));
        h32 = mix(h32, k6_u32(r as! u32));
        h32 = mix(h32, k7_u32(r as! u32));
        h32 = mix(h32, k8_u32(r as! u32));
        h32 = mix(h32, k9_u32(r as! u32));
        h32 = mix(h32, k10_u32(r as! u32));
        h32 = mix(h32, k11_u32(r as! u32));
        h32 = mix(h32, k12_u32(r as! u32));
        h32 = mix(h32, k13_u32(r as! u32));
        h32 = mix(h32, k14_u32(r as! u32));
        h32 = mix(h32, k15_u32(r as! u32));
        h32 = mix(h32, k16_u32(r as! u32));
        h32 = mix(h32, k17_u32(r as! u32));
        h32 = mix(h32, k18_u32(r as! u32));
        h32 = mix(h32, k19_u32(r as! u32));
        h32 = mix(h32, k20_u32(r as! u32));
        h32 = mix(h32, k21_u32(r as! u32));
        h32 = mix(h32, k22_u32(r as! u32));
        h32 = mix(h32, k23_u32(r as! u32));
        h32 = mix(h32, k24_u32(r as! u32));
        h32 = mix(h32, k25_u32(r as! u32));
        h32 = mix(h32, k26_u32(r as! u32));
        h32 = mix(h32, k27_u32(r as! u32));
        h32 = mix(h32, k28_u32(r as! u32));
        h32 = mix(h32, k29_u32(r as! u32));
        h32 = mix(h32, k30_u32(r as! u32));
        h32 = mix(h32, k31_u32(r as! u32));
        h32 = mix(h32, k32_u32(r as! u32));
        h32 = mix(h32, x1_u32(r as! u32));
        h32 = mix(h32, p1_u32(r as! u32));
        h32 = mix(h32, m1_u32(r as! u32));
        h32 = mix(h32, x16_u32(r as! u32));
        h32 = mix(h32, p16_u32(r as! u32));
        h32 = mix(h32, m16_u32(r as! u32));
        h32 = mix(h32, x31_u32(r as! u32));
        h32 = mix(h32, p31_u32(r as! u32));
        h32 = mix(h32, m31_u32(r as! u32));
        h32 = mix(h32, rol_u32_u8(r as! u32, c as! u8));
        h32 = mix(h32, ror_u32_u8(r as! u32, c as! u8));
        h32 = mix(h32, rol_u32_i32(r as! u32, c as! i32));
        h32 = mix(h32, ror_u32_i32(r as! u32, c as! i32));
        h32 = mix(h32, rol_u32_u64(r as! u32, c as! u64));
        h32 = mix(h32, ror_u32_u64(r as! u32, c as! u64));
        h32 = mix(h32, neg_u32(r as! u32, c as! u32));
        h32 = mix(h32, twice_u32(r as! u32, c as! u8));
        h32 = mix(h32, xv_u32(r as! u32, c as! u8));
        h32 = mix(h32, sk_i32(r as! i32) as! u64);
        h32 = mix(h32, sv_i32(r as! i32, c as! u8) as! u64);
        h64 = mix(h64, k0_u64(r));
        h64 = mix(h64, k1_u64(r));
        h64 = mix(h64, k2_u64(r));
        h64 = mix(h64, k3_u64(r));
        h64 = mix(h64, k4_u64(r));
        h64 = mix(h64, k5_u64(r));
        h64 = mix(h64, k6_u64(r));
        h64 = mix(h64, k7_u64(r));
        h64 = mix(h64, k8_u64(r));
        h64 = mix(h64, k9_u64(r));
        h64 = mix(h64, k10_u64(r));
        h64 = mix(h64, k11_u64(r));
        h64 = mix(h64, k12_u64(r));
        h64 = mix(h64, k13_u64(r));
        h64 = mix(h64, k14_u64(r));
        h64 = mix(h64, k15_u64(r));
        h64 = mix(h64, k16_u64(r));
        h64 = mix(h64, k17_u64(r));
        h64 = mix(h64, k18_u64(r));
        h64 = mix(h64, k19_u64(r));
        h64 = mix(h64, k20_u64(r));
        h64 = mix(h64, k21_u64(r));
        h64 = mix(h64, k22_u64(r));
        h64 = mix(h64, k23_u64(r));
        h64 = mix(h64, k24_u64(r));
        h64 = mix(h64, k25_u64(r));
        h64 = mix(h64, k26_u64(r));
        h64 = mix(h64, k27_u64(r));
        h64 = mix(h64, k28_u64(r));
        h64 = mix(h64, k29_u64(r));
        h64 = mix(h64, k30_u64(r));
        h64 = mix(h64, k31_u64(r));
        h64 = mix(h64, k32_u64(r));
        h64 = mix(h64, k33_u64(r));
        h64 = mix(h64, k34_u64(r));
        h64 = mix(h64, k35_u64(r));
        h64 = mix(h64, k36_u64(r));
        h64 = mix(h64, k37_u64(r));
        h64 = mix(h64, k38_u64(r));
        h64 = mix(h64, k39_u64(r));
        h64 = mix(h64, k40_u64(r));
        h64 = mix(h64, k41_u64(r));
        h64 = mix(h64, k42_u64(r));
        h64 = mix(h64, k43_u64(r));
        h64 = mix(h64, k44_u64(r));
        h64 = mix(h64, k45_u64(r));
        h64 = mix(h64, k46_u64(r));
        h64 = mix(h64, k47_u64(r));
        h64 = mix(h64, k48_u64(r));
        h64 = mix(h64, k49_u64(r));
        h64 = mix(h64, k50_u64(r));
        h64 = mix(h64, k51_u64(r));
        h64 = mix(h64, k52_u64(r));
        h64 = mix(h64, k53_u64(r));
        h64 = mix(h64, k54_u64(r));
        h64 = mix(h64, k55_u64(r));
        h64 = mix(h64, k56_u64(r));
        h64 = mix(h64, k57_u64(r));
        h64 = mix(h64, k58_u64(r));
        h64 = mix(h64, k59_u64(r));
        h64 = mix(h64, k60_u64(r));
        h64 = mix(h64, k61_u64(r));
        h64 = mix(h64, k62_u64(r));
        h64 = mix(h64, k63_u64(r));
        h64 = mix(h64, k64_u64(r));
        h64 = mix(h64, x1_u64(r));
        h64 = mix(h64, p1_u64(r));
        h64 = mix(h64, m1_u64(r));
        h64 = mix(h64, x32_u64(r));
        h64 = mix(h64, p32_u64(r));
        h64 = mix(h64, m32_u64(r));
        h64 = mix(h64, x63_u64(r));
        h64 = mix(h64, p63_u64(r));
        h64 = mix(h64, m63_u64(r));
        h64 = mix(h64, rol_u64_u8(r, c as! u8));
        h64 = mix(h64, ror_u64_u8(r, c as! u8));
        h64 = mix(h64, rol_u64_i32(r, c as! i32));
        h64 = mix(h64, ror_u64_i32(r, c as! i32));
        h64 = mix(h64, rol_u64_u64(r, c as! u64));
        h64 = mix(h64, ror_u64_u64(r, c as! u64));
        h64 = mix(h64, neg_u64(r, c as! u32));
        h64 = mix(h64, twice_u64(r, c as! u8));
        h64 = mix(h64, xv_u64(r, c as! u8));
        h64 = mix(h64, sk_i64(r as! i64) as! u64);
        h64 = mix(h64, sv_i64(r as! i64, c as! u8) as! u64);
    }
    print("32-bit ", h32, " 64-bit ", h64);
}
