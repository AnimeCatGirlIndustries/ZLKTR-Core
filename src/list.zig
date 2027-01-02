//! A list of tracks as a value: what a prepare playlist is, how it is changed, and how the
//! changes of two machines come together. Nothing here reads a file, a clock or random bits:
//! the caller hands them over. docs/spec/profiles.md, docs/spec/tracks.md.
//!
//! This file is the map and nothing else.
//!
//!   reference  `Reference`: what names a track to another machine, with the file it was found in
//!   value      `List`, `Entry`, `Revision`: the entries in play order, in fixed memory
//!   edit       `Edit`, `apply`: one change, which does no harm when it comes twice or late
//!   tie        `Tie`: what a list had when last taken from its primary, and what changed since
//!   place      `Place`: where a deck is in a list that changes under it
//!   file       `read`, `write`: a list and its tie as the bytes of one file
pub const reference = @import("list/reference.zig");
pub const value = @import("list/value.zig");
pub const edit = @import("list/edit.zig");
pub const tie = @import("list/tie.zig");
pub const place = @import("list/place.zig");
pub const file = @import("list/file.zig");

pub const Reference = reference.Reference;
pub const List = value.List;
pub const Entry = value.Entry;
pub const Revision = value.Revision;
pub const Edit = edit.Edit;
pub const Seen = edit.Seen;
pub const apply = edit.apply;
pub const Tie = tie.Tie;
pub const Place = place.Place;

test {
    _ = reference;
    _ = value;
    _ = edit;
    _ = tie;
    _ = place;
    _ = file;
}
