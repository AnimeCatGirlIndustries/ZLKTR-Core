//! The reference painter: what a list looks like, as pixels. It is the one definition of a
//! command's pixels, and every display is held to it: a display draws the same picture by
//! its own means. It is not a display and has none of a display's calls.
//!
//! It lays nothing out: a glyph is where the list's placed glyphs put it, and a waveform's
//! rows are wave.zig's. It draws over what the picture holds and clears nothing first. Pure:
//! no allocation, no I/O, no float, and nothing of what it is given is kept after it
//! returns. Its work is bounded by the commands' areas on the picture and, for a whole
//! track's row, the columns the row shows. No real-time turn calls it.
//! docs/spec/draw-reference.md.
const std = @import("std");
const cmd = @import("cmd.zig");
const text = @import("text.zig");
const ring = @import("ring.zig");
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
/// the frame's waveforms. The caller's errors, each asserted: an ink the palette lacks; a
/// source the frame lacks, or one that is not of the command's kind; a run past `placed`;
/// a glyph past the face's, or one whose rectangle is not within the page; a page that is
/// not `width * height` long.
pub fn paint(picture: Picture, given: Given, commands: []const Cmd, placed: []const text.Placed, sources: []const wave.Source) void {
    std.debug.assert(picture.pixels.len == @as(usize, picture.w) * picture.h);
    std.debug.assert(given.page.coverage.len == @as(usize, given.page.width) * given.page.height);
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
                // of the command's kind, whether or not a row of the strip is on the picture
                std.debug.assert((c.op == .wave_whole) == (source == .whole));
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
            .ring => {
                const side = @min(c.rect.w, c.rect.h);
                const left = @as(i32, c.rect.x) + (c.rect.w - side) / 2;
                const top = @as(i32, c.rect.y) + (c.rect.h - side) / 2;
                var y = @max(on.y0, top);
                while (y < @min(on.y1, top + side)) : (y += 1) {
                    var x = @max(on.x0, left);
                    while (x < @min(on.x1, left + side)) : (x += 1) {
                        lay(picture, x, y, ink, part(ring.cover(c.ring(), side, @intCast(x - left), @intCast(y - top)), c.cover));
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
    std.debug.assert(@as(u32, g.x) + g.w <= given.page.width and @as(u32, g.y) + g.h <= given.page.height);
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

const white = 0;
const green = 1;
const red = 2;
const amber = 3;
const least = 4;
const ground = 5;
const leaf = 6;
const cyan = 7;
const dark = 8;
const inks = [_]Colour{
    Colour.rgb(0xFF, 0xFF, 0xFF),
    Colour.rgb(0x00, 0xFF, 0x00),
    Colour.rgb(0xFF, 0x00, 0x00),
    Colour.rgb(0xFF, 0x80, 0x00),
    Colour.rgb(0x01, 0x01, 0x01),
    Colour.rgb(0x10, 0x20, 0x30),
    Colour.rgb(0x43, 0xA0, 0x47),
    Colour.rgb(0x00, 0xAC, 0xC1),
    Colour.rgb(0x10, 0x10, 0x10),
};

/// A page four pixels by three, and a face of three glyphs of it, each two by two: `a` the
/// top left, `b` the top right, and `c` the middle of the lower two rows.
const coverage = [12]u8{
    255, 128, 0,   1,
    64,  255, 255, 0,
    32,  200, 16,  240,
};
const face: text.Face = made: {
    var f: text.Face = .{ .ascent = 2, .descent = 0, .box = '#', .glyphs = @splat(.none) };
    f.glyphs['a'] = .{ .x = 0, .y = 0, .w = 2, .h = 2, .left = 0, .top = 2, .advance = 3 };
    f.glyphs['b'] = .{ .x = 2, .y = 0, .w = 2, .h = 2, .left = 0, .top = 2, .advance = 3 };
    f.glyphs['c'] = .{ .x = 1, .y = 1, .w = 2, .h = 2, .left = 0, .top = 2, .advance = 3 };
    f.glyphs['#'] = .{ .x = 0, .y = 0, .w = 2, .h = 2, .left = 0, .top = 2, .advance = 3 };
    break :made f;
};
const sample: Given = .{
    .face = &face,
    .page = .{ .width = 4, .height = 3, .coverage = &coverage },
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
    // wholly off it: beside it, below it, and ending at its edge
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
    // `a` at a cover of 129, white over black:
    //   255 * 129 / 255 = 129 -> (255 * 129 + 127) / 255 = 129 = 0x81
    //   128 * 129 / 255 = 64.75 -> 64 -> 0x40 (the nearest, 65, would be 0x41)
    //    64 * 129 / 255 = 32.4 -> 32 -> 0x20
    const a = [_]text.Placed{.{ .dx = 0, .dy = 0, .glyph = 'a' }};
    try expectPicture(2, &all(4, 0), &.{glyphs(0, 0, 0, 1, white, 129)}, &a, &.{}, &.{
        0x818181, 0x404040,
        0x202020, 0x818181,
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
    const sources = [_]wave.Source{.{ .window = .{ .key = 1, .first = 10, .group = 1, .columns = &columns, .made = &made } }};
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
    const start = [_]wave.Source{.{ .window = .{ .key = 2, .first = 0, .group = 1, .columns = &first, .made = &both } }};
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

test "a share of 0 leaves the whole pixel, its top byte with it: a command at no cover, a glyph's pixel of no coverage" {
    try expectPicture(1, &.{0xFF102030}, &.{fill(0, 0, 1, 1, amber, 0)}, &.{}, &.{}, &.{0xFF102030});
    // a run and a strip at no cover: `a`, every pixel of it with some coverage, and one
    // whole bar across both rows; c * 0 / 255 = 0 whatever `c` is
    const a = [_]text.Placed{.{ .dx = 0, .dy = 0, .glyph = 'a' }};
    const columns = [_]wave.Column{column(255, 255)};
    const sources = [_]wave.Source{.{ .whole = .{ .filled = 1, .columns = &columns } }};
    try expectPicture(2, &all(4, 0xFF102030), &.{
        glyphs(0, 0, 0, 1, white, 0),
        .{ .op = .wave_whole, .ink = white, .cover = 0, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 2, .h = 2 }, .arg = 0 },
    }, &a, &sources, &all(4, 0xFF102030));
    // `b`, white at the whole cover, over pixels whose top byte is AA: coverage 0 leaves
    // them; 1 is 01 01 01 and 255 is white, each with its top byte 0
    const b = [_]text.Placed{.{ .dx = 0, .dy = 0, .glyph = 'b' }};
    try expectPicture(2, &all(4, 0xAA000000), &.{glyphs(0, 0, 0, 1, white, cmd.whole)}, &b, &.{}, &.{
        0xAA000000, 0x00010101,
        0x00FFFFFF, 0xAA000000,
    });
}

test "a rectangle of no width or no height draws nothing" {
    const columns = [_]wave.Column{column(255, 255)};
    const sources = [_]wave.Source{.{ .whole = .{ .filled = 1, .columns = &columns } }};
    try expectPicture(2, &all(4, 0), &.{
        fill(0, 0, 0, 2, white, cmd.whole),
        fill(0, 0, 2, 0, white, cmd.whole),
        .{ .op = .wave_whole, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 0, .h = 2 }, .arg = 0 },
        .{ .op = .wave_whole, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 2, .h = 0 }, .arg = 0 },
    }, &.{}, &sources, &all(4, 0));
}

test "a fill off two edges at once, and the blends of the inks a screen lays over one another" {
    // off the left and the bottom together: the first pixel of the second row alone
    try expectPicture(2, &all(4, 0), &.{fill(-1, 1, 2, 5, white, cmd.whole)}, &.{}, &.{}, &.{ 0, 0, 0xFFFFFF, 0 });
    // 00 AC C1 at 32 over 90 90 90:
    //   red   (  0 * 32 + 144 * 223 + 127) / 255 = 32,239 / 255 = 126 = 0x7E
    //   green (172 * 32 + 144 * 223 + 127) / 255 = 37,743 / 255 = 148 = 0x94
    //   blue  (193 * 32 + 144 * 223 + 127) / 255 = 38,415 / 255 = 150 = 0x96
    try expectPicture(1, &.{0x909090}, &.{fill(0, 0, 1, 1, cyan, 32)}, &.{}, &.{}, &.{0x7E9496});
    // 00 AC C1 at 128 over 43 A0 47:
    //   red   (  0 * 128 +  67 * 127 + 127) / 255 =  8,636 / 255 =  33 = 0x21
    //   green (172 * 128 + 160 * 127 + 127) / 255 = 42,463 / 255 = 166 = 0xA6
    //   blue  (193 * 128 +  71 * 127 + 127) / 255 = 33,848 / 255 = 132 = 0x84
    try expectPicture(1, &.{0x43A047}, &.{fill(0, 0, 1, 1, cyan, 128)}, &.{}, &.{}, &.{0x21A684});
    // 10 10 10 at 176 over 2C 2C 2C: (16 * 176 + 44 * 79 + 127) / 255 = 6,419 / 255 = 25 = 0x19;
    // over 3C 3C 3C: (16 * 176 + 60 * 79 + 127) / 255 = 7,683 / 255 = 30 = 0x1E
    try expectPicture(2, &.{ 0x2C2C2C, 0x3C3C3C }, &.{fill(0, 0, 2, 1, dark, 176)}, &.{}, &.{}, &.{ 0x191919, 0x1E1E1E });
}

test "a glyph is read from its own rectangle of the page, wherever in the page that is" {
    // `c` is the page's two middle columns of its lower two rows: 255 255 over 200 16
    const c = [_]text.Placed{.{ .dx = 0, .dy = 0, .glyph = 'c' }};
    try expectPicture(2, &all(4, 0), &.{glyphs(0, 0, 0, 1, white, cmd.whole)}, &c, &.{}, &.{
        0xFFFFFF, 0xFFFFFF,
        0xC8C8C8, 0x101010,
    });
}

test "a run is not clipped by its command's rectangle: a glyph placed outside it is drawn where it is on the picture" {
    // the run's line is from 1, 1; `a` is placed one up and one left of it, at the
    // picture's first pixel, so three of its four pixels are outside the line
    const placed = [_]text.Placed{.{ .dx = -1, .dy = -1, .glyph = 'a' }};
    try expectPicture(3, &all(9, 0), &.{glyphs(1, 1, 0, 1, white, cmd.whole)}, &placed, &.{}, &.{
        0xFFFFFF, 0x808080, 0,
        0x404040, 0xFFFFFF, 0,
        0,        0,        0,
    });
}

test "a glyph off the right or the bottom of the picture: its pixels on the picture alone, none carried into another row" {
    const a = [_]text.Placed{.{ .dx = 0, .dy = 0, .glyph = 'a' }};
    // at the last column: its left column alone, 255 over 64
    try expectPicture(2, &all(4, 0), &.{glyphs(1, 0, 0, 1, white, cmd.whole)}, &a, &.{}, &.{
        0, 0xFFFFFF,
        0, 0x404040,
    });
    // at the last row: its top row alone, 255 and 128
    try expectPicture(2, &all(4, 0), &.{glyphs(0, 1, 0, 1, white, cmd.whole)}, &a, &.{}, &.{
        0,        0,
        0xFFFFFF, 0x808080,
    });
    // at the last pixel: its first pixel alone
    try expectPicture(2, &all(4, 0), &.{glyphs(1, 1, 0, 1, white, cmd.whole)}, &a, &.{}, &.{
        0, 0,
        0, 0xFFFFFF,
    });
}

test "a glyph wholly off the picture draws nothing, at the far ends of what a place can say too" {
    // a picture two by two, and `a`, two by two, with every pixel of some coverage
    const placed = [_]text.Placed{
        .{ .dx = 0, .dy = 0, .glyph = 'a' },
        .{ .dx = 32_767, .dy = 32_767, .glyph = 'a' },
        .{ .dx = -32_768, .dy = -32_768, .glyph = 'a' },
        .{ .dx = -32_768, .dy = 0, .glyph = 'a' },
        .{ .dx = 0, .dy = -32_768, .glyph = 'a' },
    };
    const g = 0x102030;
    try expectPicture(2, &all(4, g), &.{
        // beside it, below it, and ending at its top and at its left edge
        glyphs(2, 0, 0, 1, white, cmd.whole),
        glyphs(0, 2, 0, 1, white, cmd.whole),
        glyphs(0, -2, 0, 1, white, cmd.whole),
        glyphs(-2, 0, 0, 1, white, cmd.whole),
        // the furthest a run's line and a glyph's place in it reach together: from 65,534
        // each way, and from -65,536, which ends at -65,534
        glyphs(32_767, 32_767, 1, 1, white, cmd.whole),
        glyphs(-32_768, -32_768, 2, 1, white, cmd.whole),
        // the same on one axis alone, the other on the picture: a sum kept in 16 bits would
        // come round to 0 and put the glyph on the picture's corner
        glyphs(-32_768, 0, 3, 1, white, cmd.whole),
        glyphs(0, -32_768, 4, 1, white, cmd.whole),
    }, &placed, &.{}, &all(4, g));
}

test "glyphs of one run that overlap are each laid over the last" {
    // `a` twice at one place, on a picture of its top row: 255 is white both times; 128
    // is 80, then white at 128 over it: (255 * 128 + 128 * 127 + 127) / 255 = 49,023 / 255 = 192 = 0xC0
    const twice = [_]text.Placed{ .{ .dx = 0, .dy = 0, .glyph = 'a' }, .{ .dx = 0, .dy = 0, .glyph = 'a' } };
    try expectPicture(2, &all(2, 0), &.{glyphs(0, 0, 0, 2, white, cmd.whole)}, &twice, &.{}, &.{ 0xFFFFFF, 0xC0C0C0 });
}

test "a waveform's share is the row's cover under the command's, rounded down" {
    // one row of a peak of 255 and no high band, two wide: both pixels, a cover of 160.
    // At a cover of 129: 160 * 129 / 255 = 80.94 -> 80 -> (255 * 80 + 127) / 255 = 80 = 0x50
    // (the nearest, 81, would be 0x51)
    const columns = [_]wave.Column{column(255, 0)};
    const sources = [_]wave.Source{.{ .whole = .{ .filled = 1, .columns = &columns } }};
    const strip: Cmd = .{ .op = .wave_whole, .ink = white, .cover = 129, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 2, .h = 1 }, .arg = 0 };
    try expectPicture(2, &all(2, 0), &.{strip}, &.{}, &sources, &.{ 0x505050, 0x505050 });
}

test "a row's look: silence is nothing, a peak part way reaches part way, an odd width's last pixel is out, the high band is the cover" {
    // one column a row, each row one pixel tall, white over black at the whole cover
    const whole_of = struct {
        fn strip(w: u16) Cmd {
            return .{ .op = .wave_whole, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = w, .h = 1 }, .arg = 0 };
        }
    };
    // silence: a read row with a peak of 0 touches nothing
    const silent = [_]wave.Column{column(0, 255)};
    try expectPicture(4, &all(4, 0x102030), &.{whole_of.strip(4)}, &.{}, &.{.{ .whole = .{ .filled = 1, .columns = &silent } }}, &all(4, 0x102030));
    // a peak of 128 across 20: (128 * 10 + 254) / 255 = 6.02 -> 6 each way of the middle,
    // pixels 4 to 15, at 160 = 0xA0
    const part_way = [_]wave.Column{column(128, 0)};
    const a = 0xA0A0A0;
    try expectPicture(20, &all(20, 0), &.{whole_of.strip(20)}, &.{}, &.{.{ .whole = .{ .filled = 1, .columns = &part_way } }}, &.{
        0, 0, 0, 0, a, a, a, a, a, a, a, a, a, a, a, a, 0, 0, 0, 0,
    });
    // five wide: two halves of two, and the fifth pixel outside them
    const full = [_]wave.Column{column(255, 255)};
    const w = 0xFFFFFF;
    try expectPicture(5, &all(5, 0), &.{whole_of.strip(5)}, &.{}, &.{.{ .whole = .{ .filled = 1, .columns = &full } }}, &.{ w, w, w, w, 0 });
    // a high band of 128: 160 + 128 * 95 / 255 = 160 + 47.7 -> 207 = 0xCF
    const some_high = [_]wave.Column{column(255, 128)};
    try expectPicture(2, &all(2, 0), &.{whole_of.strip(2)}, &.{}, &.{.{ .whole = .{ .filled = 1, .columns = &some_high } }}, &.{ 0xCFCFCF, 0xCFCFCF });
}

test "a pixel row of a whole track that shows several columns is the greatest of each of their fields" {
    // two columns in one row four wide: the peak of one, 200, and the high band of the
    // other, 200. It reaches (200 * 2 + 254) / 255 = 2.56 -> 2, the whole width, at
    // 160 + 200 * 95 / 255 = 160 + 74.5 -> 234 = 0xEA. The first column alone would reach 1
    const columns = [_]wave.Column{ column(10, 200), column(200, 10) };
    const sources = [_]wave.Source{.{ .whole = .{ .filled = 2, .columns = &columns } }};
    const strip: Cmd = .{ .op = .wave_whole, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 4, .h = 1 }, .arg = 0 };
    try expectPicture(4, &all(4, 0), &.{strip}, &.{}, &sources, &all(4, 0xEAEAEA));
}

test "a whole track's strip that runs off the bottom is still the strip's height tall" {
    // three columns down a strip three tall, on a picture one tall: its row is the strip's
    // first of three, the quiet first column alone (a peak of 1: both pixels, at 160), not
    // all three columns in one row
    const columns = [_]wave.Column{ column(1, 0), column(255, 255), column(255, 255) };
    const sources = [_]wave.Source{.{ .whole = .{ .filled = 3, .columns = &columns } }};
    const strip: Cmd = .{ .op = .wave_whole, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 2, .h = 3 }, .arg = 0 };
    try expectPicture(2, &all(2, 0), &.{strip}, &.{}, &sources, &.{ 0xA0A0A0, 0xA0A0A0 });
}

