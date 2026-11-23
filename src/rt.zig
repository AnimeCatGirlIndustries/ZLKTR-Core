//! What threads share without waiting. docs/spec/realtime.md.
//!
//! Nothing here allocates, blocks, makes a system call, creates a thread or needs a C
//! library; every operation is a constant amount of work, and no atomic is wider than
//! 32 bits. A value of one of these types is placed once, before the threads that use it
//! start, and is never moved or copied afterwards.
pub const Ring = @import("rt/ring.zig").Ring;
pub const Generation = @import("rt/generation.zig").Generation;
pub const Published = @import("rt/published.zig").Published;
pub const PublishedList = @import("rt/published.zig").PublishedList;

test {
    _ = @import("rt/ring.zig");
    _ = @import("rt/generation.zig");
    _ = @import("rt/published.zig");
}
