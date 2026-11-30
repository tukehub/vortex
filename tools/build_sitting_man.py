#!/usr/bin/env python3
"""Burri i Ulur's bronze: godot/assets/landmarks/burri_i_ulur.glb.

Prishtina's "Sitting Man" is a life-size bronze of a man sitting
cross-legged on the paving, after Hazir Reka's photograph of Faik Rexhepi in
the 1990 protests. This builds a stand-in from a scanned-quality model of a
man sitting cross-legged:

    "Meditating Man by Tripo", AI3Duser1, CC BY 4.0
    https://sketchfab.com/3d-models/meditating-man-by-tripo-56ed5768fbe6410791011730c88e5945

It is not a scan of the Prishtina statue. The tool welds the model's nine
meshes, decimates ~1M triangles to a phone budget, turns it to face -Z, sets
it on the ground at life size and bakes a bronze patina into the vertex
colours: dark in the hollows, worn bright on the raised edges (knees, nose,
knuckles), as hands polish a street bronze. The texture is dropped: the
statue is all bronze. Needs trimesh and fast-simplification.

    python3 tools/build_sitting_man.py [SOURCE.glb]

SOURCE defaults to tools/cache/sketchfab/meditating_man.glb (download it
from the page above; Sketchfab needs a signed-in account).
"""
import sys
from pathlib import Path

import fast_simplification
import numpy as np
import trimesh

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'tools' / 'cache' / 'sketchfab' / 'meditating_man.glb'
OUT = ROOT / 'godot' / 'assets' / 'landmarks' / 'burri_i_ulur.glb'
TRIANGLES = 16000
SEATED_HEIGHT = 0.92          # metres, crown of the head above the paving
PATINA = np.array([0.30, 0.21, 0.10])
BRONZE = np.array([0.50, 0.36, 0.17])
POLISHED = np.array([0.80, 0.62, 0.32])


def main():
    src = Path(sys.argv[1]) if len(sys.argv) > 1 else SOURCE
    scene = trimesh.load(src)
    mesh = trimesh.util.concatenate(scene.dump())
    mesh = trimesh.Trimesh(mesh.vertices, mesh.faces, process=False)
    mesh.merge_vertices()
    print(f'source {len(mesh.faces)} triangles')
    points, faces = fast_simplification.simplify(mesh.vertices.astype(np.float32), mesh.faces.astype(np.int32),
                                                 target_reduction=1.0 - TRIANGLES / len(mesh.faces))
    mesh = trimesh.Trimesh(points, faces, process=True)
    mesh.update_faces(mesh.nondegenerate_faces())
    mesh.remove_unreferenced_vertices()
    # The source faces +X with Y up: turn it a quarter to face -Z, stand it on
    # the ground, centred, at life size.
    mesh.apply_transform(trimesh.transformations.rotation_matrix(np.pi / 2, [0, 1, 0]))
    lo, hi = mesh.bounds
    mesh.apply_translation([-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2])
    mesh.apply_scale(SEATED_HEIGHT / (hi[1] - lo[1]))
    # Patina from curvature: how far each vertex stands out of its neighbours.
    neighbours = mesh.vertex_neighbors
    lap = np.array([mesh.vertices[n].mean(axis=0) - v if len(n) else np.zeros(3)
                    for v, n in zip(mesh.vertices, neighbours)])
    bulge = -np.einsum('ij,ij->i', lap, mesh.vertex_normals)
    bulge = np.clip(bulge / (np.percentile(np.abs(bulge), 90) + 1e-9), -1.0, 1.0)
    up = np.clip(mesh.vertex_normals[:, 1], 0.0, 1.0)
    shine = np.clip(bulge * 0.8 + up * 0.25, 0.0, 1.0)[:, None]
    dark = np.clip(-bulge, 0.0, 1.0)[:, None]
    col = BRONZE + (POLISHED - BRONZE) * shine
    col = col + (PATINA - col) * dark * 0.8
    rgba = np.clip(np.hstack([col, np.ones((len(col), 1))]) * 255.0, 0, 255).astype(np.uint8)
    mesh.visual = trimesh.visual.ColorVisuals(mesh, vertex_colors=rgba)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    mesh.export(OUT)
    print(f'{OUT}: {len(mesh.faces)} triangles, {mesh.bounds.round(3).tolist()}, {OUT.stat().st_size // 1024} kB')


if __name__ == '__main__':
    main()
