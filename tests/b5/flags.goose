// B2.4 corpus: a sum or difference of 32 or 64 bits compared with 0 for ==
// or != reads the ZF its add or sub left, no test between. And the cases
// that must test: a sum of 8 or 16 bits (computed in 32 bits, whose flags
// are not the type's: 255 + 1), a shift (whose flags a count of 0 leaves
// as they were), a product by 3 (lea, no flags), a sum lea computes into
// another register, a comparison other than == and != (add's OF is not a
// test's). main makes each sum 0 every few calls and prints a checksum;
// difftest's (d) calls each with random arguments and edge values (0, 1,
// all ones, the sign bit), some of which make the sums 0.
// asm: sum_zero diff_nonzero dec_zero signed_sum narrow_sum wide16 shifted
// asm: sar_nz tripled lea_sum sum_neg sum_select mix bit main

fn sum_zero(a: u32, b: u32) -> u32 { let s = a + b; if s == 0 { return 7; } return s; }
fn diff_nonzero(a: u64, b: u64) -> bool { return a - b != 0; }
fn dec_zero(x: u32) -> bool { return x - 1 == 0; }
fn signed_sum(a: i32, b: i32) -> bool { return a + b == 0; }
fn narrow_sum(a: u8, b: u8) -> u32 { let s = a + b; if s == 0 { return 1; } return 2; }
fn wide16(a: u16, b: u16) -> bool { return a + b == 0; }
fn shifted(x: u32, n: u32) -> bool { let y = x + 1; return (y << (n & 31)) == 0; }
fn sar_nz(x: i64, n: u64) -> bool { let y = x - 3; return (y >> (n & 63)) != 0; }
fn tripled(x: u32) -> bool { return x * 3 == 0; }
fn lea_sum(a: u64, b: u64) -> u64 { let s = a + b; if s == 0 { return a; } return s ^ a ^ b; }
fn sum_neg(a: i32, b: i32) -> bool { return a + b < 0; }
fn sum_select(a: u64, b: u64, c: u64) -> u64 { let s = a - b; if s != 0 { return c; } return s + 9; }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }
fn bit(c: bool) -> u64 { if c { return 1; } return 0; }

fn main() {
    var seed: u64 = 0x6a09e667f3bcc908;
    var h: u64 = 0;
    for n in 0..3000 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        let a = (seed >> 20) as! u32; let b = if n % 3 == 0 { 0 - a } else { (seed >> 7) as! u32 };
        let c = seed >> 5; let d = if n % 4 == 0 { c } else { seed };
        h = mix(h, sum_zero(a, b)); h = mix(h, bit(diff_nonzero(c, d))); h = mix(h, bit(dec_zero(a & 3)));
        h = mix(h, bit(signed_sum(a as! i32, b as! i32))); h = mix(h, narrow_sum(a as! u8, b as! u8)); h = mix(h, bit(wide16(a as! u16, b as! u16)));
        h = mix(h, bit(shifted(a | 0xffffff00, b))); h = mix(h, bit(sar_nz((d as! i64) & 7, c))); h = mix(h, bit(tripled(a & 0x80000001)));
        h = mix(h, lea_sum(c, 0 - d)); h = mix(h, bit(sum_neg(a as! i32, b as! i32))); h = mix(h, sum_select(c, d, seed));
    }
    print("flags ", h);
}
