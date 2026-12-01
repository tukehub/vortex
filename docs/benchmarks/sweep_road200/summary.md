### sweep_road200

| City | Preset | Draw calls | Primitives (k) | Prim. p95 (k) | Shadow DC | Shadow prim. (k) | CPU render ms | GPU ms* | Frame p95 ms* | Load ms | RAM MB | VRAM MB | Scene tris (k) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| tirane | medium | 213.9 | 179.5 | 266.9 | 9.1 | 7.3 | 0.8 | 849.3 | 1036.1 | 1548.0 | 138.7 | 265.5 | 2012.9 |
| vlore | medium | 263.8 | 253.7 | 416.2 | 4.2 | 4.8 | 1.0 | 3166.1 | 4679.2 | 3679.2 | 190.0 | 315.2 | 4048.3 |
| korce | medium | 141.4 | 123.5 | 228.0 | 5.0 | 6.3 | 0.7 | 850.4 | 1388.5 | 1476.4 | 156.0 | 240.9 | 1341.2 |

\* llvmpipe (LLVM 20.1.2, 256 bits) (software rasteriser: relative only)
