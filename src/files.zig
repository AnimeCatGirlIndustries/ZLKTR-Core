//! Files as values: an act on a file and what comes of it, whatever holds the file; the table
//! of what is in flight; a file written whole and read back. Nothing here makes a call:
//! whoever performs an op hands it over and feeds back its result. docs/spec/files.md.
//!
//! This file is the map and nothing else.
//!
//!   op       `Op`, `Done`, `Fault`, `Volume`, `File`, `Path`: the one vocabulary
//!   flights  `Flights(Who, shape)`: every op handed over and not yet answered
//!   peer     `Peer(Id, shape)`: another device's 9P session asked the same ops
//!   whole    `Write`, `Read`: a file written whole by drive.md's rule, and read back
pub const op = @import("files/op.zig");
pub const flights = @import("files/flights.zig");
pub const peer = @import("files/peer.zig");
pub const whole = @import("files/whole.zig");

pub const Op = op.Op;
pub const Done = op.Done;
pub const Fault = op.Fault;
pub const Volume = op.Volume;
pub const File = op.File;
pub const Path = op.Path;
pub const Flights = flights.Flights;

test {
    _ = op;
    _ = flights;
    _ = peer;
    _ = whole;
}
