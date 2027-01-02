// B1 corpus: products by constants, which the backend writes as clang and
// GCC do where a shift or lea does it in fewer cycles than imul: by 3, 5
// and 9 (one lea), 2^k times those (a shift and a lea), products of two
// of them (two leas), 1 + 2^k times them (two leas), 2^k - 1 and 2^k + 1
// (a shift and a subtraction or a sum), their negations, and constants
// that stay imul. At 8, 16, 32 and 64 bits, each product wrapping. main
// runs the 8- and 16-bit ones over every argument and the rest over random
// ones, and prints a checksum of each group.
// asm: m2_u8 m3_u8 m6_u8 m7_u8 m9_u8 m10_u8 m11_u8 m12_u8 m13_u8 m15_u8
// asm: m17_u8 m19_u8 m21_u8 m24_u8 m25_u8 m27_u8 m31_u8 m33_u8 m37_u8 m41_u8
// asm: m45_u8 m63_u8 m65_u8 m73_u8 m81_u8 m100_u8 m127_u8 m255_u8 mn3_u8
// asm: mn5_u8 mn7_u8 mn9_u8 mn15_u8 mn100_u8 keep_u8 sum_u8 m2_i16 m3_i16
// asm: m6_i16 m7_i16 m9_i16 m10_i16 m11_i16 m12_i16 m13_i16 m15_i16 m17_i16
// asm: m19_i16 m21_i16 m24_i16 m25_i16 m27_i16 m31_i16 m33_i16 m37_i16
// asm: m41_i16 m45_i16 m63_i16 m65_i16 m73_i16 m81_i16 m100_i16 m127_i16
// asm: m255_i16 m257_i16 mn3_i16 mn5_i16 mn7_i16 mn9_i16 mn15_i16 mn100_i16
// asm: keep_i16 sum_i16 m2_u32 m3_u32 m6_u32 m7_u32 m9_u32 m10_u32 m11_u32
// asm: m12_u32 m13_u32 m15_u32 m17_u32 m19_u32 m21_u32 m24_u32 m25_u32
// asm: m27_u32 m31_u32 m33_u32 m37_u32 m41_u32 m45_u32 m63_u32 m65_u32
// asm: m73_u32 m81_u32 m100_u32 m127_u32 m255_u32 m257_u32 mn3_u32 mn5_u32
// asm: mn7_u32 mn9_u32 mn15_u32 mn100_u32 keep_u32 sum_u32 m2_i64 m3_i64
// asm: m6_i64 m7_i64 m9_i64 m10_i64 m11_i64 m12_i64 m13_i64 m15_i64 m17_i64
// asm: m19_i64 m21_i64 m24_i64 m25_i64 m27_i64 m31_i64 m33_i64 m37_i64
// asm: m41_i64 m45_i64 m63_i64 m65_i64 m73_i64 m81_i64 m100_i64 m127_i64
// asm: m255_i64 m257_i64 mn3_i64 mn5_i64 mn7_i64 mn9_i64 mn15_i64 mn100_i64
// asm: keep_i64 sum_i64 mix main next_random

