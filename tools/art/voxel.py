"""MagicaVoxel (.vox) reader and voxel -> box merging for the WORLDS asset
pipeline (docs/IMMERSION_AND_LIVING_WORLD_MASTERPLAN.md, Anhang A).
The file is treated as untrusted data: chunk sizes and counts are checked,
nothing is executed. Returns (size (x, y, z), voxels [(x, y, z, colour_index)],
palette [256 x (r, g, b, a)])."""
import struct

MAX_VOXELS = 400000


def read_vox(path):
    with open(path, 'rb') as f:
        data = f.read()
    if len(data) < 20 or data[:4] != b'VOX ':
        raise ValueError('not a .vox file')
    pos = 8
    size = None
    voxels = []
    palette = None

    def chunk(p):
        if p + 12 > len(data):
            raise ValueError('truncated chunk')
        cid = data[p:p + 4]
        n, m = struct.unpack_from('<ii', data, p + 4)
        if n < 0 or m < 0 or p + 12 + n + m > len(data):
            raise ValueError('bad chunk size')
        return cid, n, m, p + 12

    cid, n, m, body = chunk(pos)
    if cid != b'MAIN':
        raise ValueError('no MAIN chunk')
    p = body + n
    end = body + n + m
    while p < end:
        cid, n, m, body = chunk(p)
        if cid == b'SIZE' and size is None:
            size = struct.unpack_from('<iii', data, body)
        elif cid == b'XYZI' and not voxels:
            cnt = struct.unpack_from('<i', data, body)[0]
            if cnt < 0 or cnt > MAX_VOXELS or 4 + cnt * 4 > n:
                raise ValueError('bad voxel count')
            for i in range(cnt):
                x, y, z, c = data[body + 4 + i * 4: body + 8 + i * 4]
                voxels.append((x, y, z, c))
        elif cid == b'RGBA':
            palette = [tuple(data[body + i * 4: body + i * 4 + 4]) for i in range(256)]
        p = body + n + m
    if size is None or not voxels:
        raise ValueError('no model')
    if palette is None:
        palette = [(255, 255, 255, 255)] * 256
    return size, voxels, palette


def merge_boxes(voxels):
    """Greedy merge of same-coloured voxels into boxes: runs along x, then
    stacked along y, then z. Returns [(x0, y0, z0, x1, y1, z1, colour)]."""
    grid = {(x, y, z): c for x, y, z, c in voxels}
    used = set()
    boxes = []
    for (x, y, z) in sorted(grid, key=lambda k: (k[2], k[1], k[0])):
        if (x, y, z) in used:
            continue
        c = grid[(x, y, z)]
        x1 = x
        while (x1 + 1, y, z) in grid and grid[(x1 + 1, y, z)] == c and (x1 + 1, y, z) not in used:
            x1 += 1
        y1 = y
        while all((xx, y1 + 1, z) in grid and grid[(xx, y1 + 1, z)] == c and (xx, y1 + 1, z) not in used for xx in range(x, x1 + 1)):
            y1 += 1
        z1 = z
        while all((xx, yy, z1 + 1) in grid and grid[(xx, yy, z1 + 1)] == c and (xx, yy, z1 + 1) not in used for xx in range(x, x1 + 1) for yy in range(y, y1 + 1)):
            z1 += 1
        for xx in range(x, x1 + 1):
            for yy in range(y, y1 + 1):
                for zz in range(z, z1 + 1):
                    used.add((xx, yy, zz))
        boxes.append((x, y, z, x1 + 1, y1 + 1, z1 + 1, c))
    return boxes
