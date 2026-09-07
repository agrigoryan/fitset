// Road ports are N, E, S, W. Neighboring tiles must agree on their shared port.
export const width = 20;
export const height = 14;
export const tiles = [0, 5, 10, 3, 6, 12, 9, 15];
export const names = [
  "Meadow",
  "North–south",
  "East–west",
  "North–east",
  "East–south",
  "South–west",
  "West–north",
  "Crossing",
];

export function modelInput() {
  return {
    width,
    height,
    sockets: true,
    variants: tiles.map((ports, tile) => ({
      tile,
      weight: tile === 0 ? 5 : tile === 7 ? 1 : 3,
      sockets: [2, 8, 4, 1, 0, 0].map((port) => Number(Boolean(ports & port))),
    })),
    rules: [0, 1].flatMap((axis) =>
      [0, 1].map((socket) => ({
        axis,
        from: socket,
        to: socket,
      })),
    ),
  };
}

export function restrictions() {
  const pins = [];
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      let forbidden = 0;
      if (y === 0) forbidden |= 1;
      if (x === width - 1) forbidden |= 2;
      if (y === height - 1) forbidden |= 4;
      if (x === 0) forbidden |= 8;
      if (forbidden) {
        pins.push({
          variable: x + width * y,
          values: tiles.flatMap((ports, value) =>
            ports & forbidden ? [] : [value],
          ),
        });
      }
    }
  }
  pins.push({ variable: 10 + width * 7, values: [7] });
  return pins;
}
