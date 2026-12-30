// The entry module of package baz, checked out as goose's cache keeps
// owner/repo@v1 of github.com: an owner with an underscore is a plain path.
namespace baz;

fn greet() -> const u8[:] { return "from foo_bar/baz"; }
