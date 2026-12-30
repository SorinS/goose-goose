// The runtime's functions that goose's standard library names, as goose's
// runtime has them: os's files and directories (writes, appends, atomic
// writes, whole and ranged reads, a file and a directory told apart,
// directories made, listed in bytewise order and removed, a rename over an
// existing file, failures that append nothing), a line of stdin at its end,
// and std's shortest digits of a float (none for 0, NaN and infinities, as
// many as the buffer holds).
fn digits(x: f64) {
    var buf: u8[24] = [0; 24];
    var point: i64 = 0;
    let n = float_text::shortest_digits(x, buf, point);
    print(n, " ", buf[..n], " ", point);
}
import std;
import os;
fn main() {
    delete_file("f3_t1.txt"); delete_file("f3_d1/a"); delete_file("f3_d1/b"); delete_dir("f3_d1");
    print(write_file("f3_t1.txt", "hello"));
    var buf: u8[>..] = [];
    buf.append("[");
    print(read_file("f3_t1.txt", buf), " ", buf);
    var part: u8[>..] = [];
    print(read_file("f3_t1.txt", 1, 3, part), " ", part);
    print(read_file("f3_t1.txt", 3, 100, part), " ", part);
    print(read_file("f3_t1.txt", -1, 3, part), " ", read_file("f3_missing.txt", 0, 3, part), " ", part);
    print(append_file("f3_t1.txt", " world"));
    var all: u8[>..] = [];
    read_file("f3_t1.txt", all);
    print(all);
    print(write_file_atomic("f3_t1.txt", "atomic"));
    var again: u8[>..] = [];
    read_file("f3_t1.txt", again);
    print(again, " ", file_exists("f3_t1.txt"), " ", is_dir("f3_t1.txt"));
    print(make_dir("f3_d1"), " ", make_dir("f3_d1"), " ", is_dir("f3_d1"), " ", file_exists("f3_d1"));
    print(delete_file("f3_d1"), " ", is_dir("f3_d1"));
    write_file("f3_d1/b", "B");
    write_file("f3_d1/a", "A");
    var names: u8[>..] = [];
    print(list_dir("f3_d1", names), " [", names, "]");
    print(rename_file("f3_d1/a", "f3_d1/b"));
    var after: u8[>..] = [];
    list_dir("f3_d1", after);
    var moved: u8[>..] = [];
    read_file("f3_d1/b", moved);
    print("[", after, "] ", moved);
    print(delete_dir("f3_d1"), " ", delete_file("f3_d1/b"), " ", delete_dir("f3_d1"), " ", is_dir("f3_d1"));
    var none: u8[>..] = [];
    none.append("kept");
    print(read_file("f3_missing.txt", none), " ", none, " ", list_dir("f3_missing_dir", none), " ", none);
    print(delete_file("f3_t1.txt"), " ", file_exists("f3_t1.txt"), " ", delete_file("f3_t1.txt"));
    var line: u8[>..] = [];
    line.append("x\r");
    print(read_line(line), " ", line.len);
    for x in [0.0, 1.0, 0.1, 123.456, -2.5, 1e300, 5e-324, 1e21, 0.3, 1.7976931348623157e308, 0.0 / 0.0, 1.0 / 0.0] { digits(x); }
    var small: u8[3] = [0; 3];
    var p: i64 = 0;
    let n = float_text::shortest_digits(0.123456789, small, p);
    print(n, " ", small[..n], " ", p);
}
