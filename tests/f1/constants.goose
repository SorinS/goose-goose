// Constants adapt to the type they are wanted at (spec 3.1): an if of two
// constants takes its destination's type, or the other operand's; a
// constant branch takes the other branch's; `~c` is computed at the type c
// adapts to.
fn main() {
    let constructed = true;
    let base: u32 = if constructed { 0xa0 } else { 0x80 };
    var tmp: u8[4] = [1, 2, 3, 4];
    var out: u16[>..] = [];
    for k in 4 { out.push(tmp[k] | (if k > 0 { 0x80 } else { 0 })); }
    let last = false;
    let v14: u64 = if last { ~0x1f83d9abfb41bd6b } else { 0x1f83d9abfb41bd6b };
    let c: u8 = 7;
    let d = if last { 95 } else { c };
    let m: u8 = ~0x80;
    let w: u64 = ~0x1f;
    let s: i8 = ~0x0f;
    let x: u16 = 0x1234;
    print(base, " ", out, " ", v14, " ", d, " ", m, " ", w, " ", s, " ", x & ~0xff);
}
