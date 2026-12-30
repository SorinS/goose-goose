// A copy of an element that is a view points where the elements do, as one
// read by an index does (spec 9.2), and an array's elements hold what the
// array holds: none of them views the array itself. So a shrink of another
// array while such copies are used after it is goose's to allow, as in a
// test reading vectors line by line into a buffer it assigns whole.
fn split(text: const u8[:], sep: u8) -> (const u8[:])[>..] {
    var out: (const u8[:])[>..] = [];
    var start = 0;
    for c, i in text { if c == sep { out.push(text[start..i]); start = i + 1; } }
    out.push(text[start..]);
    return out;
}
fn unhex(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    var i = 0;
    while i + 1 < s.len {
        let hi = if s[i] <= '9' { s[i] - '0' } else { s[i] - 'a' + 10 };
        let lo = if s[i + 1] <= '9' { s[i + 1] - '0' } else { s[i + 1] - 'a' + 10 };
        out.push(hi * 16 + lo);
        i += 2;
    }
    return out;
}
fn main() {
    var der: u8[>..] = [];
    var seen: u8[>..<] = [];
    for line in split("key 0a0b\ndump x y\nkey ff\nend", '\n') {
        let w = split(line, ' ');
        if w[0] == "key" {
            der = unhex(w[1]);
            seen.clear();
            print("key ", der, " ", w.len);
            continue;
        }
        for i in 1..w.len { seen.append(w[i]); }
        print(w[0], " ", seen);
    }
}
