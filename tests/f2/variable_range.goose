// A variable array's length must fit its length field (spec 3.3): built
// from a call's 256 elements, a `u8[u8]` panics.
fn make(n: i64) -> u8[] {
    var out: u8[>..] = [];
    for i in n { out.push(i as u8); }
    return out;
}
fn main() {
    let fits: u8[u8] = make(255);
    print(fits.len);
    let too_long: u8[u8] = make(256);
    print(too_long.len);
}
// exit: 1
