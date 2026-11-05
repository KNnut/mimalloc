const std = @import("std");

pub fn build(b: *std.Build) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // TODO: add an option to disable override
    if (target.result.os.tag == .windows)
        return error.UnsupportedOperatingSystem;

    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });

    const upstream_dep = b.dependency("mimalloc", .{
        .target = target,
        .optimize = optimize,
    });
    mod.addIncludePath(upstream_dep.path("include"));

    mod.addCMacro("MI_MALLOC_OVERRIDE", "");

    if (optimize != .debug)
        mod.addCMacro("MI_BUILD_RELEASE", "");

    var cflags: std.ArrayList([]const u8) = .empty;
    try cflags.appendSlice(b.allocator, &.{
        "-Wno-unknown-pragmas",
        "-fvisibility=hidden",
        "-Wstrict-prototypes",
        "-fno-builtin-malloc",
    });

    if (target.result.abi.isMusl()) {
        mod.addCMacro("MI_LIBC_MUSL", "");
        try cflags.append(b.allocator, "-ftls-model=local-dynamic");
    } else {
        try cflags.append(b.allocator, "-ftls-model=initial-exec");
    }

    if (target.result.cpu.arch.endian() == .big)
        mod.addCMacro("MI_BIG_ENDIAN", "1");

    mod.addCMacro("MI_HAS_UNISTDH", "1");

    if (b.option(SecureLevel, "secure", "Security mitigations")) |secure|
        mod.addCMacro("MI_SECURE", b.fmt("{d}", .{secure}));

    if (b.option(DebugLevel, "debug", "Assertion and invariant checking")) |debug|
        mod.addCMacro("MI_DEBUG", b.fmt("{d}", .{debug}));

    if (b.option(StatLevel, "stat", "Statistics")) |stat|
        mod.addCMacro("MI_STATS", b.fmt("{d}", .{stat}));

    if (b.option(bool, "xmalloc", "abort() call on memory allocation failure by default") orelse false)
        mod.addCMacro("MI_XMALLOC", "1");

    if (b.option(bool, "show-errors", "Printing of error and warning messages by default") orelse (optimize == .debug))
        mod.addCMacro("MI_SHOW_ERRORS", "1");

    if (b.option(bool, "guarded", "Guard pages behind certain object allocations") orelse (optimize == .debug))
        mod.addCMacro("MI_GUARDED", "1");

    if (b.option(bool, "simd", "Use SIMD instructions if available") orelse false)
        mod.addCMacro("MI_OPT_SIMD", "1");

    if (b.option(bool, "padding", "Explicit padding of heap blocks")) |padding|
        mod.addCMacro("MI_PADDING", if (padding) "1" else "0");

    mod.addCSourceFile(.{
        .language = .c,
        .file = upstream_dep.path("src/static.c"),
        .flags = cflags.items,
    });

    if (b.option(bool, "object", "Single object file") orelse false) {
        const obj = b.addObject(.{
            .name = "mimalloc",
            .root_module = mod,
        });
        const install_artifact = b.addInstallArtifact(obj, .{
            .dest_dir = .{ .override = .{ .custom = "obj" } },
        });
        b.getInstallStep().dependOn(&install_artifact.step);
    } else {
        const lib = b.addLibrary(.{
            .linkage = .static,
            .name = "mimalloc",
            .root_module = mod,
        });
        inline for (headers) |header|
            lib.installHeader(upstream_dep.path("include/" ++ header), header);
        b.installArtifact(lib);
    }
}

const StatLevel = enum(u8) {
    low = 0,
    medium = 1,
    full = 2,
};

const SecureLevel = enum(u8) {
    off = 0,
    basic = 1,
    checked = 2,
    on = 4,
    full = 5,
};

const DebugLevel = enum(u8) {
    off = 0,
    low = 1,
    medium = 2,
    full = 3,
};

const headers = &[_][]const u8{
    "mimalloc.h", "mimalloc-override.h", "mimalloc-new-delete.h", "mimalloc-stats.h",
};
