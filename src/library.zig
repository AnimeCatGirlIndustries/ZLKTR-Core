//! The library's database: SQLite, built from source, and what makes, opens and reads a
//! library with it. docs/spec/schema.md.
//!
//! A module of its own, `zlktr_library`, apart from `zlktr_core`: it links C, and a program
//! that needs only the types links none. It is never reached from `src/root.zig`.
//!
//!   sqlite       the declarations of the SQLite functions the library uses
//!   schema       the schema's one text, which docs/spec/schema.sql copies byte for byte
//!   connection   making a library, opening a drive's and a local one
pub const sqlite = @import("library/sqlite.zig");
pub const schema = @import("library/schema.zig");
pub const connection = @import("library/connection.zig");

pub const Connection = connection.Connection;
pub const Error = connection.Error;
pub const create = connection.create;
pub const openDrive = connection.openDrive;
pub const openLocal = connection.openLocal;
pub const refusal = connection.refusal;

test {
    _ = sqlite;
    _ = schema;
    _ = connection;
}
