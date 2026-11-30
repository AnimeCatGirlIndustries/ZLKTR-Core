//! The library's database: SQLite, built from source, and what opens and reads a library
//! with it. docs/spec/schema.md.
//!
//! A module of its own, `zlktr_library`, apart from `zlktr_core`: it links C, and a program
//! that needs only the types links none. It is never reached from `src/root.zig`.
//!
//!   sqlite   the declarations of the SQLite functions the library uses
pub const sqlite = @import("library/sqlite.zig");

test {
    _ = sqlite;
}
