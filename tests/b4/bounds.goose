// B2.3 corpus: an index out of bounds in assembly panics as goose-goose's C
// does: "goose runtime error: array index out of bounds" on stderr, exit
// status 1, after what was printed before it. The check comes before the
// store it guards, and a store before it stays (nothing reads it after the
// panic, as nothing would after the C's).
// asm: store_at load_at mix main
// exit: 1

fn store_at(a: u32[8]&, i: i64, v: u32) { a[0] = v; a[i] = v + 1; }
fn load_at(s: const u16[:], i: u32) -> u16 { return s[i]; }
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var a: u32[8] = [0; 8];
    var b: u16[5] = [1, 2, 3, 4, 5];
    var h: u64 = 0;
    for i in 0..8 { store_at(a, i as i64, i as! u32); h = mix(h, a[i] as u64); h = mix(h, load_at(b, (i % 5) as! u32) as u64); }
    print("bounds ", h);
    print(load_at(b, 5));
}
