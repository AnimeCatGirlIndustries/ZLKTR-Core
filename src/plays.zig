//! Plays counted alike by every device: when a load counts as a play, the report of it to the
//! device that holds its file, and what that device does with the report. docs/spec/plays.md.
//! The line that crosses is `ctl`'s. Nothing here makes a call or reads a clock.
//!
//! This file is the map and nothing else.
//!
//!   meter    `Meter`: how long a deck's load has been heard, and whether it counts
//!   reports  `Play`, `Reports`: plays not yet answered by the device that holds their files
//!   kept     `answer`, `Entry`, `Log`: a holder's answer to a report, and its log of plays
pub const meter = @import("plays/meter.zig");
pub const reports = @import("plays/reports.zig");
pub const kept = @import("plays/kept.zig");

pub const Meter = meter.Meter;
pub const Play = reports.Play;
pub const Outcome = reports.Outcome;
pub const Reports = reports.Reports;

test {
    _ = meter;
    _ = reports;
    _ = kept;
}
