// A non-fixed value a call or a copy makes, appended to a resizable array
// (spec 4.2): a local's, a reference parameter's and a global's; from calls,
// copies, results of several, a str, blocks and ifs; in loops.
var LOG: u8[>..] = [];
fn hex(b: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for c in b { out.push("0123456789abcdef"[c >> 4]); out.push("0123456789abcdef"[c & 15]); }
    return out;
}
fn split2(s: const u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    out.append(s);
    return out, s.len > 0;
}
fn variable(n: i64) -> u8[] {
    var b: u8[>..] = [];
    for i in n { b.push('A' + i as u8); }
    return b;
}
fn render(out: u8[>..]&, b: const u8[:]) {
    out.append(hex(b));
    out.append(str("/", b.len));
}
fn main() {
    var out: u8[>..] = [];
    out.append(hex([1, 171, 255]));
    let g: u8[>..] = hex([7]);
    out.append(copy(g));
    out.append(split2("-pair-"));
    out.append(variable(3));
    out.append(if out.len > 4 { hex([9]) } else { hex([8]) });
    out.append({ let k = 2; hex([k as u8]) });
    print(out);
    var lines: u8[>..] = [];
    for w in ["ab", "c", ""] { lines.append(hex(w)); lines.push(','); }
    print(lines);
    var r: u8[>..] = [];
    render(r, "xyz");
    render(r, "");
    print(r);
    LOG.append(hex([254]));
    LOG.append(str(" log ", LOG.len));
    print(LOG);
}
