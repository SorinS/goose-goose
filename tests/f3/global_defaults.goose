// A global of a type and no initializer starts as its type's default
// value (spec 11.1): integers, a float, a bool, a struct with declared
// defaults, a fixed array, a slice, a limited array, a grow-only and a
// grow-shrink array; read, assigned, grown.
struct V { x: f32, y: f32 = 1.5 }
struct Stats { hp: i32 = 100, level: i64 }
var counter: i64;
var small: u8;
var ratio: f64;
var flag: bool;
var origin: V;
var stats: Stats;
var grid: i64[3];
var view: const u8[:];
var recent: i64[..4];
var log: u8[>..];
var stack: i64[>..<];
fn bump() -> i64 { counter++; return counter; }
fn main() {
    print(counter, " ", small, " ", ratio, " ", flag);
    print(origin.x, " ", origin.y, " ", stats.hp, " ", stats.level);
    print(grid, " ", view.len, " ", recent.len, " ", log.len, " ", stack.len);
    bump(); bump();
    grid[1] = 7;
    recent.push(4);
    log.append("abc");
    stack.push(9); stack.push(8); stack.pop();
    view = log[1..];
    print(counter, " ", grid, " ", recent, " ", log, " ", stack, " ", view);
}
