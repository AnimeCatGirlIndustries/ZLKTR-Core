//! The reference painter: what a list looks like, as pixels. It is the one definition of a
//! command's pixels, and every display is held to it: a display draws the same picture by
//! its own means. It is not a display and has none of a display's calls.
//!
//! It lays nothing out: a glyph is where the list's placed glyphs put it, and a waveform's
//! rows are wave.zig's. It draws over what the picture holds and clears nothing first. Pure:
//! no allocation, no I/O, no float, and nothing of what it is given is kept after it
//! returns. Its work is bounded by the commands' areas on the picture. No real-time turn
//! calls it.
//! docs/spec/draw.md.
const std = @import("std");
const cmd = @import("cmd.zig");
const text = @import("text.zig");
const wave = @import("wave.zig");
const units = @import("../units.zig");
const Cmd = cmd.Cmd;

/// The caller's pixels: `w` by `h`, rows from the top with no gap between them, each a
/// `units.Colour`'s value (0x00RRGGBB, the top byte written 0 and never read). `pixels`
/// is `w * h` long.
pub const Picture = struct {
    w: u16,
    h: u16,
    pixels: []u32,
};

/// What a display is given at its open, by the same names: the face its glyphs are of, the
/// face's page and the colour of each ink.
pub const Given = struct {
    face: *const text.Face,
    page: text.Page,
    palette: []const units.Colour,
};

/// Draw `commands` in order over what `picture` holds, with the list's placed glyphs and
/// the frame's waveforms. An ink the palette lacks, a source the frame lacks or is not of
/// the command's kind, and a run past `placed` are the caller's error, asserted.
pub fn paint(picture: Picture, given: Given, commands: []const Cmd, placed: []const text.Placed, sources: []const wave.Source) void {
    std.debug.assert(picture.pixels.len == @as(usize, picture.w) * picture.h);
    for (commands) |c| {
        const ink = given.palette[c.ink];
        const on = Area.of(c.rect, picture);
        switch (c.op) {
            .fill => {
                var y = on.y0;
                while (y < on.y1) : (y += 1) {
                    var x = on.x0;
                    while (x < on.x1) : (x += 1) lay(picture, x, y, ink, c.cover);
                }
            },
            .glyphs => {
                const run = c.run();
                for (placed[run.first..][0..run.count]) |p| glyph(picture, given, c, p, ink);
            },
            .wave_whole, .wave_up => {
                const source = sources[c.source];
                var y = on.y0;
                while (y < on.y1) : (y += 1) {
                    // the strip's own pixel row, whatever of the strip is off the picture
                    const k: u16 = @intCast(y - c.rect.y);
                    const look = wave.look(switch (c.op) {
                        .wave_whole => wave.wholeRow(k, c.rect.h, source.whole),
                        .wave_up => wave.windowRow(c.place(), k, source.window),
                        else => unreachable,
                    }, c.rect.w);
                    const share = part(look.cover, c.cover);
                    var x = on.x0;
                    while (x < on.x1) : (x += 1) {
                        if (wave.lit(@intCast(x - c.rect.x), c.rect.w, look.reach)) lay(picture, x, y, ink, share);
                    }
                }
            },
        }
    }
}

/// The part of a rectangle that is on a picture: from `x0`, `y0` up to and not `x1`, `y1`,
/// in the picture's pixels. Nothing of it when the first is not before the second.
const Area = struct {
    x0: i32,
    y0: i32,
    x1: i32,
    y1: i32,

    fn of(rect: cmd.Rect, picture: Picture) Area {
        return .{
            .x0 = @max(0, @as(i32, rect.x)),
            .y0 = @max(0, @as(i32, rect.y)),
            .x1 = @min(@as(i32, picture.w), @as(i32, rect.x) + rect.w),
            .y1 = @min(@as(i32, picture.h), @as(i32, rect.y) + rect.h),
        };
    }
};

