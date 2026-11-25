//! Layout and decoder-frame probe; all data are synthetic. Example ARMv7 build:
//! zig build-exe --dep core -target arm-linux-musleabihf -mcpu cortex_a9 -OReleaseSafe \
//!   -Mroot=tools/mdns_cost.zig -target arm-linux-musleabihf -mcpu cortex_a9 \
//!   -OReleaseSafe -Mcore=src/root.zig -femit-bin=zig-out/mdns-cost \
//!   -femit-asm=zig-out/mdns-cost.s
//! Run the binary in the same ARMv7 container as core's tests. Inspect the two
//! exported decoder functions and readNameInto in the assembly for frame sizes;
//! these are local frames, not a complete call-chain or real-time measurement.
const std = @import("std");
const mdns = @import("core").mdns;
const Deck = mdns.Message(.{ .questions = 8, .records = 16 });
const Desktop = mdns.Message(.{ .questions = 16, .records = 32 });

export fn mdns_decode_deck(m: *Deck, bytes: [*]const u8, len: usize) u8 {
    m.decodeInto(bytes[0..len]) catch return 0;
    return 1;
}

export fn mdns_decode_desktop(m: *Desktop, bytes: [*]const u8, len: usize) u8 {
    m.decodeInto(bytes[0..len]) catch return 0;
    return 1;
}

pub fn main() void {
    std.debug.print("Name={d} Txt={d} Question={d} Record={d} Message(8,16)={d} Message(16,32)={d} Writer(16)={d}\n", .{
        @sizeOf(mdns.Name), @sizeOf(mdns.Txt), @sizeOf(mdns.Question),   @sizeOf(mdns.Record),
        @sizeOf(Deck),      @sizeOf(Desktop),  @sizeOf(mdns.Writer(16)),
    });
}
