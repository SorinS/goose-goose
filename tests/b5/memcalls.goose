// B2.4 corpus: calls with memory arguments and results, as goose-goose's C
// makes them and SysV places them. References and slices handed to callees
// that stay calls (recursive ones, which the C calls too); structs by value
// of the INTEGER class (in registers) and of the MEMORY class (their bytes
// on the stack, a field across two eightbytes among them); struct results of
// both classes (rax and rdx, or an area of the caller's frame whose address
// goes in rdi); more eightbytes than registers, the rest on the stack. main
// runs each over many arguments and prints a checksum; difftest's (d) calls
// each with random arguments and buffers.
// asm: rsum rfill sums fills pair_of quad_of wide_of mixed_of use_pair
// asm: use_quad use_wide use_mixed by_wide by_mixed by_pair pass_wide
// asm: pass_mixed pass_pair three_slices many_slices relay mix main

struct Pair { lo: u32, hi: u32 }
struct Quad { w: u16, x: u16, y: u32, z: u64 }
struct Wide { p: u64, q: u64, r: u64 }
struct Mixed { a: u8, b: u32, c: u16, d: i8 }

// Recursive: a slice and a reference handed on. The C compilers make
// their recursion a loop and inline it, so the eligibility rule keeps sums
// and fills in C without --all (the gate timed them 1.2 to 2.2 times the
// C's code with the recursion a call).
recursive fn rsum(s: u32[:], n: i64) -> u64 {
    if n <= 0 || n > s.len { return 0; }
    return (s[n - 1] as u64) + rsum(s, n - 1);
}
recursive fn rfill(a: u32[8]&, i: i64, v: u32) {
    if i < 0 || i >= 8 { return; }
    a[i] = v;
    rfill(a, i + 1, v * 3 + 1);
}
fn sums(s: u32[:], k: i64) -> u64 { return rsum(s, k & 15) + rsum(s[1..], (k >> 4) & 7); }
fn fills(a: u32[8]&, v: u32) -> u32 { rfill(a, (v & 3) as i64, v); return a[7] ^ a[0]; }
// Struct results: the INTEGER class in rax (and rdx), the MEMORY class
// through the caller's area.
fn pair_of(a: u32, b: u32) -> Pair { return Pair { lo: a ^ b, hi: a + b }; }
fn quad_of(a: u64) -> Quad { return Quad { w: a as! u16, x: (a >> 16) as! u16, y: (a >> 32) as! u32, z: a * 3 }; }
fn wide_of(a: u64) -> Wide { return Wide { p: a, q: a * 5, r: a ^ 0x5555 }; }
fn mixed_of(a: u32) -> Mixed { return Mixed { a: a as! u8, b: a * 7, c: (a >> 8) as! u16, d: -(a as! i8) }; }
fn use_pair(a: u32, b: u32) -> u32 { let p = pair_of(a, b); return p.lo * 3 + p.hi; }
fn use_quad(a: u64) -> u64 { let q = quad_of(a); return (q.w as u64) + (q.x as u64) * 7 + (q.y as u64) + q.z; }
fn use_wide(a: u64) -> u64 { let w = wide_of(a); return w.p + w.q * 3 + w.r; }
fn use_mixed(a: u32) -> i64 { let m = mixed_of(a); return (m.a as i64) + (m.b as i64) - (m.c as i64) + (m.d as i64); }
// Structs by value: the MEMORY class on the stack, the INTEGER class in
// registers.
fn by_wide(w: Wide, k: u64) -> u64 { return w.p * k + w.q - w.r; }
fn by_mixed(m: Mixed, k: u32) -> u32 { return (m.a as u32) + m.b * k + (m.c as u32) + ((m.d as i32) as! u32); }
fn by_pair(p: Pair, k: u32) -> u32 { return p.lo * k + p.hi; }
fn pass_wide(a: u64, b: u64) -> u64 { return by_wide(Wide { p: a, q: b, r: a ^ b }, 7) + by_wide(wide_of(b), a); }
fn pass_mixed(a: u32) -> u32 { return by_mixed(Mixed { a: a as! u8, b: a ^ 0x1234, c: 77, d: -5 }, a) + by_mixed(mixed_of(a), 3); }
fn pass_pair(a: u32, b: u32) -> u32 { return by_pair(Pair { lo: a, hi: b }, 9) ^ by_pair(pair_of(b, a), a); }
// Three slices take six registers: the rest, and the stack base, on the
// stack.
recursive fn three_slices(s: u8[:], t: u8[:], u: u8[:], k: u32) -> u32 {
    if k == 0 || s.len == 0 || t.len == 0 || u.len == 0 { return k; }
    return (s[0] as u32) + (t[t.len - 1] as u32) * 3 + (u[u.len >> 1] as u32) + three_slices(s[1..], t, u[1..], k - 1);
}
fn many_slices(s: u8[:], k: u32) -> u32 {
    if s.len < 4 { return 0; }
    return three_slices(s, s[1..], s[2..], k & 7);
}
// A struct result handed straight on.
fn relay(a: u32, b: u32) -> u32 { return use_pair(a, b) + by_pair(pair_of(a, b), b); }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var words: u32[16] = [0; 16];
    var bytes: u8[24] = [0; 24];
    var cells: u32[8] = [0; 8];
    var seed: u64 = 0x243f6a8885a308d3;
    for i in 0..16 { seed = seed * 6364136223846793005 + 1442695040888963407; words[i] = (seed >> 29) as! u32; }
    for i in 0..24 { seed = seed * 6364136223846793005 + 1442695040888963407; bytes[i] = (seed >> 37) as! u8; }
    var h: u64 = 0;
    for n in 0..2000 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        let a = (seed >> 17) as! u32; let b = (seed >> 31) as! u32;
        h = mix(h, sums(words, (seed >> 8) as! i64)); h = mix(h, fills(cells, a));
        h = mix(h, use_pair(a, b)); h = mix(h, use_quad(seed)); h = mix(h, use_wide(seed >> 5)); h = mix(h, use_mixed(a) as! u64);
        h = mix(h, pass_wide(seed, seed >> 9)); h = mix(h, pass_mixed(a)); h = mix(h, pass_pair(a, b));
        h = mix(h, many_slices(bytes, a)); h = mix(h, relay(a, b));
    }
    print("memcalls ", h);
}
