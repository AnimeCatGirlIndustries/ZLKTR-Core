//! Targets and steps only. docs/design.md, Builds.
//!
//!   zig build test    the tests on this host
//!   zig build check   the library and its tests compiled for every target in `targets`
//!   zig build         both: a change that breaks the deck's build fails here
const std = @import("std");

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

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // What a consumer imports: `b.dependency("zlktr_core", .{}).module("zlktr_core")`.
    const core = b.addModule("zlktr_core", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run the tests on this host");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = core })).step);

    const check = b.step("check", "Compile the library and its tests for every target");
    for (targets) |t| {
        const module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = b.resolveTargetQuery(t.query),
            .optimize = t.optimize,
        });
        const lib = b.addLibrary(.{ .name = b.fmt("zlktr_core-{s}", .{t.name}), .root_module = module });
        check.dependOn(&lib.step);
        // a freestanding target has no test runner; everywhere else the tests must compile
        if (t.query.os_tag != .freestanding) check.dependOn(&b.addTest(.{ .root_module = module }).step);
    }

    const deck_tests = b.step("test-deck", "Run the tests in the deck's 32-bit build (pass -fqemu off the deck)");
    deck_tests.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = b.resolveTargetQuery(targets[0].query),
        .optimize = targets[0].optimize,
    }) })).step);

    b.default_step.dependOn(test_step);
    b.default_step.dependOn(check);
}
