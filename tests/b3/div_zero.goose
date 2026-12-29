// B2.2 corpus: a zero divisor in assembly panics as goose-goose's C does:
// "goose runtime error: division by zero" on stderr, exit status 1, after
// what was printed before it.
// asm: quotient remainder mix main
// exit: 1

fn quotient(a: u64, b: u64) -> u64 { return a / b; }
fn remainder(a: u32, b: u32) -> u32 { return a % b; }
fn mix(h: u64, v: u64) -> u64 { return (h ^ v) * 0x100000001b3; }

fn main() {
    var h: u64 = 0;
    for k in 1..100 { h = mix(h, quotient(h, k as u64)); h = mix(h, remainder(h as! u32, k as u32) as u64); }
    print("div_zero ", h);
    let z = h & 0;
    print(quotient(h, z));
}
