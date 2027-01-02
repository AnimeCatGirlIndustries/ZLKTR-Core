//! Targets and steps only. docs/development.md, "Builds and tests".
//!
//!   zig build test    the tests on this host
//!   zig build check   the library and its tests compiled for every target in `targets`
//!   zig build         both: a change that breaks the deck's build fails here
//!   zig build pictures   a PNG of each screen to zig-out/pictures, for looking at the design
const std = @import("std");

/// The image the deck's tests run in, by its digest: Alpine 3.21 for ARMv7 itself, not the
/// index that holds every processor, which Docker's own image store keeps for one processor only.
/// The checks on GitHub read this line (.github/workflows/ci.yml): one line, in this form.
/// zlktr-xz names the same image for its deck tests (its zbuild/container.zig).
const deck_image = "alpine@sha256:b85f3f905a8354927a036d3d08a3dfd2f88719431290c88d5ab15f14b299451a";

/// Every target the library must compile for, beyond the host. The deck's is first: 32-bit,
/// no 64-bit atomics, with its safety checks on.
const targets = [_]struct { name: []const u8, query: std.Target.Query, optimize: std.builtin.OptimizeMode }{
    .{ .name = "deck", .optimize = .ReleaseSafe, .query = .{
        .cpu_arch = .arm,
        .os_tag = .linux,
        .abi = .musleabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_a9 },
    } },
    .{ .name = "freestanding", .optimize = .ReleaseSmall, .query = .{
        .cpu_arch = .arm,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_a9 },
    } },
    .{ .name = "wasm", .optimize = .ReleaseSmall, .query = .{ .cpu_arch = .wasm32, .os_tag = .wasi } },
    .{ .name = "macos-arm64", .optimize = .Debug, .query = .{ .cpu_arch = .aarch64, .os_tag = .macos } },
    .{ .name = "macos-x86_64", .optimize = .Debug, .query = .{ .cpu_arch = .x86_64, .os_tag = .macos } },
    .{ .name = "linux-x86_64", .optimize = .Debug, .query = .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .musl } },
    .{ .name = "windows-x86_64", .optimize = .Debug, .query = .{ .cpu_arch = .x86_64, .os_tag = .windows } },
};

/// SQLite's options that change what SQL means or what a file holds: the same in every
/// program that opens a library (docs/spec/schema.md, The SQLite build).
pub const sqlite_shared_flags = [_][]const u8{
    "-DSQLITE_DQS=0",
    "-DSQLITE_LIKE_DOESNT_MATCH_BLOBS",
    "-DSQLITE_DEFAULT_FOREIGN_KEYS=1",
    "-DSQLITE_MAX_PAGE_SIZE=65536",
    "-D_FILE_OFFSET_BITS=64",
    // SQLite is tested by its authors as it is written; the compiler's checks for undefined
    // behaviour, which the safe builds turn on for C, are not part of that
    "-fno-sanitize=undefined",
    "-g0",
};

/// The options this repository's own tests build SQLite with: one thread, its memory one
/// buffer given at start, no WAL, no memory mapping, as the deck builds it. A program's own
/// options are its; only `sqlite_shared_flags` must be the same.
const sqlite_test_flags = [_][]const u8{
    "-DSQLITE_THREADSAFE=0",
    "-DSQLITE_ENABLE_MEMSYS5",
    "-DSQLITE_DEFAULT_MEMSTATUS=0",
    "-DSQLITE_TEMP_STORE=3",
    "-DSQLITE_OMIT_WAL",
    "-DSQLITE_MAX_MMAP_SIZE=0",
    "-DSQLITE_OMIT_LOAD_EXTENSION",
    "-DSQLITE_OMIT_SHARED_CACHE",
    "-DSQLITE_OMIT_DEPRECATED",
    "-DSQLITE_OMIT_AUTOINIT",
};

