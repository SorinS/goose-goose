// B2.3 corpus: structs. Fields at the offsets goose's packed C gives them
// (#pragma pack(1): a u32 after a u8 at offset 1), read and written through
// references at every width; struct arguments by value (16 bytes or fewer,
// each field at its own alignment: in one or two registers, the fields
// taken from their bits); struct locals, a variable for each field; and
// struct results as both C compilers return goose's structs: in rax, or in
// rax and rdx, their bytes in order, where 16 bytes or fewer have every
// field at its alignment; else written where the hidden pointer in rdi
// points, and that pointer returned. main builds, reads and changes them
// and prints a checksum; difftest's (d) compares each result's bytes, and
// the memory behind each reference.
// asm: lo_hi set_lo mixed_get mixed_set grow wide_sum by_value by_value16
// asm: make_pair make_quad make_wide make_mixed make_three copy_pair
// asm: swapped built mix flag_of main

struct Pair { lo: u32, hi: u32 }
struct Mixed { a: u8, b: u32, c: u16, d: i8 }
struct Quad { w: u16, x: u16, y: u32, z: u64 }
struct Wide { p: u64, q: u64, r: u64 }
struct Flags { on: bool, level: i16, mask: u8 }
struct Three { a: u8, b: u8, c: u8 }

fn lo_hi(p: Pair&) -> u32 { return p.lo ^ p.hi; }
fn set_lo(p: Pair&, v: u32) { p.lo = v; p.hi += 1; }
fn mixed_get(m: Mixed&) -> i64 { return (m.a as i64) + (m.b as i64) + (m.c as i64) + (m.d as i64); }
fn mixed_set(m: Mixed&, v: u32) { m.b = v; m.c = (v >> 16) as! u16; m.d = -3; m.a += 1; }
fn grow(q: Quad&) { q.z = q.z + (q.y as u64); q.w = q.x; }
fn wide_sum(w: Wide&) -> u64 { return w.p + w.q * 3 + w.r; }
fn by_value(p: Pair) -> u32 { return p.lo * 7 + p.hi; }
fn by_value16(q: Quad) -> u64 { return (q.w as u64) + (q.x as u64) + (q.y as u64) + q.z; }
fn flag_of(f: Flags) -> i32 { if f.on { return (f.level as i32) + (f.mask as i32); } return 0; }
fn make_pair(a: u32, b: u32) -> Pair { return Pair { lo: a, hi: b }; }
fn make_quad(a: u16, b: u64) -> Quad { return Quad { w: a, x: a + 1, y: 7, z: b }; }
fn make_wide(a: u64) -> Wide { return Wide { p: a, q: a ^ 5, r: 9 }; }
fn make_mixed(a: u8, b: u32) -> Mixed { return Mixed { a: a, b: b, c: 300, d: -1 }; }
fn make_three(a: u8) -> Three { return Three { a: a, b: a + 1, c: 255 }; }
fn copy_pair(p: Pair&) -> Pair { return Pair { lo: p.hi, hi: p.lo }; }
fn swapped(p: Pair) -> Pair { var q = p; let t = q.lo; q.lo = q.hi; q.hi = t; return q; }
fn built(a: u32, b: u32) -> u64 { var p = Pair { lo: a, hi: b }; p.lo += 3; return (p.lo as u64) * (p.hi as u64); }

fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h: u64 = 0;
    var p = Pair { lo: 5, hi: 9 };
    var m = Mixed { a: 1, b: 2, c: 3, d: 4 };
    var q = Quad { w: 1, x: 2, y: 3, z: 4 };
    var w = Wide { p: 10, q: 20, r: 30 };
    var seed: u64 = 0x452821e638d01377;
    for i in 0..64 {
        seed = seed * 6364136223846793005 + 1442695040888963407;
        let x = (seed >> 32) as! u32; let y = seed as! u32;
        h = mix(h, lo_hi(p)); set_lo(p, x);
        h = mix(h, mixed_get(m) as! u64); mixed_set(m, y);
        grow(q); h = mix(h, q.z); h = mix(h, wide_sum(w)); w.q = h;
        h = mix(h, by_value(p)); h = mix(h, by_value16(q));
        h = mix(h, flag_of(Flags { on: i % 3 == 0, level: (i * -7) as! i16, mask: (i * 5) as! u8 }) as! u64);
        let r = make_pair(x, y); h = mix(h, r.lo); h = mix(h, r.hi);
        let s = make_quad(x as! u16, seed); h = mix(h, s.w); h = mix(h, s.x); h = mix(h, s.y); h = mix(h, s.z);
        let t = make_wide(seed); h = mix(h, t.p + t.q + t.r);
        let u = make_mixed(x as! u8, y); h = mix(h, u.a); h = mix(h, u.b); h = mix(h, u.c); h = mix(h, u.d as! u64);
        let v = make_three(x as! u8); h = mix(h, v.a); h = mix(h, v.b); h = mix(h, v.c);
        let c = copy_pair(p); h = mix(h, c.lo); h = mix(h, c.hi);
        let z = swapped(r); h = mix(h, z.lo); h = mix(h, z.hi);
        h = mix(h, built(x, y));
    }
    print("structs ", h, " ", p.lo, " ", m.b, " ", q.w);
}
