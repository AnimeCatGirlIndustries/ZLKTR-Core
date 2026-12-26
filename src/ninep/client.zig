//! One connection of a 9P client after its opening: requests in as values, messages to
//! send out, whole received messages in, results out; the same machine on the deck and on
//! the desktop. docs/spec/ninep.md, The client machine.
//!
//! No I/O, no allocation, no clock, no random of its own, no atomics: every call is made
//! on one thread. The caller owns the socket, every buffer and every deadline. Each call
//! does a fixed amount of work: at most one pass over one message and one scan of a table
//! whose length is fixed at compile time.
const std = @import("std");
const p = @import("protocol.zig");
const codec = @import("codec.zig");
const header = @import("header.zig");
const op = @import("../files/op.zig");
const constants = @import("../constants.zig");
const Refusal = @import("../refusal.zig").Refusal;

pub const Capacity = struct {
    /// Files held open at once, the root apart.
    files: u16,
    /// Requests outstanding at once, each holding a tag; several are legal.
    requests: u16,
    /// Bytes the caller keeps before each message for the seal's header.
    prefix: u16 = 0,
    /// And after it, for the seal's tag.
    suffix: u16 = 0,
};

/// A file held open: `index` names an entry of the machine's table, `generation` counts
/// the entry's reuse. A value.
pub const File = struct { index: u16, generation: u16 };

/// A request outstanding: `slot` indexes the machine's table and is its tag on the wire,
/// `generation` counts the slot's reuse. A value.
pub const Token = struct { slot: u16, generation: u16 };

pub const Access = enum { read, write, read_write };

/// Bytes of a file at an offset, into the caller's buffer.
pub const Read = struct { file: File, offset: u64, into: []u8 };

/// Bytes written at an offset of a file opened for writing.
pub const Write = struct { file: File, offset: u64, bytes: []const u8 };

/// What is asked. A view: a path, and a read's `into`, are borrowed until the request's
/// result, its `forget`, or the session's end.
pub const Request = union(enum) {
    /// A walk from the root for every sixteen names of `path`, an open and a stat, as one
    /// request. `path` is names separated by `/`, with none first or last; empty for the
    /// root.
    open: struct { path: []const u8, access: Access },
    /// Asked on until `into` is full or the file ends; a directory's is one message.
    read: Read,
    /// One reply and no more: what a stream's read gives.
    read_once: Read,
    /// Sent as `Twrite`s one after another, each at most a message's; a short count is
    /// asked on, so fewer bytes than given means the far end took no more.
    write: Write,
    stat: File,
    /// The file is stale from `submit` on.
    close: File,
};

/// A file opened: its length by its stat, the qid's version and path. A value.
pub const Opened = struct { file: File, bytes: u64, version: u32, path: u64, directory: bool };

/// A request's result. A value, but for `stat`, whose text lies in the message handed to
/// `receive` and is valid until the caller changes that buffer.
pub const Done = union(enum) {
    opened: Opened,
    /// Bytes placed at the start of `into`. For a `read` of a file, fewer than asked only
    /// at the file's end.
    read: u32,
    /// Bytes the far end took, in order from the offset: all of them unless it took none
    /// at some point.
    wrote: u32,
    stat: p.Stat,
    ok,
    /// The server's refusal; null for a word this build does not know.
    refused: ?Refusal,
};

/// Why a session ended. A value.
pub const End = enum {
    /// The caller's socket ended or failed.
    closed,
    /// Bytes that are no message of 9P2000, a request from the server, a reply of another
    /// type than its request's, a read's reply carrying more than was asked, a walk
    /// answered with more qids than names.
    malformed,
    /// A reply to no request outstanding.
    unknown_tag,
    /// A request the caller found late was late again: neither it nor its flush was
    /// answered.
    late,
    /// An `out` too short for the message due: the caller's fault.
    short_buffer,
};

pub const Full = enum { requests, files };

pub const Submit = union(enum) {
    token: Token,
    /// No slot, or for an open no file, is free. Nothing changed; ask again.
    full: Full,
    /// Wrong before anything is sent. Nothing changed.
    refused: Refusal,
    ended: End,
};

/// A message to send: `head`, a slice of the caller's `out`, then `body`, a request's own
/// bytes where they lie. `body` is empty for every message of the reading requests.
pub const Send = struct { head: []u8, body: []const u8 };

pub const Sending = union(enum) { idle, message: Send, ended: End };

pub const Event = union(enum) {
    /// A request advanced, or one given up was answered: nothing to report.
    none,
    done: struct { token: Token, done: Done },
    ended: End,
};

/// The fid an opening attaches the root as.
pub const root_fid: u32 = 0;

/// What a walk's message holds beside its names' text: the header, two fids, the count,
/// and a length for each of sixteen names.
const walk_room = p.header_bytes + 4 + 4 + 2 + p.max_walk_names * 2;

