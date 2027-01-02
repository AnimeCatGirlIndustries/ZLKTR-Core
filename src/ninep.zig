//! 9P2000 between devices: the codec over whole messages. docs/spec/ninep.md; the rules
//! are docs/spec/wire.md's.
//!
//! This file is the map and nothing else.
//!
//!   protocol   9P2000's own numbers, and the shapes of its messages as views
//!   codec      a whole message to bytes and back
//!   header     a message's header apart from its payload; the negotiated message size
//!   pairing    what `Tauth`'s file carries: a challenge, a response under a code's key
//!   pairs      what a serving device keeps of pairing: the code shown, the keys kept, the view
//!   server     one connection of a server: fids, pending requests, pairing, a tree through Host
//!   client     one connection of a client: files, requests outstanding, a result a request
//!   opening    what makes a client's session: the version, who must answer, pairing or a resume, the attach
//!   reach      one outgoing connection's life: its deadline, why it ended, the next try
//!   tree       the places every device's tree is made of: their names, walks, stats and reads
//!   link       a connection as a value: a socket's bytes on one side, the machine in the middle
//!   seal       one whole message as a sealed record: ChaCha20-Poly1305, a count a direction
//!
//! No I/O, no allocation, no state between calls: fids, tags and deadlines are the
//! caller's, in tables of a capacity it fixes.
pub const protocol = @import("ninep/protocol.zig");
pub const codec = @import("ninep/codec.zig");
pub const header = @import("ninep/header.zig");
pub const pairing = @import("ninep/pairing.zig");
pub const pairs = @import("ninep/pairs.zig");
pub const server = @import("ninep/server.zig");
pub const client = @import("ninep/client.zig");
pub const opening = @import("ninep/opening.zig");
pub const reach = @import("ninep/reach.zig");
pub const tree = @import("ninep/tree.zig");
pub const link = @import("ninep/link.zig");
pub const seal = @import("ninep/seal.zig");

pub const Type = protocol.Type;
pub const Message = protocol.Message;
pub const Qid = protocol.Qid;
pub const Stat = protocol.Stat;
pub const decode = codec.decode;
pub const encode = codec.encode;

test {
    _ = protocol;
    _ = codec;
    _ = header;
    _ = pairing;
    _ = pairs;
    _ = server;
    _ = client;
    _ = opening;
    _ = reach;
    _ = tree;
    _ = link;
    _ = seal;
}
