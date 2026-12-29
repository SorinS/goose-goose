// B1 corpus: variable shift counts in cl. One count read by shifts of
// several widths, whose masks differ (an 8-bit shift's count masked to 3
// bits, a 32-bit one's left to x86's 5): cl is masked again where it can
// be and loaded again where it cannot. A count w - n, 0 - n or 2w - n
// beside n, which cl holds negated; the fourth argument arriving in cl;
// two counts taking turns; counts of every type, negative ones too. main
// runs each over every 8-bit value and count, or over random arguments,
// and prints a checksum.
// asm: mask_down mask_up neg_after neg_masked neg_wide arrives turns types same_rotate
// asm: rcx_masked rcx_negated rcx_shifted rcx_plus mix

// The same count for an 8-bit, a 16-bit and a 32-bit shift, in both orders.
fn mask_down(a: u32, n: u8) -> u32 { let x = a << n; let y = (a as! u16) >> n; let z = (a as! u8) >> n; return x ^ y ^ z; }
fn mask_up(a: u32, n: u8) -> u32 { let z = (a as! u8) << n; let y = (a as! u16) << n; let x = a >> n; return x ^ y ^ z; }
// n, then w - n.
fn neg_after(a: u32, n: u32) -> u32 { return (a >> n) + ((a as i64) << (64 - n)) as! u32; }
fn neg_masked(a: i8, n: u8) -> i8 { return (a >> n) ^ (a << (8 - n)); }
fn neg_wide(a: u64, n: i32) -> u64 { return (a >> n) - (a << (0 - n)) + (a << (128 - n)); }
// The fourth argument, in cl as it arrives, kept there while it serves as
// the count: masked for an 8-bit shift and then read whole, negated at its
// last read and before it, shifted itself, and n + 1 beside n.
fn rcx_masked(a: u32, b: u8, c: u32, n: u32) -> u32 { return (b << n) ^ (a >> n) ^ (c << n) ^ n; }
fn rcx_negated(a: u64, b: u64, c: u64, n: u32) -> u64 { return (a >> n) ^ (b << (64 - n)) ^ (c >> n); }
fn rcx_shifted(a: u32, b: u32, c: u32, n: u32) -> u32 { return (n << a) + (b >> n) + (n << c); }
fn rcx_plus(a: u16, b: u16, c: u16, n: u8) -> u16 { return (a << n) ^ (b >> (n + 1)) ^ (c << (n + 2)) ^ (a >> n); }
// The fourth argument, in cl as it arrives.
fn arrives(a: u64, b: u64, c: u64, n: u64) -> u64 { return (a << n) ^ (b >> n) ^ (c << (n + 1)); }
// Two counts taking turns.
fn turns(a: u32, m: u32, n: u32) -> u32 { return (a << m) ^ (a >> n) ^ (a << n) ^ (a >> m); }
// Counts of every type.
fn types(a: u16, b: i8, c: u64, d: i64) -> u16 { return (a << b) ^ (a >> c) ^ (a << d); }
// A rotate and a shift by the same count.
fn same_rotate(a: u32, n: u32) -> u32 { let r = (a << n) | (a >> (32 - n)); return r ^ (a >> n); }

var seed: u64 = 0x510E527FADE682D1;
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
        for c in 0..256 {
            let a = (i * 0x01010101) as! u32;
            h8 = mix(h8, mask_down(a, c as! u8)); h8 = mix(h8, mask_up(a, c as! u8)); h8 = mix(h8, neg_after(a, c as! u32));
            h8 = mix(h8, neg_masked(i as! i8, c as! u8) as! u64); h8 = mix(h8, same_rotate(a, c as! u32));
        }
    }
    print("8-bit ", h8);
    var h: u64 = 0;
    for k in 0..20000 {
        let r = next_random(); let q = next_random();
        h = mix(h, neg_wide(r, q as! i32)); h = mix(h, arrives(r, q, r ^ q, q >> 3)); h = mix(h, turns(r as! u32, q as! u32, (q >> 32) as! u32));
        h = mix(h, types(r as! u16, q as! i8, q >> 8, (q >> 16) as! i64));
        h = mix(h, rcx_masked(r as! u32, q as! u8, (r >> 32) as! u32, (q >> 40) as! u32)); h = mix(h, rcx_negated(r, q, r ^ q, (q >> 50) as! u32));
        h = mix(h, rcx_shifted(r as! u32, q as! u32, (r >> 32) as! u32, (q >> 32) as! u32)); h = mix(h, rcx_plus(r as! u16, q as! u16, (r >> 16) as! u16, (q >> 56) as! u8));
    }
    print("random ", h);
}