pub fn Client(comptime capacity: Capacity) type {
    if (capacity.files == 0 or capacity.requests == 0) @compileError("a client holds at least one file and one request");
    if (capacity.requests > 0x7FFF) @compileError("a request's flush takes a second tag: at most 32,767 requests");

    return struct {
        const Self = @This();

        const EntryState = enum {
            free,
            /// An open is on its way; no `File` names it yet.
            opening,
            open,
            /// Its clunk is on its way; every `File` of it is stale.
            closing,
        };
        const Entry = struct {
            state: EntryState = .free,
            generation: u16 = 0,
            access: Access = .read,
            directory: bool = false,
            /// A directory's next offset: the last read's offset and its count.
            next: u64 = 0,
            /// A read of the directory is outstanding.
            reading: bool = false,
        };

        const Kind = enum { open, read, stat, close, write };
        /// Where an open is.
        const Step = enum {
            walk,
            open,
            stat,
            /// The fid is clunked: after a refusal part way, or when given up.
            undo,
        };
        /// Where a slot's message is.
        const Wire = enum {
            /// Its next message waits to be sent.
            due,
            /// Its message is sent, its reply awaited.
            sent,
            /// Given up with its reply awaited: a `Tflush` waits to be sent.
            flush_due,
            /// The `Tflush` is sent: the slot is free when it is answered.
            flushing,
        };
        const Slot = struct {
            used: bool = false,
            generation: u16 = 0,
            kind: Kind = .open,
            wire: Wire = .due,
            /// When its message came due, by the machine's count.
            turn: u32 = 0,
            /// Given up: its result is never reported.
            forgotten: bool = false,
            entry: u16 = 0,
            // an open
            step: Step = .walk,
            path: []const u8 = "",
            /// Bytes of `path` whose names are walked, and with the walk now sent.
            walked: u32 = 0,
            reach: u32 = 0,
            names: u8 = 0,
            /// The server holds the fid: its first walk answered in full.
            made: bool = false,
            access: Access = .read,
            qid: p.Qid = .{ .type = 0, .version = 0, .path = 0 },
            /// What an undo reports when it has answered.
            failed: bool = false,
            refusal: ?Refusal = null,
            // a read
            once: bool = false,
            /// The read is a directory's, and its entry's `reading` is this slot's to clear.
            directory: bool = false,
            offset: u64 = 0,
            into: []u8 = &.{},
            filled: u32 = 0,
            // a write; `offset` and `filled` are a read's and a write's alike
            data: []const u8 = &.{},
        };

        msize: u32,
        end: ?End = null,
        entries: [capacity.files]Entry = @splat(.{}),
        slots: [capacity.requests]Slot = @splat(.{}),
        /// Counts the messages that have come due, so `send` takes them in that order.
        turn: u32 = 0,

        /// A machine for a session an opening made: `msize` is the size agreed, and the
        /// root is attached as `root_fid`.
        pub fn init(msize: u32) Self {
            std.debug.assert(msize >= constants.ninep.msize_min);
            return .{ .msize = msize };
        }

        /// The bytes `out` should hold for every message at a message size of `msize`.
        pub fn outBytes(msize: u32) usize {
            return capacity.prefix + @as(usize, msize) + capacity.suffix;
        }

        /// Records `request` and marks its first message due; writes and sends nothing.
        /// What the request borrows is the caller's to keep until its result, its
        /// `forget` or the session's end. Changes only `self`. Work: a scan of each table
        /// and, for an open, a pass over its path.
        pub fn submit(self: *Self, request: Request) Submit {
            if (self.end) |e| return .{ .ended = e };
            switch (request) {
                .open => |o| {
                    if (!pathOk(o.path)) return .{ .refused = .malformed };
                    const index = self.freeSlot() orelse return .{ .full = .requests };
                    const entry = self.freeEntry() orelse return .{ .full = .files };
                    self.entries[entry] = .{ .state = .opening, .generation = self.entries[entry].generation +% 1 };
                    const slot = self.reserve(index, .open, entry);
                    slot.path = o.path;
                    slot.access = o.access;
                    return .{ .token = self.tokenOf(index) };
                },
                .read => |r| return self.submitRead(r, false),
                .read_once => |r| return self.submitRead(r, true),
                .write => |w| {
                    const index = self.held(w.file) orelse return .{ .refused = .unknown_fid };
                    if (self.entries[index].access == .read) return .{ .refused = .not_open };
                    if (w.bytes.len == 0 or w.bytes.len > std.math.maxInt(u32)) return .{ .refused = .malformed };
                    const free = self.freeSlot() orelse return .{ .full = .requests };
                    const slot = self.reserve(free, .write, index);
                    slot.offset = w.offset;
                    slot.data = w.bytes;
                    return .{ .token = self.tokenOf(free) };
                },
                .stat => |file| {
                    const entry = self.held(file) orelse return .{ .refused = .unknown_fid };
                    const index = self.freeSlot() orelse return .{ .full = .requests };
                    _ = self.reserve(index, .stat, entry);
                    return .{ .token = self.tokenOf(index) };
                },
                .close => |file| {
                    const entry = self.held(file) orelse return .{ .refused = .unknown_fid };
                    const index = self.freeSlot() orelse return .{ .full = .requests };
                    // what is outstanding on the file is given up; a read's claim on the
                    // entry ends here, since the entry may be another file's by its reply
                    for (&self.slots) |*s| if (s.used and s.entry == entry) switch (s.kind) {
                        .read, .stat, .write => {
                            s.directory = false;
                            self.giveUp(s);
                        },
                        .open, .close => {},
                    };
                    self.entries[entry].state = .closing;
                    self.entries[entry].reading = false;
                    _ = self.reserve(index, .close, entry);
                    return .{ .token = self.tokenOf(index) };
                },
            }
        }

        fn submitRead(self: *Self, r: Read, once: bool) Submit {
            const index = self.held(r.file) orelse return .{ .refused = .unknown_fid };
            const entry = &self.entries[index];
            if (entry.access == .write) return .{ .refused = .not_open };
            if (r.into.len == 0 or r.into.len > std.math.maxInt(u32)) return .{ .refused = .malformed };
            if (entry.directory) {
                if (r.offset != 0 and r.offset != entry.next) return .{ .refused = .malformed };
                if (entry.reading) return .{ .refused = .busy };
            }
            const free = self.freeSlot() orelse return .{ .full = .requests };
            const slot = self.reserve(free, .read, index);
            slot.once = once or entry.directory;
            slot.directory = entry.directory;
            slot.offset = r.offset;
            slot.into = r.into;
            entry.reading = entry.directory;
            return .{ .token = self.tokenOf(free) };
        }

        /// The next message due, of any request, written into `out` after
        /// `capacity.prefix`; `.idle` when none is. A message returned is taken as sent:
        /// the caller sends all of it, `head` then `body`, before any other byte. `out` is
        /// the caller's again once it has. An `out` too short for the message ends the
        /// session. Work: a scan of the requests and one message encoded.
        pub fn send(self: *Self, out: []u8) Sending {
            if (self.end) |e| return .{ .ended = e };
            const index = self.nextDue() orelse return .idle;
            if (out.len < capacity.prefix + capacity.suffix) return .{ .ended = self.ending(.short_buffer) };
            const area = out[capacity.prefix .. out.len - capacity.suffix];
            const slot = &self.slots[index];
            const fid = fidOf(slot.entry);
            var tag: u16 = index;
            const message: p.Message = switch (slot.wire) {
                .due => switch (slot.kind) {
                    .open => switch (slot.step) {
                        .walk => walkOf(slot),
                        .open => .{ .topen = .{ .fid = fid, .mode = modeOf(slot.access) } },
                        .stat => .{ .tstat = .{ .fid = fid } },
                        .undo => .{ .tclunk = .{ .fid = fid } },
                    },
                    .read => .{ .tread = .{ .fid = fid, .offset = slot.offset +| slot.filled, .count = self.asking(slot) } },
                    .stat => .{ .tstat = .{ .fid = fid } },
                    .close => .{ .tclunk = .{ .fid = fid } },
                    .write => .{ .twrite = .{ .fid = fid, .offset = slot.offset +| slot.filled, .data = slot.data[slot.filled..][0..self.writing(slot)] } },
                },
                .flush_due => flush: {
                    tag = flushTag(index);
                    break :flush .{ .tflush = .{ .oldtag = index } };
                },
                .sent, .flushing => unreachable, // nextDue gives neither
            };
            // a path was held to its cap at submit, under which a walk fits the least
            // `msize` a session has (`pathOk`), and every other message is a
            // few bytes, so what cannot be written is an `out` too short
            const bytes = codec.encode(area, self.msize, tag, message) catch return .{ .ended = self.ending(.short_buffer) };
            slot.wire = switch (slot.wire) {
                .due => .sent,
                .flush_due => .flushing,
                .sent, .flushing => unreachable,
            };
            return .{ .message = .{ .head = bytes, .body = &.{} } };
        }

        /// Takes one whole message: its size field equals `message.len`. `message` is read
        /// during the call and not kept, but for a stat's text, a view into it. A read's
        /// data is copied into the buffer its request lent, which nothing else writes.
        /// Changes `self` and that buffer. Work: one pass over the message and a copy of at
        /// most `msize` bytes.
        pub fn receive(self: *Self, message: []const u8) Event {
            if (self.end) |e| return .{ .ended = e };
            const decoded = codec.decode(message, self.msize) catch return self.ended(.malformed);
            const reply: Reply = switch (decoded.message) {
                .tversion, .tauth, .tattach, .tflush, .twalk, .topen, .tcreate, .tread, .twrite, .tclunk, .tremove, .tstat, .twstat => return self.ended(.malformed),
                .rerror => |e| .{ .refused = Refusal.fromWord(e.ename) },
                .rwalk => |w| .{ .walked = w.count },
                .ropen => |o| .{ .opened = o.qid },
                .rread => |r| .{ .read = r.data },
                .rstat => |st| .{ .stat = st.stat },
                .rclunk => .clunked,
                .rflush => .flushed,
                .rwrite => |w| .{ .wrote = w.count },
                .rversion, .rauth, .rattach, .rcreate, .rremove, .rwstat => .other,
            };
            if (decoded.tag >= 2 * capacity.requests) return self.ended(.unknown_tag);
            if (decoded.tag >= capacity.requests) {
                // a flush's answer: the slot's tag is free from here, and no reply to
                // what was flushed comes after it
                const slot = &self.slots[decoded.tag - capacity.requests];
                if (!slot.used or slot.wire != .flushing) return self.ended(.unknown_tag);
                if (reply != .flushed) return self.ended(.malformed);
                self.release(slot);
                return .none;
            }
            const index: u16 = decoded.tag;
            const slot = &self.slots[index];
            if (!slot.used) return self.ended(.unknown_tag);
            switch (slot.wire) {
                .due => return self.ended(.unknown_tag),
                .sent => {},
                // the reply came before its flush was sent: there is nothing to flush
                .flush_due => {
                    self.release(slot);
                    return .none;
                },
                // the reply crossed its flush: dropped, and the flush's answer awaited
                .flushing => return .none,
            }
            return switch (slot.kind) {
                .open => self.openReply(index, reply),
                .read => self.readReply(index, reply),
                .stat => self.statReply(index, reply),
                .write => self.writeReply(index, reply),
                .close => self.closeReply(index, reply),
            };
        }

        /// Gives a request up: its result is never reported, and nothing it borrowed is
        /// read or written again, from this call on. A read or a stat whose reply is
        /// awaited is flushed, and its slot is free when the flush is answered; an open
        /// runs on and the machine clunks what it opened; a close is still sent. A stale
        /// token does nothing.
        pub fn forget(self: *Self, token: Token) void {
            if (self.end != null) return;
            const slot = self.live(token) orelse return;
            self.giveUp(slot);
        }

        /// The caller's deadline for a request has passed. The first time, the request is
        /// given up as by `forget` (a read or a stat flushed, an open run on to its clunk)
        /// and the session goes on: null. Late again, while its slot is still held, the far
        /// end has answered neither the request nor its flush: the session ends `late`, and
        /// the end is returned. Null for a stale token, with nothing changed.
        pub fn late(self: *Self, token: Token) ?End {
            if (self.end) |e| return e;
            if (token.slot >= capacity.requests) return null;
            const slot = &self.slots[token.slot];
            if (!slot.used or slot.generation != token.generation) return null;
            if (slot.forgotten) return self.ending(.late);
            self.giveUp(slot);
            return null;
        }

        /// The caller's socket ended or failed: the session ends `closed`.
        pub fn closed(self: *Self) void {
            _ = self.ending(.closed);
        }

        /// For a new session after an end: every table cleared and the generations kept,
        /// so a `File` or a `Token` of the session before is stale. `msize` is the new
        /// session's.
        pub fn restart(self: *Self, msize: u32) void {
            std.debug.assert(msize >= constants.ninep.msize_min);
            for (&self.entries) |*e| e.* = .{ .generation = e.generation };
            for (&self.slots) |*s| s.* = .{ .generation = s.generation };
            self.turn = 0;
            self.end = null;
            self.msize = msize;
        }

        // ---- replies

        /// What a reply carries, as a request's step takes it. `receive` has turned every
        /// request away, so no step need name one. A view, as the message it came from.
        const Reply = union(enum) {
            /// An `Rerror`: its word, or null for one this build does not know.
            refused: ?Refusal,
            /// An `Rwalk`: how many names were walked.
            walked: u8,
            /// An `Ropen`: the file's qid.
            opened: p.Qid,
            /// An `Rread`: its data.
            read: []const u8,
            /// An `Rwrite`: how many bytes were taken.
            wrote: u32,
            stat: p.Stat,
            clunked,
            flushed,
            /// A reply none of these requests is answered by.
            other,
        };

        fn openReply(self: *Self, index: u16, reply: Reply) Event {
            const slot = &self.slots[index];
            switch (slot.step) {
                .walk => switch (reply) {
                    .walked => |count| {
                        if (count > slot.names) return self.ended(.malformed);
                        // a walk that stops early leaves its new fid unmade, and one
                        // from the fid to itself leaves it where it was
                        if (count < slot.names) return self.openFailed(index, .no_such_file);
                        slot.walked = slot.reach;
                        slot.made = true;
                        if (slot.forgotten) return self.undo(slot);
                        if (slot.walked == slot.path.len) slot.step = .open;
                        self.due(slot, .due);
                        return .none;
                    },
                    .refused => |refusal| return self.openFailed(index, refusal),
                    .opened, .read, .stat, .clunked, .flushed, .other, .wrote => return self.ended(.malformed),
                },
                .open => switch (reply) {
                    .opened => |qid| {
                        if (slot.forgotten) return self.undo(slot);
                        slot.qid = qid;
                        slot.step = .stat;
                        self.due(slot, .due);
                        return .none;
                    },
                    .refused => |refusal| return self.openFailed(index, refusal),
                    .walked, .read, .stat, .clunked, .flushed, .other, .wrote => return self.ended(.malformed),
                },
                .stat => switch (reply) {
                    .stat => |st| {
                        if (slot.forgotten) return self.undo(slot);
                        const entry = &self.entries[slot.entry];
                        const directory = slot.qid.type & p.qid_type.dir != 0;
                        entry.* = .{ .state = .open, .generation = entry.generation, .access = slot.access, .directory = directory };
                        const opened: Opened = .{
                            .file = .{ .index = slot.entry, .generation = entry.generation },
                            .bytes = st.length,
                            .version = slot.qid.version,
                            .path = slot.qid.path,
                            .directory = directory,
                        };
                        return self.finish(index, .{ .opened = opened });
                    },
                    .refused => |refusal| return self.openFailed(index, refusal),
                    .walked, .opened, .read, .clunked, .flushed, .other, .wrote => return self.ended(.malformed),
                },
                .undo => switch (reply) {
                    // a clunk frees its fid whether it is refused or not
                    .clunked, .refused => {
                        self.entries[slot.entry].state = .free;
                        if (slot.forgotten or !slot.failed) {
                            slot.used = false;
                            return .none;
                        }
                        return self.finish(index, .{ .refused = slot.refusal });
                    },
                    .walked, .opened, .read, .stat, .flushed, .other, .wrote => return self.ended(.malformed),
                },
            }
        }

        /// An open refused at a step: reported now when the server holds no fid for it,
        /// and after the fid's clunk when it does.
        fn openFailed(self: *Self, index: u16, refusal: ?Refusal) Event {
            const slot = &self.slots[index];
            if (slot.made) {
                slot.failed = true;
                slot.refusal = refusal;
                return self.undo(slot);
            }
            self.entries[slot.entry].state = .free;
            if (slot.forgotten) {
                slot.used = false;
                return .none;
            }
            return self.finish(index, .{ .refused = refusal });
        }

        fn undo(self: *Self, slot: *Slot) Event {
            slot.step = .undo;
            self.due(slot, .due);
            return .none;
        }

        /// A slot's next message waits to be sent, behind those already waiting.
        fn due(self: *Self, slot: *Slot, wire: Wire) void {
            slot.wire = wire;
            slot.turn = self.turn;
            self.turn +%= 1;
        }

        fn readReply(self: *Self, index: u16, reply: Reply) Event {
            const slot = &self.slots[index];
            switch (reply) {
                .read => |data| {
                    if (data.len > self.asking(slot)) return self.ended(.malformed);
                    const count: u32 = @intCast(data.len); // at most what was asked
                    @memcpy(slot.into[slot.filled..][0..count], data);
                    slot.filled += count;
                    if (!slot.once and count != 0 and slot.filled != slot.into.len) {
                        self.due(slot, .due);
                        return .none;
                    }
                    if (slot.directory) {
                        const entry = &self.entries[slot.entry];
                        entry.reading = false;
                        entry.next = slot.offset +| count;
                    }
                    return self.finish(index, .{ .read = slot.filled });
                },
                .refused => |refusal| {
                    if (slot.directory) self.entries[slot.entry].reading = false;
                    return self.finish(index, .{ .refused = refusal });
                },
                .walked, .opened, .stat, .clunked, .flushed, .other, .wrote => return self.ended(.malformed),
            }
        }

        fn writeReply(self: *Self, index: u16, reply: Reply) Event {
            const slot = &self.slots[index];
            switch (reply) {
                .wrote => |count| {
                    if (count > self.writing(slot)) return self.ended(.malformed);
                    slot.filled += count;
                    // a far end that took none takes no more: the total is the answer
                    if (count != 0 and slot.filled != slot.data.len) {
                        self.due(slot, .due);
                        return .none;
                    }
                    return self.finish(index, .{ .wrote = slot.filled });
                },
                .refused => |refusal| return self.finish(index, .{ .refused = refusal }),
                .walked, .opened, .read, .stat, .clunked, .flushed, .other => return self.ended(.malformed),
            }
        }

        /// What a write's next `Twrite` carries: what is left, at most a message's.
        fn writing(self: *const Self, slot: *const Slot) u32 {
            return @intCast(@min(slot.data.len - slot.filled, header.maxWrite(self.msize)));
        }

        fn statReply(self: *Self, index: u16, reply: Reply) Event {
            switch (reply) {
                .stat => |st| return self.finish(index, .{ .stat = st }),
                .refused => |refusal| return self.finish(index, .{ .refused = refusal }),
                .walked, .opened, .read, .clunked, .flushed, .other, .wrote => return self.ended(.malformed),
            }
        }

        fn closeReply(self: *Self, index: u16, reply: Reply) Event {
            const slot = &self.slots[index];
            const done: Done = switch (reply) {
                .clunked => .ok,
                // a clunk frees its fid whether it is refused or not
                .refused => |refusal| .{ .refused = refusal },
                .walked, .opened, .read, .stat, .flushed, .other, .wrote => return self.ended(.malformed),
            };
            self.entries[slot.entry].state = .free;
            if (slot.forgotten) {
                slot.used = false;
                return .none;
            }
            return self.finish(index, done);
        }

        /// A request's result, its slot free again.
        fn finish(self: *Self, index: u16, done: Done) Event {
            const token = self.tokenOf(index);
            self.slots[index].used = false;
            return .{ .done = .{ .token = token, .done = done } };
        }

        // ---- giving up, and the end

        fn giveUp(self: *Self, slot: *Slot) void {
            if (slot.forgotten) return;
            slot.forgotten = true;
            // nothing it borrowed is named again
            slot.path = "";
            slot.into = &.{};
            slot.data = &.{};
            switch (slot.kind) {
                // an open not yet sent took nothing; one under way runs to its clunk
                .open => switch (slot.wire) {
                    .due => if (slot.made) {
                        slot.step = .undo;
                    } else {
                        self.entries[slot.entry].state = .free;
                        slot.used = false;
                    },
                    .sent => {},
                    .flush_due, .flushing => unreachable, // an open is never flushed
                },
                .read, .stat, .write => switch (slot.wire) {
                    // nothing is in flight
                    .due => self.release(slot),
                    .sent => self.due(slot, .flush_due),
                    .flush_due, .flushing => unreachable, // given up once
                },
                .close => {},
            }
        }

        /// A read's or a stat's slot freed without a result: given up, and answered,
        /// flushed or never sent. A directory then reads again from its beginning.
        fn release(self: *Self, slot: *Slot) void {
            if (slot.directory) {
                const entry = &self.entries[slot.entry];
                entry.reading = false;
                entry.next = 0;
            }
            slot.used = false;
        }

        fn ending(self: *Self, end: End) End {
            if (self.end == null) self.end = end;
            return self.end.?;
        }

        fn ended(self: *Self, end: End) Event {
            return .{ .ended = self.ending(end) };
        }

        // ---- tables

        /// The entry a `File` names, if it is open and the file's own.
        fn held(self: *const Self, file: File) ?u16 {
            if (file.index >= capacity.files) return null;
            const entry = self.entries[file.index];
            if (entry.state != .open or entry.generation != file.generation) return null;
            return file.index;
        }

        /// The slot a token names, if the request is outstanding and not given up.
        fn live(self: *Self, token: Token) ?*Slot {
            if (token.slot >= capacity.requests) return null;
            const slot = &self.slots[token.slot];
            if (!slot.used or slot.generation != token.generation or slot.forgotten) return null;
            return slot;
        }

        fn freeSlot(self: *const Self) ?u16 {
            for (self.slots, 0..) |s, i| if (!s.used) return @intCast(i);
            return null;
        }

        fn freeEntry(self: *const Self) ?u16 {
            for (self.entries, 0..) |e, i| if (e.state == .free) return @intCast(i);
            return null;
        }

        fn reserve(self: *Self, index: u16, kind: Kind, entry: u16) *Slot {
            const slot = &self.slots[index];
            slot.* = .{ .used = true, .generation = slot.generation +% 1, .kind = kind, .entry = entry };
            self.due(slot, .due);
            return slot;
        }

        fn tokenOf(self: *const Self, index: u16) Token {
            return .{ .slot = index, .generation = self.slots[index].generation };
        }

        /// The slot whose message has waited longest. The count of turns wraps, so ages
        /// are compared, not turns: no message waits four thousand million turns.
        fn nextDue(self: *const Self) ?u16 {
            var oldest: ?u16 = null;
            var age: u32 = 0;
            for (self.slots, 0..) |slot, i| {
                if (!slot.used or (slot.wire != .due and slot.wire != .flush_due)) continue;
                const waited = self.turn -% slot.turn;
                if (oldest == null or waited > age) {
                    oldest = @intCast(i);
                    age = waited;
                }
            }
            return oldest;
        }

        /// What a read's next `Tread` asks: what `into` still lacks, at most a message's.
        fn asking(self: *const Self, slot: *const Slot) u32 {
            return @intCast(@min(slot.into.len - slot.filled, header.maxRead(self.msize)));
        }

        /// A file's fid on the wire: its entry's index, after the root's.
        fn fidOf(entry: u16) u32 {
            return @as(u32, entry) + 1;
        }

        /// A flush's own tag: the tag it flushes, beyond the requests'.
        fn flushTag(index: u16) u16 {
            return index + capacity.requests;
        }

        /// The walk of the next sixteen names of an open's path: from the root to the
        /// file's fid first, then from that fid to itself. The names are views of the
        /// path, borrowed until the message is encoded.
        fn walkOf(slot: *Slot) p.Message {
            const fid = fidOf(slot.entry);
            var walk: p.Twalk = .{ .fid = if (slot.made) fid else root_fid, .newfid = fid, .count = 0, .names = @splat("") };
            var at: usize = slot.walked;
            while (walk.count < p.max_walk_names and at < slot.path.len) {
                const rest = slot.path[at..];
                const len = std.mem.indexOfScalar(u8, rest, '/') orelse rest.len;
                walk.names[walk.count] = rest[0..len];
                walk.count += 1;
                at += len + @intFromBool(len != rest.len);
            }
            slot.reach = @intCast(at); // a path is under the message size
            slot.names = walk.count;
            return .{ .twalk = walk };
        }
    };
}

