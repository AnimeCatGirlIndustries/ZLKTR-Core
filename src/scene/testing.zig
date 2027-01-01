//! What the tests of the scene's parts share. Test code alone: nothing a program builds
//! names it.
const std = @import("std");
const draw = @import("../root.zig").draw;

/// A moment well past the clock's start, on the monotonic clock, in nanoseconds.
pub const t0: u64 = 100 * std.time.ns_per_s;

/// What the `glyphs` command `c` says, into `out`: its run among `placed`, a character a
/// glyph. A space places no glyph, so what is said has none.
pub fn saidBy(placed: []const draw.text.Placed, c: draw.Cmd, out: []u8) []const u8 {
    const run = c.run();
    for (placed[run.first..][0..run.count], out[0..run.count]) |p, *o| o.* = @intCast(p.glyph);
    return out[0..run.count];
}
