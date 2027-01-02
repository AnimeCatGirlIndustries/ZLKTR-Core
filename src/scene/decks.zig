//! The decks' view: the screen with a column down each side and the two decks side by side
//! between them, each with a band at its top that names its track, says whether it plays
//! and gives its tempo, and under it, along the deck's outer edge, the whole track's
//! waveform with a mark where the playhead is; beside that strip the deck's lane, its
//! track scrolling past the playhead's line, time running up. One lane a deck.
//!
//! `build` is the whole of it: a list made from what it is given and nothing else.
const std = @import("std");
const draw = @import("../root.zig").draw;
const core = @import("../root.zig");
/// What a deck's pads do: the deck's own pad mode.
const PadMode = @import("../deck/sent.zig").PadMode;
/// A deck's loop as the deck says it: none, started (its in alone), set or looping.
const LoopView = @import("../deck/model.zig").LoopView;
/// A stretch of the track: a stored loop's two ends.
const Loop = @import("../sinc.zig").Loop;
const Said = @import("../ui/said.zig").Said;

pub fn Of(comptime N: type) type {
    return struct {
        const layout = N.layout;
        const palette = N.palette;
        const face = N.face;
        const List = N.screen.List;

        const Rect = draw.Rect;
        const whole = draw.cmd.whole;

        /// What the view shows of a deck: what the draw thread reads of it each frame.
        pub const DeckView = struct {
            /// The name of the track the deck holds; empty for a deck that holds none. Read during
            /// `build` and not kept.
            name: []const u8 = "",
            playing: bool = false,
            /// The deck's tempo as it was last sent: parts a million from the track's own speed, as
            /// the deck reports it.
            tempo_ppm: i32 = 0,
            /// Whether the frame has the deck's track's overview, as waveform source the deck's
            /// number.
            overview: bool = false,
            /// Whether the frame has the deck's track's rows about the playhead, as waveform source
            /// `scrollSource`.
            detail: bool = false,
            /// The playhead and the track's length, in the arena's frames: where the mark is.
            at: u32 = 0,
            frames: u32 = 0,
            /// The deck's cue point, in the arena's frames: where CUE takes it.
            cue: u32 = 0,
            /// The deck's loop: its state and ends, in the arena's frames.
            loop: LoopView = .{},
            /// The power of two of beats that loop is long by the track's grid, when it is one
            /// (`Grid.expOf`): said in beats in place of seconds.
            loop_beats: ?i8 = null,
            /// The track's hot cues the deck holds, by their number, in the arena's frames; null
            /// for one not set.
            hot: [hot_cues]?u32 = @splat(null),
            /// The track's stored loops the deck holds, by their number, in the arena's frames;
            /// null for one not kept.
            loops: [stored_loops]?Loop = @splat(null),
            /// The track's beat grid, in the arena's frames; null with none. Read during `build`
            /// and not kept.
            grid: ?*const core.model.grid.Grid = null,
            /// What the deck's pads send, said at the right end of the band's first line; null
            /// says nothing.
            pads: ?PadMode = null,
            /// QUANTIZE on: `Q` before what the pads send.
            quantize: bool = false,
            /// SLIP on: `S` before that.
            slip: bool = false,
            /// What the deck's lane says of the load asked of it, beside the track it holds.
            next: Next = .none,
            /// What its band says for a while of a press that did nothing, in place of the third
            /// line.
            said: Said = .none,
        };

        /// A load asked of a deck's lane and not yet held: the file's name while it loads, or why it
        /// was refused, which stands until the next load is asked. The name is read during `build`
        /// and not kept.
        pub const Next = union(enum) {
            none,
            loading: []const u8,
            refused: core.Refusal,
        };

        /// The hot cues a track has, and its stored loops.
        const hot_cues = core.model.points.hot_cues;
        const stored_loops = core.model.points.loops;

        /// The frame's waveforms, by their number in a waveform command: each deck's overview, then
        /// each deck's scrolling rows.
        pub const sources = 2 * N.deck_count;

        pub fn overviewSource(deck: layout.Deck) u8 {
            return @backingInt(deck);
        }

        pub fn scrollSource(deck: layout.Deck) u8 {
            return @as(u8, N.deck_count) + @backingInt(deck);
        }

        const screen: Rect = .{ .x = 0, .y = 0, .w = layout.panel_width, .h = layout.panel_height };
        const flank = layout.flank_width;
        /// The column down each side of the screen.
        const left_flank: Rect = .{ .x = 0, .y = 0, .w = flank, .h = screen.h };
        const right_flank: Rect = .{ .x = screen.w - flank, .y = 0, .w = flank, .h = screen.h };
        /// A deck's half of what is between them.
        const half_w: u16 = (screen.w - 2 * flank) / N.deck_count;

        /// The band at the top of a deck's half: the left deck's half is the left one.
        fn band(deck: layout.Deck) Rect {
            return .{ .x = @intCast(flank + @as(u16, @backingInt(deck)) * half_w), .y = 0, .w = half_w, .h = layout.header_height };
        }

        /// The strip along a deck's outer edge under its band that shows the whole track: the left
        /// deck's on its left, the right's on its right, so the decks mirror.
        fn strip(deck: layout.Deck) Rect {
            const b = band(deck);
            const w = layout.overview_width;
            return .{
                .x = switch (deck) {
                    .left => b.x,
                    .right => b.x + @as(i16, half_w - w),
                },
                .y = layout.header_height,
                .w = w,
                .h = screen.h - layout.header_height,
            };
        }

        /// A deck's lanes' area: under its band, between its whole-track strip and its inner edge, a
        /// margin from each. One lane a deck: it is the whole area.
        fn lanes(deck: layout.Deck) Rect {
            const s = strip(deck);
            const margin = layout.lane_margin;
            return .{
                .x = switch (deck) {
                    .left => s.x + @as(i16, @intCast(s.w)) + margin,
                    .right => band(deck).x + margin,
                },
                .y = s.y,
                .w = half_w - layout.overview_width - 2 * margin,
                .h = s.h,
            };
        }

        /// The picture's row the playhead is on, across a deck's lanes.
        pub const playhead_y: i16 = layout.header_height + layout.playhead_row;

        /// The detail rows a pixel row of a lane shows: 10 ms of the track.
        pub const lane_group: u32 = 2;

        /// The pixel rows a lane has beside the playhead's: under it, and above it, one more where
        /// the playhead is past the middle of its own.
        const pixels_behind: u32 = screen.h - layout.header_height - 1 - layout.playhead_row;
        const pixels_ahead: u32 = layout.playhead_row + 1;

        /// The detail rows a lane shows before the one that the playhead is in, and after it, at the
        /// most. The lane moves by a pixel row once the playhead is past the middle of a group, so
        /// under half a group is shown beside the whole pixel rows on either side.
        pub const rows_behind: u32 = pixels_behind * lane_group + (lane_group - 1) / 2;
        pub const rows_ahead: u32 = pixels_ahead * lane_group + (lane_group - 1) / 2;

        const rows_per_second: u64 = core.constants.waveform.detail_rows_per_second;

        /// The place in the track a playhead at `frame` is, in 256ths of a pixel row.
        fn placeOf(frame: u32) i32 {
            return @intCast(@as(u64, frame) * draw.wave.one * rows_per_second / (layout.rate * lane_group));
        }

        /// The frames that `pixels` of a lane's pixel rows are.
        fn framesIn(pixels: i32) u64 {
            return @as(u64, @intCast(pixels)) * lane_group * layout.rate / rows_per_second;
        }

        /// The band holds three lines of text, the space left over shared above, between and below.
        const lines = 3;
        const pad = (layout.header_height - lines * face.line) / (lines + 1);
        /// The top of the band's third line, down from the band's.
        const third_line = 3 * pad + 2 * face.line;
        /// The width a line of the band has for text.
        const text_w = half_w - 2 * pad;

        const playing = "PLAY";
        const paused = "PAUSE";
        /// Characters of a tempo at most: a sign, two digits, a point, two digits, a percent.
        const tempo_chars = 7;

        /// The frame at its largest, which the list is made to hold: the screen, the two columns,
        /// and for each deck its band, its track's name, whether it plays, its tempo, its third line
        /// (a word and a name), its strip, the strip's loop span, cue tick and mark, its lane's
        /// waveform, the lane's loop span, in and out lines, the cue's line and the playhead's line;
        /// for each hot cue its tick on the strip, and its line and its number on the lane; for
        /// each stored loop its span on the strip and its two lines on the lane; the lane's beats;
        /// and what the pads send. The glyphs are at their most with nothing said of the pads: a
        /// name gives up more room than that takes.
        pub const worst = struct {
            pub const commands = 3 + N.deck_count * (1 + 3 + 1 + 2 + 4 + 6 + 3 * hot_cues + 3 * stored_loops + lane_beats);
            pub const glyphs = N.deck_count * (text_w / face.advance + @max(playing.len, paused.len) + tempo_chars + text_w / face.advance - 1 + hot_cues);
        };

        /// A lane's beats are drawn while they are no nearer than this many pixel rows: a choice. A
        /// grid with more beats in the lane's sight than that leaves draws none: lines that
        /// close say nothing, and the list holds a known most.
        const beat_rows_least = 8;
        /// The most beats a lane draws.
        const lane_beats = (layout.panel_height - layout.header_height - 1) / beat_rows_least + 1;
        /// A beat's line that is not a bar's first, of 255: a choice.
        const beat_cover = 96;
        /// A stored loop's lines across the lane, of 255: a choice, fainter than the deck's own
        /// loop's. Its span on the strip is half the deck's own loop's cover.
        const stored_cover = 128;

        /// What the pads send, in words; and the most characters the band's first line gives it,
        /// `Q` and a space before the longest.
        fn padsText(pads: PadMode) []const u8 {
            return switch (pads) {
                .hot_cue => "HOT CUE",
                .beat_loop => "BEAT LOOP",
                .slip_loop => "SLIP LOOP",
                .beat_jump => "BEAT JUMP",
            };
        }
        const pads_chars = "S Q BEAT LOOP".len;
        /// Characters of a tempo in beats a minute at most: `999.99`.
        const bpm_chars = 6;

        const loading = "LOADING";
        const not_loaded = "NOT LOADED";
        /// What is said of a press that did nothing.
        fn saidWords(said: Said) []const u8 {
            return switch (said) {
                .none => "",
                .keep_stop => "KEEP STOP DOWN TO EJECT",
                .stuck => "DRIVE STUCK: LEAVE IT IN",
                .refused => |why| switch (why) {
                    .no_track => "LOAD A TRACK FIRST",
                    .no_grid => "NO BEAT GRID",
                    .grid_to_come => "NO BEAT GRID YET",
                    .must_play => "START THE DECK FIRST",
                    .nothing_there => "NOTHING THERE",
                    .stored_already => "ALREADY STORED",
                    .full => std.fmt.comptimePrint("ALL {d} USED: DELETE ONE", .{core.model.points.loops}),
                    .too_short => "LOOP TOO SHORT",
                    .out_of_track => "LOOP LEAVES THE TRACK",
                    .moved => "THE JOG IS MOVING IT",
                    .unreadable => "CAN'T READ THAT PART",
                },
            };
        }
        /// Each that there is.
        const every_said = blk: {
            const whys = std.enums.values(core.deck.model.Refused);
            var every: [2 + whys.len]Said = undefined;
            every[0..2].* = .{ .keep_stop, .stuck };
            for (every[2..], whys) |*said, why| said.* = .{ .refused = why };
            break :blk every;
        };
        /// Characters of the cue's line at most: CUE, a space, and a time of an hour at most to the
        /// hundredth (`60:00.00`).
        const cue_chars = "CUE 60:00.00".len;
        /// Characters of the loop's line at most: LOOP and its length to the hundredth of a second,
        /// an hour at most (`3600.00`), or in beats, the most a loop of beats is long.
        const loop_chars = @max("LOOP 3600.00 S".len, "LOOP 65536 BEATS".len);

        comptime {
            // the longest loop of beats said is the longest there is
            std.debug.assert(core.model.grid.loop_max_exp == 16 and core.model.grid.loop_min_exp == -6);
        }

        comptime {
            // the third line at its widest is LOADING, a space and the rest of the line a name
            std.debug.assert(loading.len + 1 + (text_w - (loading.len + 1) * face.advance) / face.advance == text_w / face.advance);
            for (every_said) |said| std.debug.assert(saidWords(said).len * face.advance <= text_w);
        }

        /// The frame for these decks, written into `list` from nothing; `blink_on`, the screen's one
        /// blink in this frame (`screen.Frame.blinkOn`).
        pub fn build(list: *List, decks: *const [N.deck_count]DeckView, blink_on: bool) void {
            list.reset();
            list.fill(screen, palette.background, whole);
            list.fill(left_flank, palette.column, whole);
            list.fill(right_flank, palette.column, whole);
            for (decks, std.enums.values(layout.Deck)) |*deck, which| {
                const b = band(which);
                list.fill(b, palette.column, whole);
                const x = b.x + pad;
                const second = b.y + 2 * pad + face.line;
                const third = b.y + third_line;
                // what a press that did nothing wants has the third line for its while
                const says = saidWords(deck.said);
                if (says.len != 0) list.text(&face.face, x, third, says, text_w, palette.chosen, whole);
                var why: [core.Refusal.max_word_bytes]u8 = undefined;
                // a deck that holds no track says only what is asked of it: the file it loads, dim,
                // and LOADING on the blink; or NOT LOADED and why
                if (deck.name.len == 0) {
                    switch (deck.next) {
                        .none => {},
                        .loading => |name| {
                            list.text(&face.face, x, b.y + pad, name, text_w, palette.dim, whole);
                            if (blink_on and says.len == 0) list.text(&face.face, x, third, loading, text_w, palette.dim, whole);
                        },
                        .refused => |r| {
                            list.text(&face.face, x, b.y + pad, not_loaded, text_w, palette.dim, whole);
                            if (says.len == 0) list.text(&face.face, x, third, r.capitals(&why), text_w, palette.chosen, whole);
                        },
                    }
                    continue;
                }
                // the name; and at the line's right end what the pads send, `Q` before it while
                // QUANTIZE is on, the name giving up that much of the line and a space
                var mode: [pads_chars]u8 = undefined;
                const pads = padsSaid(deck, &mode);
                const mode_w: u16 = if (pads.len == 0) 0 else @intCast((pads.len + 1) * face.advance);
                list.text(&face.face, x, b.y + pad, deck.name, text_w - mode_w, palette.label, whole);
                if (pads.len != 0) list.text(&face.face, @intCast(@as(i32, b.x) + half_w - pad - @as(i32, @intCast(pads.len * face.advance))), b.y + pad, pads, text_w, palette.dim, whole);
                list.text(&face.face, x, second, if (deck.playing) playing else paused, text_w, palette.label, whole);
                var buf: [tempo_chars]u8 = undefined;
                const tempo = tempoText(deck.tempo_ppm, &buf);
                const right: i16 = @intCast(@as(i32, b.x) + half_w - pad - draw.text.measure(&face.face, tempo));
                list.text(&face.face, right, second, tempo, text_w, palette.label, whole);
                // under them, the next track: LOADING and its name on the blink, or why it was refused;
                // with none, where the cue point is
                if (says.len == 0) switch (deck.next) {
                    .none => if (deck.frames != 0) {
                        // while looping, the loop's length in place of the cue point
                        var buf3: [@max(cue_chars, loop_chars)]u8 = undefined;
                        const said = if (deck.loop.state == .looping) loopText(deck.loop, deck.loop_beats, buf3[0..loop_chars]) else cueText(deck.cue, buf3[0..cue_chars]);
                        list.text(&face.face, x, third, said, text_w, palette.label, whole);
                        // at the line's right end, the deck's tempo in beats a minute: the grid's
                        // at the playhead, at the deck's tempo
                        var bpm_buf: [bpm_chars]u8 = undefined;
                        if (bpmText(deck, &bpm_buf)) |bpm| {
                            list.text(&face.face, @intCast(@as(i32, b.x) + half_w - pad - @as(i32, @intCast(bpm.len * face.advance))), third, bpm, text_w, palette.label, whole);
                        }
                    },
                    .loading => |name| if (blink_on) {
                        list.text(&face.face, x, third, loading, text_w, palette.dim, whole);
                        const after = x + @as(i16, (loading.len + 1) * face.advance);
                        list.text(&face.face, after, third, name, text_w - (loading.len + 1) * face.advance, palette.dim, whole);
                    },
                    .refused => |r| list.text(&face.face, x, third, r.capitals(&why), text_w, palette.chosen, whole),
                };
                // the whole track down its strip, the deck's number its source; and where the
                // playhead is on it: a mark as far down the strip as the playhead is into the track
                const s = strip(which);
                if (deck.overview) list.wave(s, overviewSource(which), palette.overview, whole);
                if (deck.frames != 0) {
                    // each stored loop's span over the waveform, fainter than the deck's own and
                    // under it
                    for (deck.loops) |kept| if (kept) |span| {
                        const in_down = @as(u64, @min(span.in, deck.frames)) * s.h / deck.frames;
                        const out_down = @as(u64, @min(span.out, deck.frames)) * s.h / deck.frames;
                        const h: u16 = @intCast(@max(1, out_down -| in_down));
                        list.fill(.{ .x = s.x, .y = s.y + @as(i16, @intCast(@min(in_down, s.h - h))), .w = s.w, .h = h }, palette.loop, layout.loop_strip_cover / 2);
                    };
                    // a set loop's span over the waveform, from its in to its out
                    switch (deck.loop.state) {
                        .set, .looping => {
                            const in_down = @as(u64, @min(deck.loop.in, deck.frames)) * s.h / deck.frames;
                            const out_down = @as(u64, @min(deck.loop.out, deck.frames)) * s.h / deck.frames;
                            const h: u16 = @intCast(@max(1, out_down -| in_down));
                            list.fill(.{ .x = s.x, .y = s.y + @as(i16, @intCast(@min(in_down, s.h - h))), .w = s.w, .h = h }, palette.loop, layout.loop_strip_cover);
                        },
                        .none, .started => {},
                    }
                    // each hot cue's tick, as the cue's and under it; then the cue's tick, as far
                    // down as the cue point is into the track, under the playhead's mark where they
                    // meet
                    const tick = layout.cue_tick_height;
                    for (deck.hot) |point| if (point) |frame| {
                        const hot_down: u32 = @intCast(@as(u64, @min(frame, deck.frames)) * (s.h - tick) / deck.frames);
                        list.fill(.{ .x = s.x, .y = s.y + @as(i16, @intCast(hot_down)), .w = s.w, .h = tick }, palette.hot, whole);
                    };
                    const cue_down: u32 = @intCast(@as(u64, @min(deck.cue, deck.frames)) * (s.h - tick) / deck.frames);
                    list.fill(.{ .x = s.x, .y = s.y + @as(i16, @intCast(cue_down)), .w = s.w, .h = tick }, palette.cue, whole);
                    const mark = layout.marker_height;
                    const down: u32 = @intCast(@as(u64, @min(deck.at, deck.frames)) * (s.h - mark) / deck.frames);
                    list.fill(.{ .x = s.x, .y = s.y + @as(i16, @intCast(down)), .w = s.w, .h = mark }, palette.position, whole);
                }
                // the lane: the track's rows scrolling past the playhead's line, time running up, the
                // cue's line at its row while the lane shows it, and the playhead's line over them
                const l = lanes(which);
                if (deck.detail) list.scroll(l, scrollSource(which), draw.wave.top(placeOf(deck.at), l.y, playhead_y), palette.lane, whole);
                if (deck.frames != 0) {
                    // the track's beats in the lane's sight, under everything else drawn on it
                    if (deck.grid) |grid| switch (grid.*) {
                        .none, .tempo => {},
                        .grid => |*anchors| beats(list, l, deck, anchors),
                    };
                    // each stored loop's in and out lines, where the lane shows them
                    for (deck.loops) |kept| if (kept) |span| {
                        across(list, l, rowOf(deck.at, span.in), 1, palette.loop, stored_cover);
                        across(list, l, rowOf(deck.at, span.out), 1, palette.loop, stored_cover);
                    };
                    // the loop: a set one's span under its ink, from its out row above to its in row,
                    // and its in and out lines; a started one's in line alone; the out line thicker
                    // while the deck loops, out from the span
                    const in_y = rowOf(deck.at, deck.loop.in);
                    const out_y = rowOf(deck.at, deck.loop.out);
                    switch (deck.loop.state) {
                        .none => {},
                        .started => across(list, l, in_y, 1, palette.loop, whole),
                        .set, .looping => {
                            across(list, l, out_y, in_y - out_y + 1, palette.loop, layout.loop_lane_cover);
                            across(list, l, in_y, 1, palette.loop, whole);
                            const out_h: i32 = if (deck.loop.state == .looping) layout.loop_out_looping else 1;
                            across(list, l, out_y - (out_h - 1), out_h, palette.loop, whole);
                        },
                    }
                    // each hot cue the lane shows: its line, and its number at the line's left end,
                    // over the line and held inside the lane
                    for (deck.hot, 0..) |point, n| if (point) |frame| {
                        const row = rowOf(deck.at, frame);
                        if (row < l.y or row >= @as(i32, l.y) + l.h) continue;
                        across(list, l, row, 1, palette.hot, whole);
                        const number = [1]u8{'1' + @as(u8, @intCast(n))};
                        const top = std.math.clamp(row - face.line, @as(i32, l.y), @as(i32, l.y) + l.h - face.line);
                        list.text(&face.face, l.x + 1, @intCast(top), &number, face.advance, palette.hot, whole);
                    };
                    across(list, l, rowOf(deck.at, deck.cue), 1, palette.cue, whole);
                }
                list.fill(.{ .x = l.x, .y = playhead_y, .w = l.w, .h = 1 }, palette.playhead, whole);
            }
        }

        /// The picture's row the track's frame `frame` is on across a lane whose playhead is at
        /// `at`: as many rows above the playhead's line as it is ahead of the playhead, below it as
        /// it is behind, time running up, to the nearest row.
        fn rowOf(at: u32, frame: u32) i32 {
            return playhead_y + @divFloor(placeOf(at) - placeOf(frame) + draw.wave.one / 2, draw.wave.one);
        }

        /// Rows `y` down for `h` across the lane `l`, as much of them as the lane shows; nothing when
        /// it shows none.
        fn across(list: *List, l: Rect, y: i32, h: i32, ink: draw.Ink, cover: u8) void {
            const top = @max(y, l.y);
            const foot = @min(y + h, @as(i32, l.y) + l.h);
            if (foot <= top) return;
            list.fill(.{ .x = l.x, .y = @intCast(top), .w = l.w, .h = @intCast(foot - top) }, ink, cover);
        }

        /// The grid's beats the lane `l` shows about the deck's playhead, a line each: one that
        /// begins a bar whole, the others fainter. None when there are more than the lane draws.
        fn beats(list: *List, l: Rect, deck: *const DeckView, anchors: *const core.model.grid.Anchors) void {
            const unit = core.units.beat;
            // the track's frames at the lane's foot and at its top, time running up
            const behind = framesIn(@as(i32, l.y) + l.h - 1 - playhead_y);
            const ahead = framesIn(playhead_y - @as(i32, l.y));
            const first: u64 = deck.at -| behind;
            const last: u64 = @min(deck.at + ahead, deck.frames);
            // the first whole beat at or after the foot's frame, and the last at or before the top's
            const from = @divFloor(anchors.beatAt(first) + unit - 1, unit);
            const to = @divFloor(anchors.beatAt(last), unit);
            if (to < from or to - from >= lane_beats) return;
            var beat = from;
            while (beat <= to) : (beat += 1) {
                const frame = anchors.frameAt(beat * unit) orelse continue;
                if (frame > last) break;
                const place = anchors.sections.barAt(beat * unit).place;
                const strong = place.segment == 0 and place.part == 0;
                across(list, l, rowOf(deck.at, @intCast(frame)), 1, palette.beat, if (strong) whole else beat_cover);
            }
        }

        /// What the band's first line says of the pads: `S` while SLIP is on, `Q` while
        /// QUANTIZE is on, and what the pads send, a space between; nothing when none is said.
        fn padsSaid(deck: *const DeckView, out: *[pads_chars]u8) []const u8 {
            var len: usize = 0;
            for ([_][]const u8{ if (deck.slip) "S" else "", if (deck.quantize) "Q" else "", if (deck.pads) |pads| padsText(pads) else "" }) |word| {
                if (word.len == 0) continue;
                if (len != 0) {
                    out[len] = ' ';
                    len += 1;
                }
                @memcpy(out[len..][0..word.len], word);
                len += word.len;
            }
            return out[0..len];
        }

        /// The deck's tempo in beats a minute, to the hundredth, `128.00`: its grid's tempo at
        /// the playhead (a tempo alone, the whole track's) at the deck's tempo. Null with no
        /// grid, and for one past what the line holds.
        fn bpmText(deck: *const DeckView, out: *[bpm_chars]u8) ?[]const u8 {
            const grid = deck.grid orelse return null;
            const beat_frames = grid.beatFramesAt(deck.at) orelse return null;
            const track: u64 = core.units.microBpmFromBeatFrames(layout.rate, beat_frames);
            const hundredths = track * @as(u64, @intCast(@as(i64, 1_000_000) + deck.tempo_ppm)) / 1_000_000 / 10_000;
            if (hundredths > 99_999) return null;
            return std.fmt.bufPrint(out, "{d}.{d:0>2}", .{ hundredths / 100, hundredths % 100 }) catch unreachable;
        }

        /// A loop as LOOP and its length: in beats when it is a power of two of the grid's beats,
        /// "LOOP 4 BEATS", "LOOP 1 BEAT", "LOOP 1/2 BEAT"; else in seconds, to the hundredth,
        /// "LOOP 2.00 S". A track is an hour at most.
        fn loopText(loop: LoopView, loop_beats: ?i8, out: *[loop_chars]u8) []const u8 {
            if (loop_beats) |exp| if (exp >= core.model.grid.loop_min_exp and exp <= core.model.grid.loop_max_exp) {
                if (exp < 0) return std.fmt.bufPrint(out, "LOOP 1/{d} BEAT", .{@as(u32, 1) << @intCast(-exp)}) catch unreachable;
                return std.fmt.bufPrint(out, "LOOP {d} BEAT{s}", .{ @as(u32, 1) << @intCast(exp), if (exp == 0) "" else "S" }) catch unreachable;
            };
            const hundredths: u64 = @min(@as(u64, loop.out -| loop.in) * 100 / layout.rate, 60 * 60 * 100);
            return std.fmt.bufPrint(out, "LOOP {d}.{d:0>2} S", .{ hundredths / 100, hundredths % 100 }) catch unreachable;
        }

        /// A cue point as CUE and its time into the track: minutes, and seconds to the hundredth,
        /// "CUE 1:23.45". A track is an hour at most.
        fn cueText(frame: u32, out: *[cue_chars]u8) []const u8 {
            const hundredths: u64 = @min(@as(u64, frame) * 100 / layout.rate, 60 * 60 * 100);
            return std.fmt.bufPrint(out, "CUE {d}:{d:0>2}.{d:0>2}", .{ hundredths / 6000, hundredths / 100 % 60, hundredths % 100 }) catch unreachable;
        }

        /// A tempo as the change from the track's own speed, signed, in percent to two places:
        /// "+0.00%" at none. Held to what two digits say.
        fn tempoText(ppm: i32, out: *[tempo_chars]u8) []const u8 {
            // a hundredth of a percent is a hundred parts a million
            const hundredths: u32 = @min((@abs(ppm) + 50) / 100, 9999);
            const sign: u8 = if (ppm < 0 and hundredths != 0) '-' else '+';
            return std.fmt.bufPrint(out, "{c}{d}.{d:0>2}%", .{ sign, hundredths / 100, hundredths % 100 }) catch unreachable;
        }

        const testing = std.testing;
        const saidBy = @import("testing.zig").saidBy;
        const Cmd = draw.Cmd;

        fn fill(rect: Rect, ink: draw.Ink) Cmd {
            return .{ .op = .fill, .ink = ink, .cover = whole, .source = 0, .rect = rect, .arg = 0 };
        }

        test "two decks that hold nothing: the screen, the two columns and each deck's band, and no text" {
            var list: List = .empty;
            build(&list, &.{ .{}, .{} }, true);
            try testing.expectEqualSlices(Cmd, &.{
                fill(.{ .x = 0, .y = 0, .w = 800, .h = 480 }, palette.background),
                fill(.{ .x = 0, .y = 0, .w = 120, .h = 480 }, palette.column),
                fill(.{ .x = 680, .y = 0, .w = 120, .h = 480 }, palette.column),
                fill(.{ .x = 120, .y = 0, .w = 280, .h = 56 }, palette.column),
                fill(.{ .x = 400, .y = 0, .w = 280, .h = 56 }, palette.column),
            }, list.items());
            try testing.expectEqual(@as(usize, 0), list.placed().len);
        }

        test "a deck that holds a track: its name on the band's first line, whether it plays and its tempo on the second" {
            var list: List = .empty;
            // the right deck, playing a track named in four characters, three percent fast
            build(&list, &.{ .{}, .{ .name = "LOOP", .playing = true, .tempo_ppm = 30_000 } }, true);
            const got = list.items();
            // the band, the three texts and the playhead's line (no strip, no mark: no overview and
            // no length)
            try testing.expectEqual(@as(usize, 5 + 3 + 1), got.len);
            // the name: two pixels in from the band's corner, four glyphs of 8 pixels each
            try testing.expectEqual(Cmd{ .op = .glyphs, .ink = palette.label, .cover = whole, .source = 0, .rect = .{ .x = 402, .y = 2, .w = 32, .h = 16 }, .arg = Cmd.ofRun(.{ .first = 0, .count = 4 }) }, got[5]);
            // "PLAY", under it
            try testing.expectEqual(Rect{ .x = 402, .y = 20, .w = 32, .h = 16 }, got[6].rect);
            try testing.expectEqual(@as(u16, 4), got[6].run().count);
            // "+3.00%", six glyphs, ending two pixels from the band's right edge
            try testing.expectEqual(Rect{ .x = 680 - 2 - 6 * 8, .y = 20, .w = 6 * 8, .h = 16 }, got[7].rect);
            try testing.expectEqual(@as(u16, 6), got[7].run().count);
            try testing.expectEqual(@as(u16, '+'), list.placed()[got[7].run().first].glyph);
        }

        test "a deck that holds a track and does not play says so" {
            var list: List = .empty;
            build(&list, &.{ .{ .name = "A" }, .{} }, true);
            const state = list.items()[5];
            try testing.expectEqual(@as(u16, paused.len), state.run().count);
            try testing.expectEqual(@as(u16, 'P'), list.placed()[state.run().first].glyph);
            try testing.expectEqual(@as(u16, 'A'), list.placed()[state.run().first + 1].glyph);
        }

        test "a name longer than the band is cut to it" {
            var list: List = .empty;
            build(&list, &.{ .{ .name = "A TRACK WITH A NAME LONGER THAN ITS BAND.WAV" }, .{} }, true);
            const name = list.items()[4];
            // 276 pixels of text are 34 glyphs' room; the name's first 34 characters, "A TRACK WITH A
            // NAME LONGER THAN IT", hold seven spaces
            try testing.expectEqual(@as(u16, 34 * 8), name.rect.w);
            try testing.expectEqual(@as(u16, 34 - 7), name.run().count);
            try testing.expect(@as(i32, name.rect.x) + name.rect.w <= 400 - 2);
        }

        test "the frame at its largest fits the list: nothing is dropped" {
            var list: List = .empty;
            // names with no space in them, longer than a band; a tempo of the most characters; a
            // loop looping about the playhead, the cue in the lane's sight
            const name: [64]u8 = @splat('W');
            var full: DeckView = .{ .name = &name, .playing = false, .tempo_ppm = -150_000, .overview = true, .detail = true, .at = 30 * 44_100, .frames = 60 * 44_100, .cue = 30 * 44_100, .loop = .{ .state = .looping, .in = 29 * 44_100, .out = 31 * 44_100 }, .next = .{ .loading = &name } };
            // every hot cue set and in the lane's sight: a fifth of a second apart about the playhead
            for (&full.hot, 0..) |*point, n| point.* = @intCast(29 * 44_100 + n * 8_820);
            // every stored loop kept, both its ends in the lane's sight
            for (&full.loops, 0..) |*kept, n| kept.* = .{ .in = @intCast(29 * 44_100 + n * 4_410 + 100), .out = @intCast(29 * 44_100 + n * 4_410 + 2_100) };
            // a grid whose beats are as near as the lane draws them, 8 rows (750 beats a minute),
            // the first on the lane's foot row: as many beats in sight as there can be
            const l = lanes(.left);
            const foot: u64 = full.at - framesIn(@as(i32, l.y) + l.h - 1 - playhead_y);
            const grid: core.model.grid.Grid = .{ .grid = try .of(&.{foot}, &.{0}, core.units.beatFramesFromMicroBpm(44_100, 750_000_000)) };
            full.grid = &grid;
            build(&list, &.{ full, full }, true);
            try testing.expectEqual(@as(u32, 0), list.dropped);
            // with nothing said of the pads the glyphs are at their most, and the commands one
            // a deck short of theirs
            try testing.expectEqual(@as(usize, worst.commands - N.deck_count), list.items().len);
            try testing.expectEqual(@as(usize, worst.glyphs), list.placed().len);
            var beat_lines: usize = 0;
            for (list.items()) |c| beat_lines += @intFromBool(c.ink == palette.beat);
            try testing.expectEqual(@as(usize, N.deck_count * lane_beats), beat_lines);
            // what the pads send said, at its longest: every command; the name twelve characters
            // shorter, for the nine glyphs of `Q BEAT LOOP`
            full.pads = .beat_loop;
            full.quantize = true;
            build(&list, &.{ full, full }, true);
            try testing.expectEqual(@as(u32, 0), list.dropped);
            try testing.expectEqual(@as(usize, worst.commands), list.items().len);
            try testing.expectEqual(@as(usize, worst.glyphs - N.deck_count * 3), list.placed().len);
        }

        test "a deck's stored loops: each one kept a span on the strip at half the deck's own loop's cover and under it; on the lane its in and out lines, fainter, where the lane shows them" {
            var list: List = .empty;
            const s = strip(.left);
            const l = lanes(.left);
            // a minute's track heard at 30 s: the first stored loop from a second ahead to two,
            // the eighth the track's first second, out of the lane's sight; and the deck's own
            // loop set
            var deck: DeckView = .{ .name = "A", .at = 30 * 44_100, .frames = 60 * 44_100, .loop = .{ .state = .set, .in = 30 * 44_100, .out = 30 * 44_100 + 4_410 } };
            deck.loops[0] = .{ .in = 31 * 44_100, .out = 32 * 44_100 };
            deck.loops[7] = .{ .in = 0, .out = 44_100 };
            build(&list, &.{ deck, .{} }, false);
            var spans: [stored_loops + 1]Cmd = undefined;
            var n_spans: usize = 0;
            for (list.items()) |c| {
                if (c.op == .fill and c.ink == palette.loop and c.rect.x == s.x) {
                    spans[n_spans] = c;
                    n_spans += 1;
                }
            }
            // the two kept, then the deck's own over them: 31 s to 32 s of 60 down 424 rows
            try testing.expectEqual(@as(usize, 3), n_spans);
            try testing.expectEqual(Rect{ .x = s.x, .y = s.y + 219, .w = s.w, .h = 7 }, spans[0].rect);
            try testing.expectEqual(@as(u8, layout.loop_strip_cover / 2), spans[0].cover);
            try testing.expectEqual(Rect{ .x = s.x, .y = s.y, .w = s.w, .h = 7 }, spans[1].rect);
            try testing.expectEqual(@as(u8, layout.loop_strip_cover / 2), spans[1].cover);
            try testing.expectEqual(@as(u8, layout.loop_strip_cover), spans[2].cover);
            // on the lane: the first's in line a hundred rows above the playhead's, its out two
            // hundred; nothing of the eighth; then the deck's own loop's three
            var fills: [8]Cmd = undefined;
            const across_lane = lanesFills(&list, palette.loop, &fills);
            try testing.expectEqual(@as(usize, 5), across_lane.len);
            try testing.expectEqual(Rect{ .x = l.x, .y = playhead_y - 100, .w = l.w, .h = 1 }, across_lane[0].rect);
            try testing.expectEqual(Rect{ .x = l.x, .y = playhead_y - 200, .w = l.w, .h = 1 }, across_lane[1].rect);
            try testing.expectEqual(@as(u8, stored_cover), across_lane[0].cover);
            try testing.expectEqual(@as(u8, stored_cover), across_lane[1].cover);
        }

        test "the grid's beats on the lane: a line at each beat in sight, a bar's first whole and the others fainter; a grid with more beats in sight than the lane draws, a tempo alone and no grid draw none" {
            var list: List = .empty;
            var fills: [lane_beats]Cmd = undefined;
            const l = lanes(.left);
            // a minute's track heard at 30 s; beats half a second apart (120 a minute, 50 rows),
            // the first at the track's start: the playhead is on beat 60, a bar's first
            const at = 30 * 44_100;
            var grid: core.model.grid.Grid = .{ .grid = try .of(&.{0}, &.{0}, core.units.beatFramesFromMicroBpm(44_100, 120_000_000)) };
            const deck: DeckView = .{ .name = "A", .at = at, .frames = 60 * 44_100, .grid = &grid };
            build(&list, &.{ deck, .{} }, false);
            const drawn = lanesFills(&list, palette.beat, &fills);
            // 119 rows under the playhead's line and 304 above it: beats 58 to 66, from the foot up
            try testing.expectEqual(@as(usize, 9), drawn.len);
            for (drawn, 0..) |line, n| {
                const beat: i32 = 58 + @as(i32, @intCast(n));
                try testing.expectEqual(Rect{ .x = l.x, .y = @intCast(playhead_y - (beat - 60) * 50), .w = l.w, .h = 1 }, line.rect);
                try testing.expectEqual(@as(u8, if (@mod(beat, 4) == 0) whole else beat_cover), line.cover);
            }
            // in 3/4 from beat 1: the bars' lines are where that has them
            grid.grid.sections = try .of(&.{.{ .from = core.units.beat, .signature = .{ .count = 3, .unit = 4, .units_a_beat = 1 }, .one = .set }});
            build(&list, &.{ deck, .{} }, false);
            for (lanesFills(&list, palette.beat, &fills), 0..) |line, n| {
                try testing.expectEqual(@as(u8, if (@mod(58 + n, 3) == 1) whole else beat_cover), line.cover);
            }
            // in 7/8 every other bar begins between two beats, where there is no line: of the
            // beats in sight only 63 begins one
            const seven: core.timing.Signature = .{ .count = 7, .unit = 8, .units_a_beat = 2 };
            grid.grid.sections = try .of(&.{.{ .from = 0, .signature = seven, .one = .set }});
            build(&list, &.{ deck, .{} }, false);
            for (lanesFills(&list, palette.beat, &fills), 0..) |line, n| {
                try testing.expectEqual(@as(u8, if (58 + n == 63) whole else beat_cover), line.cover);
            }
            // and in 4/4 from there on, with a bar of it first, none does
            grid.grid.sections = try .of(&.{
                .{ .from = 0, .signature = seven, .one = .set },
                .{ .from = 3_500_000, .signature = .common, .one = .set },
            });
            build(&list, &.{ deck, .{} }, false);
            for (lanesFills(&list, palette.beat, &fills)) |line| try testing.expectEqual(beat_cover, line.cover);
            // near the track's end no beat is drawn past it: heard a second before the end, the
            // beats to the end and none beyond
            var ending = deck;
            ending.at = 59 * 44_100;
            build(&list, &.{ ending, .{} }, false);
            const to_end = lanesFills(&list, palette.beat, &fills);
            try testing.expectEqual(Rect{ .x = l.x, .y = playhead_y - 100, .w = l.w, .h = 1 }, to_end[to_end.len - 1].rect);
            // beats two rows apart (3,000 a minute): more in sight than the lane draws, so none
            grid = .{ .grid = try .of(&.{0}, &.{0}, core.units.beatFramesFromMicroBpm(44_100, 3_000_000_000)) };
            build(&list, &.{ deck, .{} }, false);
            try testing.expectEqual(@as(usize, 0), lanesFills(&list, palette.beat, &fills).len);
            // a tempo alone has no beat's place, and no grid none
            grid = .{ .tempo = core.units.beatFramesFromMicroBpm(44_100, 120_000_000) };
            build(&list, &.{ deck, .{} }, false);
            try testing.expectEqual(@as(usize, 0), lanesFills(&list, palette.beat, &fills).len);
            grid = .{ .none = .no_source };
            build(&list, &.{ deck, .{} }, false);
            try testing.expectEqual(@as(usize, 0), lanesFills(&list, palette.beat, &fills).len);
        }

        test "the deck's tempo in beats a minute: its grid's at the playhead at the deck's tempo, a tempo alone the whole track's; nothing with no grid" {
            var buf: [bpm_chars]u8 = undefined;
            var grid: core.model.grid.Grid = .{ .tempo = core.units.beatFramesFromMicroBpm(44_100, 120_000_000) };
            var deck: DeckView = .{ .name = "A", .at = 0, .frames = 60 * 44_100, .grid = &grid };
            try testing.expectEqualStrings("120.00", bpmText(&deck, &buf).?);
            // 5% up
            deck.tempo_ppm = 50_000;
            try testing.expectEqualStrings("126.00", bpmText(&deck, &buf).?);
            deck.tempo_ppm = -80_000;
            try testing.expectEqualStrings("110.40", bpmText(&deck, &buf).?);
            // every beat's place, the tempo changing at ten seconds from 120 to 174.5: the
            // playhead's stretch is said
            deck.tempo_ppm = 0;
            grid = .{ .grid = try .of(&.{ 0, 10 * 44_100 }, &.{ 0, 20 }, core.units.beatFramesFromMicroBpm(44_100, 174_500_000)) };
            try testing.expectEqualStrings("120.00", bpmText(&deck, &buf).?);
            deck.at = 20 * 44_100;
            try testing.expectEqualStrings("174.50", bpmText(&deck, &buf).?);
            // no grid, and none given: nothing
            grid = .{ .none = .no_source };
            try testing.expectEqual(@as(?[]const u8, null), bpmText(&deck, &buf));
            deck.grid = null;
            try testing.expectEqual(@as(?[]const u8, null), bpmText(&deck, &buf));
            // on the band's third line, at its right end, beside the cue's
            grid = .{ .tempo = core.units.beatFramesFromMicroBpm(44_100, 128_000_000) };
            deck.grid = &grid;
            var list: List = .empty;
            build(&list, &.{ deck, .{} }, false);
            const b = band(.left);
            var found = false;
            for (list.items()) |c| {
                if (c.op != .glyphs or c.rect.y != b.y + third_line) continue;
                if (c.rect.x == @as(i32, b.x) + half_w - pad - bpm_chars * face.advance) found = true;
            }
            try testing.expect(found);
        }

        test "what the pads send is said at the right end of the band's first line, Q before it while QUANTIZE is on; the name gives up that much of the line and a space" {
            var out: [pads_chars]u8 = undefined;
            var deck: DeckView = .{ .name = "A" };
            try testing.expectEqualStrings("", padsSaid(&deck, &out));
            deck.quantize = true;
            try testing.expectEqualStrings("Q", padsSaid(&deck, &out));
            deck.pads = .hot_cue;
            try testing.expectEqualStrings("Q HOT CUE", padsSaid(&deck, &out));
            deck.pads = .beat_jump;
            try testing.expectEqualStrings("Q BEAT JUMP", padsSaid(&deck, &out));
            deck.slip = true;
            deck.pads = .slip_loop;
            try testing.expectEqualStrings("S Q SLIP LOOP", padsSaid(&deck, &out));
            deck.quantize = false;
            try testing.expectEqualStrings("S SLIP LOOP", padsSaid(&deck, &out));
            deck.pads = null;
            try testing.expectEqualStrings("S", padsSaid(&deck, &out));
            deck.slip = false;
            deck.pads = .beat_loop;
            try testing.expectEqualStrings("BEAT LOOP", padsSaid(&deck, &out));
            // a name longer than the line: it and BEAT LOOP on the first line, a space between
            const name: [64]u8 = @splat('W');
            deck.name = &name;
            var list: List = .empty;
            build(&list, &.{ deck, .{} }, false);
            const b = band(.left);
            var name_glyphs: usize = 0;
            var said_at: ?i16 = null;
            for (list.items()) |c| {
                if (c.op != .glyphs or c.rect.y != b.y + pad) continue;
                if (c.ink == palette.label) name_glyphs = c.run().count;
                if (c.ink == palette.dim) said_at = c.rect.x;
            }
            const chars = text_w / face.advance;
            try testing.expectEqual(@as(usize, chars - "BEAT LOOP".len - 1), name_glyphs);
            try testing.expectEqual(@as(?i16, @intCast(@as(i32, b.x) + half_w - pad - @as(i32, "BEAT LOOP".len * face.advance))), said_at);
        }

        test "the same decks are the same list" {
            var a: List = .empty;
            var b: List = .empty;
            const decks: [N.deck_count]DeckView = .{ .{ .name = "ONE", .playing = true }, .{ .name = "TWO", .tempo_ppm = -12_345 } };
            build(&a, &decks, true);
            build(&b, &decks, true);
            try testing.expectEqualSlices(Cmd, a.items(), b.items());
            try testing.expectEqualSlices(draw.text.Placed, a.placed(), b.placed());
        }

        test "a tempo is its change in percent to two places, signed" {
            var buf: [tempo_chars]u8 = undefined;
            try testing.expectEqualStrings("+0.00%", tempoText(0, &buf));
            try testing.expectEqualStrings("+3.00%", tempoText(30_000, &buf));
            try testing.expectEqualStrings("-1.23%", tempoText(-12_345, &buf));
            // to the nearest hundredth, and nothing is not negative
            try testing.expectEqualStrings("+0.01%", tempoText(50, &buf));
            try testing.expectEqualStrings("+0.00%", tempoText(-49, &buf));
            // a tenth either way, a slider's stop over one of its ranges; whatever is sent, two
            // digits are said
            try testing.expectEqualStrings("-10.00%", tempoText(-100_000, &buf));
            try testing.expectEqualStrings("+99.99%", tempoText(std.math.maxInt(i32), &buf));
            try testing.expectEqualStrings("-99.99%", tempoText(std.math.minInt(i32), &buf));
        }

        test "a deck with its overview: the whole track down the strip on its outer edge, the mark a quarter down when the playhead is a quarter in" {
            var list: List = .empty;
            const deck: DeckView = .{ .name = "A", .overview = true, .at = 11_025, .frames = 44_100 };
            build(&list, &.{ deck, deck }, true);
            const got = list.items();
            // after the screen, the columns and the left deck's band and four texts: its strip,
            // on the band's left edge under it, the deck's number its source
            try testing.expectEqual(Cmd{ .op = .wave_whole, .ink = palette.overview, .cover = whole, .source = 0, .rect = .{ .x = 120, .y = 56, .w = 20, .h = 424 }, .arg = 0 }, got[8]);
            // after the cue's tick, the mark: (424 - 2) * 11,025 / 44,100 = 105.5, so 105 rows down
            // the strip
            try testing.expectEqual(fill(.{ .x = 120, .y = 56 + 105, .w = 20, .h = 2 }, palette.position), got[10]);
            // the right deck's strip, on its band's right edge, its source 1: before its cue's tick,
            // its mark, its cue's line and its playhead's line
            const right = got[got.len - 5];
            try testing.expectEqual(@as(u8, 1), right.source);
            try testing.expectEqual(draw.Rect{ .x = 680 - 20, .y = 56, .w = 20, .h = 424 }, right.rect);
        }

        test "a deck at its track's end has its mark at the strip's foot, and with no overview no strip" {
            var list: List = .empty;
            build(&list, &.{ .{ .name = "A", .at = 44_100, .frames = 44_100 }, .{} }, true);
            const got = list.items();
            for (got) |c| try testing.expect(c.op != .wave_whole);
            // the left deck's mark, then its cue's line, its playhead's line and the right deck's
            // band
            try testing.expectEqual(fill(.{ .x = 120, .y = 480 - 2, .w = 20, .h = 2 }, palette.position), got[got.len - 4]);
        }

        test "a deck with its rows: its lane beside its strip, scrolling with the playhead's row on the line, and the line over it" {
            var list: List = .empty;
            // a quarter of a second in: row 25 of the track
            build(&list, &.{ .{ .name = "A", .detail = true, .at = 11_025, .frames = 44_100 }, .{} }, true);
            const got = list.items();
            // the left deck: its strip's cue tick and mark, then its lane, the cue's line and the
            // playhead's line
            const scroll = got[10];
            try testing.expectEqual(draw.Op.wave_up, scroll.op);
            try testing.expectEqual(scrollSource(.left), scroll.source);
            try testing.expectEqual(draw.Rect{ .x = 142, .y = 56, .w = 256, .h = 424 }, scroll.rect);
            // the place at the lane's top: row 25 at the line, which is 304 rows down, time running
            // up, so the top is 305 rows later at its top edge
            try testing.expectEqual(@as(i32, (25 + 305) * draw.wave.one), scroll.place());
            try testing.expectEqual(@as(i64, 25), draw.wave.groupAt(scroll.place(), 304));
            try testing.expectEqual(fill(.{ .x = 142, .y = 360, .w = 256, .h = 1 }, palette.playhead), got[12]);
        }

        test "the right deck's lane is between its inner edge and its strip, the decks mirrored" {
            var list: List = .empty;
            build(&list, &.{ .{}, .{ .name = "B", .detail = true, .at = 0, .frames = 44_100 } }, true);
            const got = list.items();
            // its lane, before the cue's line and the playhead's
            const lane_cmd = got[got.len - 3];
            try testing.expectEqual(draw.Rect{ .x = 402, .y = 56, .w = 256, .h = 424 }, lane_cmd.rect);
            try testing.expectEqual(scrollSource(.right), lane_cmd.source);
            // 402 + 256 + 2 is the strip's left edge: 660
            try testing.expectEqual(@as(i32, 660), @as(i32, lane_cmd.rect.x) + lane_cmd.rect.w + 2);
        }

        test "a lane's sight: wherever the playhead is in its pixel row, no row shown is past the rows behind and ahead, and both ends are reached" {
            const l = lanes(.left);
            var behind: i64 = 0;
            var ahead: i64 = 0;
            for (0..draw.wave.one) |part| {
                const top = draw.wave.top(@intCast(5_000 * draw.wave.one + part), l.y, playhead_y);
                const row: i64 = @intCast((5_000 * draw.wave.one + part) * lane_group / draw.wave.one);
                ahead = @max(ahead, draw.wave.groupAt(top, 0) * lane_group + lane_group - 1 - row);
                behind = @max(behind, row - draw.wave.groupAt(top, l.h - 1) * lane_group);
            }
            try testing.expectEqual(@as(i64, rows_behind), behind);
            try testing.expectEqual(@as(i64, rows_ahead), ahead);
        }

        test "a playhead's place is its frames in pixel rows of 441, in 256ths" {
            try testing.expectEqual(@as(i32, 0), placeOf(0));
            try testing.expectEqual(@as(i32, 256), placeOf(441));
            // part way into one: its 256ths, rounded down (220 of 441 frames is 127.7)
            try testing.expectEqual(@as(i32, 127), placeOf(220));
            // an hour of frames is well inside what a place can say
            try testing.expectEqual(@as(i32, 360_000 * 256), placeOf(3_600 * 44_100));
        }

        /// What the texts of the band of `deck` on line `y` say, spaces left out, in order.
        fn bandLine(list: *const List, deck: layout.Deck, y: i16, out: []u8) []const u8 {
            const b = band(deck);
            var n: usize = 0;
            for (list.items()) |c| {
                if (c.op != .glyphs or c.rect.y != y or c.rect.x < b.x or c.rect.x >= b.x + @as(i16, @intCast(b.w))) continue;
                n += saidBy(list.placed(), c, out[n..]).len;
            }
            return out[0..n];
        }

        test "an empty deck loading: the file's name dim on the first line, LOADING on the third on the blink" {
            var list: List = .empty;
            var buf: [128]u8 = undefined;
            build(&list, &.{ .{ .next = .{ .loading = "NEXT.WAV" } }, .{} }, true);
            // the band's lines are 2, 20 and 38 down
            try testing.expectEqual(38, third_line);
            try testing.expectEqualStrings("NEXT.WAV", bandLine(&list, .left, pad, &buf));
            try testing.expectEqualStrings("LOADING", bandLine(&list, .left, third_line, &buf));
            for (list.items()) |c| {
                if (c.op == .glyphs) try testing.expectEqual(palette.dim, c.ink);
            }
            list.reset();
            build(&list, &.{ .{ .next = .{ .loading = "NEXT.WAV" } }, .{} }, false);
            try testing.expectEqualStrings("", bandLine(&list, .left, third_line, &buf));
        }

        test "a deck playing while the next loads: its own lines, and LOADING and the next's name under them on the blink" {
            var list: List = .empty;
            var buf: [128]u8 = undefined;
            build(&list, &.{ .{}, .{ .name = "NOW.WAV", .playing = true, .next = .{ .loading = "NEXT.WAV" } } }, true);
            try testing.expectEqualStrings("NOW.WAV", bandLine(&list, .right, pad, &buf));
            try testing.expectEqualStrings("LOADINGNEXT.WAV", bandLine(&list, .right, third_line, &buf));
        }

        test "a refused load: NOT LOADED on an empty deck, and why in the mark's ink on the third line, held or not" {
            var list: List = .empty;
            var buf: [128]u8 = undefined;
            build(&list, &.{ .{ .next = .{ .refused = .unsupported_rate } }, .{ .name = "NOW.WAV", .next = .{ .refused = .no_stick } } }, false);
            try testing.expectEqualStrings("NOTLOADED", bandLine(&list, .left, pad, &buf));
            try testing.expectEqualStrings("UNSUPPORTEDRATE", bandLine(&list, .left, third_line, &buf));
            try testing.expectEqualStrings("NOSTICK", bandLine(&list, .right, third_line, &buf));
            var marked: usize = 0;
            for (list.items()) |c| {
                if (c.op == .glyphs and c.ink == palette.chosen) marked += 1;
            }
            try testing.expectEqual(@as(usize, 2), marked);
        }

        test "a cue point's time: CUE, minutes, and seconds to the hundredth" {
            var buf: [cue_chars]u8 = undefined;
            try testing.expectEqualStrings("CUE 0:00.00", cueText(0, &buf));
            // 83.45 s: a minute, 23.45
            try testing.expectEqualStrings("CUE 1:23.45", cueText(83 * 44_100 + 45 * 441, &buf));
            // a frame short of a hundredth is still the hundredth before
            try testing.expectEqualStrings("CUE 0:00.00", cueText(440, &buf));
            try testing.expectEqualStrings("CUE 60:00.00", cueText(60 * 60 * 44_100, &buf));
        }

        test "a cue point's row: on the playhead's line at the playhead, a row above for a row ahead, below for behind" {
            try testing.expectEqual(@as(i32, playhead_y), rowOf(44_100, 44_100));
            try testing.expectEqual(@as(i32, playhead_y - 1), rowOf(44_100, 44_100 + 441));
            try testing.expectEqual(@as(i32, playhead_y + 100), rowOf(44_100, 0));
            // under half a row from the playhead's is its row
            try testing.expectEqual(@as(i32, playhead_y), rowOf(44_100, 44_100 + 220));
        }

        test "what a press that did nothing wants: in the mark's ink on the band's third line, in place of all that stands there, on a deck with a track and without, loading or refused; the other lines as they were" {
            // with a grid, so that the tempo in beats a minute stands there too
            const grid: core.model.grid.Grid = .{ .grid = try .of(&.{0}, &.{0}, core.units.beatFramesFromMicroBpm(44_100, 120_000_000)) };
            const holding: DeckView = .{ .name = "A", .at = 100, .cue = 1, .frames = 1000, .grid = &grid };
            for ([_]DeckView{ .{}, holding }) |deck| {
                for ([_]Next{ .none, .{ .loading = "NEXT.WAV" }, .{ .refused = .no_stick } }) |next| {
                    var saying = deck;
                    saying.next = next;
                    var list: List = .{};
                    var first: [64]u8 = undefined;
                    build(&list, &.{ saying, .{} }, true);
                    const name = bandLine(&list, .left, pad, &first);
                    saying.said = .keep_stop;
                    build(&list, &.{ saying, .{} }, true);
                    var buf: [64]u8 = undefined;
                    try testing.expectEqualStrings("KEEPSTOPDOWNTOEJECT", bandLine(&list, .left, third_line, &buf));
                    for (list.items()) |c| {
                        if (c.op == .glyphs and c.rect.y == third_line) try testing.expectEqual(palette.chosen, c.ink);
                    }
                    try testing.expectEqualStrings(name, bandLine(&list, .left, pad, &buf));
                    try testing.expectEqualStrings("", bandLine(&list, .right, third_line, &buf));
                }
            }
        }

        test "each that is said of a press that did nothing has words of its own, whole on the line" {
            for (every_said, 0..) |said, n| {
                var list: List = .{};
                build(&list, &.{ .{ .said = said }, .{} }, true);
                var buf: [64]u8 = undefined;
                var wanted: [64]u8 = undefined;
                const words = saidWords(said);
                const gaps = std.mem.replace(u8, words, " ", "", &wanted);
                try testing.expectEqualStrings(wanted[0 .. words.len - gaps], bandLine(&list, .left, third_line, &buf));
                for (every_said[0..n]) |other| try testing.expect(!std.mem.eql(u8, saidWords(other), words));
            }
        }

        test "a deck with a track: the cue's tick on the strip under the playhead's mark, its line across the lane, and CUE on the third line" {
            var list: List = .empty;
            var buf: [128]u8 = undefined;
            // a minute's track, played to its middle, the cue a second before
            const deck: DeckView = .{ .name = "A", .at = 30 * 44_100, .frames = 60 * 44_100, .cue = 29 * 44_100 };
            build(&list, &.{ deck, .{} }, true);
            try testing.expectEqualStrings("CUE0:29.00", bandLine(&list, .left, third_line, &buf));
            const s = strip(.left);
            const l = lanes(.left);
            var tick: ?usize = null;
            var mark: ?usize = null;
            var line: ?Rect = null;
            for (list.items(), 0..) |c, i| {
                if (c.op != .fill) continue;
                if (c.ink == palette.cue and c.rect.x == s.x) tick = i;
                if (c.ink == palette.position) mark = i;
                if (c.ink == palette.cue and c.rect.x == l.x) line = c.rect;
            }
            // the tick 29/60 of the way down the strip less its height, before the mark, which is
            // drawn over it
            try testing.expectEqual(s.y + @as(i16, @intCast(29 * (s.h - 2) / 60)), list.items()[tick.?].rect.y);
            try testing.expect(tick.? < mark.?);
            // a second behind the playhead is a hundred rows under its line
            try testing.expectEqual(Rect{ .x = l.x, .y = playhead_y + 100, .w = l.w, .h = 1 }, line.?);
            // a cue far behind, out of the lane's sight, has no line
            list.reset();
            var far_behind = deck;
            far_behind.cue = 0;
            build(&list, &.{ far_behind, .{} }, true);
            for (list.items()) |c| try testing.expect(!(c.ink == palette.cue and c.rect.x == l.x));
            // a next track loading takes the third line
            list.reset();
            var next = deck;
            next.next = .{ .loading = "B" };
            build(&list, &.{ next, .{} }, true);
            try testing.expectEqualStrings("LOADINGB", bandLine(&list, .left, third_line, &buf));
        }

        test "a loop's length: LOOP and its seconds to the hundredth" {
            var buf: [loop_chars]u8 = undefined;
            try testing.expectEqualStrings("LOOP 2.00 S", loopText(.{ .state = .looping, .in = 44_100, .out = 3 * 44_100 }, null, &buf));
            try testing.expectEqualStrings("LOOP 0.50 S", loopText(.{ .state = .looping, .in = 0, .out = 22_050 }, null, &buf));
            try testing.expectEqualStrings("LOOP 3600.00 S", loopText(.{ .state = .looping, .in = 0, .out = 60 * 60 * 44_100 }, null, &buf));
        }

        test "a loop of beats' length: LOOP and its beats, a part of a beat as a fraction; a power there is no loop of is said in seconds" {
            var buf: [loop_chars]u8 = undefined;
            const two_seconds: LoopView = .{ .state = .looping, .in = 44_100, .out = 3 * 44_100 };
            for ([_]struct { i8, []const u8 }{
                .{ 2, "LOOP 4 BEATS" },   .{ 0, "LOOP 1 BEAT" },     .{ 1, "LOOP 2 BEATS" },
                .{ -1, "LOOP 1/2 BEAT" }, .{ -6, "LOOP 1/64 BEAT" }, .{ 16, "LOOP 65536 BEATS" },
                .{ 17, "LOOP 2.00 S" },   .{ -7, "LOOP 2.00 S" },
            }) |case| {
                try testing.expectEqualStrings(case[1], loopText(two_seconds, case[0], &buf));
            }
        }

        test "a deck's hot cues: each one set a tick on the strip in the hot cues' ink, under the cue's tick; on the lane a line at its row with its number over the line's left end, held inside the lane; one out of the lane's sight has a tick and no line" {
            var list: List = .empty;
            const s = strip(.left);
            const l = lanes(.left);
            // a minute's track heard at 30 s: the second hot cue a second ahead, the eighth at
            // the track's start, out of the lane's sight
            var deck: DeckView = .{ .name = "A", .at = 30 * 44_100, .frames = 60 * 44_100, .cue = 0 };
            deck.hot[1] = 31 * 44_100;
            deck.hot[7] = 0;
            build(&list, &.{ deck, .{} }, false);
            var ticks: [hot_cues]Rect = undefined;
            var n_ticks: usize = 0;
            var across_lane: [hot_cues]Rect = undefined;
            var n_lines: usize = 0;
            var numbers: usize = 0;
            var cue_tick: ?usize = null;
            var last_hot_tick: usize = 0;
            for (list.items(), 0..) |c, i| {
                if (c.ink == palette.cue and c.rect.x == s.x) cue_tick = i;
                if (c.ink != palette.hot) continue;
                switch (c.op) {
                    .fill => if (c.rect.x == s.x) {
                        ticks[n_ticks] = c.rect;
                        n_ticks += 1;
                        last_hot_tick = i;
                    } else {
                        across_lane[n_lines] = c.rect;
                        n_lines += 1;
                    },
                    else => numbers += 1,
                }
            }
            try testing.expectEqual(@as(usize, 2), n_ticks);
            // 31 s of 60 down a strip of 424 rows less the tick: (424 - 2) * 31 / 60 = 218
            try testing.expectEqual(Rect{ .x = s.x, .y = s.y + 218, .w = s.w, .h = 2 }, ticks[0]);
            try testing.expectEqual(Rect{ .x = s.x, .y = s.y, .w = s.w, .h = 2 }, ticks[1]);
            try testing.expect(last_hot_tick < cue_tick.?);
            // a second ahead is a hundred rows above the playhead's line
            try testing.expectEqual(@as(usize, 1), n_lines);
            try testing.expectEqual(Rect{ .x = l.x, .y = playhead_y - 100, .w = l.w, .h = 1 }, across_lane[0]);
            try testing.expectEqual(@as(usize, 1), numbers);
            try testing.expectEqual(@as(?u8, '2'), laneGlyph(&list, palette.hot));
        }

        /// The first glyph of the first text in `ink` on the left deck's lane.
        fn laneGlyph(list: *const List, ink: draw.Ink) ?u8 {
            const l = lanes(.left);
            for (list.items()) |c| {
                if (c.ink != ink or c.op != .glyphs or c.rect.x < l.x or c.rect.x >= l.x + @as(i16, @intCast(l.w))) continue;
                return @intCast(list.placed()[c.run().first].glyph);
            }
            return null;
        }

        /// The fills across the left deck's lane in `ink`, in order.
        fn lanesFills(list: *const List, ink: draw.Ink, out: []Cmd) []Cmd {
            const l = lanes(.left);
            var n: usize = 0;
            for (list.items()) |c| {
                if (c.op == .fill and c.ink == ink and c.rect.x == l.x and c.rect.w == l.w) {
                    out[n] = c;
                    n += 1;
                }
            }
            return out[0..n];
        }

        test "a loop on the lane: a started one's in line; a set one's span, in and out lines; looping, the out line two tall and LOOP on the band" {
            var list: List = .empty;
            var fills: [8]Cmd = undefined;
            var buf: [128]u8 = undefined;
            const l = lanes(.left);
            // a minute's track heard at 30 s; the loop from a second behind to a second ahead
            var deck: DeckView = .{ .name = "A", .at = 30 * 44_100, .frames = 60 * 44_100, .cue = 30 * 44_100 };
            deck.loop = .{ .state = .started, .in = 29 * 44_100 };
            build(&list, &.{ deck, .{} }, true);
            try testing.expectEqualSlices(Cmd, &.{fill(.{ .x = l.x, .y = playhead_y + 100, .w = l.w, .h = 1 }, palette.loop)}, lanesFills(&list, palette.loop, &fills));
            list.reset();
            deck.loop = .{ .state = .set, .in = 29 * 44_100, .out = 31 * 44_100 };
            build(&list, &.{ deck, .{} }, true);
            const set = lanesFills(&list, palette.loop, &fills);
            try testing.expectEqual(@as(usize, 3), set.len);
            // the span from the out row, 100 above the line, to the in row, 100 under it, at its cover
            try testing.expectEqual(Rect{ .x = l.x, .y = playhead_y - 100, .w = l.w, .h = 201 }, set[0].rect);
            try testing.expectEqual(@as(u8, layout.loop_lane_cover), set[0].cover);
            try testing.expectEqual(@as(i16, playhead_y + 100), set[1].rect.y);
            try testing.expectEqual(Rect{ .x = l.x, .y = playhead_y - 100, .w = l.w, .h = 1 }, set[2].rect);
            try testing.expectEqualStrings("CUE0:30.00", bandLine(&list, .left, third_line, &buf));
            list.reset();
            deck.loop.state = .looping;
            build(&list, &.{ deck, .{} }, true);
            try testing.expectEqual(Rect{ .x = l.x, .y = playhead_y - 101, .w = l.w, .h = 2 }, lanesFills(&list, palette.loop, &fills)[2].rect);
            try testing.expectEqualStrings("LOOP2.00S", bandLine(&list, .left, third_line, &buf));
            // a loop far ahead, out of the lane's sight above, is clipped to its top
            list.reset();
            deck.loop = .{ .state = .set, .in = 31 * 44_100, .out = 59 * 44_100 };
            build(&list, &.{ deck, .{} }, true);
            const far_ahead = lanesFills(&list, palette.loop, &fills);
            try testing.expectEqual(@as(usize, 2), far_ahead.len);
            try testing.expectEqual(l.y, far_ahead[0].rect.y);
        }

        test "a set loop's span on the strip, at its cover, under the cue's tick and the mark" {
            var list: List = .empty;
            const deck: DeckView = .{ .name = "A", .at = 0, .frames = 60 * 44_100, .loop = .{ .state = .set, .in = 15 * 44_100, .out = 30 * 44_100 } };
            build(&list, &.{ deck, .{} }, true);
            const s = strip(.left);
            var span: ?usize = null;
            var mark: ?usize = null;
            for (list.items(), 0..) |c, i| {
                if (c.ink == palette.loop and c.rect.x == s.x) span = i;
                if (c.ink == palette.position) mark = i;
            }
            // a quarter to a half of 424 rows: 106 to 212
            try testing.expectEqual(fill(.{ .x = s.x, .y = s.y + 106, .w = s.w, .h = 106 }, palette.loop).rect, list.items()[span.?].rect);
            try testing.expectEqual(@as(u8, layout.loop_strip_cover), list.items()[span.?].cover);
            try testing.expect(span.? < mark.?);
        }
    };
}
