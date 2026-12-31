.pragma library

// Returns disjoint rectangles covering the union of the active edge/corner hot zones.
function zoneCells(width, height, zone, flags) {
    if (!(width > 0) || !(height > 0) || !(zone > 0))
        return [];
    const w = Math.min(zone, width);
    const h = Math.min(zone, height);
    const rects = [];
    if (flags.edgeLeft)
        rects.push([0, 0, w, height]);
    if (flags.edgeRight)
        rects.push([width - w, 0, w, height]);
    if (flags.edgeTop)
        rects.push([0, 0, width, h]);
    if (flags.edgeBottom)
        rects.push([0, height - h, width, h]);
    if (flags.cornerTopLeft)
        rects.push([0, 0, w, h]);
    if (flags.cornerTopRight)
        rects.push([width - w, 0, w, h]);
    if (flags.cornerBottomLeft)
        rects.push([0, height - h, w, h]);
    if (flags.cornerBottomRight)
        rects.push([width - w, height - h, w, h]);
    if (rects.length === 0)
        return [];
    const xs = [];
    const ys = [];
    for (const rect of rects) {
        xs.push(rect[0], rect[0] + rect[2]);
        ys.push(rect[1], rect[1] + rect[3]);
    }
    const uniqueSorted = values => values.sort((a, b) => a - b).filter((value, index, list) => index === 0 || Math.abs(value - list[index - 1]) > 1e-6);
    const ux = uniqueSorted(xs);
    const uy = uniqueSorted(ys);
    const cells = [];
    for (let row = 0; row < uy.length - 1; row++) {
        const y0 = uy[row];
        const y1 = uy[row + 1];
        for (let col = 0; col < ux.length - 1; col++) {
            const x0 = ux[col];
            const x1 = ux[col + 1];
            const cx = (x0 + x1) / 2;
            const cy = (y0 + y1) / 2;
            if (!rects.some(rect => cx >= rect[0] && cx <= rect[0] + rect[2] && cy >= rect[1] && cy <= rect[1] + rect[3]))
                continue;
            const previous = cells[cells.length - 1];
            if (previous && Math.abs(previous.y - y0) <= 1e-6 && Math.abs(previous.height - (y1 - y0)) <= 1e-6 && Math.abs(previous.x + previous.width - x0) <= 1e-6) {
                previous.width += x1 - x0;
            } else {
                cells.push({
                    "x": x0,
                    "y": y0,
                    "width": x1 - x0,
                    "height": y1 - y0
                });
            }
        }
    }
    return cells;
}
