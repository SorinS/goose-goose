// B2.3 corpus: loops over arrays and slices, which the eligibility rule
// keeps in C (the C compilers vectorize, unroll or drop the bounds checks of
// most; --all takes them for difftest and for the gate's report). A sum, a
// search, a copy, a dot product, a reversal in place, a running maximum, a
// fill, and a byte histogram (stores at indices the data gives).
// asm: sum32 find_byte copy_into dot16 reverse8 max_i32 fill64 histogram
// asm: count_zero mix main

fn sum32(s: const u32[:]) -> u32 { var t: u32 = 0; for i in 0..s.len { t += s[i]; } return t; }
fn find_byte(s: const u8[:], c: u8) -> i64 { for i in 0..s.len { if s[i] == c { return i; } } return -1; }
fn copy_into(d: u32[:], s: const u32[:]) -> i64 {
    var n = d.len;
    if s.len < n { n = s.len; }
    for i in 0..n { d[i] = s[i]; }
    return n;
}
fn dot16(a: const u16[:], b: const u16[:]) -> u64 {
    var t: u64 = 0;
    var n = a.len;
    if b.len < n { n = b.len; }
    for i in 0..n { t += (a[i] as u64) * (b[i] as u64); }
    return t;
}
fn reverse8(a: u8[32]&) { for i in 0..16 { let t = a[i]; a[i] = a[31 - i]; a[31 - i] = t; } }
fn max_i32(s: const i32[:]) -> i32 { var m: i32 = -2147483648; for i in 0..s.len { if s[i] > m { m = s[i]; } } return m; }
fn fill64(a: u64[8]&, v: u64) { for i in 0..8 { a[i] = v + (i as! u64); } }
fn histogram(h: u32[16]&, s: const u8[:]) { for i in 0..s.len { h[s[i] & 15] += 1; } }
fn count_zero(s: const u8[:]) -> u32 { var n: u32 = 0; var i = 0; while i < s.len { if s[i] == 0 { n += 1; } i += 1; } return n; }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var b8: u8[64] = [0; 64];
    var b16: u16[64] = [0; 64];
    var c16: u16[64] = [0; 64];
    var b32: u32[64] = [0; 64];
    var d32: u32[64] = [0; 64];
    var bi32: i32[64] = [0; 64];
    var r: u8[32] = [0; 32];
    var f: u64[8] = [0; 8];
    var hist: u32[16] = [0; 16];
    var seed: u64 = 0x13198a2e03707344;
    for i in 0..64 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        b8[i] = (seed >> 40) as! u8; b16[i] = (seed >> 23) as! u16; c16[i] = (seed >> 7) as! u16;
        b32[i] = (seed >> 17) as! u32; bi32[i] = (seed >> 3) as! i32;
        if i < 32 { r[i] = (seed >> 50) as! u8; }
    }
    var h: u64 = 0;
    for k in 0..64 {
        let n = k as i64;
        h = mix(h, sum32(b32[..n]) as u64);
        h = mix(h, find_byte(b8[..n], (k * 7) as! u8) as! u64);
        h = mix(h, copy_into(d32[..n], b32[(64 - n)..]) as! u64);
        h = mix(h, dot16(b16[..n], c16[(n / 2)..]));
        h = mix(h, max_i32(bi32[..n]) as! u64);
        h = mix(h, count_zero(b8[..n]) as u64);
        histogram(hist, b8[..n]);
        reverse8(r); fill64(f, h);
        h = mix(h, r[k % 32] as u64); h = mix(h, f[k % 8]);
    }
    for i in 0..16 { h = mix(h, hist[i] as u64); }
    for i in 0..64 { h = mix(h, d32[i] as u64); }
    print("memloops ", h);
}
