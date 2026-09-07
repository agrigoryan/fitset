export const presets = {
    pocket: {
        label: "Pocket puzzle · 4 × 4",
        size: 4,
        rows: ["1..4", ".4..", "..4.", "4..1"],
        note: "A small place to start. Watch one clue remove possibilities from its neighbors.",
    },
    classic: {
        label: "Morning edition · 9 × 9",
        size: 9,
        rows: [
            "53..7....",
            "6..195...",
            ".98....6.",
            "8...6...3",
            "4..8.3..1",
            "7...2...6",
            ".6....28.",
            "...419..5",
            "....8..79",
        ],
        note: "The familiar puzzle, expressed entirely as variables and pairwise constraints.",
    },
    search: {
        label: "Room to search · 9 × 9",
        size: 9,
        rows: [
            "1....7.9.",
            ".3..2...8",
            "..96..5..",
            "..53..9..",
            ".1..8...2",
            "6....4...",
            "3......1.",
            ".4......7",
            "..7...3..",
        ],
        note: "A sparse puzzle that asks the solver to make decisions and reconsider them.",
    },
    contradiction: {
        label: "Impossible clues · 4 × 4",
        size: 4,
        rows: ["11..", "....", "....", "...."],
        note: "Two equal clues in one row. Let propagation prove that no solution exists.",
    },
};

export function cluesFor(preset) {
    return preset.rows
        .join("")
        .split("")
        .map((value) => (value === "." ? 0 : Number(value)));
}

export function peers(size, first, second) {
    const box = Math.sqrt(size);
    const firstRow = Math.floor(first / size);
    const secondRow = Math.floor(second / size);
    return (
        firstRow === secondRow ||
        first % size === second % size ||
        (Math.floor(firstRow / box) === Math.floor(secondRow / box) &&
            Math.floor((first % size) / box) ===
                Math.floor((second % size) / box))
    );
}

/** One shared inequality table; each unordered peer pair gets one constraint. */
export function sudokuModel(size, clues) {
    const pairs = [];
    for (let first = 0; first < size; first++) {
        for (let second = 0; second < size; second++) {
            if (first !== second) pairs.push([first, second]);
        }
    }

    const binaries = [];
    for (let first = 0; first < size * size; first++) {
        for (let second = first + 1; second < size * size; second++) {
            if (peers(size, first, second))
                binaries.push({ x: first, y: second, relation: 0 });
        }
    }

    return {
        universes: [{ size }],
        variables: clues.map((value) =>
            value ? { universe: 0, values: [value - 1] } : { universe: 0 },
        ),
        relations: [{ x: 0, y: 0, pairs }],
        binaries,
    };
}

export function startingDomains(size, clues) {
    return clues.map((value) =>
        value ? [value - 1] : Array.from({ length: size }, (_, index) => index),
    );
}
