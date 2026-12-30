// A for loop's binder with a type (spec 6.5): an integer range's or count's
// values at that type, each bound a value of it, the end one past its
// largest where literals alone write it.
fn count_u8() -> i64 {
    var n = 0;
    for i: u8 in 0..256 { n += 1; if i == 255 { n += 1000; } }
    return n;
}
fn main() {
    print(count_u8());
    for i: u8 in 250..255 + 1 { print(i); }
    for i: i8 in -2..3 { print(i); }
    for i: u16 in 3 { print(i * 1000); }
    let k: u8 = 4;
    var sum: u32 = 0;
    for i: u32 in 0..k { sum += i; }
    print(sum);
    for i: i16 in 0..32768 { if i == 32767 { print("last ", i); } }
    indices();
}
fn indices() {
    var grid: i64[4] = [10, 20, 30, 40];
    for x, i: u8 in grid { print(i * 100, " ", x); }
    var words: u8[..8] = [1, 2, 3];
    for w, k: u8 in words { print(k + 250, " ", w); }
    for &x, i: u64 in grid { x += 1; }
    var all: i64[256] = [0; 256];
    var n = 0;
    for v, j: u8 in all { n += 1; if j == 255 { n += 1000; } }
    print(n, " ", grid);
}
