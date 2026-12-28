//! The library database's schema: the one text that makes a library's tables, version
//! `constants.schema.version`. docs/spec/tables.md says what the tables mean.
//!
//! docs/spec/schema.sql is this text byte for byte, for any reader; the first test below holds the two together, so a
//! change is made to both. `create` (connection.zig) runs it inside one transaction, after
//! fixing the page size, the text encoding and `auto_vacuum`.
const std = @import("std");
const core = @import("zlktr_core");
const constants = core.constants;
const sqlite = @import("sqlite.zig");

/// Every statement that makes a version-1 library: static, valid for the program's life.
pub const sql: [:0]const u8 =
    \\-- The library database, version 1: PROPOSED, not agreed (tables.md says why). Described in
    \\-- tables.md; this file is the definition.
    \\-- Moved from the desktop's docs/spec/schema.sql at b721e81. The same text,
    \\-- byte for byte, is src/library/schema.zig's, which `library.create` runs; a test there
    \\-- holds the two together, so a change is made to both.
    \\-- One file a library (a drive's .zlktr/library.db, or the local library's), same schema
    \\-- on the deck and on the desktop, created by the schema module's one function (schema.md).
    \\-- Checked with SQLite 3.54.1, the release every program builds.
    \\--
    \\-- Conventions
    \\--   *_ms      wall time, milliseconds since the Unix epoch, UTC. Written only by a
    \\--             device that has a clock: the deck has none, so every one is nullable
    \\--   *_at_ms   milliseconds since the row's session began, by a monotonic clock
    \\--             (played_ms, heard_ms and length_ms are lengths of time; mtime_ms is the file system's)
    \\--   *_frames  frames of the file's own audio at the file's own rate
    \\--   uid       random 64-bit integer, the row's identity in every library it is copied to
    \\--   id        this file's rowid: never leaves the file
    \\--   a reference  a column named for the row it refers to (root, parent, track, session,
    \\--             device, file, tag, list) holds that row's id in this file. A row as it crosses
    \\--             names the same row by its uid (by audio_key for a file): tables.md
    \\--   *_key     a sort key of the text column of that name: a BLOB of at most 64 bytes, made
    \\--             by core's one fold (sort-key.md), compared as bytes
    \\--   rev       the library's change counter when the row was last written (sync.md)
    \\--   enums     integers; the cases and their numbers are src/model/enums.zig's (model.md)
    \\--   colour    0x00RRGGBB, the top byte 0 (units.md, Colour)
    \\--
    \\-- Fixed by `library.create` before this text runs (constants.schema):
    \\--   page_size=4096, encoding='UTF-8', auto_vacuum=NONE
    \\-- Per connection, not stored here (schema.md, Threads and files):
    \\--   a drive:  journal_mode=PERSIST, synchronous=FULL, fullfsync=ON, journal_size_limit,
    \\--             foreign_keys=ON
    \\--   local:    journal_mode=WAL, synchronous=NORMAL, foreign_keys=ON
    \\-- No transaction writes more than constants.schema.transaction_rows rows, and each is whole
    \\-- on its own: what a row names is committed in the same transaction or an earlier one.
    \\
    \\PRAGMA application_id = 0x5A4C4B54;  -- "ZLKT"
    \\PRAGMA user_version = 1;
    \\
    \\-- One value a row: created_ms, the scanner's version, the sort key's fold version and
    \\-- articles (sort-key.md).
    \\CREATE TABLE meta (
    \\    key   TEXT PRIMARY KEY,
    \\    value
    \\) WITHOUT ROWID;
    \\
    \\-- This library (is_self = 1, exactly one row) and every library it has exchanged
    \\-- changes with. A library is a drive, or the local library of one computer.
    \\CREATE TABLE library (
    \\    id            INTEGER PRIMARY KEY,
    \\    uid           INTEGER NOT NULL UNIQUE,
    \\    is_self       INTEGER NOT NULL DEFAULT 0 CHECK (is_self IN (0, 1)),
    \\    kind          INTEGER NOT NULL,           -- LibraryKind: local, drive, remote (reserved)
    \\    name          TEXT    NOT NULL,
    \\    colour        INTEGER,
    \\    rev           INTEGER NOT NULL DEFAULT 0, -- self: the change counter. A peer: its rev we hold up to
    \\    acked_rev     INTEGER NOT NULL DEFAULT 0, -- a peer: our rev it holds up to
    \\    last_sync_ms  INTEGER,
    \\    -- the library's public signing key: written by the desktop that prepares the drive,
    \\    -- never by the deck; replaced or cleared at any time. NULL when it has none
    \\    sign_alg      INTEGER,                    -- KeyAlgorithm: ed25519 = 1; a new algorithm is a new number
    \\    sign_key      BLOB,                       -- the public key's bytes (32 for Ed25519)
    \\    CHECK ((sign_alg IS NULL) = (sign_key IS NULL)),
    \\    CHECK (sign_key IS NULL OR length(sign_key) BETWEEN 1 AND 64)  -- constants.schema.sign_key_max_bytes: the deck's fixed field
    \\);
    \\CREATE UNIQUE INDEX library_self ON library (is_self) WHERE is_self = 1;
    \\
    \\-- Where this library's files are. A drive has one root, the drive itself (path '').
    \\-- The local library has one a folder.
    \\CREATE TABLE root (
    \\    id            INTEGER PRIMARY KEY,
    \\    uid           INTEGER NOT NULL UNIQUE,
    \\    volume        TEXT,            -- the volume's own id (its UUID); NULL for a drive's root
    \\    path          TEXT    NOT NULL, -- absolute on its volume, '/' separated; '' for a drive's root
    \\    label         TEXT,
    \\    host_ref      BLOB,            -- what the host needs to reopen it (macOS: a security-scoped bookmark). Never synced
    \\    scanned_ms    INTEGER,
    \\    UNIQUE (volume, path)
    \\);
    \\
    \\-- One audio file. A description, never a promise of bytes (model.md, A library with no audio).
    \\CREATE TABLE file (
    \\    id            INTEGER PRIMARY KEY,
    \\    audio_key     INTEGER NOT NULL,  -- identity of the audio, whatever the file is called (audio-key.md)
    \\    root          INTEGER NOT NULL REFERENCES root (id),
    \\    path          TEXT    NOT NULL,  -- relative to its root, '/' separated; bytes as the file system gave them (open.md, O26)
    \\    size_bytes    INTEGER NOT NULL,
    \\    mtime_ms      INTEGER NOT NULL,
    \\    content_hash  BLOB,              -- of the whole file; set when a transfer or a verify computed it
    \\    container     INTEGER NOT NULL,  -- Container: wav, aiff, flac, mp3, m4a
    \\    encoding      INTEGER NOT NULL,  -- Encoding: pcm, flac, mp3, aac, alac
    \\    rate_hz       INTEGER NOT NULL,
    \\    channels      INTEGER NOT NULL,
    \\    depth_bits    INTEGER NOT NULL,
    \\    bitrate_kbps  INTEGER,           -- a lossy file's; NULL for PCM, FLAC and ALAC
    \\    frames        INTEGER NOT NULL,
    \\    region_offset INTEGER NOT NULL,  -- the audio region: where its bytes begin in the file,
    \\    region_bytes  INTEGER NOT NULL,  -- and how many; what the audio key was made of (audio-key.md)
    \\    artwork       INTEGER,           -- the jog's artwork: the content_hash of its asset row,
    \\                                     -- shared by an album's files (drive.md); NULL for none
    \\    analysis      INTEGER NOT NULL DEFAULT 0, -- Analysis: none, partial, complete
    \\    missing       INTEGER NOT NULL DEFAULT 0 CHECK (missing IN (0, 1)),
    \\    rev           INTEGER NOT NULL,
    \\    UNIQUE (root, path)
    \\);
    \\CREATE INDEX file_audio_key ON file (audio_key);
    \\
    \\-- What a deck loads and a row of the browser shows: a stem set (a plain file is a set
    \\-- of one) or a deck program.
    \\CREATE TABLE track (
    \\    id              INTEGER PRIMARY KEY,
    \\    uid             INTEGER NOT NULL UNIQUE,
    \\    kind            INTEGER NOT NULL DEFAULT 0, -- ItemKind: stem_set, deck_program
    \\    title           TEXT    NOT NULL DEFAULT '',
    \\    title_key       BLOB    NOT NULL DEFAULT x'',
    \\    artist          TEXT    NOT NULL DEFAULT '',
    \\    artist_key      BLOB    NOT NULL DEFAULT x'',
    \\    album           TEXT    NOT NULL DEFAULT '',
    \\    album_key       BLOB    NOT NULL DEFAULT x'',
    \\    genre           TEXT    NOT NULL DEFAULT '',
    \\    genre_key       BLOB    NOT NULL DEFAULT x'',
    \\    label           TEXT    NOT NULL DEFAULT '',
    \\    remixer         TEXT    NOT NULL DEFAULT '',
    \\    comment         TEXT    NOT NULL DEFAULT '',
    \\    year            INTEGER,
    \\    tempo_micro_bpm INTEGER,           -- MicroBpm: 128,000,000 is 128 beats a minute
    \\    key             INTEGER,           -- its stored number; the cases are undecided (open.md, O7). NULL when unknown
    \\    gain_mdb        INTEGER,           -- thousandths of a dB to apply
    \\    frames          INTEGER,           -- length; NULL for a deck program
    \\    rate_hz         INTEGER,
    \\    colour          INTEGER,
    \\    rating          INTEGER NOT NULL DEFAULT 0 CHECK (rating BETWEEN 0 AND 5), -- 0 is unrated
    \\    added_ms        INTEGER,
    \\    content         INTEGER NOT NULL DEFAULT 0, -- Content: unknown, clean, explicit
    \\    quality         INTEGER NOT NULL DEFAULT 0, -- how good its audio's encoding is; higher is better (File.quality)
    \\    -- variations: the forms of one piece (a remix, a clean edit, an instrumental, a stem
    \\    -- set, the same audio in another encoding) share a group
    \\    variation_group INTEGER,           -- the group's uid; NULL for a track with no variations
    \\    variation_kind  INTEGER NOT NULL DEFAULT 0, -- VariationKind
    \\    variation_label TEXT,              -- "Club Mix", "Radio Edit"
    \\    variation_rank  INTEGER NOT NULL DEFAULT 0, -- its place in its group, best first; 0 is the one shown when variations are hidden
    \\    variation_pinned INTEGER NOT NULL DEFAULT 0 CHECK (variation_pinned IN (0, 1)), -- the DJ chose it to lead
    \\    -- worked out from `play` (tables.md), so the browser sorts on them by index
    \\    play_count      INTEGER NOT NULL DEFAULT 0,
    \\    last_played_rev INTEGER,           -- the rev of its latest counted play: the order "last played" sorts in
    \\    last_played_ms  INTEGER,           -- when that was, where a clock knew
    \\    rotation        INTEGER NOT NULL DEFAULT 0 CHECK (rotation BETWEEN 0 AND 3), -- flames, as last worked out by a device with a clock
    \\    deleted         INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    \\    rev             INTEGER NOT NULL
    \\);
    \\-- One index a column the browser sorts by: a screen of rows is read along it from a key,
    \\-- (column, id) the cursor. Text sorts by its key, binary (schema.md, Sorting text). Each
    \\-- also holds deleted, content and variation_rank, so a tombstone or a hidden row is passed
    \\-- over in the index without reading its table page.
    \\CREATE INDEX track_title        ON track (title_key, id, deleted, content, variation_rank);
    \\CREATE INDEX track_artist       ON track (artist_key, id, deleted, content, variation_rank);
    \\CREATE INDEX track_album        ON track (album_key, id, deleted, content, variation_rank);
    \\CREATE INDEX track_genre        ON track (genre_key, id, deleted, content, variation_rank);
    \\CREATE INDEX track_tempo        ON track (tempo_micro_bpm, id, deleted, content, variation_rank);
    \\CREATE INDEX track_key          ON track (key, id, deleted, content, variation_rank);
    \\CREATE INDEX track_rating       ON track (rating, id, deleted, content, variation_rank);
    \\CREATE INDEX track_added        ON track (added_ms, id, deleted, content, variation_rank);
    \\CREATE INDEX track_play_count   ON track (play_count, id, deleted, content, variation_rank);
    \\CREATE INDEX track_last_played  ON track (last_played_rev, id, deleted, content, variation_rank);
    \\CREATE INDEX track_variation    ON track (variation_group, variation_rank) WHERE variation_group IS NOT NULL;
    \\CREATE INDEX track_rev          ON track (rev);
    \\
    \\-- The files of a track: stem n of a stem set. A plain file is stem 0 alone.
    \\CREATE TABLE track_file (
    \\    track     INTEGER NOT NULL REFERENCES track (id) ON DELETE CASCADE,
    \\    stem      INTEGER NOT NULL CHECK (stem BETWEEN 0 AND 7), -- below constants.stems.max (provisional, open.md O3)
    \\    file      INTEGER NOT NULL REFERENCES file (id),
    \\    name      TEXT,              -- "drums", "vocals"
    \\    deleted   INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    \\    rev       INTEGER NOT NULL,
    \\    PRIMARY KEY (track, stem)
    \\) WITHOUT ROWID;
    \\CREATE INDEX track_file_file ON track_file (file);
    \\CREATE INDEX track_file_rev  ON track_file (rev);
    \\
    \\-- A defined point of a track: the cue, a hot cue, a loop. At most 26 a track. Across
    \\-- libraries a point is (its track's uid, kind, slot): a cleared slot is a tombstone of it.
    \\CREATE TABLE point (
    \\    track       INTEGER NOT NULL REFERENCES track (id) ON DELETE CASCADE,
    \\    kind        INTEGER NOT NULL,  -- PointKind: cue, hot_cue, loop
    \\    slot        INTEGER NOT NULL,  -- which hot cue or loop
    \\    frame       INTEGER NOT NULL,
    \\    end_frame   INTEGER,           -- a loop's end
    \\    swatch      INTEGER,           -- an index into the palette's swatches
    \\    colour      INTEGER,           -- the colour its source gave it, which a palette change re-maps from
    \\    name        TEXT,
    \\    deleted     INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    \\    rev         INTEGER NOT NULL,
    \\    PRIMARY KEY (track, kind, slot)
    \\) WITHOUT ROWID;
    \\CREATE INDEX point_rev ON point (rev);
    \\
    \\-- The browser's row waveform: waveform.Row, 256 columns of 4 bytes (model.md, Waveforms).
    \\CREATE TABLE row_waveform (
    \\    track     INTEGER PRIMARY KEY REFERENCES track (id) ON DELETE CASCADE,
    \\    columns   BLOB NOT NULL CHECK (length(columns) = 1024)
    \\);
    \\
    \\-- The tree in the side bar: folders, playlists, and filter views.
    \\CREATE TABLE list (
    \\    id         INTEGER PRIMARY KEY,
    \\    uid        INTEGER NOT NULL UNIQUE,
    \\    parent     INTEGER REFERENCES list (id),
    \\    kind       INTEGER NOT NULL,   -- ListKind: folder, playlist, filter
    \\    name       TEXT    NOT NULL,
    \\    position   INTEGER NOT NULL,   -- order among its siblings
    \\    filter     TEXT,               -- a filter view's expression (model.md, The filter grammar); NULL otherwise
    \\    materialised_rev INTEGER,      -- a filter view: the library's rev its list_track rows were worked out at
    \\    sort       INTEGER,            -- SortColumn the view opens in
    \\    descending INTEGER NOT NULL DEFAULT 0 CHECK (descending IN (0, 1)),
    \\    deleted    INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    \\    rev        INTEGER NOT NULL,
    \\    CHECK ((kind = 2) = (filter IS NOT NULL))
    \\);
    \\CREATE INDEX list_parent ON list (parent, position);
    \\CREATE INDEX list_rev    ON list (rev);
    \\
    \\-- A playlist's tracks in order, and a filter view's matches as last worked out.
    \\-- Positions are spaced so a move writes one row.
    \\CREATE TABLE list_track (
    \\    list      INTEGER NOT NULL REFERENCES list (id) ON DELETE CASCADE,
    \\    position  INTEGER NOT NULL,   -- spaced constants.schema.list_position_step apart on insert
    \\    track     INTEGER NOT NULL REFERENCES track (id),
    \\    added_ms  INTEGER,
    \\    deleted   INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    \\    rev       INTEGER NOT NULL,   -- a list has changed since a peer's rev when one of its rows has
    \\    PRIMARY KEY (list, position)
    \\) WITHOUT ROWID;
    \\CREATE INDEX list_track_track ON list_track (track);
    \\CREATE INDEX list_track_rev   ON list_track (rev);
    \\
    \\-- A label a DJ puts on tracks, for filter views to select by. The desktop's proposal,
    \\-- provisional (open.md, O8).
    \\CREATE TABLE tag (
    \\    id       INTEGER PRIMARY KEY,
    \\    uid      INTEGER NOT NULL UNIQUE,
    \\    name     TEXT    NOT NULL UNIQUE, -- the writer refuses a name equal to another's under the fold's tables alone (tables.md)
    \\    colour   INTEGER,
    \\    deleted  INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    \\    rev      INTEGER NOT NULL
    \\);
    \\CREATE TABLE track_tag (
    \\    track     INTEGER NOT NULL REFERENCES track (id) ON DELETE CASCADE,
    \\    tag       INTEGER NOT NULL REFERENCES tag (id) ON DELETE CASCADE,
    \\    deleted   INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    \\    rev       INTEGER NOT NULL,
    \\    PRIMARY KEY (track, tag)
    \\) WITHOUT ROWID;
    \\CREATE INDEX track_tag_tag ON track_tag (tag, track);
    \\CREATE INDEX track_tag_rev ON track_tag (rev);
    \\
    \\-- A controller or a computer this library has met. A controller's uid is derived from its
    \\-- factory values (units.md, A controller's uid); no address or serial is stored.
    \\CREATE TABLE device (
    \\    id            INTEGER PRIMARY KEY,
    \\    uid           INTEGER NOT NULL UNIQUE,
    \\    kind          INTEGER NOT NULL,   -- DeviceKind: desktop, xdj_xz, server
    \\    name          TEXT    NOT NULL,
    \\    last_seen_ms  INTEGER
    \\);
    \\
    \\-- One sitting at the decks.
    \\CREATE TABLE session (
    \\    id          INTEGER PRIMARY KEY,
    \\    uid         INTEGER NOT NULL UNIQUE,
    \\    device      INTEGER REFERENCES device (id),
    \\    name        TEXT    NOT NULL DEFAULT '',
    \\    started_ms  INTEGER,             -- wall time of its beginning; NULL until a device with a clock learns it
    \\    length_ms   INTEGER,             -- how long it ran; NULL while it runs, and after a power cut
    \\    deleted     INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    \\    rev         INTEGER NOT NULL
    \\);
    \\CREATE INDEX session_started ON session (started_ms);  -- the desktop's order; the deck orders sessions by rev
    \\CREATE INDEX session_rev     ON session (rev);
    \\
    \\-- A track played in a session, and how. Never updated once ended, never deleted
    \\-- except with its session: play_count, last_played_ms and rotation come from here.
    \\CREATE TABLE play (
    \\    id            INTEGER PRIMARY KEY,
    \\    uid           INTEGER NOT NULL UNIQUE,
    \\    session       INTEGER NOT NULL REFERENCES session (id) ON DELETE CASCADE,
    \\    track         INTEGER NOT NULL REFERENCES track (id),
    \\    deck          INTEGER NOT NULL,   -- the deck's index on the device that played it
    \\    loaded_at_ms  INTEGER NOT NULL,
    \\    started_at_ms INTEGER,            -- first played; NULL when loaded and never played
    \\    ended_at_ms   INTEGER,
    \\    played_ms     INTEGER NOT NULL DEFAULT 0, -- time it was moving
    \\    heard_ms      INTEGER,            -- time it was moving and heard; NULL when the mixer was not read
    \\    heard_basis   INTEGER NOT NULL DEFAULT 0, -- OnAirBasis: what "heard" was judged by; none (0) when nothing was
    \\    from_frame    INTEGER,            -- where it was first played from
    \\    to_frame      INTEGER,            -- where it was when it ended
    \\    tempo_micro_bpm INTEGER,          -- the tempo it mostly played at
    \\    key_shift     INTEGER NOT NULL DEFAULT 0, -- semitones
    \\    counted       INTEGER NOT NULL DEFAULT 0 CHECK (counted IN (0, 1)), -- met the rule for a play
    \\    rev           INTEGER NOT NULL
    \\);
    \\CREATE INDEX play_session ON play (session, loaded_at_ms);
    \\CREATE INDEX play_track   ON play (track, rev);
    \\CREATE INDEX play_rev     ON play (rev);
    \\
    \\-- A note on a track, a session, a play or a list. A track's note may sit at a place in it.
    \\CREATE TABLE note (
    \\    id           INTEGER PRIMARY KEY,
    \\    uid          INTEGER NOT NULL UNIQUE,
    \\    target_kind  INTEGER NOT NULL,   -- NoteTarget: track, session, play, list
    \\    target       INTEGER NOT NULL,   -- the target's uid, not its id: a note may arrive before what it is on
    \\    frame        INTEGER,            -- a place in a track; NULL for the whole thing
    \\    body         TEXT    NOT NULL,
    \\    created_ms   INTEGER,
    \\    edited_ms    INTEGER,
    \\    deleted      INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    \\    rev          INTEGER NOT NULL
    \\);
    \\CREATE INDEX note_target ON note (target_kind, target);
    \\CREATE INDEX note_rev    ON note (rev);
    \\
    \\-- Who wrote each transaction: one row a commit, written by whoever commits, joined by a
    \\-- changes answer to name each row's writer (sync-records.md), and kept as tombstones are.
    \\-- device is that device's row id, a reference as everywhere.
    \\CREATE TABLE rev_writer (rev INTEGER PRIMARY KEY, device INTEGER NOT NULL);
    \\
    \\-- Where an asset's bytes are. What can be made again from the audio (analysis, the beat
    \\-- grid, waveforms, the jog's artwork) lies in files under .zlktr in a container of our own,
    \\-- whose form is container.md's (open.md, O10); a row points at one entry, whole.
    \\CREATE TABLE asset (
    \\    id            INTEGER PRIMARY KEY,
    \\    kind          INTEGER NOT NULL,  -- AssetKind: the grid, the jog's artwork and the rest; its cases come with the container
    \\    audio_key     INTEGER NOT NULL,  -- the audio it belongs to (audio-key.md)
    \\    part          INTEGER NOT NULL DEFAULT 0 CHECK (part >= 0), -- a detail waveform's chunk number; 0 for every other kind
    \\    path          TEXT    NOT NULL,  -- the file it lies in, relative to .zlktr, '/' separated
    \\    offset_bytes  INTEGER NOT NULL CHECK (offset_bytes >= 0),
    \\    length_bytes  INTEGER NOT NULL CHECK (length_bytes >= 0),
    \\    version       INTEGER NOT NULL,  -- of its kind's layout
    \\    content_hash  INTEGER NOT NULL   -- XxHash64, seed 0, of the entry's body, as the entry's header holds it; what file.artwork names
    \\);
    \\CREATE INDEX asset_audio_key ON asset (audio_key, kind, part);
    \\CREATE INDEX asset_hash      ON asset (content_hash);
    \\
;

const testing = std.testing;

test "docs/spec/schema.sql is this text, byte for byte" {
    try testing.expectEqualStrings(@embedFile("spec_schema_sql"), sql);
}

test "the text sets the application_id and the version constants.schema declares" {
    const id = std.fmt.comptimePrint("\nPRAGMA application_id = 0x{X};", .{constants.schema.application_id});
    const version = std.fmt.comptimePrint("\nPRAGMA user_version = {d};\n", .{constants.schema.version});
    try testing.expect(std.mem.indexOf(u8, sql, id) != null);
    try testing.expect(std.mem.indexOf(u8, sql, version) != null);
}

/// A database in memory holding the schema, for a test's plans. The caller closes it.
fn withSchema() !*sqlite.Db {
    try sqlite.startForTests();
    const db = try sqlite.open(":memory:", sqlite.open_readwrite | sqlite.open_create);
    errdefer sqlite.close(db);
    try sqlite.execScript(db, sql);
    return db;
}

/// Each field of `Row` is a column of `table`, null where the column may be, and each column is
/// a field or one of `others`, which something else fills.
fn expectColumns(db: *sqlite.Db, comptime Row: type, comptime table: []const u8, others: []const []const u8) !void {
    const statement = try sqlite.prepare(db, "SELECT name, \"notnull\" FROM pragma_table_info('" ++ table ++ "')");
    defer sqlite.finalize(statement);
    var fields: usize = 0;
    var left: usize = 0;
    while (try sqlite.step(statement)) {
        const name = sqlite.columnText(statement, 0);
        errdefer std.debug.print("{s}.{s}\n", .{ table, name });
        const optional: ?bool = inline for (@typeInfo(Row).@"struct".field_names, @typeInfo(Row).@"struct".field_types) |field, T| {
            if (std.mem.eql(u8, field, name)) break @typeInfo(T) == .optional;
        } else null;
        const other = for (others) |o| {
            if (std.mem.eql(u8, o, name)) break true;
        } else false;
        try testing.expect((optional != null) != other);
        if (optional) |may| {
            try testing.expectEqual(sqlite.columnInt(statement, 1) == 0, may);
            fields += 1;
        } else left += 1;
    }
    try testing.expectEqual(@typeInfo(Row).@"struct".field_names.len, fields);
    try testing.expectEqual(others.len, left);
}

test "a row's type and its table are one: each field a column, each column a field or filled by another" {
    const db = try withSchema();
    defer sqlite.close(db);
    const rows = core.model.library;
    // the store's own: its row id, its change counter, its tombstone
    try expectColumns(db, rows.File, "file", &.{
        "id", "rev",
        "content_hash", // a transfer or a verify
        "artwork", // the picture's entry
    });
    try expectColumns(db, rows.Track, "track", &.{
        "id", "rev", "deleted",
        "title_key", "artist_key", "album_key", "genre_key", // sort keys, made as the text is written
    });
    try expectColumns(db, rows.Point, "point", &.{ "track", "rev", "deleted" });
}

/// Fails the test when the plan of `query` scans a table or an index, or builds a temporary
/// B-tree, or does not search as `search` says: an index and the range it seeks, as
/// SQLite's plan writes them. schema.md, Bounded work.
fn expectSearch(db: *sqlite.Db, query: []const u8, search: []const u8) !void {
    var text: [512]u8 = undefined;
    const statement = try sqlite.prepare(db, try std.fmt.bufPrint(&text, "EXPLAIN QUERY PLAN {s}", .{query}));
    defer sqlite.finalize(statement);
    var searched = false;
    while (try sqlite.step(statement)) {
        const detail = sqlite.columnText(statement, 3);
        if (std.mem.indexOf(u8, detail, "SCAN") != null or std.mem.indexOf(u8, detail, "TEMP B-TREE") != null) {
            std.debug.print("{s}\n  plans: {s}\n", .{ query, detail });
            return error.TestUnexpectedResult;
        }
        if (std.mem.endsWith(u8, detail, search)) searched = true;
    }
    if (!searched) {
        std.debug.print("{s}\n  does not search {s}\n", .{ query, search });
        return error.TestUnexpectedResult;
    }
}

/// The browser's sorts: a column of `track` and the index a screen is read along.
const sorts = [_]struct { column: []const u8, index: []const u8 }{
    .{ .column = "title_key", .index = "track_title" },
    .{ .column = "artist_key", .index = "track_artist" },
    .{ .column = "album_key", .index = "track_album" },
    .{ .column = "genre_key", .index = "track_genre" },
    .{ .column = "tempo_micro_bpm", .index = "track_tempo" },
    .{ .column = "key", .index = "track_key" },
    .{ .column = "rating", .index = "track_rating" },
    .{ .column = "added_ms", .index = "track_added" },
    .{ .column = "play_count", .index = "track_play_count" },
    .{ .column = "last_played_rev", .index = "track_last_played" },
};

// A screen from the cursor (key, id) is read in two ranges, each one descent of the index:
// the rest of the cursor's key (`column = ? AND id > ?`), then the keys after it
// (`column > ?`). One row-value range, `(column, id) > (?, ?)`, plans as a search too, but
// SQLite seeks it by `column` alone and passes over every row of the cursor's key before
// it: thousands of index entries for a rating, and not bounded.
test "a screen along each sort, either way, from a key, hidden rows passed over: two searches, never a scan or a sort" {
    const db = try withSchema();
    defer sqlite.close(db);
    var text: [512]u8 = undefined;
    var search: [128]u8 = undefined;
    const hidden = "deleted = 0 AND content <> 2 AND variation_rank = 0";
    for (sorts) |s| {
        try expectSearch(db, try std.fmt.bufPrint(&text,
            \\SELECT id, title FROM track WHERE {0s} = ?1 AND id > ?2 AND {1s} ORDER BY id LIMIT ?3
        , .{ s.column, hidden }), try std.fmt.bufPrint(&search, "INDEX {s} ({s}=? AND id>?)", .{ s.index, s.column }));
        try expectSearch(db, try std.fmt.bufPrint(&text,
            \\SELECT id, title FROM track WHERE {0s} > ?1 AND {1s} ORDER BY {0s}, id LIMIT ?2
        , .{ s.column, hidden }), try std.fmt.bufPrint(&search, "INDEX {s} ({s}>?)", .{ s.index, s.column }));
        // and descending, the screen before the cursor
        try expectSearch(db, try std.fmt.bufPrint(&text,
            \\SELECT id, title FROM track WHERE {0s} = ?1 AND id < ?2 AND {1s} ORDER BY id DESC LIMIT ?3
        , .{ s.column, hidden }), try std.fmt.bufPrint(&search, "INDEX {s} ({s}=? AND id<?)", .{ s.index, s.column }));
        try expectSearch(db, try std.fmt.bufPrint(&text,
            \\SELECT id, title FROM track WHERE {0s} < ?1 AND {1s} ORDER BY {0s} DESC, id DESC LIMIT ?2
        , .{ s.column, hidden }), try std.fmt.bufPrint(&search, "INDEX {s} ({s}<?)", .{ s.index, s.column }));
    }
}

test "what changed since a rev is one range of an index, in each table that has one" {
    const db = try withSchema();
    defer sqlite.close(db);
    const tables = [_][]const u8{ "track", "track_file", "point", "list", "list_track", "track_tag", "session", "play", "note" };
    var text: [256]u8 = undefined;
    var search: [64]u8 = undefined;
    for (tables) |table| {
        try expectSearch(
            db,
            try std.fmt.bufPrint(&text, "SELECT * FROM {0s} WHERE rev > ?1 ORDER BY rev LIMIT ?2", .{table}),
            try std.fmt.bufPrint(&search, "INDEX {s}_rev (rev>?)", .{table}),
        );
    }
}

test "the text makes its eighteen tables, and nothing a drive's file may not hold" {
    const db = try withSchema();
    defer sqlite.close(db);
    const count = try sqlite.prepare(db, "SELECT count(*) FROM sqlite_schema WHERE type = 'table'");
    defer sqlite.finalize(count);
    try testing.expect(try sqlite.step(count));
    try testing.expectEqual(@as(i64, 18), sqlite.columnInt(count, 0));
    // schema.md, What a drive's file may hold: no trigger, no virtual table, no statistics
    const forbidden = try sqlite.prepare(db,
        \\SELECT count(*) FROM sqlite_schema
        \\ WHERE type = 'trigger' OR sql LIKE '%VIRTUAL%' OR name LIKE 'sqlite_stat%'
    );
    defer sqlite.finalize(forbidden);
    try testing.expect(try sqlite.step(forbidden));
    try testing.expectEqual(@as(i64, 0), sqlite.columnInt(forbidden, 0));
}
