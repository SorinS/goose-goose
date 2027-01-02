// B2.2 corpus: / and %. Unsigned ones of every width in the function
// (div of 32 bits for 8, 16 and 32, of 64 for 64, after a test of the
// divisor that panics as the C's gg_udiv does), by a variable, by a
// constant, by a value known not to be 0 (no test then), the quotient and
// the remainder of one division, a division whose value nothing reads (it
// still panics on 0), /= and %=; signed ones through the runtime's gg_div
// and gg_mod: truncated quotients, remainders that are never negative
// (goose's %), the most negative value divided by -1 (for 8, 16 and 32
// bits it wraps; for 64 it panics: div_overflow.goose), and a division
// beside a call and a branch. main runs each over edges and random
// arguments (its divisors never 0: div_zero.goose panics) and prints a
// checksum.
// asm: udiv8 umod8 udiv16 umod16 udiv32 umod32 udiv64 umod64 by_const odd_div
// asm: both unused assign_div sdiv8 smod8 sdiv16 smod16 sdiv32 smod32 sdiv64 smod64
// asm: min_div branch_div helper call_div mix nonzero main next_random

fn udiv8(a: u8, b: u8) -> u8 { return a / b; }
fn umod8(a: u8, b: u8) -> u8 { return a % b; }
fn udiv16(a: u16, b: u16) -> u16 { return a / b; }
fn umod16(a: u16, b: u16) -> u16 { return a % b; }
fn udiv32(a: u32, b: u32) -> u32 { return a / b; }
fn umod32(a: u32, b: u32) -> u32 { return a % b; }
fn udiv64(a: u64, b: u64) -> u64 { return a / b; }
fn umod64(a: u64, b: u64) -> u64 { return a % b; }
fn by_const(a: u32) -> u32 { return a / 10 + a % 16; }
fn odd_div(a: u64, b: u64) -> u64 { return a / (b | 1); }
fn both(a: u32, b: u32) -> u32 { let q = a / b; let r = a % b; return q * 3 + r; }
fn unused(a: u32, b: u32) -> u32 { let q = a / b; return a + 1; }
fn assign_div(a: u32, b: u32) -> u32 { var x = a; x /= b; x %= b; return x + a; }
fn sdiv8(a: i8, b: i8) -> i8 { return a / b; }
fn smod8(a: i8, b: i8) -> i8 { return a % b; }
fn sdiv16(a: i16, b: i16) -> i16 { return a / b; }
fn smod16(a: i16, b: i16) -> i16 { return a % b; }
fn sdiv32(a: i32, b: i32) -> i32 { return a / b; }
fn smod32(a: i32, b: i32) -> i32 { return a % b; }
fn sdiv64(a: i64, b: i64) -> i64 { return a / b; }
fn smod64(a: i64, b: i64) -> i64 { return a % b; }
// The most negative 32-bit value divided by -1: 2^31, wrapped.
fn min_div(a: u32) -> i32 { let m = (a | 0x80000000) & 0x80000000; return (m as! i32) / -1; }
fn branch_div(a: u32, b: u32) -> u32 { if a > b { return a / b; } return b % a; }
fn helper(x: u32) -> u32 { return x * 7 + 1; }
fn call_div(a: u32, b: u32) -> u32 { return helper(a / b) % b; }

var seed: u64 = 0x94D049BB133111EB;
fn next_random() -> u64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }
fn nonzero(v: u64) -> u64 { if v & 0xff == 0 { return v | 1; } return v; }

fn main() {
    var h: u64 = 0;
    let edges: u64[10] = [1, 2, 3, 7, 0x7f, 0x80, 0xff, 0x7fffffff, 0x80000000, 0xffffffffffffffff];
    for e in edges {
        for g in edges {
            let f = nonzero(g);
            let x = e as! u32; let y = f as! u32;
            h = mix(h, udiv8(x as! u8, y as! u8) as u64); h = mix(h, umod8(x as! u8, y as! u8) as u64);
            h = mix(h, udiv16(x as! u16, y as! u16) as u64); h = mix(h, umod16(x as! u16, y as! u16) as u64);
            h = mix(h, udiv32(x, y) as u64); h = mix(h, umod32(x, y) as u64);
            h = mix(h, udiv64(e, f)); h = mix(h, umod64(e, f)); h = mix(h, by_const(x) as u64); h = mix(h, odd_div(e, f));
            h = mix(h, both(x, y) as u64); h = mix(h, unused(x, y) as u64); h = mix(h, assign_div(x, y) as u64);
            h = mix(h, sdiv8(x as! i8, y as! i8) as! u64); h = mix(h, smod8(x as! i8, y as! i8) as! u64);
            h = mix(h, sdiv16(x as! i16, y as! i16) as! u64); h = mix(h, smod16(x as! i16, y as! i16) as! u64);
            h = mix(h, sdiv32(x as! i32, y as! i32) as! u64); h = mix(h, smod32(x as! i32, y as! i32) as! u64);
            h = mix(h, smod64(e as! i64, f as! i64) as! u64); h = mix(h, min_div(x) as! u64);
            h = mix(h, branch_div(x, y) as u64); h = mix(h, call_div(x, y) as u64);
            if e != 0x8000000000000000 || f != 0xffffffffffffffff { h = mix(h, sdiv64(e as! i64, f as! i64) as! u64); }
        }
    }
    for k in 0..20000 {
        let e = next_random(); let f = nonzero(next_random());
        let x = e as! u32; let y = f as! u32;
        h = mix(h, udiv8(x as! u8, y as! u8) as u64); h = mix(h, umod8(x as! u8, y as! u8) as u64);
        h = mix(h, udiv16(x as! u16, y as! u16) as u64); h = mix(h, umod16(x as! u16, y as! u16) as u64);
        h = mix(h, udiv32(x, y) as u64); h = mix(h, umod32(x, y) as u64);
        h = mix(h, udiv64(e, f)); h = mix(h, umod64(e, f)); h = mix(h, by_const(x) as u64); h = mix(h, odd_div(e, f));
        h = mix(h, both(x, y) as u64); h = mix(h, unused(x, y) as u64); h = mix(h, assign_div(x, y) as u64);
        h = mix(h, sdiv8(x as! i8, y as! i8) as! u64); h = mix(h, smod8(x as! i8, y as! i8) as! u64);
        h = mix(h, sdiv16(x as! i16, y as! i16) as! u64); h = mix(h, smod16(x as! i16, y as! i16) as! u64);
        h = mix(h, sdiv32(x as! i32, y as! i32) as! u64); h = mix(h, smod32(x as! i32, y as! i32) as! u64);
        h = mix(h, sdiv64(e as! i64, f as! i64) as! u64); h = mix(h, smod64(e as! i64, f as! i64) as! u64);
        h = mix(h, min_div(x) as! u64); h = mix(h, branch_div(x, y) as u64); h = mix(h, call_div(x, y) as u64);
    }
    print("divide ", h);
}
