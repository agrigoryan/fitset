const std = @import("std");
const fitset = @import("fitset");
pub fn main() !void {
    const a = std.heap.page_allocator;
    var builder = fitset.model.Model.init(a);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    _ = try builder.addVariable(0, &.{1});
    var model = try builder.compile();
    defer model.deinit();
    const options = fitset.storage.Options{};
    const bytes = try a.alignedAlloc(u8, .@"16", try fitset.solver.Solver.size(&model, options));
    defer a.free(bytes);
    const solver = try fitset.solver.Solver.init(bytes, &model, options);
    while (solver.state == .running) _ = solver.step(7);
    if (solver.state != .solved or solver.memory.assignment[0] != 1) return error.UnexpectedResult;
}