fn modeOf(access: Access) u8 {
    return switch (access) {
        .read => p.open_mode.read,
        .write => p.open_mode.write,
        .read_write => p.open_mode.rdwr,
    };
}

/// Whether `path` may be opened: one a volume takes (`files.op.wellFormed`: the root, or
/// names with none empty, none `.` or `..`, none longer than a drive holds, the whole no
/// longer than the one cap) that is also text a message may carry. Every walk of such a
/// path is one message of any size a session may have: `init` and `restart` take no
/// `msize` under the least.
fn pathOk(path: []const u8) bool {
    comptime std.debug.assert(op.path_bytes + walk_room <= constants.ninep.msize_min);
    return op.wellFormed(path) and codec.textOk(path);
}

// ---- tests: the server's machine as the far end, over a tree in memory

const testing = std.testing;
const server = @import("server.zig");
const cpace = @import("pairing.zig");
const Uid = @import("../ids.zig").Uid;
const MonoNs = @import("../units.zig").MonoNs;
const big = 64 * 1024;

const large_bytes = 150_000;

/// `d/` eighteen times: a path's beginning, deeper than one walk carries.
const eighteen = chain: {
    var text: [36]u8 = undefined;
    for (0..18) |i| text[2 * i ..][0..2].* = "d/".*;
    const made = text;
    break :chain made;
};