/// The library's database module over `core`, with SQLite compiled in.
fn libraryModule(b: *std.Build, core: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    const module = b.createModule(.{
        .root_source_file = b.path("src/library.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{.{ .name = "zlktr_core", .module = core }},
    });
    const flags = std.mem.concat(b.allocator, []const u8, &.{ &sqlite_shared_flags, &sqlite_test_flags }) catch @panic("out of memory");
    module.addCSourceFile(.{ .file = b.path("third_party/sqlite/sqlite3.c"), .flags = flags });
    return module;
}

/// The MP3 decoder's module over `core`, with minimp3 compiled in, freestanding: it takes
/// nothing of a C library but what the Zig compiler's runtime gives every target.
fn mp3Module(b: *std.Build, core: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    const module = b.createModule(.{
        .root_source_file = b.path("src/mp3.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "zlktr_core", .module = core }},
    });
    module.addIncludePath(b.path("third_party/minimp3/include"));
    module.addCSourceFile(.{ .file = b.path("third_party/minimp3/minimp3.c"), .flags = &.{ "-std=c99", "-ffreestanding", "-fno-sanitize=undefined" } });
    return module;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // What a consumer imports: `b.dependency("zlktr_core", .{}).module("zlktr_core")`.
    const core = b.addModule("zlktr_core", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    // The library's database, a module of its own because it links C. A consumer that builds
    // through this file takes `b.dependency("zlktr_core", ...).module("zlktr_library")`.
    const library = libraryModule(b, core, target, optimize);
    b.modules.put(b.graph.arena, "zlktr_library", library) catch @panic("out of memory");
    // The MP3 decoder, likewise: `b.dependency("zlktr_core", ...).module("zlktr_mp3")`.
    const mp3 = mp3Module(b, core, target, optimize);
    b.modules.put(b.graph.arena, "zlktr_mp3", mp3) catch @panic("out of memory");

    const test_step = b.step("test", "Run the tests on this host");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = core })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = library })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mp3 })).step);

    // A picture of each screen, by the reference painter, for the host's eyes alone.
    const pictures = b.createModule(.{
        .root_source_file = b.path("src/pictures.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "zlktr_core", .module = core }},
    });
    const pictures_exe = b.addExecutable(.{ .name = "pictures", .root_module = pictures });
    const draw_pictures = b.addRunArtifact(pictures_exe);
    const pictures_dir = draw_pictures.addOutputDirectoryArg("pictures");
    b.step("pictures", "Draw a picture of each screen to zig-out/pictures").dependOn(&b.addInstallDirectory(.{ .source_dir = pictures_dir, .install_dir = .prefix, .install_subdir = "pictures" }).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = pictures })).step);
    // no test reaches its `main`, which is compiled only for the program itself
    test_step.dependOn(&pictures_exe.step);

    const check = b.step("check", "Compile the library and its tests for every target");
    for (targets) |t| {
        const module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = b.resolveTargetQuery(t.query),
            .optimize = t.optimize,
        });
        const lib = b.addLibrary(.{ .name = b.fmt("zlktr_core-{s}", .{t.name}), .root_module = module });
        check.dependOn(&lib.step);
        // the MP3 decoder on every target, freestanding and WebAssembly among them
        const mp3_module = mp3Module(b, module, b.resolveTargetQuery(t.query), t.optimize);
        check.dependOn(&b.addLibrary(.{ .name = b.fmt("zlktr_mp3-{s}", .{t.name}), .root_module = mp3_module }).step);
        // a freestanding target has no test runner and no C library; everywhere else the
        // tests must compile, and the library's database with them
        if (t.query.os_tag != .freestanding) {
            check.dependOn(&b.addTest(.{ .root_module = module }).step);
            check.dependOn(&b.addTest(.{ .root_module = libraryModule(b, module, b.resolveTargetQuery(t.query), t.optimize) }).step);
            check.dependOn(&b.addTest(.{ .root_module = mp3_module }).step);
        }
    }

    const deck_tests = b.step("test-deck", "Run the tests in the deck's 32-bit build (pass -fqemu off the deck)");
    deck_tests.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = b.resolveTargetQuery(targets[0].query),
        .optimize = targets[0].optimize,
    }) })).step);

    // The deck's test binaries, installed to run where an ARMv7 machine is: on the unit, or
    // in a container (docs/development.md, "Builds and tests").
    const deck_bins = b.step("deck-tests", "Install the deck's 32-bit test binaries to zig-out/deck");
    // The same binaries run in an ARMv7 container, each in turn, the first failure ending it.
    // The image is named by its digest (Alpine 3.21), so a run meets the same bytes on every
    // machine and day; .github/workflows/ci.yml names the same one.
    const deck_run = b.addSystemCommand(&.{
        "sh",       "-euc",
        \\for t in "$@"; do
        \\    dir=$(cd "$(dirname "$t")" && pwd)
        \\    docker run --rm --platform linux/arm/v7 --volume "$dir:/t:ro" "$0" "/t/$(basename "$t")"
        \\done
        ,
        deck_image,
    });
    deck_run.has_side_effects = true;
    b.step("test-deck-container", "Run the deck's 32-bit tests in an ARMv7 container (Docker)").dependOn(&deck_run.step);
    const deck_target = b.resolveTargetQuery(targets[0].query);
    const deck_core = b.createModule(.{ .root_source_file = b.path("src/root.zig"), .target = deck_target, .optimize = targets[0].optimize });
    const deck_library = libraryModule(b, deck_core, deck_target, targets[0].optimize);
    const deck_mp3 = mp3Module(b, deck_core, deck_target, targets[0].optimize);
    for ([_]struct { name: []const u8, module: *std.Build.Module }{ .{ .name = "core-test", .module = deck_core }, .{ .name = "library-test", .module = deck_library }, .{ .name = "mp3-test", .module = deck_mp3 } }) |t| {
        const bin = b.addTest(.{ .name = t.name, .root_module = t.module });
        deck_bins.dependOn(&b.addInstallArtifact(bin, .{ .dest_dir = .{ .override = .{ .custom = "deck" } } }).step);
        deck_run.addArtifactArg(bin);
    }

    b.default_step.dependOn(test_step);
    b.default_step.dependOn(check);
}