/// One placed glyph of a run: its rectangle of the page, a pixel of the page a pixel of the
/// picture, each at its coverage under the command's cover.
fn glyph(picture: Picture, given: Given, c: Cmd, p: text.Placed, ink: units.Colour) void {
    const g = given.face.glyphs[p.glyph];
    const left = @as(i32, c.rect.x) + p.dx;
    const top = @as(i32, c.rect.y) + p.dy;
    var y = @max(0, top);
    while (y < @min(@as(i32, picture.h), top + g.h)) : (y += 1) {
        const page_y: usize = @as(usize, g.y) + @as(usize, @intCast(y - top));
        var x = @max(0, left);
        while (x < @min(@as(i32, picture.w), left + g.w)) : (x += 1) {
            const page_x: usize = @as(usize, g.x) + @as(usize, @intCast(x - left));
            lay(picture, x, y, ink, part(given.page.coverage[page_y * given.page.width + page_x], c.cover));
        }
    }
}

/// A part `of` a cover: `of * cover / 255`, rounded down.
fn part(of: u8, cover: u8) u8 {
    return @intCast(@as(u32, of) * cover / 255);
}

/// The ink over the picture's pixel at `x`, `y`, which is on it, at the share `a`: each of
/// red, green and blue `(s * a + d * (255 - a) + 127) / 255`. A share of 0 leaves the pixel.
fn lay(picture: Picture, x: i32, y: i32, ink: units.Colour, a: u8) void {
    if (a == 0) return;
    const pixel = &picture.pixels[@as(usize, @intCast(y)) * picture.w + @as(usize, @intCast(x))];
    const was = units.Colour.from(pixel.*);
    pixel.* = units.Colour.rgb(
        over(ink.red(), was.red(), a),
        over(ink.green(), was.green(), a),
        over(ink.blue(), was.blue(), a),
    ).value();
}

fn over(s: u8, d: u8, a: u8) u8 {
    return @intCast((@as(u32, s) * a + @as(u32, d) * (255 - @as(u32, a)) + 127) / 255);
}

// ---------------------------------------------------------------------------------------
// The vectors. Every expected pixel is written out and worked by hand beside it: the
// share `a` a command lays at a pixel, then each of red, green and blue as
// (s * a + d * (255 - a) + 127) / 255, `s` the ink's and `d` what was there.

const testing = std.testing;
const Colour = units.Colour;

const black = 0;
const white = 1;
const green = 2;
const red = 3;
const amber = 4;
const least = 5;
const ground = 6;
const inks = [_]Colour{
    Colour.rgb(0x00, 0x00, 0x00),
    Colour.rgb(0xFF, 0xFF, 0xFF),
    Colour.rgb(0x00, 0xFF, 0x00),
    Colour.rgb(0xFF, 0x00, 0x00),
    Colour.rgb(0xFF, 0x80, 0x00),
    Colour.rgb(0x01, 0x01, 0x01),
    Colour.rgb(0x10, 0x20, 0x30),
};

/// A page four pixels by two, and a face of two glyphs of it, each two by two: `a` the left
/// half and `b` the right.
const coverage = [8]u8{
    255, 128, 0,   1,
    64,  255, 255, 0,
};
const face: text.Face = made: {
    var f: text.Face = .{ .ascent = 2, .descent = 0, .box = '#', .glyphs = @splat(.none) };
    f.glyphs['a'] = .{ .x = 0, .y = 0, .w = 2, .h = 2, .left = 0, .top = 2, .advance = 3 };
    f.glyphs['b'] = .{ .x = 2, .y = 0, .w = 2, .h = 2, .left = 0, .top = 2, .advance = 3 };
    f.glyphs['#'] = .{ .x = 0, .y = 0, .w = 2, .h = 2, .left = 0, .top = 2, .advance = 3 };
    break :made f;
};
const sample: Given = .{
    .face = &face,
    .page = .{ .width = 4, .height = 2, .coverage = &coverage },
    .palette = &inks,
};

fn fill(x: i16, y: i16, w: u16, h: u16, ink: cmd.Ink, cover: u8) Cmd {
    return .{ .op = .fill, .ink = ink, .cover = cover, .source = 0, .rect = .{ .x = x, .y = y, .w = w, .h = h }, .arg = 0 };
}

fn glyphs(x: i16, y: i16, first: u16, count: u16, ink: cmd.Ink, cover: u8) Cmd {
    return .{ .op = .glyphs, .ink = ink, .cover = cover, .source = 0, .rect = .{ .x = x, .y = y, .w = 6, .h = 2 }, .arg = Cmd.ofRun(.{ .first = first, .count = count }) };
}

fn column(peak: u8, high: u8) wave.Column {
    return .{ .peak = peak, .low = 0, .mid = 0, .high = high };
}

