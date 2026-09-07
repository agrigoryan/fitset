const md = @import("model.zig");
pub fn tick(s: anytype) void {
    const m = s.model;
    const c = m.counts.items[s.active - m.binaries.items.len * 2];
    switch (s.phase) {
        .count_scan => {
            if (s.count_index == c.scope.len) {
                if (s.count_min > c.hi or s.count_max < c.lo) {
                    s.contradiction();
                    return;
                }
                s.count_mode = if (s.count_min == c.hi) 1 else if (s.count_max == c.lo) 2 else 0;
                if (s.count_mode == 0) {
                    s.phase = .next_task;
                    return;
                }
                s.count_index = 0;
                s.word = 0;
                s.count_inside = false;
                s.count_outside = false;
                s.phase = .count_prune_scan;
                return;
            }
            const variable = c.scope[s.count_index];
            const v = m.variables.items[variable];
            if (s.memory.cardinalities[variable] == 0) {
                s.contradiction();
                return;
            }
            if (s.word < v.words) {
                const bits = s.memory.domains[v.offset + s.word];
                const member = c.members[s.word];
                s.count_inside = s.count_inside or bits & member != 0;
                s.count_outside = s.count_outside or bits & ~member != 0;
                s.word += 1;
            } else {
                if (s.count_inside) s.count_max += 1;
                if (s.count_inside and !s.count_outside) s.count_min += 1;
                s.count_index += 1;
                s.word = 0;
                s.count_inside = false;
                s.count_outside = false;
            }
        },
        .count_prune_scan => {
            if (s.count_index == c.scope.len) {
                s.phase = .next_task;
                return;
            }
            const v = m.variables.items[c.scope[s.count_index]];
            if (s.word < v.words) {
                const bits = s.memory.domains[v.offset + s.word];
                const member = c.members[s.word];
                s.count_inside = s.count_inside or bits & member != 0;
                s.count_outside = s.count_outside or bits & ~member != 0;
                s.word += 1;
            } else {
                if (s.count_inside and (s.count_mode == 2 or s.count_outside)) {
                    s.word = 0;
                    s.phase = .count_apply;
                } else {
                    s.count_index += 1;
                    s.word = 0;
                    s.count_inside = false;
                    s.count_outside = false;
                }
            }
        },
        .count_apply => {
            const variable = c.scope[s.count_index];
            const v = m.variables.items[variable];
            if (s.word == v.words) {
                s.count_index += 1;
                s.word = 0;
                s.count_inside = false;
                s.count_outside = false;
                s.phase = .count_prune_scan;
                return;
            }
            const w = v.offset + s.word;
            const member = c.members[s.word];
            s.word += 1;
            const bits = s.memory.domains[w] & (if (s.count_mode == 1) ~member else member);
            if (bits != s.memory.domains[w] and s.change(variable, w, bits)) s.schedule(variable, .count_apply);
        },
        else => unreachable,
    }
}
pub fn validate(s: anytype) void {
    if (s.cursor == s.model.counts.items.len) {
        s.state = .solved;
        return;
    }
    const c = s.model.counts.items[s.cursor];
    if (s.count_index < c.scope.len) {
        const value = s.memory.assignment[c.scope[s.count_index]];
        if (md.has(c.members, value)) s.count_min += 1;
        s.count_index += 1;
    } else {
        if (s.count_min < c.lo or s.count_min > c.hi) s.state = .internal_error;
        s.cursor += 1;
        s.count_index = 0;
        s.count_min = 0;
    }
}
