// A git source (goose's docs/packages.md) is the directory goose fetches
// it into, GOOSE_HOME/pkg/<host>/<owner>/<repo>/<ref>: an underscore is a
// character of a plain key, as `_` and `-` and `.` are, not one that makes
// the key a hash. make frontend sets GOOSE_HOME to tests/f3/home.
import baz from "foo_bar/baz@v1";

fn main() { print(baz::greet()); }
