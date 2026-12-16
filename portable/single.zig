// The executable carries a standard ZIP containing the private Python and Qt runtime.
// Extract once per content hash into LocalAppData, never alongside the user's EXE.
const std = @import("std");
const builtin = @import("builtin");
const fs = std.fs;

extern "user32" fn MessageBoxW(?*anyopaque, [*:0]const u16, [*:0]const u16, u32) callconv(.winapi) i32;

pub fn main() void {
    run() catch |err| {
        if (builtin.os.tag == .windows) {
            const msg = std.unicode.utf8ToUtf16LeAllocZ(std.heap.page_allocator, @errorName(err)) catch return;
            _ = MessageBoxW(null, msg, std.unicode.utf8ToUtf16LeStringLiteral("Micro-Pandora could not start"), 16);
        } else std.process.exit(1);
    };
}

fn run() !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const args = try std.process.argsAlloc(a);
    const test_mode = builtin.os.tag != .windows;
    const exe = if (test_mode) args[1] else try fs.selfExePathAlloc(a);
    const base = if (test_mode) args[2] else try fs.getAppDataDir(a, "micro23/Micro-Pandora/Packages");
    var dir = try fs.cwd().makeOpenPath(base, .{});
    defer dir.close();
    const file = try fs.openFileAbsolute(exe, .{});
    defer file.close();
    var sha = std.crypto.hash.sha2.Sha256.init(.{});
    var buf: [65536]u8 = undefined;
    while (true) {
        const n = try file.read(&buf);
        if (n == 0) break;
        sha.update(buf[0..n]);
    }
    const name = std.fmt.bytesToHex(sha.finalResult()[0..12], .lower);
    dir.access(&name, .{}) catch |err| {
        if (err != error.FileNotFound) return err;
        const tmp = try std.fmt.allocPrint(a, "stage-{x}", .{std.crypto.random.int(u64)});
        try dir.makeDir(tmp);
        defer dir.deleteTree(tmp) catch {};
        {
            var stage = try dir.openDir(tmp, .{});
            defer stage.close();
            try std.zip.extract(stage, file.seekableStream(), .{});
        }
        dir.rename(tmp, &name) catch |failure| {
            // A concurrent launch may already have published this exact build.
            dir.access(&name, .{}) catch return failure;
        };
    };
    if (test_mode) return;
    const root = try fs.path.join(a, &.{ base, &name });
    const python = try fs.path.join(a, &.{ root, "runtime", "pythonw.exe" });
    const entry = try fs.path.join(a, &.{ root, "app", "main.py" });
    var env = try std.process.getEnvMap(a);
    try env.put("MICRO_PANDORA_LAUNCHER", exe);
    var child = std.process.Child.init(&.{ python, "-B", entry }, a);
    child.cwd = root;
    child.env_map = &env;
    try child.spawn();
}