test "a waveform in a coloured ink: the band of a row not read, over a ground" {
    // 43 A0 47 as the band, 48, over 10 10 10:
    //   red   ( 67 * 48 + 16 * 207 + 127) / 255 =  6,655 / 255 = 26 = 0x1A
    //   green (160 * 48 + 16 * 207 + 127) / 255 = 11,119 / 255 = 43 = 0x2B
    //   blue  ( 71 * 48 + 16 * 207 + 127) / 255 =  6,847 / 255 = 26 = 0x1A
    const columns = [_]wave.Column{column(255, 255)};
    const sources = [_]wave.Source{.{ .whole = .{ .filled = 0, .columns = &columns } }};
    const strip: Cmd = .{ .op = .wave_whole, .ink = leaf, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 2, .h = 1 }, .arg = 0 };
    try expectPicture(2, &all(2, 0x101010), &.{strip}, &.{}, &sources, &.{ 0x1A2B1A, 0x1A2B1A });
}

test "a scrolling strip partly off the picture, at a part of its cover, its place part way into a row: the strip's own rows and pixels" {
    // a strip four by four from -1, -1 on a picture three by three: the picture's pixel
    // x, y is the strip's x + 1 of its row y + 1. The place at the strip's top edge is a
    // quarter of a row past the foot of row 3 (3 * 256 + 64), so its row k shows
    // floor((832 - 256 * k - 128) / 256): rows 2, 1, 0 and then before the track.
    //   picture row 0  strip row 1  track row 1: a peak of 255, the whole width, at 160
    //   picture row 1  strip row 2  track row 0: a peak of 1, the strip's two middle
    //                               pixels, which are the picture's first two, at 160
    //   picture row 2  strip row 3  before the track: nothing
    // white at 129 over black: 160 * 129 / 255 = 80.94 -> 80 = 0x50
    const columns = [_]wave.Column{ column(1, 0), column(255, 0), column(255, 255) };
    const made = [_]usize{0b111};
    const sources = [_]wave.Source{.{ .window = .{ .key = 3, .first = 0, .group = 1, .columns = &columns, .made = &made } }};
    var strip: Cmd = .{ .op = .wave_up, .ink = white, .cover = 129, .source = 0, .rect = .{ .x = -1, .y = -1, .w = 4, .h = 4 }, .arg = 3 * wave.one + 64 };
    const p = 0x505050;
    try expectPicture(3, &all(9, 0), &.{strip}, &.{}, &sources, &.{
        p, p, p,
        p, p, 0,
        0, 0, 0,
    });
    // a place before the track's start: every row of the strip is before it
    strip.arg = @bitCast(@as(i32, -192));
    try expectPicture(3, &all(9, 0x102030), &.{strip}, &.{}, &sources, &all(9, 0x102030));
}