fn largeByte(at: u64) u8 {
    return @truncate(at *% 31 +% (at >> 8));
}

/// The far end's tree. The root (0) holds the file `a` (1, "hello"), `large` (2, 150,000
/// bytes of a pattern), the directory `dir` (3) holding `b` (4), `events` (5), whose reads
/// wait, `locked` (6), which refuses its open, and `d` (101), the first of a chain of
/// twenty directories each holding the next as `d`; the eighteenth (118) holds `f` (200,
/// "deep").
const Tree = struct {
    pub const Node = u32;
    const opened_bit: Node = 0x1000;

    shown: ?cpace.Shown = null,
    kept: ?cpace.Key = null,
    /// Every read waits, not `events` alone.
    wait: bool = false,
    waiting: [4]?server.Token = @splat(null),
    reads: u32 = 0,
    clunks: u32 = 0,
    forgets: u32 = 0,
    /// `sink` (7) takes writes: each `Twrite` counted; at most 1,000 bytes a call while
    /// `short`, none while `stuck`.
    writes: u32 = 0,
    short: bool = false,
    stuck: bool = false,
    sink: [large_bytes]u8 = undefined,

    const names = [_]struct { node: Node, name: []const u8 }{
        .{ .node = 1, .name = "a" },
        .{ .node = 2, .name = "large" },
        .{ .node = 3, .name = "dir" },
        .{ .node = 5, .name = "events" },
        .{ .node = 6, .name = "locked" },
        .{ .node = 7, .name = "sink" },
        .{ .node = 101, .name = "d" },
    };

    fn isDir(node: Node) bool {
        return node == 0 or node == 3 or (node >= 100 and node < 200);
    }

    fn qid(node: Node) p.Qid {
        return .{ .type = if (isDir(node)) p.qid_type.dir else p.qid_type.file, .version = 7, .path = node };
    }

    fn length(node: Node) u64 {
        return switch (node) {
            1 => 5,
            2 => large_bytes,
            200 => 4,
            else => 0,
        };
    }

    fn child(node: Node, name: []const u8) ?Node {
        if (node == 0) {
            for (names) |n| if (std.mem.eql(u8, n.name, name)) return n.node;
            return null;
        }
        if (node == 3) return if (std.mem.eql(u8, name, "b")) 4 else null;
        if (node >= 100 and node < 120) {
            if (std.mem.eql(u8, name, "d")) return node + 1;
            if (node == 118 and std.mem.eql(u8, name, "f")) return 200;
        }
        return null;
    }

    pub fn attach(_: *Tree, _: []const u8, _: server.Peer, _: server.Token) server.Answer(server.Attached(Node)) {
        return .{ .done = .{ .node = 0, .qid = qid(0) } };
    }

    pub fn walk(_: *Tree, _: Node, from: Node, path: []const []const u8, qids: *[p.max_walk_names]p.Qid, _: server.Token) server.Answer(server.Walked(Node)) {
        var at = from;
        for (path, 0..) |name, i| {
            const stopped: server.Answer(server.Walked(Node)) = .{ .done = .{ .count = @intCast(i), .node = at } };
            if (!isDir(at)) return if (i == 0) .{ .refused = .not_a_directory } else stopped;
            at = child(at, name) orelse return if (i == 0) .{ .refused = .no_such_file } else stopped;
            qids[i] = qid(at);
        }
        return .{ .done = .{ .count = @intCast(path.len), .node = at } };
    }

    pub fn stat(_: *Tree, node: Node, text: []u8, _: server.Token) server.Answer(p.Stat) {
        const name = "name";
        @memcpy(text[0..name.len], name);
        const plain = node & ~opened_bit;
        return .{ .done = .{ .type = 0, .dev = 0, .qid = qid(plain), .mode = 0o444, .atime = 0, .mtime = 0, .length = length(plain), .name = text[0..name.len], .uid = "", .gid = "", .muid = "" } };
    }

    pub fn open(_: *Tree, node: Node, _: u8, _: server.Token) server.Answer(server.Opened(Node)) {
        if (node == 6) return .{ .refused = .locked };
        return .{ .done = .{ .node = node | opened_bit, .qid = qid(node), .iounit = 0 } };
    }

    pub fn create(_: *Tree, _: Node, _: []const u8, _: u32, _: u8, _: server.Token) server.Answer(server.Opened(Node)) {
        return .{ .refused = .read_only };
    }

    pub fn read(self: *Tree, opened: Node, offset: u64, into: []u8, token: server.Token) server.Answer(u32) {
        self.reads += 1;
        const node = opened & ~opened_bit;
        if (self.wait or node == 5) {
            for (&self.waiting) |*w| if (w.* == null) {
                w.* = token;
                break;
            };
            return .pending;
        }
        if (node == 0) return .{ .done = rootEntries(offset, into) };
        const size = length(node);
        if (offset >= size) return .{ .done = 0 };
        const n: usize = @intCast(@min(into.len, size - offset));
        for (into[0..n], 0..) |*b, i| b.* = switch (node) {
            1 => "hello"[@intCast(offset + i)],
            200 => "deep"[@intCast(offset + i)],
            else => largeByte(offset + i),
        };
        return .{ .done = @intCast(n) };
    }

    /// The root's entries from `offset`, which is where an earlier read stopped: whole
    /// entries, as many as fit.
    fn rootEntries(offset: u64, into: []u8) u32 {
        var at: u64 = 0;
        var put: usize = 0;
        for (names) |n| {
            var scratch: [128]u8 = undefined;
            const entry = codec.encodeStat(&scratch, .{ .type = 0, .dev = 0, .qid = qid(n.node), .mode = 0o444, .atime = 0, .mtime = 0, .length = length(n.node), .name = n.name, .uid = "", .gid = "", .muid = "" }) catch unreachable;
            defer at += entry.len;
            if (at < offset) continue;
            if (entry.len > into.len - put) break;
            @memcpy(into[put..][0..entry.len], entry);
            put += entry.len;
        }
        return @intCast(put);
    }

    pub fn write(self: *Tree, opened: Node, offset: u64, bytes: []const u8, _: server.Token) server.Answer(u32) {
        if (opened & ~opened_bit != 7) return .{ .refused = .read_only };
        self.writes += 1;
        const n: usize = if (self.stuck) 0 else if (self.short) @min(bytes.len, 1000) else bytes.len;
        if (offset + n > self.sink.len) return .{ .refused = .out_of_memory };
        const at: usize = @intCast(offset);
        @memcpy(self.sink[at..][0..n], bytes[0..n]);
        return .{ .done = @intCast(n) };
    }

    pub fn remove(_: *Tree, _: Node, _: server.Token) server.Answer(void) {
        return .{ .refused = .read_only };
    }

    pub fn wstat(_: *Tree, _: Node, _: p.Stat, _: server.Token) server.Answer(void) {
        return .{ .refused = .read_only };
    }

    pub fn clunk(self: *Tree, _: Node) void {
        self.clunks += 1;
    }

    pub fn forget(self: *Tree, token: server.Token) void {
        self.forgets += 1;
        for (&self.waiting) |*w| if (w.*) |t| {
            if (t.slot == token.slot and t.generation == token.generation) w.* = null;
        };
    }

    pub fn pairing(self: *Tree, _: Uid) server.Pairing {
        return .{
            .server = .from(0x1111_2222_3333_4444),
            .shown = self.shown,
            .session = self.kept,
            .now = .from(1_000_000_000),
            .random = @splat(0x5A),
        };
    }

    pub fn judged(self: *Tree, j: server.Judged) bool {
        const shown = if (self.shown) |*s| s else return false;
        if (!j.applyTo(shown)) return false;
        self.kept = j.session.?.*;
        return true;
    }
};

