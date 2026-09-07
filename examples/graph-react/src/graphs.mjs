const node = (x, y, index) => ({
  x,
  y,
  label: String.fromCharCode(65 + index),
});

function ring(count, radius, offset = 0) {
  return Array.from({ length: count }, (_, index) => {
    const angle = -Math.PI / 2 + (index * Math.PI * 2) / count;
    return node(
      340 + Math.cos(angle) * radius,
      270 + Math.sin(angle) * radius,
      index + offset,
    );
  });
}

function cycle(count, offset = 0) {
  return Array.from({ length: count }, (_, index) => [
    index + offset,
    ((index + 1) % count) + offset,
  ]);
}

export const graphs = {
  petersen: {
    title: "Petersen graph",
    subtitle: "Two pentagons. One stubborn little star.",
    nodes: [...ring(5, 208), ...ring(5, 96, 5)],
    edges: [
      ...cycle(5),
      ...Array.from({ length: 5 }, (_, index) => [index, index + 5]),
      ...Array.from({ length: 5 }, (_, index) => [
        index + 5,
        ((index + 2) % 5) + 5,
      ]),
    ],
    minimum: 3,
  },
  prism: {
    title: "Hexagonal prism",
    subtitle: "An alternating rhythm, folded into two rings.",
    nodes: [...ring(6, 208), ...ring(6, 103, 6)],
    edges: [
      ...cycle(6),
      ...cycle(6, 6),
      ...Array.from({ length: 6 }, (_, index) => [index, index + 6]),
    ],
    minimum: 2,
  },
  k4: {
    title: "Complete graph K₄",
    subtitle: "Every node is a neighbor. There is nowhere to hide.",
    nodes: [
      node(340, 65, 0),
      node(145, 410, 1),
      node(535, 410, 2),
      node(340, 285, 3),
    ],
    edges: [
      [0, 1],
      [0, 2],
      [0, 3],
      [1, 2],
      [1, 3],
      [2, 3],
    ],
    minimum: 4,
  },
  wheel: {
    title: "Seven-spoke wheel",
    subtitle: "An odd cycle needs three colors. Its hub needs one more.",
    nodes: [...ring(7, 208), node(340, 270, 7)],
    edges: [
      ...cycle(7),
      ...Array.from({ length: 7 }, (_, index) => [index, 7]),
    ],
    minimum: 4,
  },
};

/** Each edge reuses one binary relation: connected variables must differ. */
export function modelInput(graph, colorCount) {
  const pairs = [];
  for (let left = 0; left < colorCount; left++) {
    for (let right = 0; right < colorCount; right++) {
      if (left !== right) pairs.push([left, right]);
    }
  }
  return {
    universes: [{ size: colorCount }],
    variables: graph.nodes.map(() => ({ universe: 0 })),
    relations: [{ x: 0, y: 0, pairs }],
    binaries: graph.edges.map(([x, y]) => ({ x, y, relation: 0 })),
  };
}
