const std = @import("std");
const fitset = @import("fitset");

pub fn main() !void {
    const allocator = std.heap.page_allocator;
    var builder = fitset.model.Model.init(allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    _ = try builder.addVariable(0, &.{1});

    var model = try builder.compile();
    defer model.deinit();
    const options = fitset.storage.Options{};
    const workspace_size = try fitset.solver.Solver.size(&model, options);
    const workspace = try allocator.alignedAlloc(u8, .@"16", workspace_size);
    defer allocator.free(workspace);
    const solver = try fitset.solver.Solver.init(workspace, &model, options);

    while (solver.state == .running) _ = solver.step(7);
    if (solver.state != .solved or solver.memory.assignment[0] != 1) return error.UnexpectedResult;
}