test "silence in a scrolling strip touches nothing" {
    // one row of the window, made, with a peak of 0, at the strip's only pixel row
    const columns = [_]wave.Column{column(0, 0)};
    const made = [_]usize{0b1};
    const sources = [_]wave.Source{.{ .window = .{ .key = 4, .first = 0, .group = 1, .columns = &columns, .made = &made } }};
    const strip: Cmd = .{ .op = .wave_up, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 2, .h = 1 }, .arg = wave.one };
    try expectPicture(2, &all(2, 0x102030), &.{strip}, &.{}, &sources, &all(2, 0x102030));
}

test "a scrolling strip off the right and the bottom of the picture: its own rows and pixels, none carried into another row" {
    // a strip four by three from 1, 1 on a picture three by three: the picture's pixel
    // x, y is the strip's x - 1 of its row y - 1, so the strip's last two columns and its
    // last row are off it. The place at the strip's top edge is the foot of row 2, so its
    // row k shows row 1 - k:
    //   picture row 0               outside the strip: not touched
    //   picture row 1  strip row 0  track row 1: a peak of 1, the strip's two middle
    //                               pixels at 160, of which its second is the picture's last
    //   picture row 2  strip row 1  track row 0: a whole bar, the strip's first two pixels
    //                  strip row 2  before the track, and off the picture
    const columns = [_]wave.Column{ column(255, 255), column(1, 0) };
    const made = [_]usize{0b11};
    const sources = [_]wave.Source{.{ .window = .{ .key = 5, .first = 0, .group = 1, .columns = &columns, .made = &made } }};
    const strip: Cmd = .{ .op = .wave_up, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 1, .y = 1, .w = 4, .h = 3 }, .arg = 2 * wave.one };
    try expectPicture(3, &all(9, 0), &.{strip}, &.{}, &sources, &.{
        0, 0,        0,
        0, 0,        0xA0A0A0,
        0, 0xFFFFFF, 0xFFFFFF,
    });
}

