//! The sort key: text folded so that a plain comparison of bytes orders it. docs/spec/sort-key.md.
//!
//! This file is the map: one line a file.
//!
//!   table   step 2: one code point folded, from tables built at compile time from unicode.txt
//!   fold    every step in order: a key, the articles dropped from its front
const constants = @import("constants.zig");

pub const table = @import("sortkey/table.zig");
pub const fold = @import("sortkey/fold.zig");

pub const max_bytes = constants.sort_key.max_bytes;

pub const Articles = fold.Articles;
pub const key = fold.key;

test {
    _ = table;
    _ = fold;
}