/// `n` pixels, each `v`.
fn all(comptime n: usize, v: u32) [n]u32 {
    return @splat(v);
}

/// The picture `w` wide that `before` becomes when `commands` are painted over it.
fn expectPicture(w: u16, before: []const u32, commands: []const Cmd, placed: []const text.Placed, sources: []const wave.Source, after: []const u32) !void {
    var pixels: [64]u32 = undefined;
    @memcpy(pixels[0..before.len], before);
    paint(.{ .w = w, .h = @intCast(before.len / w), .pixels = pixels[0..before.len] }, sample, commands, placed, sources);
    try testing.expectEqualSlices(u32, after, pixels[0..before.len]);
}

test "a fill at the whole of its cover replaces what is there, and no pixel outside it is touched" {
    const g = 0x102030;
    try expectPicture(4, &all(12, g), &.{fill(1, 1, 2, 1, amber, cmd.whole)}, &.{}, &.{}, &.{
        g, g,        g,        g,
        g, 0xFF8000, 0xFF8000, g,
        g, g,        g,        g,
    });
}

test "a fill at a part of its cover is the blend, each channel rounded to the nearest" {
    // amber FF 80 00 at 64 over 10 20 30:
    //   red   (255 * 64 + 16 * 191 + 127) / 255 = 19,503 / 255 = 76 = 0x4C
    //   green (128 * 64 + 32 * 191 + 127) / 255 = 14,431 / 255 = 56 = 0x38
    //   blue  (  0 * 64 + 48 * 191 + 127) / 255 =  9,295 / 255 = 36 = 0x24
    try expectPicture(1, &.{0x102030}, &.{fill(0, 0, 1, 1, amber, 64)}, &.{}, &.{}, &.{0x4C3824});
    // green over black at 191 and at 64: (255 * 191 + 127) / 255 = 191, (255 * 64 + 127) / 255 = 64
    try expectPicture(2, &.{ 0, 0 }, &.{ fill(0, 0, 1, 1, green, 191), fill(1, 0, 1, 1, green, 64) }, &.{}, &.{}, &.{ 0x00BF00, 0x004000 });
    // red at 128 over white: red (255 * 128 + 255 * 127 + 127) / 255 = 255; green and blue
    // (0 * 128 + 255 * 127 + 127) / 255 = 32,512 / 255 = 127
    try expectPicture(1, &.{0xFFFFFF}, &.{fill(0, 0, 1, 1, red, 128)}, &.{}, &.{}, &.{0xFF7F7F});
    // the least ink, 01 01 01, over black: at 128, (128 + 127) / 255 = 1; at 127, 254 / 255 = 0
    try expectPicture(2, &.{ 0, 0 }, &.{ fill(0, 0, 1, 1, least, 128), fill(1, 0, 1, 1, least, 127) }, &.{}, &.{}, &.{ 0x010101, 0x000000 });
    // white at 1 over black: (255 + 127) / 255 = 1
    try expectPicture(1, &.{0}, &.{fill(0, 0, 1, 1, white, 1)}, &.{}, &.{}, &.{0x010101});
}

test "a pixel written has its top byte 0, what was in it is not read, and one not written keeps it" {
    // as amber at 64 over 10 20 30 above, whatever the top byte was
    try expectPicture(2, &.{ 0xFF102030, 0xFF102030 }, &.{fill(0, 0, 1, 1, amber, 64)}, &.{}, &.{}, &.{ 0x004C3824, 0xFF102030 });
}

test "commands are drawn in order, each over the last" {
    // white, then red at 128 over it: FF 7F 7F as above
    try expectPicture(1, &.{0}, &.{ fill(0, 0, 1, 1, white, cmd.whole), fill(0, 0, 1, 1, red, 128) }, &.{}, &.{}, &.{0xFF7F7F});
    // red at 128 over black is (255 * 128 + 127) / 255 = 128; then white replaces it
    try expectPicture(1, &.{0}, &.{ fill(0, 0, 1, 1, red, 128), fill(0, 0, 1, 1, white, cmd.whole) }, &.{}, &.{}, &.{0xFFFFFF});
}

