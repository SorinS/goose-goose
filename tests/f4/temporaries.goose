// A temporary array a print or str makes is opened empty each time: a loop
// of many turns reuses its stack, which grew until the function returned.
fn main() {
    let big: u8[1000] = [65; 1000];
    var total = 0;
    for i in 300000 { total += str(big[..], i % 10).len; }
    var k = 0;
    while k < 300000 { let s = str(k); total += s.len; k++; }
    print(total);
}