const far_pending = 4;
const TestServer = server.Server(Tree, .{ .fids = 8, .pending = far_pending });
const TestClient = Client(.{ .files = 3, .requests = 4 });

/// A test's connection: the client, the far end and its tree, and the buffers each end's
/// caller keeps. Every message the client sends goes to the server; every reply comes
/// back to the client, and what the client reports is kept in `events`.
const Rig = struct {
    tree: Tree = .{},
    far: TestServer = .init(big),
    client: TestClient = .init(big),
    /// The client's one buffer to send from.
    out: [big]u8 = undefined,
    /// The server's buffers: one a request it may hold, and one more.
    in: [far_pending + 1][big]u8 = undefined,
    reply: [far_pending + 1][big]u8 = undefined,
    holder: [far_pending + 1]?server.Token = @splat(null),
    events: [16]Event = undefined,
    count: usize = 0,
    sent: u32 = 0,
    dropped: bool = false,

    fn make() !*Rig {
        const rig = try testing.allocator.create(Rig);
        rig.* = .{};
        try rig.attach();
        return rig;
    }

    fn destroy(self: *Rig) void {
        testing.allocator.destroy(self);
    }

    /// The opening by hand, from the codec and pairing: version, a pairing by the code
    /// shown, the root attached as `root_fid`, the auth fid clunked.
    fn attach(self: *Rig) !void {
        const uname = "5555666677778888";
        const uid: Uid = .from(0x5555_6666_7777_8888);
        _ = try self.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
        self.tree.shown = cpace.Shown.issue(123_456, .from(1_000_000_000));
        _ = try self.ask(1, .{ .tauth = .{ .afid = 99, .uname = uname, .aname = "" } });
        const challenge = (try self.ask(2, .{ .tread = .{ .fid = 99, .offset = 0, .count = 100 } })).rread.data;
        const pair = try cpace.pair("123456", try cpace.Challenge.decode(challenge[0..cpace.challenge_bytes]), uid, @splat(0x22));
        var response: [cpace.response_bytes]u8 = undefined;
        pair.response.encode(&response);
        _ = (try self.ask(3, .{ .twrite = .{ .fid = 99, .offset = 0, .data = &response } })).rwrite;
        _ = (try self.ask(4, .{ .tattach = .{ .fid = root_fid, .afid = 99, .uname = uname, .aname = "" } })).rattach;
        _ = (try self.ask(5, .{ .tclunk = .{ .fid = 99 } })).rclunk;
    }

    fn ask(self: *Rig, tag: u16, message: p.Message) !p.Message {
        const bytes = try codec.encode(&self.in[0], big, tag, message);
        return (try codec.decode(self.far.answer(&self.tree, bytes, &self.reply[0]).reply, big)).message;
    }

    fn submit(self: *Rig, request: Request) !Token {
        const submitted = self.client.submit(request);
        try testing.expect(submitted == .token);
        return submitted.token;
    }

    fn refused(self: *Rig, request: Request, refusal: Refusal) !void {
        try testing.expectEqual(Submit{ .refused = refusal }, self.client.submit(request));
    }

    /// The client's next message, sent; null when it has none.
    fn sendOne(self: *Rig) ?[]u8 {
        switch (self.client.send(&self.out)) {
            .idle, .ended => return null,
            .message => |m| {
                self.sent += 1;
                return m.head;
            },
        }
    }

    /// A message of the client's reaches the far end, and its reply, if it has one yet,
    /// the client.
    fn deliver(self: *Rig, bytes: []const u8) void {
        const i = for (self.holder, 0..) |h, i| {
            if (h == null) break i;
        } else unreachable; // the server holds at most far_pending
        @memcpy(self.in[i][0..bytes.len], bytes);
        switch (self.far.answer(&self.tree, self.in[i][0..bytes.len], &self.reply[i])) {
            .reply => |r| self.take(self.client.receive(r)),
            .pending => |t| self.holder[i] = t,
            .drop => {
                self.dropped = true;
                self.client.closed();
            },
        }
    }

    /// Messages go back and forth until the client has none to send.
    fn run(self: *Rig) void {
        while (self.sendOne()) |bytes| self.deliver(bytes);
    }

    /// The far end's host finishes the read it holds as `waiting[which]` with `bytes`.
    fn finishRead(self: *Rig, which: usize, bytes: []const u8) void {
        const token = self.tree.waiting[which].?;
        self.tree.waiting[which] = null;
        const i = for (self.holder, 0..) |h, i| {
            if (h) |t| if (t.slot == token.slot and t.generation == token.generation) break i;
        } else unreachable;
        self.holder[i] = null;
        @memcpy(self.reply[i][p.rread_header_bytes..][0..bytes.len], bytes);
        if (self.far.complete(&self.tree, token, .{ .read = @intCast(bytes.len) }, &self.reply[i])) |r| self.take(self.client.receive(r));
    }

    /// The server forgot what it held (a flush, a clunk): its buffers are free again.
    fn settle(self: *Rig) void {
        for (&self.holder) |*h| if (h.*) |t| {
            const still = for (self.tree.waiting) |w| {
                if (w) |x| if (x.slot == t.slot and x.generation == t.generation) break true;
            } else false;
            if (!still) h.* = null;
        };
    }

    fn take(self: *Rig, event: Event) void {
        if (event == .none) return;
        self.events[self.count] = event;
        self.count += 1;
    }

    /// The one result reported since the last look, which is `token`'s.
    fn done(self: *Rig, token: Token) !Done {
        try testing.expectEqual(@as(usize, 1), self.count);
        self.count = 0;
        try testing.expectEqual(token, self.events[0].done.token);
        return self.events[0].done.done;
    }

    fn quiet(self: *Rig) !void {
        try testing.expectEqual(@as(usize, 0), self.count);
    }

    fn open(self: *Rig, path: []const u8) !Opened {
        const token = try self.submit(.{ .open = .{ .path = path, .access = .read } });
        self.run();
        return (try self.done(token)).opened;
    }

    /// A reply made by hand reaches the client.
    fn forge(self: *Rig, tag: u16, message: p.Message) !Event {
        var bytes: [256]u8 = undefined;
        return self.client.receive(try codec.encode(&bytes, big, tag, message));
    }
};

