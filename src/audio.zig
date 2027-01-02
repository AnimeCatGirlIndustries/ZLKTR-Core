//! An audio file read before any decoding: where its audio lies, what it is, and the JPEG
//! embedded in it. docs/spec/audio.md.
//!
//! This file is the map and nothing else.
//!
//!   header   `Header`, `parse`, `refusal`: the one choice among the containers
//!   pcm      a WAV's or an AIFF's samples as they lie: `Depth`, `Info`
//!   chunks   the walk over a RIFF or FORM file's chunks
//!   wav      a RIFF/WAVE file's header
//!   aiff     a FORM/AIFF or AIFF-C file's header
//!   flac     a FLAC's header, and the walk over its metadata blocks
//!   mp3      an MP3's header: its length and delay, from the encoder's tag or its frames counted
//!   tail     the tags behind an MP3's or a FLAC's audio, and so where that ends
//!   picture  the JPEG embedded in any of them, found as the file is read
//!   waveform the overview and a window of detail rows, made from the frames a chunk at a time,
//!            and a whole track's rows with their bands, in order
//!   bands    the sound split into a column's low, mid and high
//!   spectral where a sound lies between low and high, from transforms of it, as one byte
//!   pictures the whole track in 1,024 columns and in 96, each a peak and a spectral value
//!   convert  a file's frames at a player's rate, a chunk at a time through the resampler
//!   sample   a sample as a 24-bit word: the scale, and the one way a float becomes a word
//!   form     a track in a deck's page form as a file: where its parts lie, its mark, its words
//!   decoding a file's frames for a run of them, from a window of its bytes: unpacked or decoded in order
//!   converting a file converted to a deck's page form front to back, its waveform beside it
//!   form_tags the tags and the pictures a page-form file carries, written from its source's
//!   form_file a page-form file planned and written from its source, front to back
pub const header = @import("audio/header.zig");
pub const pcm = @import("audio/pcm.zig");
pub const chunks = @import("audio/chunks.zig");
pub const wav = @import("audio/wav.zig");
pub const aiff = @import("audio/aiff.zig");
pub const flac = @import("audio/flac.zig");
pub const mp3 = @import("audio/mp3.zig");
pub const tail = @import("audio/tail.zig");
pub const picture = @import("audio/picture.zig");
pub const waveform = @import("audio/waveform.zig");
pub const bands = @import("audio/bands.zig");
pub const spectral = @import("audio/spectral.zig");
pub const pictures = @import("audio/pictures.zig");
pub const convert = @import("audio/convert.zig");
pub const sample = @import("audio/sample.zig");
pub const form = @import("audio/form.zig");
pub const decoding = @import("audio/decoding.zig");
pub const converting = @import("audio/converting.zig");
pub const form_tags = @import("audio/form_tags.zig");
pub const form_file = @import("audio/form_file.zig");

pub const Header = header.Header;
pub const Error = header.Error;
pub const parse = header.parse;
pub const Start = header.Start;
pub const start = header.start;
pub const refusal = header.refusal;

test {
    _ = header;
    _ = pcm;
    _ = chunks;
    _ = wav;
    _ = aiff;
    _ = flac;
    _ = mp3;
    _ = picture;
    _ = waveform;
    _ = bands;
    _ = spectral;
    _ = pictures;
    _ = convert;
    _ = sample;
    _ = form;
    _ = decoding;
    _ = converting;
    _ = form_tags;
    _ = form_file;
}
