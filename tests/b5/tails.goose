// B2.4 corpus: tail calls. A function that returns a call of itself jumps
// back to the start of its body, a loop (gcd, count_bits, walk over a
// slice); one that returns a call of another function the C does not inline
// (a recursive one) leaves through the epilogue and a jump to it, which
// returns to the caller (even_odd's pair, mutually recursive; via, of a
// 64-bit result; flag_of, a boolean). A 32-bit result is no tail call (a C
// callee need not leave it zero-extended), nor is a call with arguments on
// the stack. The C compilers make such recursion (a tail call, or one
// under + * & | ^) a loop and inline it, so the eligibility rule keeps
// parity, via, flag_of, wide32 and ten in C without --all (the gate timed
// them 1.07 to 2.06 times the C's code). main prints a checksum.
// asm: gcd count_bits walk is_even is_odd parity via deep flag_of flag
// asm: wide32 half ten tenth mix main

recursive fn gcd(a: u64, b: u64) -> u64 { if b == 0 { return a; } return gcd(b, a % b); }
recursive fn count_bits(x: u32, n: u8) -> u8 { if x == 0 { return n; } return count_bits(x & (x - 1), n + 1); }
recursive fn walk(s: u8[:], i: i64, h: u64) -> u64 {
    if i >= s.len { return h; }
    return walk(s, i + 1, h * 31 + s[i]);
}
recursive fn is_even(n: u8) -> bool { if n == 0 { return true; } return is_odd(n - 1); }
recursive fn is_odd(n: u8) -> bool { if n == 0 { return false; } return is_even(n - 1); }
fn parity(n: u64) -> bool { return is_even((n & 63) as! u8); }
recursive fn deep(x: u64, n: u8) -> u64 { if n == 0 { return x; } return deep(x * 3 + 1, n - 1) ^ x; }
fn via(x: u64) -> u64 { return deep(x, (x & 7) as! u8); }
recursive fn flag(x: u32, n: u8) -> bool { if n == 0 { return x & 1 == 1; } return flag(x >> 1, n - 1); }
fn flag_of(x: u32) -> bool { return flag(x, (x & 15) as! u8); }
recursive fn half(x: u32, n: u8) -> u32 { if n == 0 { return x; } return half(x >> 1, n - 1) + 1; }
fn wide32(x: u32) -> u32 { return half(x, (x & 7) as! u8); }
recursive fn tenth(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, n: u8) -> u64 {
    if n == 0 { return a + b + c + d + e + f + g; }
    return tenth(b, c, d, e, f, g, a, n - 1) ^ (n as u64);
}
fn ten(x: u64) -> u64 { return tenth(x, x + 1, x + 2, x + 3, x + 4, x + 5, x + 6, (x & 3) as! u8); }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var bytes: u8[20] = [0; 20];
    var seed: u64 = 0x082efa98ec4e6c89;
    for i in 0..20 { seed = seed * 6364136223846793005 + 1442695040888963407; bytes[i] = (seed >> 40) as! u8; }
    var h: u64 = 0;
    for n in 0..3000 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        let a = seed >> 20; let b = (seed >> 3) | 1;
        h = mix(h, gcd(a & 0xffff, b & 0xfff)); h = mix(h, count_bits((seed >> 11) as! u32, 0));
        h = mix(h, walk(bytes, ((seed >> 50) & 15) as i64, 7)); if parity(seed) { h = mix(h, 1); }
        h = mix(h, via(seed)); if flag_of((seed >> 9) as! u32) { h = mix(h, 2); }
        h = mix(h, wide32((seed >> 13) as! u32)); h = mix(h, ten(seed));
    }
    print("tails ", h);
}
