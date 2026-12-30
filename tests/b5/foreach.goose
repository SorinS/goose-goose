// B2.4 corpus: loops over memory. `for x in s` and `for x, i in s` over
// slices and fixed arrays (the slice's length read again at each turn, as
// goose-goose's C takes its view again; a slice the loop rebinds ends where
// the C's does), loops a constant trip count unrolls whole, and the bounds
// checks a loop's range makes redundant (0..s.len, 0..16 over an array of
// 16) against those it does not (0..n). main prints a checksum; difftest's
// (d) calls each with random buffers and lengths, and indices in and out of
// bounds (sum_first panics where n passes the length). The eligibility rule
// keeps a function with an unrolled loop in C without --all (unrolled,
// dot4, xor_fold: the C compilers unroll it too, and fold or vectorize it).
// asm: sum_slice weighted sum_array first_byte double_all sum_first hist
// asm: find shrink unrolled dot4 xor_fold count_le mix main

fn sum_slice(s: u32[:]) -> u64 { var t: u64 = 0; for x in s { t += x; } return t; }
fn weighted(s: u16[:]) -> u64 { var t: u64 = 0; for x, i in s { t += (x as u64) * ((i + 1) as! u64); } return t; }
fn sum_array(a: u32[32]&) -> u32 { var t: u32 = 0; for x in a { t = (t ^ x) * 3; } return t; }
fn first_byte(s: u8[:]) -> u8 { for x in s { if x != 0 { return x; } } return 0; }
fn double_all(s: u32[:]) { for i in 0..s.len { s[i] = s[i] * 2 + 1; } }
fn sum_first(s: u32[:], n: u8) -> u32 { var t: u32 = 0; for i in 0..n { t += s[i]; } return t; }
fn hist(s: u8[:], h: u32[16]&) { for b in s { h[b & 15] += 1; } }
fn find(s: u8[:], v: u8) -> i64 { for x, i in s { if x == v { return i; } } return -1; }
fn shrink(s: u8[:]) -> u32 {
    var t = s;
    var n: u32 = 0;
    for x in t { n = n * 7 + x; if t.len > 1 { t = t[1..]; } }
    return n;
}
fn unrolled(a: u32[4]&) -> u32 { var t: u32 = 0; for i in 0..4 { t ^= a[i] << (i * 3); } return t; }
fn dot4(a: u16[4]&, b: u16[4]&) -> u32 { var t: u32 = 0; for i in 0..4 { t += (a[i] as u32) * b[i]; } return t; }
fn xor_fold(a: u64[16]&) -> u64 { var t: u64 = 0; for i in 0..16 { t ^= a[i] >> i; } return t; }
fn count_le(s: i32[:], v: i32) -> u32 { var n: u32 = 0; for x in s { if x <= v { n += 1; } } return n; }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var words: u32[40] = [0; 40];
    var shorts: u16[40] = [0; 40];
    var bytes: u8[40] = [0; 40];
    var ints: i32[40] = [0; 40];
    var big: u64[16] = [0; 16];
    var arr: u32[32] = [0; 32];
    var h4: u32[16] = [0; 16];
    var q: u32[4] = [0; 4];
    var p: u16[4] = [0; 4];
    var seed: u64 = 0xa4093822299f31d0;
    var h: u64 = 0;
    for n in 0..400 {
        for i in 0..40 {
            seed = seed * 6364136223846793005 + 1442695040888963407;
            words[i] = (seed >> 23) as! u32; shorts[i] = (seed >> 41) as! u16; bytes[i] = ((seed >> 53) & 7) as! u8; ints[i] = (seed >> 19) as! i32;
            if i < 16 { big[i] = seed; }
            if i < 32 { arr[i] = (seed >> 11) as! u32; }
            if i < 4 { q[i] = (seed >> 7) as! u32; p[i] = (seed >> 3) as! u16; }
        }
        let k = ((seed >> 58) & 15) as i64;
        h = mix(h, sum_slice(words[k..])); h = mix(h, weighted(shorts[..k + 3])); h = mix(h, sum_array(arr));
        h = mix(h, first_byte(bytes[k..])); double_all(words[3..k + 9]); h = mix(h, sum_first(words, (k + 5) as! u8));
        hist(bytes, h4); h = mix(h, h4[3]); h = mix(h, find(bytes, 5) as! u64); h = mix(h, shrink(bytes[k..]));
        h = mix(h, unrolled(q)); h = mix(h, dot4(p, p)); h = mix(h, xor_fold(big)); h = mix(h, count_le(ints, (seed >> 33) as! i32));
    }
    print("foreach ", h);
}