test "a ring is in the largest square in the middle of its rectangle, at what it covers under the command's cover" {
    // a square of 50 in the middle of 52 by 50; the ring not cut, so that any place from
    // 11 to 18 pixels from its middle is in it
    const not_cut: ring.Ring = .{ .count = 1, .part = .segments, .which = 1 };
    const as = Cmd.ofRing(not_cut);
    const c: Cmd = .{ .op = .ring, .ink = white, .cover = 128, .source = as.source, .rect = .{ .x = 0, .y = 0, .w = 52, .h = 50 }, .arg = as.arg };
    try testing.expectEqual(not_cut, c.ring());
    var pixels: [52 * 50]u32 = @splat(0xAA000000);
    paint(.{ .w = 52, .h = 50, .pixels = &pixels }, sample, &.{c}, &.{}, &.{});
    // (255 * 128 + 0 * 127 + 127) / 255 is 128
    const lit = 0x00808080;
    // the middle is between the pixels 25 and 26 across, and 24 and 25 down
    try testing.expectEqual(@as(u32, lit), pixels[24 * 52 + 26 + 12]);
    try testing.expectEqual(@as(u32, lit), pixels[25 * 52 + 25 - 12]);
    try testing.expectEqual(@as(u32, lit), pixels[(25 + 12) * 52 + 25]);
    // the hole, and past the ring, are not touched
    for ([_]usize{ 24 * 52 + 26, 24 * 52 + 26 + 7, 24 * 52 + 26 + 20, 0, 52 * 50 - 1 }) |i| try testing.expectEqual(@as(u32, 0xAA000000), pixels[i]);
    // the same with its left half off the picture, and its top: what is on it is the same
    var half: [26 * 25]u32 = @splat(0xAA000000);
    var moved = c;
    moved.rect.x = -26;
    moved.rect.y = -25;
    paint(.{ .w = 26, .h = 25, .pixels = &half }, sample, &.{moved}, &.{}, &.{});
    for (0..25) |y| try testing.expectEqualSlices(u32, pixels[(y + 25) * 52 + 26 ..][0..26], half[y * 26 ..][0..26]);
    // in a rectangle much wider or taller it is the square's own picture, 20 in
    var square: [20 * 20]u32 = @splat(0xAA000000);
    var wide: [60 * 20]u32 = @splat(0xAA000000);
    var tall: [20 * 60]u32 = @splat(0xAA000000);
    var at = c;
    at.rect = .{ .x = 0, .y = 0, .w = 20, .h = 20 };
    paint(.{ .w = 20, .h = 20, .pixels = &square }, sample, &.{at}, &.{}, &.{});
    at.rect.w = 60;
    paint(.{ .w = 60, .h = 20, .pixels = &wide }, sample, &.{at}, &.{}, &.{});
    at.rect = .{ .x = 0, .y = 0, .w = 20, .h = 60 };
    paint(.{ .w = 20, .h = 60, .pixels = &tall }, sample, &.{at}, &.{}, &.{});
    for (0..20) |y| try testing.expectEqualSlices(u32, square[y * 20 ..][0..20], wide[y * 60 + 20 ..][0..20]);
    try testing.expectEqualSlices(u32, &square, tall[20 * 20 ..][0..400]);
}