test "a command is drawn where it lies on the picture and nowhere else" {
    const w = 0xFFFFFF;
    // three by two. Off the top left by one each way: the picture's first pixel alone
    try expectPicture(3, &all(6, 0), &.{fill(-1, -1, 2, 2, white, cmd.whole)}, &.{}, &.{}, &.{ w, 0, 0, 0, 0, 0 });
    // past the bottom right: the picture's last pixel alone
    try expectPicture(3, &all(6, 0), &.{fill(2, 1, 10, 10, white, cmd.whole)}, &.{}, &.{}, &.{ 0, 0, 0, 0, 0, w });
    // wholly off it: beside it, above it, and ending at its edge
    try expectPicture(3, &all(6, 0), &.{ fill(3, 0, 1, 1, white, cmd.whole), fill(0, 2, 3, 1, white, cmd.whole), fill(-5, -5, 5, 5, white, cmd.whole) }, &.{}, &.{}, &all(6, 0));
    // at the far ends of what a rectangle can say: from 32,767 on, nothing; from -32,768
    // for 65,535, which ends at 32,767, all of it
    try expectPicture(3, &all(6, 0), &.{fill(32_767, 0, 65_535, 1, white, cmd.whole)}, &.{}, &.{}, &all(6, 0));
    try expectPicture(3, &all(6, 0), &.{fill(-32_768, -32_768, 65_535, 65_535, white, cmd.whole)}, &.{}, &.{}, &all(6, w));
}

test "a glyph is its own bitmap at its place: one pixel of the page a pixel of the picture, its coverage the share" {
    // `a` at the run's left and `b` three on, the run's line from 1, 1 of a picture six by
    // three. White over black at the whole cover, so a pixel is its coverage:
    //   a: 255 -> FF   128 -> (255 * 128 + 127) / 255 = 128 = 0x80
    //       64 -> 40   255 -> FF
    //   b:   0 -> not touched   1 -> 01
    //      255 -> FF            0 -> not touched
    const placed = [_]text.Placed{ .{ .dx = 0, .dy = 0, .glyph = 'a' }, .{ .dx = 3, .dy = 0, .glyph = 'b' } };
    try expectPicture(6, &all(18, 0), &.{glyphs(1, 1, 0, 2, white, cmd.whole)}, &placed, &.{}, &.{
        0, 0,        0,        0, 0,        0,
        0, 0xFFFFFF, 0x808080, 0, 0,        0x010101,
        0, 0x404040, 0xFFFFFF, 0, 0xFFFFFF, 0,
    });
}

test "a glyph's share is its coverage under the command's cover, rounded down, and a share of 0 leaves the pixel" {
    // `a` at a cover of 128, white over black:
    //   255 * 128 / 255 = 128 -> 80   128 * 128 / 255 = 64.25 -> 64 -> 40
    //    64 * 128 / 255 = 32.1 -> 32 -> 20   255 -> 80
    const a = [_]text.Placed{.{ .dx = 0, .dy = 0, .glyph = 'a' }};
    try expectPicture(2, &all(4, 0), &.{glyphs(0, 0, 0, 1, white, 128)}, &a, &.{}, &.{
        0x808080, 0x404040,
        0x202020, 0x808080,
    });
    // `b` at a cover of 128, white over 10 20 30: coverage 0 and 1 * 128 / 255 = 0 leave the
    // pixel (a share of 1 would make its red 17); coverage 255 is a share of 128:
    //   red   (255 * 128 + 16 * 127 + 127) / 255 = 34,799 / 255 = 136 = 0x88
    //   green (255 * 128 + 32 * 127 + 127) / 255 = 36,831 / 255 = 144 = 0x90
    //   blue  (255 * 128 + 48 * 127 + 127) / 255 = 38,863 / 255 = 152 = 0x98
    const g = 0x102030;
    const b = [_]text.Placed{.{ .dx = 0, .dy = 0, .glyph = 'b' }};
    try expectPicture(2, &all(4, g), &.{glyphs(0, 0, 0, 1, white, 128)}, &b, &.{}, &.{
        g,        g,
        0x889098, g,
    });
}

