//! The library's database: SQLite, built from source, and what makes, opens and reads a
//! library with it. docs/spec/schema.md.
//!
//! A module of its own, `zlktr_library`, apart from `zlktr_core`: it links C, and a program
//! that needs only the types links none. It is never reached from `src/root.zig`.
//!
//!   sqlite       the declarations of the SQLite functions the library uses
//!   connection   making a library and opening one
//!   trial        a trial library's folders, files and changes, and which store is in use
//!   keeper       the files beside the database, and the one that writes them
pub const sqlite = @import("library/sqlite.zig");
pub const connection = @import("library/connection.zig");

pub const keeper = @import("library/keeper.zig");
pub const trial = @import("library/trial.zig");

pub const Library = trial.Library;
pub const Keeper = keeper.Keeper;
pub const Rows = keeper.Rows;
pub const Connection = connection.Connection;
pub const Error = connection.Error;
pub const create = connection.create;
pub const open = connection.open;

test {
    _ = sqlite;
    _ = connection;
    _ = keeper;
    _ = trial;
}