test "a file is opened as one request, read to its end, stated and closed" {
    const rig = try Rig.make();
    defer rig.destroy();
    const opened = try rig.open("a");
    try testing.expectEqual(@as(u64, 5), opened.bytes);
    try testing.expectEqual(@as(u32, 7), opened.version);
    try testing.expectEqual(@as(u64, 1), opened.path);
    try testing.expect(!opened.directory);
    try testing.expectEqual(@as(u32, 3), rig.sent); // a walk, an open, a stat

    var into: [16]u8 = undefined;
    const read = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 1, .into = &into } });
    rig.run();
    try testing.expectEqual(@as(u32, 4), (try rig.done(read)).read);
    try testing.expectEqualStrings("ello", into[0..4]);

    const stat = try rig.submit(.{ .stat = opened.file });
    rig.run();
    const st = (try rig.done(stat)).stat;
    try testing.expectEqual(@as(u64, 5), st.length);
    try testing.expectEqualStrings("name", st.name);

    const close = try rig.submit(.{ .close = opened.file });
    rig.run();
    try testing.expect((try rig.done(close)) == .ok);
    try testing.expectEqual(@as(u32, 1), rig.tree.clunks);
    // the file is stale, and its entry is another's to take
    try rig.refused(.{ .stat = opened.file }, .unknown_fid);
    const again = try rig.open("a");
    try testing.expectEqual(opened.file.index, again.file.index);
    try testing.expect(again.file.generation != opened.file.generation);
}

test "a read is asked on across messages until its buffer is full or the file ends" {
    const rig = try Rig.make();
    defer rig.destroy();
    const opened = try rig.open("large");
    try testing.expectEqual(@as(u64, large_bytes), opened.bytes);
    const into = try testing.allocator.alloc(u8, large_bytes + 100);
    defer testing.allocator.free(into);

    // more than the file holds: every message's worth, then the empty reply that ends it
    rig.tree.reads = 0;
    const whole = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 0, .into = into } });
    rig.run();
    try testing.expectEqual(@as(u32, large_bytes), (try rig.done(whole)).read);
    for (into[0..large_bytes], 0..) |b, i| if (b != largeByte(i)) return error.TestUnexpectedResult;
    try testing.expectEqual(@as(u32, 4), rig.tree.reads); // 65,525 three times is past the end, and one more to see it

    // exactly a buffer's worth: full, with no read after
    rig.tree.reads = 0;
    const part = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 1000, .into = into[0..100_000] } });
    rig.run();
    try testing.expectEqual(@as(u32, 100_000), (try rig.done(part)).read);
    try testing.expectEqual(largeByte(1000), into[0]);
    try testing.expectEqual(largeByte(100_999), into[99_999]);
    try testing.expectEqual(@as(u32, 2), rig.tree.reads);

    // taken once: one reply, however much the buffer lacks
    rig.tree.reads = 0;
    const once = try rig.submit(.{ .read_once = .{ .file = opened.file, .offset = 0, .into = into } });
    rig.run();
    try testing.expectEqual(header.maxRead(big), (try rig.done(once)).read);
    try testing.expectEqual(@as(u32, 1), rig.tree.reads);
}

test "a directory is read a message at a time, in whole entries, held to its offsets" {
    const rig = try Rig.make();
    defer rig.destroy();
    const root = try rig.open("");
    try testing.expect(root.directory);
    var into: [130]u8 = undefined; // two entries, not three
    var offset: u64 = 0;
    var seen: usize = 0;
    while (true) {
        rig.tree.reads = 0;
        const token = try rig.submit(.{ .read = .{ .file = root.file, .offset = offset, .into = &into } });
        rig.run();
        const n = (try rig.done(token)).read;
        try testing.expectEqual(@as(u32, 1), rig.tree.reads); // never asked on
        if (n == 0) break;
        var at: usize = 0;
        while (at < n) {
            const entry = try codec.decodeStat(into[at..n]);
            try testing.expectEqualStrings(Tree.names[seen].name, entry.stat.name);
            seen += 1;
            at += entry.len;
        }
        offset += n;
    }
    try testing.expectEqual(Tree.names.len, seen);
    // an offset that is neither the beginning nor where the last read stopped
    try rig.refused(.{ .read = .{ .file = root.file, .offset = 3, .into = &into } }, .malformed);
    // one read of a directory at a time
    rig.tree.wait = true;
    const first = try rig.submit(.{ .read = .{ .file = root.file, .offset = 0, .into = &into } });
    try rig.refused(.{ .read = .{ .file = root.file, .offset = 0, .into = &into } }, .busy);
    rig.run();
    // given up, the directory is read again from its beginning
    rig.client.forget(first);
    rig.run();
    rig.settle();
    rig.tree.wait = false;
    try rig.refused(.{ .read = .{ .file = root.file, .offset = offset, .into = &into } }, .malformed);
    const again = try rig.submit(.{ .read = .{ .file = root.file, .offset = 0, .into = &into } });
    rig.run();
    try testing.expect((try rig.done(again)).read > 0);
}

test "a path deeper than one walk; a refusal part way clunks the fid before it is reported" {
    const rig = try Rig.make();
    defer rig.destroy();
    const deep = eighteen ++ "f"; // nineteen names: two walks
    const opened = try rig.open(deep);
    try testing.expectEqual(@as(u64, 200), opened.path);
    try testing.expectEqual(@as(u64, 4), opened.bytes);
    try testing.expectEqual(@as(u32, 4), rig.sent); // two walks, an open, a stat
    // the second walk moved the fid in place: the far end's host was told of the node left
    try testing.expectEqual(@as(u32, 1), rig.tree.clunks);
    rig.tree.clunks = 0;

    // refused at the first walk: the server holds no fid, and none is clunked
    const none = try rig.submit(.{ .open = .{ .path = "nope", .access = .read } });
    rig.run();
    try testing.expectEqual(Done{ .refused = .no_such_file }, try rig.done(none));
    try testing.expectEqual(@as(u32, 0), rig.tree.clunks);
    // stopped within the first walk: the same
    const part = try rig.submit(.{ .open = .{ .path = "dir/nope", .access = .read } });
    rig.run();
    try testing.expectEqual(Done{ .refused = .no_such_file }, try rig.done(part));
    try testing.expectEqual(@as(u32, 0), rig.tree.clunks);
    // stopped in the second walk: the fid the first made is clunked first
    const second = try rig.submit(.{ .open = .{ .path = eighteen ++ "nope", .access = .read } });
    rig.run();
    try testing.expectEqual(Done{ .refused = .no_such_file }, try rig.done(second));
    try testing.expectEqual(@as(u32, 1), rig.tree.clunks);
    // refused at its open: clunked, then reported
    const locked = try rig.submit(.{ .open = .{ .path = "locked", .access = .read } });
    rig.run();
    try testing.expectEqual(Done{ .refused = .locked }, try rig.done(locked));
    try testing.expectEqual(@as(u32, 2), rig.tree.clunks);
    // no entry was lost: the table of three still holds two more
    _ = try rig.open("a");
    _ = try rig.open("dir/b");
    try testing.expectEqual(Submit{ .full = .files }, rig.client.submit(.{ .open = .{ .path = "a", .access = .read } }));
}