test "a run is its own glyphs of the list's, and a glyph partly off the picture is drawn where it is on it" {
    // the run of one from the second placed glyph: `a` one up and one left of the run's
    // line, so its last pixel alone (coverage 255) is on the picture, at its first
    const placed = [_]text.Placed{ .{ .dx = 0, .dy = 0, .glyph = 'b' }, .{ .dx = -1, .dy = -1, .glyph = 'a' } };
    try expectPicture(2, &all(4, 0), &.{glyphs(0, 0, 1, 1, white, cmd.whole)}, &placed, &.{}, &.{
        0xFFFFFF, 0,
        0,        0,
    });
}

test "a whole track down a strip: each pixel row its look about the middle, at the row's cover under the command's" {
    // three columns down three rows, two of them made, as the frame's second waveform:
    //   row 0  a peak of 255 with all its high band: reaches 2 each way, a cover of 255
    //   row 1  a peak of 1 and no high band: reaches 1, the two middle pixels, at 160
    //   row 2  not made: the faint band, 48, the whole width
    const columns = [_]wave.Column{ column(255, 255), column(1, 0), column(9, 9) };
    const sources = [_]wave.Source{
        .{ .whole = .{ .filled = 0, .columns = &.{} } },
        .{ .whole = .{ .filled = 2, .columns = &columns } },
    };
    const strip: Cmd = .{ .op = .wave_whole, .ink = white, .cover = cmd.whole, .source = 1, .rect = .{ .x = 1, .y = 0, .w = 4, .h = 3 }, .arg = 0 };
    // white over black at the whole cover: FF; (255 * 160 + 127) / 255 = 160 = 0xA0; 48 = 0x30
    try expectPicture(6, &all(18, 0), &.{strip}, &.{}, &sources, &.{
        0, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0,
        0, 0,        0xA0A0A0, 0xA0A0A0, 0,        0,
        0, 0x303030, 0x303030, 0x303030, 0x303030, 0,
    });
    // at a cover of 128: 255 * 128 / 255 = 128 = 0x80; 160 * 128 / 255 = 80.3 -> 80 = 0x50;
    // 48 * 128 / 255 = 24.09 -> 24 = 0x18
    var half = strip;
    half.cover = 128;
    try expectPicture(6, &all(18, 0), &.{half}, &.{}, &sources, &.{
        0, 0x808080, 0x808080, 0x808080, 0x808080, 0,
        0, 0,        0x505050, 0x505050, 0,        0,
        0, 0x181818, 0x181818, 0x181818, 0x181818, 0,
    });
    // a track with no waveform: nothing is touched
    var none = strip;
    none.source = 0;
    try expectPicture(6, &all(18, 0x102030), &.{none}, &.{}, &sources, &all(18, 0x102030));
}

test "a strip partly off the picture shows its own rows and pixels where they lie" {
    const columns = [_]wave.Column{ column(255, 255), column(1, 0), column(9, 9) };
    const sources = [_]wave.Source{.{ .whole = .{ .filled = 2, .columns = &columns } }};
    // a picture one wide and three tall is the strip's first pixel of each row: row 1
    // reaches only the two middle pixels, so it is not lit there
    var strip: Cmd = .{ .op = .wave_whole, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 4, .h = 3 }, .arg = 0 };
    try expectPicture(1, &.{ 0, 0, 0 }, &.{strip}, &.{}, &sources, &.{ 0xFFFFFF, 0, 0x303030 });
    // the strip one to the left: the picture is its second pixel of each row
    strip.rect.x = -1;
    try expectPicture(1, &.{ 0, 0, 0 }, &.{strip}, &.{}, &sources, &.{ 0xFFFFFF, 0xA0A0A0, 0x303030 });
    // the strip one up: the picture's rows are its rows 1 and 2, and nothing is below it
    strip.rect.y = -1;
    try expectPicture(1, &.{ 0, 0, 0 }, &.{strip}, &.{}, &sources, &.{ 0xA0A0A0, 0x303030, 0 });
}