fn m2_u8(a: u8) -> u8 { return a * 2; }
fn m3_u8(a: u8) -> u8 { return a * 3; }
fn m6_u8(a: u8) -> u8 { return a * 6; }
fn m7_u8(a: u8) -> u8 { return a * 7; }
fn m9_u8(a: u8) -> u8 { return a * 9; }
fn m10_u8(a: u8) -> u8 { return a * 10; }
fn m11_u8(a: u8) -> u8 { return a * 11; }
fn m12_u8(a: u8) -> u8 { return a * 12; }
fn m13_u8(a: u8) -> u8 { return a * 13; }
fn m15_u8(a: u8) -> u8 { return a * 15; }
fn m17_u8(a: u8) -> u8 { return a * 17; }
fn m19_u8(a: u8) -> u8 { return a * 19; }
fn m21_u8(a: u8) -> u8 { return a * 21; }
fn m24_u8(a: u8) -> u8 { return a * 24; }
fn m25_u8(a: u8) -> u8 { return a * 25; }
fn m27_u8(a: u8) -> u8 { return a * 27; }
fn m31_u8(a: u8) -> u8 { return a * 31; }
fn m33_u8(a: u8) -> u8 { return a * 33; }
fn m37_u8(a: u8) -> u8 { return a * 37; }
fn m41_u8(a: u8) -> u8 { return a * 41; }
fn m45_u8(a: u8) -> u8 { return a * 45; }
fn m63_u8(a: u8) -> u8 { return a * 63; }
fn m65_u8(a: u8) -> u8 { return a * 65; }
fn m73_u8(a: u8) -> u8 { return a * 73; }
fn m81_u8(a: u8) -> u8 { return a * 81; }
fn m100_u8(a: u8) -> u8 { return a * 100; }
fn m127_u8(a: u8) -> u8 { return a * 127; }
fn m255_u8(a: u8) -> u8 { return a * 255; }
fn mn3_u8(a: u8) -> u8 { return a * 253; }
fn mn5_u8(a: u8) -> u8 { return a * 251; }
fn mn7_u8(a: u8) -> u8 { return a * 249; }
fn mn9_u8(a: u8) -> u8 { return a * 247; }
fn mn15_u8(a: u8) -> u8 { return a * 241; }
fn mn100_u8(a: u8) -> u8 { return a * 156; }
fn keep_u8(a: u8) -> u8 { let p = a * 11; return p ^ a; }
fn sum_u8(a: u8, b: u8) -> u8 { return a * 17 + b * 7; }
fn m2_i16(a: i16) -> i16 { return a * 2; }
fn m3_i16(a: i16) -> i16 { return a * 3; }
fn m6_i16(a: i16) -> i16 { return a * 6; }
fn m7_i16(a: i16) -> i16 { return a * 7; }
fn m9_i16(a: i16) -> i16 { return a * 9; }
fn m10_i16(a: i16) -> i16 { return a * 10; }
fn m11_i16(a: i16) -> i16 { return a * 11; }
fn m12_i16(a: i16) -> i16 { return a * 12; }
fn m13_i16(a: i16) -> i16 { return a * 13; }
fn m15_i16(a: i16) -> i16 { return a * 15; }
fn m17_i16(a: i16) -> i16 { return a * 17; }
fn m19_i16(a: i16) -> i16 { return a * 19; }
fn m21_i16(a: i16) -> i16 { return a * 21; }
fn m24_i16(a: i16) -> i16 { return a * 24; }
fn m25_i16(a: i16) -> i16 { return a * 25; }
fn m27_i16(a: i16) -> i16 { return a * 27; }
fn m31_i16(a: i16) -> i16 { return a * 31; }
fn m33_i16(a: i16) -> i16 { return a * 33; }
fn m37_i16(a: i16) -> i16 { return a * 37; }
fn m41_i16(a: i16) -> i16 { return a * 41; }
fn m45_i16(a: i16) -> i16 { return a * 45; }
fn m63_i16(a: i16) -> i16 { return a * 63; }
fn m65_i16(a: i16) -> i16 { return a * 65; }
fn m73_i16(a: i16) -> i16 { return a * 73; }
fn m81_i16(a: i16) -> i16 { return a * 81; }
fn m100_i16(a: i16) -> i16 { return a * 100; }
fn m127_i16(a: i16) -> i16 { return a * 127; }
fn m255_i16(a: i16) -> i16 { return a * 255; }
fn m257_i16(a: i16) -> i16 { return a * 257; }
fn mn3_i16(a: i16) -> i16 { return a * -3; }
fn mn5_i16(a: i16) -> i16 { return a * -5; }
fn mn7_i16(a: i16) -> i16 { return a * -7; }
fn mn9_i16(a: i16) -> i16 { return a * -9; }
fn mn15_i16(a: i16) -> i16 { return a * -15; }
fn mn100_i16(a: i16) -> i16 { return a * -100; }
fn keep_i16(a: i16) -> i16 { let p = a * 11; return p ^ a; }
fn sum_i16(a: i16, b: i16) -> i16 { return a * 17 + b * 7; }
fn m2_u32(a: u32) -> u32 { return a * 2; }
fn m3_u32(a: u32) -> u32 { return a * 3; }
fn m6_u32(a: u32) -> u32 { return a * 6; }
fn m7_u32(a: u32) -> u32 { return a * 7; }
fn m9_u32(a: u32) -> u32 { return a * 9; }
fn m10_u32(a: u32) -> u32 { return a * 10; }
fn m11_u32(a: u32) -> u32 { return a * 11; }
fn m12_u32(a: u32) -> u32 { return a * 12; }
fn m13_u32(a: u32) -> u32 { return a * 13; }
fn m15_u32(a: u32) -> u32 { return a * 15; }
fn m17_u32(a: u32) -> u32 { return a * 17; }
fn m19_u32(a: u32) -> u32 { return a * 19; }
fn m21_u32(a: u32) -> u32 { return a * 21; }
fn m24_u32(a: u32) -> u32 { return a * 24; }
fn m25_u32(a: u32) -> u32 { return a * 25; }
fn m27_u32(a: u32) -> u32 { return a * 27; }
fn m31_u32(a: u32) -> u32 { return a * 31; }
fn m33_u32(a: u32) -> u32 { return a * 33; }
fn m37_u32(a: u32) -> u32 { return a * 37; }
fn m41_u32(a: u32) -> u32 { return a * 41; }
fn m45_u32(a: u32) -> u32 { return a * 45; }
fn m63_u32(a: u32) -> u32 { return a * 63; }
fn m65_u32(a: u32) -> u32 { return a * 65; }
fn m73_u32(a: u32) -> u32 { return a * 73; }
fn m81_u32(a: u32) -> u32 { return a * 81; }
fn m100_u32(a: u32) -> u32 { return a * 100; }
fn m127_u32(a: u32) -> u32 { return a * 127; }
fn m255_u32(a: u32) -> u32 { return a * 255; }
fn m257_u32(a: u32) -> u32 { return a * 257; }
fn mn3_u32(a: u32) -> u32 { return a * 4294967293; }
fn mn5_u32(a: u32) -> u32 { return a * 4294967291; }
fn mn7_u32(a: u32) -> u32 { return a * 4294967289; }
fn mn9_u32(a: u32) -> u32 { return a * 4294967287; }
fn mn15_u32(a: u32) -> u32 { return a * 4294967281; }
fn mn100_u32(a: u32) -> u32 { return a * 4294967196; }
fn keep_u32(a: u32) -> u32 { let p = a * 11; return p ^ a; }
fn sum_u32(a: u32, b: u32) -> u32 { return a * 17 + b * 7; }
fn m2_i64(a: i64) -> i64 { return a * 2; }
fn m3_i64(a: i64) -> i64 { return a * 3; }
fn m6_i64(a: i64) -> i64 { return a * 6; }
fn m7_i64(a: i64) -> i64 { return a * 7; }
fn m9_i64(a: i64) -> i64 { return a * 9; }
fn m10_i64(a: i64) -> i64 { return a * 10; }
fn m11_i64(a: i64) -> i64 { return a * 11; }
fn m12_i64(a: i64) -> i64 { return a * 12; }
fn m13_i64(a: i64) -> i64 { return a * 13; }
fn m15_i64(a: i64) -> i64 { return a * 15; }
fn m17_i64(a: i64) -> i64 { return a * 17; }
fn m19_i64(a: i64) -> i64 { return a * 19; }
fn m21_i64(a: i64) -> i64 { return a * 21; }
fn m24_i64(a: i64) -> i64 { return a * 24; }
fn m25_i64(a: i64) -> i64 { return a * 25; }
fn m27_i64(a: i64) -> i64 { return a * 27; }
fn m31_i64(a: i64) -> i64 { return a * 31; }
fn m33_i64(a: i64) -> i64 { return a * 33; }
fn m37_i64(a: i64) -> i64 { return a * 37; }
fn m41_i64(a: i64) -> i64 { return a * 41; }
fn m45_i64(a: i64) -> i64 { return a * 45; }
fn m63_i64(a: i64) -> i64 { return a * 63; }
fn m65_i64(a: i64) -> i64 { return a * 65; }
fn m73_i64(a: i64) -> i64 { return a * 73; }
fn m81_i64(a: i64) -> i64 { return a * 81; }
fn m100_i64(a: i64) -> i64 { return a * 100; }
fn m127_i64(a: i64) -> i64 { return a * 127; }
fn m255_i64(a: i64) -> i64 { return a * 255; }
fn m257_i64(a: i64) -> i64 { return a * 257; }
fn mn3_i64(a: i64) -> i64 { return a * -3; }
fn mn5_i64(a: i64) -> i64 { return a * -5; }
fn mn7_i64(a: i64) -> i64 { return a * -7; }
fn mn9_i64(a: i64) -> i64 { return a * -9; }
fn mn15_i64(a: i64) -> i64 { return a * -15; }
fn mn100_i64(a: i64) -> i64 { return a * -100; }
fn keep_i64(a: i64) -> i64 { let p = a * 11; return p ^ a; }
fn sum_i64(a: i64, b: i64) -> i64 { return a * 17 + b * 7; }