test "a path that is no path, and what is asked of a file not held, are refused before anything is sent" {
    const rig = try Rig.make();
    defer rig.destroy();
    for ([_][]const u8{ "/a", "a/", "a//b", ".", "a/./b", "..", "a/../b", "a\x00b", "a\xffb" }) |path|
        try rig.refused(.{ .open = .{ .path = path, .access = .read } }, .malformed);
    // a name past what a drive holds, and a path past the one cap, though each would fit a
    // message: the rule is files.op.wellFormed's, the same on a drive and on a device
    const name: [op.name_bytes + 1]u8 = @splat('x');
    try rig.refused(.{ .open = .{ .path = &name, .access = .read } }, .malformed);
    var path: [op.path_bytes + 1]u8 = undefined;
    for (&path, 0..) |*c, i| c.* = if (i % 5 == 4 and i != path.len - 1) '/' else 'a';
    try rig.refused(.{ .open = .{ .path = &path, .access = .read } }, .malformed);
    try testing.expect(pathOk(path[0..op.path_bytes]));
    try testing.expect(pathOk(name[0..op.name_bytes]));

    var into: [8]u8 = undefined;
    const stale: File = .{ .index = 0, .generation = 9 };
    try rig.refused(.{ .read = .{ .file = stale, .offset = 0, .into = &into } }, .unknown_fid);
    try rig.refused(.{ .close = .{ .index = 99, .generation = 0 } }, .unknown_fid);
    const opened = try rig.open("a");
    try rig.refused(.{ .read = .{ .file = opened.file, .offset = 0, .into = into[0..0] } }, .malformed);
    const token = try rig.submit(.{ .open = .{ .path = "a", .access = .write } });
    rig.run();
    const written = (try rig.done(token)).opened;
    try rig.refused(.{ .read = .{ .file = written.file, .offset = 0, .into = &into } }, .not_open);
    try testing.expectEqual(@as(?[]u8, null), rig.sendOne());
}

test "several requests outstanding are answered in any order; a full table is said, with nothing changed" {
    const rig = try Rig.make();
    defer rig.destroy();
    const opened = try rig.open("a");
    rig.tree.wait = true;
    var into: [3][8]u8 = undefined;
    var tokens: [3]Token = undefined;
    for (&tokens, 0..) |*t, i| t.* = try rig.submit(.{ .read_once = .{ .file = opened.file, .offset = i, .into = &into[i] } });
    const fourth = try rig.submit(.{ .stat = opened.file });
    try testing.expectEqual(Submit{ .full = .requests }, rig.client.submit(.{ .stat = opened.file }));
    rig.run();
    try testing.expect((try rig.done(fourth)) == .stat);
    // the last asked is answered first
    rig.finishRead(2, "two");
    try testing.expectEqual(@as(u32, 3), (try rig.done(tokens[2])).read);
    try testing.expectEqualStrings("two", into[2][0..3]);
    rig.finishRead(0, "zero");
    try testing.expectEqual(@as(u32, 4), (try rig.done(tokens[0])).read);
    rig.finishRead(1, "");
    try testing.expectEqual(@as(u32, 0), (try rig.done(tokens[1])).read);
}

test "a request given up: never sent, flushed, answered before its flush, and answered across it" {
    const rig = try Rig.make();
    defer rig.destroy();
    const opened = try rig.open("a");
    rig.tree.wait = true;
    var into: [8]u8 = @splat('.');

    // not yet sent: its slot is free at once and nothing goes out
    const unsent = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 0, .into = &into } });
    rig.client.forget(unsent);
    try testing.expectEqual(@as(?[]u8, null), rig.sendOne());

    // its reply awaited: flushed, and the far end forgets it
    const flushed = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 0, .into = &into } });
    rig.run();
    rig.client.forget(flushed);
    rig.client.forget(flushed); // given up once; a second forget does nothing
    rig.run();
    rig.settle();
    try testing.expectEqual(@as(u32, 1), rig.tree.forgets);

    // answered before its flush is sent: there is nothing to flush
    const early = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 0, .into = &into } });
    rig.run();
    rig.client.forget(early);
    rig.finishRead(0, "late");
    try testing.expectEqual(@as(?[]u8, null), rig.sendOne());

    // answered after its flush is sent and before the flush is: dropped, and the slot
    // held until the flush's answer
    const crossed = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 0, .into = &into } });
    rig.run();
    rig.client.forget(crossed);
    var flush: [16]u8 = undefined;
    const sent = rig.sendOne().?;
    @memcpy(flush[0..sent.len], sent);
    rig.finishRead(0, "late");
    for (0..3) |_| _ = try rig.submit(.{ .stat = opened.file });
    try testing.expectEqual(Submit{ .full = .requests }, rig.client.submit(.{ .stat = opened.file }));
    rig.deliver(flush[0..sent.len]);
    rig.run();
    try testing.expectEqual(@as(usize, 3), rig.count); // the three stats, and nothing of the read
    rig.count = 0;
    _ = try rig.submit(.{ .stat = opened.file });

    // nothing given up was reported, and no buffer it lent was written
    try testing.expectEqualStrings("........", &into);
}

test "an open given up is clunked by the machine; a file closed gives up what is outstanding on it" {
    const rig = try Rig.make();
    defer rig.destroy();
    // given up before anything is sent: nothing goes out
    const unsent = try rig.submit(.{ .open = .{ .path = "a", .access = .read } });
    rig.client.forget(unsent);
    try testing.expectEqual(@as(?[]u8, null), rig.sendOne());
    // given up with its walk on the wire: it runs on to a clunk and reports nothing
    const walking = try rig.submit(.{ .open = .{ .path = "a", .access = .read } });
    const walk = rig.sendOne().?;
    rig.client.forget(walking);
    rig.deliver(walk);
    rig.run();
    try rig.quiet();
    try testing.expectEqual(@as(u32, 1), rig.tree.clunks);

    // a read of `events` waits for ever; the file's close flushes it
    const events = try rig.open("events");
    var into: [8]u8 = @splat('.');
    _ = try rig.submit(.{ .read_once = .{ .file = events.file, .offset = 0, .into = &into } });
    rig.run();
    const close = try rig.submit(.{ .close = events.file });
    rig.run();
    rig.settle();
    try testing.expect((try rig.done(close)) == .ok);
    try testing.expectEqualStrings("........", &into);
    // every slot and every entry is free again
    var files: [3]File = undefined;
    for (&files) |*f| f.* = (try rig.open("a")).file;
    for (0..4) |_| _ = try rig.submit(.{ .stat = files[0] });
}

test "a late request is flushed and the session kept; late again, unanswered, it ends the session" {
    const rig = try Rig.make();
    defer rig.destroy();
    const opened = try rig.open("a");
    rig.tree.wait = true;
    var into: [8]u8 = @splat('.');

    // late once: flushed, the session goes on, and the slot is free when the flush is answered
    const once = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 0, .into = &into } });
    rig.run();
    try testing.expectEqual(@as(?End, null), rig.client.late(once));
    rig.run();
    rig.settle();
    try testing.expectEqual(@as(u32, 1), rig.tree.forgets);
    try testing.expectEqual(@as(?End, null), rig.client.late(once)); // its slot is free: stale
    try rig.quiet();
    try testing.expectEqualStrings("........", &into);
    rig.tree.wait = false;
    var again: [8]u8 = undefined;
    const read = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 0, .into = &again } });
    rig.run();
    try testing.expectEqual(@as(u32, 5), (try rig.done(read)).read);

    // late, and its flush never sent on: late again, the far end has answered neither
    rig.tree.wait = true;
    const twice = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 0, .into = &into } });
    rig.run();
    try testing.expectEqual(@as(?End, null), rig.client.late(twice));
    _ = rig.sendOne().?; // the flush goes out, and is never answered
    try testing.expectEqual(@as(?End, .late), rig.client.late(twice));
    try testing.expectEqual(Submit{ .ended = .late }, rig.client.submit(.{ .stat = opened.file }));
    try testing.expect(rig.client.send(&rig.out) == .ended);
    try testing.expectEqual(Event{ .ended = .late }, try rig.forge(0, .rclunk));
    rig.client.closed(); // the first end stands
    try testing.expectEqual(@as(?End, .late), rig.client.late(twice));

    // a new session makes the old one's files and tokens stale
    rig.client.restart(big);
    try rig.refused(.{ .stat = opened.file }, .unknown_fid);
    try testing.expectEqual(@as(?End, null), rig.client.late(twice));
    rig.client.forget(twice);
    try testing.expect(rig.client.submit(.{ .open = .{ .path = "a", .access = .read } }) == .token);
}

