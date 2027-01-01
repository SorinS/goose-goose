// B1 corpus: the shapes the backend computes with lea, at every width: a
// sum into a register that is neither operand's (both still read, or the
// result's rax), a sum with a constant (positive, negative, at the edges
// of lea's signed 32-bit displacement and past them), products by 3, 5
// and 9, a value shifted left by 1, 2 or 3 into another register, and a
// sum with a value shifted left by 1, 2 or 3 that lea computes as its
// index (read once, with another value or a constant beside it, and read
// twice, which lea does not take). 8- and 16-bit values summed in 32 bits
// with whatever is above them, then converted. main runs the 8-bit
// functions over every pair of arguments and the rest over random ones,
// and prints a checksum of each group.
// asm: sum_u8 sum_i16 sum_u32 sum_i64 keep_u32 keep_i64 addc_u32 addc_i64 subc_i8 subc_u16
// asm: disp_lo disp_hi disp_past32 disp_neg32 mul3_u8 mul5_i16 mul9_u32 mul3_i64 mul5_keep mul9_keep
// asm: dbl_u32 quad_i64 oct_u16 dbl_keep idx1_u32 idx2_i64 idx3_u8 idx2_i16
// asm: idxc_u32 idxc1_i64 idx_twice widen_u8 widen_i16 mix main next_random

// Sums into rax, and into another register while both are read later.
fn sum_u8(a: u8, b: u8) -> u8 { return a + b; }
fn sum_i16(a: i16, b: i16) -> i16 { return a + b; }
fn sum_u32(a: u32, b: u32) -> u32 { return a + b; }
fn sum_i64(a: i64, b: i64) -> i64 { return a + b; }
fn keep_u32(a: u32, b: u32) -> u32 { let s = a + b; return s ^ a ^ b * 3; }
fn keep_i64(a: i64, b: i64) -> i64 { let s = a + b; return (s * a) - b; }
// Sums with constants: lea's displacement, and past it.
fn addc_u32(a: u32) -> u32 { let s = a + 7; return s * a; }
fn addc_i64(a: i64) -> i64 { let s = a + 100000; return s ^ a; }
fn subc_i8(a: i8) -> i8 { let s = a - 3; return s * a; }
fn subc_u16(a: u16) -> u16 { return a - 1; }
fn disp_lo(a: i64) -> i64 { let s = a - 2147483648; return s ^ a; }
fn disp_hi(a: i64) -> i64 { let s = a + 2147483647; return s ^ a; }
fn disp_past32(a: i64) -> i64 { let s = a + 2147483648; return s ^ a; }
fn disp_neg32(a: u32) -> u32 { let s = a + 4294967280; return s ^ a; }
// Products by 3, 5 and 9, into rax and while the operand is read later.
fn mul3_u8(a: u8) -> u8 { return a * 3; }
fn mul5_i16(a: i16) -> i16 { return a * 5; }
fn mul9_u32(a: u32) -> u32 { return a * 9; }
fn mul3_i64(a: i64) -> i64 { return a * 3; }
fn mul5_keep(a: u32) -> u32 { let p = a * 5; return p ^ a; }
fn mul9_keep(a: i64, b: i64) -> i64 { let p = a * 9; return p + a * b; }
// Values shifted left by 1, 2 and 3 into another register.
fn dbl_u32(a: u32) -> u32 { return a << 1; }
fn quad_i64(a: i64) -> i64 { return a * 4; }
fn oct_u16(a: u16) -> u16 { return a << 3; }
fn dbl_keep(a: u64) -> u64 { let d = a << 1; return d ^ a; }
// Sums with a value shifted left, which lea computes as its index.
fn idx1_u32(a: u32, b: u32) -> u32 { return a + (b << 1); }
fn idx2_i64(a: i64, b: i64) -> i64 { return a + b * 4; }
fn idx3_u8(a: u8, b: u8) -> u8 { return (a << 3) + b; }
fn idx2_i16(a: i16, b: i16) -> i16 { let s = a + (b << 2); return s ^ b; }
fn idxc_u32(a: u32) -> u32 { return (a << 2) + 5; }
fn idxc1_i64(a: i64) -> i64 { return (a << 1) + 5; }
fn idx_twice(a: u32, b: u32) -> u32 { let t = b << 2; return (a + t) ^ t; }
// 8- and 16-bit sums with whatever is above them, converted.
fn widen_u8(a: u8, b: u8) -> u32 { let s = a + b * 2; return s; }
fn widen_i16(a: i16, b: i16) -> i64 { let s = a + 9 * b; return s; }

