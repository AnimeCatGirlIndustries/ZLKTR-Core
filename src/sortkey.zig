//! The sort key: text folded so that a plain comparison of bytes orders it, and a typed
//! prefix folded to the ranges of keys it finds. docs/spec/sort-key.md.
//!
//! This file is the map: one line a file.
//!
//!   table   step 2: one code point folded, from tables built at compile time from unicode.txt
//!   fold    every step in order: a key, a typed prefix's ranges, a library's articles
const constants = @import("constants.zig");

pub const table = @import("sortkey/table.zig");
pub const fold = @import("sortkey/fold.zig");

/// The fold's version, as a library's `meta` holds it beside the keys it made.
pub const version = constants.sort_key.version;
pub const max_bytes = constants.sort_key.max_bytes;

pub const Articles = fold.Articles;
pub const Range = fold.Range;
pub const Ranges = fold.Ranges;
pub const key = fold.key;
pub const prefix = fold.prefix;

test {
    _ = table;
    _ = fold;
}
