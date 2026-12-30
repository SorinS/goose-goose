// A local declared again in its scope hides the earlier from then on, and
// a local's own initializer reads the name it hides (spec 4.4): of a
// parameter, a loop binder, a local of the same scope or an outer one.
fn bump(x: i64) -> i64 {
    let x = x + 1;
    return x;
}
fn main() {
    var a = 1;
    a++;
    let a = a * 10;
    print(a, " ", bump(4));
    for i in 3 {
        let i = i * 100;
        print(i);
    }
    let s = "outer";
    {
        let s = s.len;
        print(s);
    }
    print(s);
}