var seed: u64 = 0x9B05688C2B3E6C1F;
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
        h8 = mix(h8, m2_u8(i as! u8));
        h8 = mix(h8, m3_u8(i as! u8));
        h8 = mix(h8, m6_u8(i as! u8));
        h8 = mix(h8, m7_u8(i as! u8));
        h8 = mix(h8, m9_u8(i as! u8));
        h8 = mix(h8, m10_u8(i as! u8));
        h8 = mix(h8, m11_u8(i as! u8));
        h8 = mix(h8, m12_u8(i as! u8));
        h8 = mix(h8, m13_u8(i as! u8));
        h8 = mix(h8, m15_u8(i as! u8));
        h8 = mix(h8, m17_u8(i as! u8));
        h8 = mix(h8, m19_u8(i as! u8));
        h8 = mix(h8, m21_u8(i as! u8));
        h8 = mix(h8, m24_u8(i as! u8));
        h8 = mix(h8, m25_u8(i as! u8));
        h8 = mix(h8, m27_u8(i as! u8));
        h8 = mix(h8, m31_u8(i as! u8));
        h8 = mix(h8, m33_u8(i as! u8));
        h8 = mix(h8, m37_u8(i as! u8));
        h8 = mix(h8, m41_u8(i as! u8));
        h8 = mix(h8, m45_u8(i as! u8));
        h8 = mix(h8, m63_u8(i as! u8));
        h8 = mix(h8, m65_u8(i as! u8));
        h8 = mix(h8, m73_u8(i as! u8));
        h8 = mix(h8, m81_u8(i as! u8));
        h8 = mix(h8, m100_u8(i as! u8));
        h8 = mix(h8, m127_u8(i as! u8));
        h8 = mix(h8, m255_u8(i as! u8));
        h8 = mix(h8, mn3_u8(i as! u8));
        h8 = mix(h8, mn5_u8(i as! u8));
        h8 = mix(h8, mn7_u8(i as! u8));
        h8 = mix(h8, mn9_u8(i as! u8));
        h8 = mix(h8, mn15_u8(i as! u8));
        h8 = mix(h8, mn100_u8(i as! u8));
        h8 = mix(h8, keep_u8(i as! u8));
        h8 = mix(h8, sum_u8(i as! u8, (i * 37) as! u8));
    }
    for i in 0..65536 {
        h16 = mix(h16, m2_i16(i as! i16) as! u64);
        h16 = mix(h16, m3_i16(i as! i16) as! u64);
        h16 = mix(h16, m6_i16(i as! i16) as! u64);
        h16 = mix(h16, m7_i16(i as! i16) as! u64);
        h16 = mix(h16, m9_i16(i as! i16) as! u64);
        h16 = mix(h16, m10_i16(i as! i16) as! u64);
        h16 = mix(h16, m11_i16(i as! i16) as! u64);
        h16 = mix(h16, m12_i16(i as! i16) as! u64);
        h16 = mix(h16, m13_i16(i as! i16) as! u64);
        h16 = mix(h16, m15_i16(i as! i16) as! u64);
        h16 = mix(h16, m17_i16(i as! i16) as! u64);
        h16 = mix(h16, m19_i16(i as! i16) as! u64);
        h16 = mix(h16, m21_i16(i as! i16) as! u64);
        h16 = mix(h16, m24_i16(i as! i16) as! u64);
        h16 = mix(h16, m25_i16(i as! i16) as! u64);
        h16 = mix(h16, m27_i16(i as! i16) as! u64);
        h16 = mix(h16, m31_i16(i as! i16) as! u64);
        h16 = mix(h16, m33_i16(i as! i16) as! u64);
        h16 = mix(h16, m37_i16(i as! i16) as! u64);
        h16 = mix(h16, m41_i16(i as! i16) as! u64);
        h16 = mix(h16, m45_i16(i as! i16) as! u64);
        h16 = mix(h16, m63_i16(i as! i16) as! u64);
        h16 = mix(h16, m65_i16(i as! i16) as! u64);
        h16 = mix(h16, m73_i16(i as! i16) as! u64);
        h16 = mix(h16, m81_i16(i as! i16) as! u64);
        h16 = mix(h16, m100_i16(i as! i16) as! u64);
        h16 = mix(h16, m127_i16(i as! i16) as! u64);
        h16 = mix(h16, m255_i16(i as! i16) as! u64);
        h16 = mix(h16, m257_i16(i as! i16) as! u64);
        h16 = mix(h16, mn3_i16(i as! i16) as! u64);
        h16 = mix(h16, mn5_i16(i as! i16) as! u64);
        h16 = mix(h16, mn7_i16(i as! i16) as! u64);
        h16 = mix(h16, mn9_i16(i as! i16) as! u64);
        h16 = mix(h16, mn15_i16(i as! i16) as! u64);
        h16 = mix(h16, mn100_i16(i as! i16) as! u64);
        h16 = mix(h16, keep_i16(i as! i16) as! u64);
        h16 = mix(h16, sum_i16(i as! i16, (i * 7919) as! i16) as! u64);
    }
    for k in 0..4000 {
        let r = next_random(); let q = next_random();
        h = mix(h, m2_u32(r as! u32));
        h = mix(h, m3_u32(r as! u32));
        h = mix(h, m6_u32(r as! u32));
        h = mix(h, m7_u32(r as! u32));
        h = mix(h, m9_u32(r as! u32));
        h = mix(h, m10_u32(r as! u32));
        h = mix(h, m11_u32(r as! u32));
        h = mix(h, m12_u32(r as! u32));
        h = mix(h, m13_u32(r as! u32));
        h = mix(h, m15_u32(r as! u32));
        h = mix(h, m17_u32(r as! u32));
        h = mix(h, m19_u32(r as! u32));
        h = mix(h, m21_u32(r as! u32));
        h = mix(h, m24_u32(r as! u32));
        h = mix(h, m25_u32(r as! u32));
        h = mix(h, m27_u32(r as! u32));
        h = mix(h, m31_u32(r as! u32));
        h = mix(h, m33_u32(r as! u32));
        h = mix(h, m37_u32(r as! u32));
        h = mix(h, m41_u32(r as! u32));
        h = mix(h, m45_u32(r as! u32));
        h = mix(h, m63_u32(r as! u32));
        h = mix(h, m65_u32(r as! u32));
        h = mix(h, m73_u32(r as! u32));
        h = mix(h, m81_u32(r as! u32));
        h = mix(h, m100_u32(r as! u32));
        h = mix(h, m127_u32(r as! u32));
        h = mix(h, m255_u32(r as! u32));
        h = mix(h, m257_u32(r as! u32));
        h = mix(h, mn3_u32(r as! u32));
        h = mix(h, mn5_u32(r as! u32));
        h = mix(h, mn7_u32(r as! u32));
        h = mix(h, mn9_u32(r as! u32));
        h = mix(h, mn15_u32(r as! u32));
        h = mix(h, mn100_u32(r as! u32));
        h = mix(h, keep_u32(r as! u32));
        h = mix(h, sum_u32(r as! u32, q as! u32));
        h = mix(h, m2_i64(r as! i64) as! u64);
        h = mix(h, m3_i64(r as! i64) as! u64);
        h = mix(h, m6_i64(r as! i64) as! u64);
        h = mix(h, m7_i64(r as! i64) as! u64);
        h = mix(h, m9_i64(r as! i64) as! u64);
        h = mix(h, m10_i64(r as! i64) as! u64);
        h = mix(h, m11_i64(r as! i64) as! u64);
        h = mix(h, m12_i64(r as! i64) as! u64);
        h = mix(h, m13_i64(r as! i64) as! u64);
        h = mix(h, m15_i64(r as! i64) as! u64);
        h = mix(h, m17_i64(r as! i64) as! u64);
        h = mix(h, m19_i64(r as! i64) as! u64);
        h = mix(h, m21_i64(r as! i64) as! u64);
        h = mix(h, m24_i64(r as! i64) as! u64);
        h = mix(h, m25_i64(r as! i64) as! u64);
        h = mix(h, m27_i64(r as! i64) as! u64);
        h = mix(h, m31_i64(r as! i64) as! u64);
        h = mix(h, m33_i64(r as! i64) as! u64);
        h = mix(h, m37_i64(r as! i64) as! u64);
        h = mix(h, m41_i64(r as! i64) as! u64);
        h = mix(h, m45_i64(r as! i64) as! u64);
        h = mix(h, m63_i64(r as! i64) as! u64);
        h = mix(h, m65_i64(r as! i64) as! u64);
        h = mix(h, m73_i64(r as! i64) as! u64);
        h = mix(h, m81_i64(r as! i64) as! u64);
        h = mix(h, m100_i64(r as! i64) as! u64);
        h = mix(h, m127_i64(r as! i64) as! u64);
        h = mix(h, m255_i64(r as! i64) as! u64);
        h = mix(h, m257_i64(r as! i64) as! u64);
        h = mix(h, mn3_i64(r as! i64) as! u64);
        h = mix(h, mn5_i64(r as! i64) as! u64);
        h = mix(h, mn7_i64(r as! i64) as! u64);
        h = mix(h, mn9_i64(r as! i64) as! u64);
        h = mix(h, mn15_i64(r as! i64) as! u64);
        h = mix(h, mn100_i64(r as! i64) as! u64);
        h = mix(h, keep_i64(r as! i64) as! u64);
        h = mix(h, sum_i64(r as! i64, q as! i64) as! u64);
    }
    print("8-bit ", h8, " 16-bit ", h16, " wide ", h);
}
