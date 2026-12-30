// pop of an empty limited array panics (spec 3.3).
fn main() {
    var xs: i64[..2] = [1];
    print(xs.pop());
    print(xs.pop());
}
// exit: 1
