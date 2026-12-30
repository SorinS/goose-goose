// A limited array's capacity is checked as the program runs where the
// checker does not know the length (spec 3.3): an append past it panics.
fn source(n: i64) -> u8[>..] {
    var out: u8[>..] = [];
    for i in n { out.push(i as u8); }
    return out;
}
fn main() {
    var xs: u8[..4] = [];
    xs.append(source(3));
    print(xs.len);
    xs.append(source(2));
    print("not reached");
}
// exit: 1
