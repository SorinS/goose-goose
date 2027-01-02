// B2.3 corpus: a slice's bounds out of range in assembly panic as
// goose-goose's C does (gg_sub): "goose runtime error: slice out of
// bounds" on stderr, exit status 1, after what was printed before it.
// asm: middle mix main
// exit: 1

fn middle(s: const u8[:], lo: i64, hi: i64) -> i64 { let t = s[lo..hi]; return t.len; }
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var b: u8[6] = [9, 8, 7, 6, 5, 4];
    var h: u64 = 0;
    for i in 0..6 { h = mix(h, middle(b, i as i64, 6) as! u64); }
    print("slice_bounds ", h);
    print(middle(b, 4, 3));
}
