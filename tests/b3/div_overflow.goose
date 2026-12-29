// B2.2 corpus: the most negative 64-bit value divided by -1 in assembly
// panics through the runtime's gg_div as goose-goose's C does: "goose
// runtime error: division overflow" on stderr, exit status 1.
// asm: quotient mix main
// exit: 1

fn quotient(a: i64, b: i64) -> i64 { return a / b; }
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h: u64 = 0;
    for k in 1..100 { h = mix(h, quotient(h as! i64, k as i64) as! u64); }
    print("div_overflow ", h);
    let m = (h | 0x8000000000000000) & 0x8000000000000000;
    print(quotient(m as! i64, -1));
}