test "an open found late runs on to its clunk, reports nothing, and keeps the session" {
    const rig = try Rig.make();
    defer rig.destroy();
    const token = try rig.submit(.{ .open = .{ .path = "a", .access = .read } });
    const walk = rig.sendOne().?;
    try testing.expectEqual(@as(?End, null), rig.client.late(token));
    rig.deliver(walk);
    rig.run();
    try rig.quiet();
    try testing.expectEqual(@as(u32, 1), rig.tree.clunks);
    _ = try rig.open("a"); // the session goes on, and the entry was freed
}

test "what ends a session: bytes that are no message, a request, another type, more than asked, an unknown tag, a short buffer, the socket" {
    const Case = enum { junk, request, other_type, too_much, too_many_qids, unknown_tag, not_sent, flush_unasked, short_buffer, closed };
    for (std.enums.values(Case)) |case| {
        const rig = try Rig.make();
        defer rig.destroy();
        const opened = try rig.open("a");
        var into: [4]u8 = undefined;
        const read = try rig.submit(.{ .read = .{ .file = opened.file, .offset = 0, .into = &into } });
        if (case != .not_sent and case != .short_buffer) _ = rig.sendOne().?;
        const end: End = switch (case) {
            .junk => rig.client.receive(&.{ 9, 0, 0, 0, 106, 0, 0, 0, 0 }).ended,
            .request => (try rig.forge(read.slot, .{ .tclunk = .{ .fid = 1 } })).ended,
            .other_type => (try rig.forge(read.slot, .{ .rwrite = .{ .count = 1 } })).ended,
            .too_much => (try rig.forge(read.slot, .{ .rread = .{ .data = "five!" } })).ended,
            .too_many_qids => walk: {
                const open = try rig.submit(.{ .open = .{ .path = "a", .access = .read } });
                _ = rig.sendOne().?;
                const two: [2]p.Qid = @splat(Tree.qid(1));
                break :walk (try rig.forge(open.slot, .{ .rwalk = try p.Rwalk.init(&two) })).ended;
            },
            .unknown_tag => (try rig.forge(3, .rclunk)).ended,
            .not_sent => (try rig.forge(read.slot, .{ .rread = .{ .data = "" } })).ended,
            .flush_unasked => (try rig.forge(4 + read.slot, .rflush)).ended,
            .short_buffer => rig.client.send(rig.out[0..8]).ended,
            .closed => closed: {
                rig.client.closed();
                break :closed rig.client.submit(.{ .stat = opened.file }).ended;
            },
        };
        const expected: End = switch (case) {
            .junk, .request, .other_type, .too_much, .too_many_qids => .malformed,
            .unknown_tag, .not_sent, .flush_unasked => .unknown_tag,
            .short_buffer => .short_buffer,
            .closed => .closed,
        };
        try testing.expectEqual(expected, end);
        try testing.expectEqual(Submit{ .ended = expected }, rig.client.submit(.{ .stat = opened.file }));
    }
}

test "a refusal in a word this build does not know is reported as none, and the session goes on" {
    const rig = try Rig.make();
    defer rig.destroy();
    const opened = try rig.open("a");
    const stat = try rig.submit(.{ .stat = opened.file });
    _ = rig.sendOne().?;
    const event = try rig.forge(stat.slot, .{ .rerror = .{ .ename = "a newer device's word" } });
    try testing.expectEqual(Done{ .refused = null }, event.done.done);
    _ = try rig.open("a");
}

test "the seal's room is kept before and after each message" {
    const Sealed = Client(.{ .files = 1, .requests = 1, .prefix = 5, .suffix = 16 });
    var client: Sealed = .init(big);
    try testing.expectEqual(@as(usize, big + 21), Sealed.outBytes(big));
    var out: [64]u8 = undefined;
    _ = client.submit(.{ .open = .{ .path = "a", .access = .read } });
    const head = client.send(&out).message.head;
    try testing.expectEqual(@intFromPtr(&out[5]), @intFromPtr(head.ptr));
    try testing.expect(head.len <= out.len - 21);
    try testing.expect((try codec.decode(head, big)).message == .twalk);
}

test "a write in one message, and one longer than a message sent as Twrites one after another" {
    const rig = try Rig.make();
    defer rig.destroy();
    const token = try rig.submit(.{ .open = .{ .path = "sink", .access = .write } });
    rig.run();
    const sink = (try rig.done(token)).opened.file;

    rig.tree.writes = 0;
    const line = "played 579f0bfa60dbc068 0123456789abcdef file 7 a/b.wav\n";
    const small = try rig.submit(.{ .write = .{ .file = sink, .offset = 0, .bytes = line } });
    rig.run();
    try testing.expectEqual(Done{ .wrote = line.len }, try rig.done(small));
    try testing.expectEqual(@as(u32, 1), rig.tree.writes);
    try testing.expectEqualStrings(line, rig.tree.sink[0..line.len]);

    const bytes = try testing.allocator.alloc(u8, large_bytes);
    defer testing.allocator.free(bytes);
    for (bytes, 0..) |*b, i| b.* = largeByte(i);
    rig.tree.writes = 0;
    const long = try rig.submit(.{ .write = .{ .file = sink, .offset = 0, .bytes = bytes } });
    rig.run();
    try testing.expectEqual(Done{ .wrote = large_bytes }, try rig.done(long));
    // 150,000 bytes at 65,513 a message: three, one after another
    try testing.expectEqual(@as(u32, 3), rig.tree.writes);
    try testing.expectEqualSlices(u8, bytes, &rig.tree.sink);
}

test "a short count is asked on; a far end that takes none ends the write with what it took" {
    const rig = try Rig.make();
    defer rig.destroy();
    const token = try rig.submit(.{ .open = .{ .path = "sink", .access = .read_write } });
    rig.run();
    const sink = (try rig.done(token)).opened.file;
    var bytes: [5000]u8 = undefined;
    for (&bytes, 0..) |*b, i| b.* = @truncate(i);

    rig.tree.short = true;
    rig.tree.writes = 0;
    const short = try rig.submit(.{ .write = .{ .file = sink, .offset = 100, .bytes = &bytes } });
    rig.run();
    try testing.expectEqual(Done{ .wrote = 5000 }, try rig.done(short));
    try testing.expectEqual(@as(u32, 5), rig.tree.writes);
    try testing.expectEqualSlices(u8, &bytes, rig.tree.sink[100..][0..5000]);

    rig.tree.stuck = true;
    rig.tree.writes = 0;
    const stuck = try rig.submit(.{ .write = .{ .file = sink, .offset = 0, .bytes = &bytes } });
    rig.run();
    try testing.expectEqual(Done{ .wrote = 0 }, try rig.done(stuck));
    try testing.expectEqual(@as(u32, 1), rig.tree.writes);
}

test "a write refused by the far end, and one not asked of a file open for writing" {
    const rig = try Rig.make();
    defer rig.destroy();
    const writable = try rig.submit(.{ .open = .{ .path = "a", .access = .write } });
    rig.run();
    const a = (try rig.done(writable)).opened.file;
    const refused = try rig.submit(.{ .write = .{ .file = a, .offset = 0, .bytes = "x" } });
    rig.run();
    try testing.expectEqual(Done{ .refused = .read_only }, try rig.done(refused));
    // the session goes on
    const reading = try rig.open("a");
    try rig.refused(.{ .write = .{ .file = reading.file, .offset = 0, .bytes = "x" } }, .not_open);
    try rig.refused(.{ .write = .{ .file = a, .offset = 0, .bytes = "" } }, .malformed);
    try rig.refused(.{ .write = .{ .file = .{ .index = 0, .generation = 99 }, .offset = 0, .bytes = "x" } }, .unknown_fid);
}

test "a write given up before it is sent is gone at once; a far end that says it took more than it was sent ends the session" {
    const rig = try Rig.make();
    defer rig.destroy();
    const token = try rig.submit(.{ .open = .{ .path = "sink", .access = .write } });
    rig.run();
    const sink = (try rig.done(token)).opened.file;

    const given_up = try rig.submit(.{ .write = .{ .file = sink, .offset = 0, .bytes = "abc" } });
    rig.client.forget(given_up);
    try testing.expectEqual(@as(?[]u8, null), rig.sendOne()); // not yet sent: gone at once

    const sent = try rig.submit(.{ .write = .{ .file = sink, .offset = 0, .bytes = "abc" } });
    _ = rig.sendOne().?;
    const event = try rig.forge(sent.slot, .{ .rwrite = .{ .count = 4 } });
    try testing.expectEqual(Event{ .ended = .malformed }, event);
}
