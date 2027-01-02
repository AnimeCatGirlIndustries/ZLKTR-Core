# AAC converted by a desktop

Status: Proposed.
Source: none yet.

A desktop would serve an AAC file in [the converted form](audio-form.md), as it does an MP3, so that a
player needs no decoder. Until then such a file is listed and refused. Of the reference library 3,478
tracks of 43,669 are AAC. Whether and when it comes is the owner's to say.

## Implements

None. Today's rule is spec:audio/files-that-play#unknown-format "begins as none of the four formats does".

## Interfaces

| Needed | |
|---|---|
| A decoder, on the desktop | the Mac's own, behind a type like the MP3 decoder's: begun with the file's configuration, and given a packet at a time. An AAC packet does not say where it begins or ends. A program without one serves the file as it is |
| The container read, in Core | the rate, the channels, the configuration, each packet's place, and the count of frames without the encoder's delay and padding: from an edit list, else from `iTunSMPB`. With neither the file is served as it is. The tables are some 600 KB for an hour and may lie at the file's end |
| The tags, in Core | its text, its picture and Serato's objects, carried as the other formats' are |
| An audio key | over the packets as they lie, and not over decoded samples. They may lie in several places, where a [key](audio-key.md) is over one region |

## Behaviour

- AAC-LC at first. HE-AAC, ALAC, protected files and those of one channel stay refused by name. HE-AAC may
  be told only by the packets, so the converter looks for it in the first of them, or it would serve such
  a file without its upper half.
- An AAC file on a drive stays refused: the player decodes none. A drive that a desktop prepares may hold
  the converted file instead, at 264,600 bytes a second: 79 MB for five minutes, against some 10.

## Limits and budgets

None yet.

## How it is checked

Not built. One generated file of 420 s was decoded by the Mac's own tools on an M1 in 0.4 s: every stated
frame came, and a click written at frame 200,000 was at frame 200,000 (2026-12-28).

## Open

| Open | Settled by |
|---|---|
| Whether and when | the owner |
| Where Serato's points lie against the decoded frames: an error there moves every cue | real files compared, before it is offered |
| The decoder fed a packet at a time, files of other encoders, and one that states no delay | the same |
| The system's decoder may change with an update, and give other samples. Whether the [mark](audio-form.md) says so | the converted form's next change |
