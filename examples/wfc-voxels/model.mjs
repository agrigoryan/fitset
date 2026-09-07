export const width = 10;
export const height = 10;
export const depth = 7;
export const AIR = 0;
export const BODY = 1;
export const CAP = 2;
export const index = (x, y, z) => x + width * (y + height * z);

export function modelInput() {
  const rules = [];
  for (let from = 0; from < 3; from++) {
    for (let to = 0; to < 3; to++) {
      // A body cannot touch air sideways; a surface cap must separate them.
      const sideAllowed = !(
        (from === AIR && to === BODY) ||
        (from === BODY && to === AIR)
      );
      if (sideAllowed) {
        rules.push({ axis: 0, from, to }, { axis: 1, from, to });
      }
      const aboveAllowed =
        (from === AIR && to === AIR) ||
        (from === BODY && (to === BODY || to === CAP)) ||
        (from === CAP && to === AIR);
      if (aboveAllowed) rules.push({ axis: 2, from, to });
    }
  }
  return {
    dimensions: 3,
    width,
    height,
    depth,
    variants: [
      { tile: AIR, weight: 3 },
      { tile: BODY, weight: 4 },
      { tile: CAP, weight: 2 },
    ],
    rules,
  };
}

export function restrictions() {
  const pins = [];
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      pins.push({ variable: index(x, y, 0), values: [BODY] });
      pins.push({ variable: index(x, y, depth - 1), values: [AIR] });
      if (x === 0 || y === 0 || x === width - 1 || y === height - 1) {
        pins.push({ variable: index(x, y, 1), values: [CAP] });
      }
    }
  }
  pins.push({ variable: index(5, 5, 4), values: [CAP] });
  return pins;
}