var seed: u64 = 0x6A09E667F3BCC908;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h8: u64 = 0;
    for i in 0..256 {
        let u = i as! u8; let s = i as! i8;
        h8 = mix(h8, subc_i8(s) as! u64); h8 = mix(h8, mul3_u8(u));
        for j in 0..256 {
            let v = j as! u8;
            h8 = mix(h8, sum_u8(u, v)); h8 = mix(h8, idx3_u8(u, v)); h8 = mix(h8, widen_u8(u, v));
        }
    }
    print("8-bit ", h8);
    var h16: u64 = 0;
    for i in 0..65536 {
        let u = i as! u16; let s = i as! i16;
        h16 = mix(h16, subc_u16(u)); h16 = mix(h16, mul5_i16(s) as! u64); h16 = mix(h16, oct_u16(u));
        h16 = mix(h16, sum_i16(s, (i * 7919) as! i16) as! u64); h16 = mix(h16, idx2_i16(s, (i * 31) as! i16) as! u64); h16 = mix(h16, widen_i16(s, (i ^ 0x5555) as! i16) as! u64);
    }
    print("16-bit ", h16);
    var h: u64 = 0;
    let edges: u64[8] = [0, 1, 0x7fffffff, 0x80000000, 0xffffffff, 0x7fffffffffffffff, 0x8000000000000000, 0xffffffffffffffff];
    for e in edges {
        h = mix(h, disp_lo(e as! i64) as! u64); h = mix(h, disp_hi(e as! i64) as! u64); h = mix(h, disp_past32(e as! i64) as! u64); h = mix(h, disp_neg32(e as! u32));
        h = mix(h, addc_i64(e as! i64) as! u64); h = mix(h, idxc1_i64(e as! i64) as! u64);
    }
    for k in 0..20000 {
        let r = next_random(); let q = next_random();
        h = mix(h, sum_u32(r as! u32, q as! u32)); h = mix(h, sum_i64(r as! i64, q as! i64) as! u64); h = mix(h, keep_u32(r as! u32, q as! u32)); h = mix(h, keep_i64(r as! i64, q as! i64) as! u64);
        h = mix(h, addc_u32(r as! u32)); h = mix(h, addc_i64(r as! i64) as! u64); h = mix(h, disp_lo(r as! i64) as! u64); h = mix(h, disp_hi(r as! i64) as! u64);
        h = mix(h, disp_past32(r as! i64) as! u64); h = mix(h, disp_neg32(r as! u32)); h = mix(h, mul9_u32(r as! u32)); h = mix(h, mul3_i64(r as! i64) as! u64);
        h = mix(h, mul5_keep(r as! u32)); h = mix(h, mul9_keep(r as! i64, q as! i64) as! u64); h = mix(h, dbl_u32(r as! u32)); h = mix(h, quad_i64(r as! i64) as! u64);
        h = mix(h, dbl_keep(r)); h = mix(h, idx1_u32(r as! u32, q as! u32)); h = mix(h, idx2_i64(r as! i64, q as! i64) as! u64); h = mix(h, idxc_u32(r as! u32));
        h = mix(h, idxc1_i64(r as! i64) as! u64); h = mix(h, idx_twice(r as! u32, q as! u32));
    }
    print("wide ", h);
}
