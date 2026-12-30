// F5: a program with C of its own (goose's docs/packages.md, section 3):
// its sidecar, own_c.build, compiles own_c/impl.c with a define, and its
// header own_c/own_c.h is put in the program's C.
extern fn own_sum(a: i32, b: i32) -> i32;
extern fn own_twice(x: i64) -> i64;
extern fn own_first(s: const u8[:]) -> u8;

fn main() {
    print(own_sum(2, 3));
    print(own_twice(21));
    print(own_first("goose"));
}