test "a picture of no width or no height: every kind of command is painted and no pixel is read or written" {
    // the picture's pixels are none, taken from the middle of four that must stand
    const placed = [_]text.Placed{.{ .dx = 0, .dy = 0, .glyph = 'a' }};
    const columns = [_]wave.Column{column(255, 255)};
    const made = [_]usize{0b1};
    const sources = [_]wave.Source{
        .{ .whole = .{ .filled = 1, .columns = &columns } },
        .{ .window = .{ .key = 6, .first = 0, .group = 1, .columns = &columns, .made = &made } },
    };
    const commands = [_]Cmd{
        fill(-1, -1, 4, 4, white, cmd.whole),
        glyphs(0, 0, 0, 1, white, cmd.whole),
        .{ .op = .wave_whole, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 2, .h = 2 }, .arg = 0 },
        .{ .op = .wave_up, .ink = white, .cover = cmd.whole, .source = 1, .rect = .{ .x = 0, .y = 0, .w = 2, .h = 2 }, .arg = wave.one },
        .{ .op = .ring, .ink = white, .cover = cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = 2, .h = 2 }, .arg = 1 },
    };
    var store: [4]u32 = @splat(0xAA102030);
    paint(.{ .w = 0, .h = 3, .pixels = store[2..2] }, sample, &commands, &placed, &sources);
    paint(.{ .w = 3, .h = 0, .pixels = store[2..2] }, sample, &commands, &placed, &sources);
    paint(.{ .w = 0, .h = 0, .pixels = store[2..2] }, sample, &commands, &placed, &sources);
    try testing.expectEqualSlices(u32, &all(4, 0xAA102030), &store);
}
