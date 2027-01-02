// B1 corpus: where the backend computes each value, the result in rax:
// rax wanted by a value while another still holds it, a constant loaded
// into rax and computed in, both operands of an operation that commutes
// read last there, a value that every later value reads, an argument
// returned as it is or narrowed, a fourth argument in rcx beside shifts
// that need cl, and many values live while the result's chain runs. main
// runs each over every 8-bit argument, or over random arguments, and
// prints a checksum.
// asm: busy chain_u32 big_mul rsub_u64 both_die every arg_out arg_narrow arg_wide
// asm: rcx_count rcx_value live_chain neg_last not_first const_out mix main
// asm: next_random

// rax wanted for the result while t, read by the result, is computed.
fn busy(a: u32, b: u32) -> u32 { let t = a * 3; let u = t + b; return (u ^ t) + t; }
fn chain_u32(a: u32, b: u32, c: u32) -> u32 { return ((a + b) * c) ^ (a - c); }
// A constant that no immediate holds, loaded where the product goes.
fn big_mul(a: u64, b: u64) -> u64 { return (a ^ b) * 0x9E3779B97F4A7C15; }
fn rsub_u64(a: u64) -> u64 { return 0x123456789 - a; }
// Both operands of the last + read last there.
fn both_die(a: i64, b: i64) -> i64 { let x = a * b; let y = a - b; return x + y; }
// One value every later value reads.
fn every(a: u16) -> u16 { let t = a + 1; let u = t * t; let v = u ^ t; return v - t; }
// Arguments returned as they are, narrowed and widened.
fn arg_out(a: u64, b: u64, c: u64) -> u64 { return c; }
fn arg_narrow(a: u64, b: u32) -> u8 { return b as! u8; }
fn arg_wide(a: u8, b: i16) -> i64 { return b; }
// The fourth argument arrives in rcx, which a shift needs.
fn rcx_count(a: u32, b: u32, c: u32, d: u32) -> u32 { return (a << d) + (b >> c) + d; }
fn rcx_value(a: u64, b: u64, c: u64, d: u64) -> u64 { return (d << a) ^ (c >> b) ^ d; }
// Many values live while the result's chain runs.
fn live_chain(a: u64, b: u64) -> u64 {
    let c = a * 3; let d = b * 5; let e = a ^ b; let f = c + d;
    return ((f * e) ^ (c - d)) + (e * f) - (a + b);
}
fn neg_last(a: i32, b: i32) -> i32 { return -(a * b + a); }
fn not_first(a: u8, b: u8) -> u8 { return ~a + b; }
fn const_out(a: u32) -> i16 { return -30000; }

var seed: u64 = 0x3C6EF372FE94F82B;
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
        for j in 0..256 {
            h8 = mix(h8, not_first(i as! u8, j as! u8));
            h8 = mix(h8, arg_wide(i as! u8, (i * 256 + j) as! i16) as! u64);
        }
        h8 = mix(h8, every((i * 251) as! u16));
    }
    print("8-bit ", h8, " ", const_out(7));
    var h: u64 = 0;
    for k in 0..20000 {
        let r = next_random(); let q = next_random(); let s = next_random();
        h = mix(h, busy(r as! u32, q as! u32)); h = mix(h, chain_u32(r as! u32, q as! u32, s as! u32)); h = mix(h, big_mul(r, q)); h = mix(h, rsub_u64(r));
        h = mix(h, both_die(r as! i64, q as! i64) as! u64); h = mix(h, every(r as! u16)); h = mix(h, arg_out(r, q, s)); h = mix(h, arg_narrow(r, q as! u32));
        h = mix(h, rcx_count(r as! u32, q as! u32, s as! u32, (r >> 40) as! u32)); h = mix(h, rcx_value(r, q, s, r ^ q)); h = mix(h, live_chain(r, q));
        h = mix(h, neg_last(r as! i32, q as! i32) as! u64);
    }
    print("random ", h);
}