test "a scrolling strip: a row of the window a pixel row, later above, the faint band where it is not read, nothing before the track" {
    // a window of four rows from the track's row 10: 10, 11 and 13 made, 12 not. The place
    // at the strip's top edge is the foot of row 15, so pixel row k shows row 14 - k:
    //   k 0  row 14  past the window: the band
    //   k 1  row 13  a peak of 1, no high band: the two middle pixels at 160
    //   k 2  row 12  not made: the band
    //   k 3  row 11  a peak of 255, no high band: the whole width at 160
    //   k 4  row 10  a peak of 255, all its high band: the whole width, whole
    //   k 5  row 9   before the window: the band
    const columns = [_]wave.Column{ column(255, 255), column(255, 0), column(9, 9), column(1, 0) };
    const made = [_]usize{0b1011};
    const sources = [_]wave.Source{.{ .window = .{ .key = 1, .first = 10, .columns = &columns, .made = &made } }};
    const strip: Cmd = .{ .op = .wave_up, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 4, .h = 6 }, .arg = 15 * wave.one };
    try expectPicture(4, &all(24, 0), &.{strip}, &.{}, &sources, &.{
        0x303030, 0x303030, 0x303030, 0x303030,
        0,        0xA0A0A0, 0xA0A0A0, 0,
        0x303030, 0x303030, 0x303030, 0x303030,
        0xA0A0A0, 0xA0A0A0, 0xA0A0A0, 0xA0A0A0,
        0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF,
        0x303030, 0x303030, 0x303030, 0x303030,
    });
    // the foot of row 2 at the top edge: rows 1 and 0, then before the track's start, where
    // nothing is touched. A window of those two rows, both whole bars
    const first = [_]wave.Column{ column(255, 255), column(255, 255) };
    const both = [_]usize{0b11};
    const start = [_]wave.Source{.{ .window = .{ .key = 2, .first = 0, .columns = &first, .made = &both } }};
    var from_start = strip;
    from_start.rect = .{ .x = 0, .y = 0, .w = 2, .h = 4 };
    from_start.arg = 2 * wave.one;
    const g = 0x102030;
    try expectPicture(2, &all(8, g), &.{from_start}, &.{}, &start, &.{
        0xFFFFFF, 0xFFFFFF,
        0xFFFFFF, 0xFFFFFF,
        g,        g,
        g,        g,
    });
}

test "a frame of every kind of command, each over what the last left" {
    // four by two. The ground, 10 20 30, whole; a strip of one whole bar down the left two
    // columns in white at 128; amber at 64 across the top row; `a` in red at the right.
    //   ground                        10 20 30 everywhere
    //   strip, a share of 128         88 90 98 (as white at 128 over 10 20 30 above)
    //   amber at 64 over 88 90 98     red   (255 * 64 + 136 * 191 + 127) / 255 = 42,423 / 255 = 166 = 0xA6
    //                                 green (128 * 64 + 144 * 191 + 127) / 255 = 35,823 / 255 = 140 = 0x8C
    //                                 blue  (  0 * 64 + 152 * 191 + 127) / 255 = 29,159 / 255 = 114 = 0x72
    //   amber at 64 over 10 20 30     4C 38 24 (as above)
    //   `a` at 2, 0, red, whole cover:
    //     255 over 4C 38 24           FF 00 00
    //     128 over 4C 38 24           red   (255 * 128 + 76 * 127 + 127) / 255 = 42,419 / 255 = 166 = 0xA6
    //                                 green (56 * 127 + 127) / 255 = 7,239 / 255 = 28 = 0x1C
    //                                 blue  (36 * 127 + 127) / 255 = 4,699 / 255 = 18 = 0x12
    //      64 over 10 20 30           red   (255 * 64 + 16 * 191 + 127) / 255 = 76 = 0x4C
    //                                 green (32 * 191 + 127) / 255 = 6,239 / 255 = 24 = 0x18
    //                                 blue  (48 * 191 + 127) / 255 = 9,295 / 255 = 36 = 0x24
    //     255 over 10 20 30           FF 00 00
    const columns = [_]wave.Column{column(255, 255)};
    const sources = [_]wave.Source{.{ .whole = .{ .filled = 1, .columns = &columns } }};
    const placed = [_]text.Placed{.{ .dx = 0, .dy = 0, .glyph = 'a' }};
    try expectPicture(4, &all(8, 0xABCDEF), &.{
        fill(0, 0, 4, 2, ground, cmd.whole),
        .{ .op = .wave_whole, .ink = white, .cover = 128, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 2, .h = 2 }, .arg = 0 },
        fill(0, 0, 4, 1, amber, 64),
        glyphs(2, 0, 0, 1, red, cmd.whole),
    }, &placed, &sources, &.{
        0xA68C72, 0xA68C72, 0xFF0000, 0xA61C12,
        0x889098, 0x889098, 0x4C1824, 0xFF0000,
    });
}
