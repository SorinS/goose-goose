// An if whose other branch exits gives the constant of the one that does
// not, which adapts to the type it is wanted at as a literal does (spec
// 3.1): a u8, a u16 element, an i32 argument.
fn half(v: i32) -> i32 { return v / 2; }
fn main() {
    var bytes: u8[>..] = [];
    var wide: u16[>..] = [];
    var sum = 0;
    for i in 6 {
        let b: u8 = if i == 2 { continue; } else { 'z' };
        bytes.push(b);
        wide.push(if i == 4 { break; } else { 60000 });
        sum += half(if i == 1 { continue; } else { 40 });
    }
    print(bytes, " ", wide, " ", sum);
    var k = 0;
    while true {
        let c: u8 = if k > 2 { break; } else { 'a' };
        bytes.push(c + k as u8);
        k++;
    }
    print(bytes);
}
