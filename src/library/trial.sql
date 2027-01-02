-- A trial library: docs/spec/schema.md, "The trial". Folders, files, what has changed since the
-- store was written, and which store is in use. It is made again, never carried over, when this
-- text changes, and its number with it.
PRAGMA application_id = 0x5A4C4B54;
PRAGMA user_version = 1000001;

-- One row.
CREATE TABLE library (
    id          INTEGER PRIMARY KEY CHECK (id = 1),
    uid         INTEGER NOT NULL,
    -- the files in use by their numbers, and what the store's must be; none until one is written
    store       INTEGER,
    store_bytes INTEGER,
    store_hash  INTEGER,            -- XxHash64, seed 0, of the whole file
    small       INTEGER,
    -- counted up where what was read is to be on the disk for certain
    turn        INTEGER NOT NULL DEFAULT 0,
    CHECK ((store IS NULL) = (store_bytes IS NULL) AND (store IS NULL) = (store_hash IS NULL))
);

-- A folder whose files are in the library. Number 0 is the drive that the library is on.
CREATE TABLE root (
    id     INTEGER PRIMARY KEY,
    uid    INTEGER NOT NULL UNIQUE,
    path   BLOB    NOT NULL UNIQUE, -- on the computer; empty for the drive
    name   TEXT    NOT NULL         -- what it is served under
);

-- What a scan asks of a file that it meets, in one row.
CREATE TABLE file (
    id         INTEGER PRIMARY KEY,
    root       INTEGER NOT NULL REFERENCES root (id),
    path       BLOB    NOT NULL,    -- docs/spec/store.md, "A path"
    file_bytes INTEGER NOT NULL,
    stamp      INTEGER NOT NULL,
    reader     INTEGER NOT NULL,    -- the number of what read its header and tags
    audio_key  INTEGER,
    track      INTEGER NOT NULL UNIQUE, -- its own track's uid
    UNIQUE (root, path)
);

-- A track that changed since the store in use was written: the track whole, as the store's row
-- is to be, or that it is gone.
CREATE TABLE pending (
    number          INTEGER PRIMARY KEY AUTOINCREMENT, -- never given twice
    track           INTEGER NOT NULL UNIQUE,
    gone            INTEGER NOT NULL CHECK (gone IN (0, 1)),
    root            INTEGER,
    path            BLOB,
    file_bytes      INTEGER,
    stamp           INTEGER,
    refusal         TEXT,
    audio_key       INTEGER,
    rate_hz         INTEGER,
    frames          INTEGER,
    skip            INTEGER,
    format          TEXT,
    bits            INTEGER,
    title           TEXT,
    artist          TEXT,
    album           TEXT,
    genre           TEXT,
    label           TEXT,
    remixer         TEXT,
    comment         TEXT,
    year            TEXT,
    key             TEXT,
    producer        TEXT,
    tempo_micro_bpm INTEGER,
    rating          INTEGER,
    small           INTEGER,
    whole           INTEGER,
    rows            INTEGER,
    CHECK (gone = (path IS NULL))
);

-- The changed tracks of one sound, which share their pictures.
CREATE INDEX pending_sound ON pending (audio_key);
