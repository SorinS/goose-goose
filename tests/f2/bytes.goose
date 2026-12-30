// bytes_of(a) (spec 12): the element region of an array or slice of
// fixed-size elements as bytes, a read-only view.
fn bits_of(x: f64) -> u64 {
    let a: f64[1] = [x];
    let b = bytes_of(a);
    var r: u64 = 0;
    for i in 8 { r |= (b[i] as u64) << (8 * i); }
    return r;
}
fn main() {
    let words: u16[3] = [0x0102, 0x0304, 0x0506];
    let b = bytes_of(words);
    print(b.len, " ", b[0], " ", b[1], " ", b[5], " ", bits_of(1.0), " ", bits_of(-2.5));
    var grown: u32[>..] = [];
    grown.push(0xdeadbeef);
    let g = bytes_of(grown[..]);
    print(g.len, " ", g[0], " ", g[3]);
}
