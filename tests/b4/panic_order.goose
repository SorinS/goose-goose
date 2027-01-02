// B2.3 corpus: two panics in one function's straight-line code, reached in
// the C's order: a / y before a[i] in `a / y + a[i]`, so a zero divisor
// with an index out of bounds panics with "division by zero" (exit 1), as
// goose-goose's C does; and a slice's bounds before the index into it.
// asm: div_then_index sub_then_index mix main
// exit: 1

fn div_then_index(a: u32[4]&, y: u32, i: i64) -> u32 { return 1000 / y + a[i]; }
fn sub_then_index(s: const u8[:], lo: i64, i: i64) -> u8 { return s[lo..][i]; }
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var a: u32[4] = [1, 2, 3, 4];
    var b: u8[4] = [5, 6, 7, 8];
    var h: u64 = 0;
    for i in 0..4 { h = mix(h, div_then_index(a, (i + 1) as! u32, i as i64) as u64); h = mix(h, sub_then_index(b, 1, (i % 3) as i64) as u64); }
    print("panic_order ", h);
    print(div_then_index(a, 0, 10));
}
