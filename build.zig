const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const options = b.addOptions();
    options.addOptionPathUntracked("std_dir", .{ .relative =  .{.base = .zig_lib, .sub_path = "std"} });

    const exe = b.addExecutable(.{
        .name = "zoogle",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{.name = "options", .module = options.createModule()}},
        }),
    });
    b.installArtifact(exe);

    // zls runs this on save
    const check = b.addExecutable(.{ .name = "zoogle", .root_module = exe.root_module });
    b.step("check", "check that it compiles").dependOn(&check.step);

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "run zoogle").dependOn(&run.step);

    const quine = b.addRunArtifact(exe);
    quine.addFileArg(b.path("src/main.zig"));
    b.step("self", "run zoogle on itself").dependOn(&quine.step);

    const tests = b.addTest(.{ .root_module = exe.root_module });
    b.step("test", "run unit tests").dependOn(&b.addRunArtifact(tests).step);
}
