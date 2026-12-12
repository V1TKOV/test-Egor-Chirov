#!/usr/bin/env python3
"""Convert Kenney Car Kit 3.1 OBJ groups to a compact native SceneKit mesh resource.
Usage: python3 scripts/import-kenney-car.py /path/to/kenney_car-kit_3.1.zip
No third-party Python packages required. Original geometry, normals and UVs retained.
"""
import json
import pathlib
import sys
import zipfile

root = pathlib.Path(__file__).resolve().parents[1] / 'HandCube'
archive = zipfile.ZipFile(sys.argv[1])
vertices, normals, uvs, groups = [], [], [], {}
group = None
for line in archive.read('Models/OBJ format/sedan-sports.obj').decode().splitlines():
    p = line.split()
    if not p:
        continue
    if p[0] == 'v': vertices.append(list(map(float, p[1:4])))
    elif p[0] == 'vn': normals.append(list(map(float, p[1:4])))
    elif p[0] == 'vt': uvs.append(list(map(float, p[1:3])))
    elif p[0] == 'g': group = groups.setdefault(p[1], [])
    elif p[0] == 'f':
        face = [tuple(int(i) - 1 for i in corner.split('/')) for corner in p[1:]]
        for i in range(1, len(face) - 1): group.extend([face[0], face[i], face[i + 1]])

scale = 0.32 / 2.55
meshes = []
for name, corners in groups.items():
    points = [vertices[c[0]] for c in corners]
    center = [(min(p[k] for p in points) + max(p[k] for p in points)) / 2 for k in range(3)] if name.startswith('wheel-') else [0, 0, 0]
    position = [center[0] * scale, center[1] * scale - 0.075, center[2] * scale]
    data, indices, lookup = [], [], {}
    for corner in corners:
        if corner not in lookup:
            lookup[corner] = len(data) // 8
            v, t, n = corner
            data.extend(round((vertices[v][k] - center[k]) * scale, 7) for k in range(3))
            data.extend(normals[n]); data.extend([uvs[t][0], round(1 - uvs[t][1], 7)])
        indices.append(lookup[corner])
    meshes.append(dict(name=name, position=position, vertices=data, indices=indices))
(root / 'SportsCar.json').write_text(json.dumps(dict(meshes=meshes), separators=(',', ':')))
(root / 'CarPalette.png').write_bytes(archive.read('Models/OBJ format/Textures/colormap.png'))
(root / 'CarLicense.txt').write_bytes(archive.read('License.txt'))
print('Triangles:', sum(len(m['indices']) // 3 for m in meshes))
print('Model + texture bytes:', sum((root / n).stat().st_size for n in ['SportsCar.json', 'CarPalette.png']))
