// embed_file(path) (spec 12): a file's bytes, read when the program is
// compiled, relative to the file of the call, as a view of static data;
// the path a string literal or a `let` or `const` global holding one; each
// file read once, whatever calls name it.
let LINES = "embed/lines.txt";
const BYTES = "embed/bytes.bin";
let TABLE = embed_file("embed/lines.txt");

fn sum(xs: const u8[:]) -> u64 { var t: u64 = 0; for x in xs { t += x; } return t; }
fn count_lines(text: const u8[:]) -> i64 {
    var n = 0;
    for c in text { if c == '\n' { n++; } }
    return n;
}
fn bytes() -> const u8[:] { embed_file(BYTES) }

fn main() {
    let text = embed_file(LINES);
    print(text.len, " ", count_lines(text), " ", text[..5], " ", text == TABLE);
    let b = bytes();
    print(b.len, " ", sum(b), " ", b[0], " ", b[255], " ", b[256], " ", b[34], " ", b[92]);
    print(embed_file("embed/empty.txt").len, " ", embed_file("embed/../embed/lines.txt").len);
    print(text);
}
