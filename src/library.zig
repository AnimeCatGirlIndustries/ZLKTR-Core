//! The library's database: SQLite, built from source, and what makes, opens, reads and
//! writes a library with it. docs/spec/schema.md.
//!
//! A module of its own, `zlktr_library`, apart from `zlktr_core`: it links C, and a program
//! that needs only the types links none. It is never reached from `src/root.zig`.
//!
//!   sqlite       the declarations of the SQLite functions the library uses
//!   schema       the schema's one text, which docs/spec/schema.sql copies byte for byte
//!   connection   making a library, opening a drive's and a local one
//!   statements   the fixed set of statements, built at compile time, prepared at open
//!   open         a library open for use: its connection, its fold, its statements
//!   browse       a screen along a sort or a typed prefix; the view and the capped copy
//!   batch        the write batch: one transaction, its rev and its writer
pub const sqlite = @import("library/sqlite.zig");
pub const schema = @import("library/schema.zig");
pub const connection = @import("library/connection.zig");
pub const statements = @import("library/statements.zig");
pub const open = @import("library/open.zig");
pub const batch = @import("library/batch.zig");
pub const browse = @import("library/browse.zig");

pub const Connection = connection.Connection;
pub const Error = connection.Error;
pub const Identity = connection.Identity;
pub const create = connection.create;
pub const openDrive = connection.openDrive;
pub const openLocal = connection.openLocal;
pub const refusal = connection.refusal;
pub const Library = open.Library;
pub const Fold = open.Fold;
pub const Browse = browse.Browse;
pub const Sort = browse.Sort;
pub const Cursor = browse.Cursor;
pub const Caps = browse.Caps;
pub const Capped = browse.Capped;
pub const Screen = browse.Screen;
pub const Edit = batch.Edit;
pub const Written = batch.Written;
pub const RowId = batch.RowId;
pub const write = batch.write;

test {
    _ = sqlite;
    _ = schema;
    _ = connection;
    _ = statements;
    _ = open;
    _ = batch;
    _ = browse;
}
