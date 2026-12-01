### sweep_road300

| City | Preset | Draw calls | Primitives (k) | Prim. p95 (k) | Shadow DC | Shadow prim. (k) | CPU render ms | GPU ms* | Frame p95 ms* | Load ms | RAM MB | VRAM MB | Scene tris (k) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| tirane | medium | 206.4 | 189.2 | 289.3 | 9.1 | 7.3 | 0.8 | 853.1 | 1337.9 | 1460.3 | 138.4 | 265.9 | 2033.6 |
| vlore | medium | 256.4 | 254.5 | 418.0 | 4.2 | 4.8 | 1.0 | 2858.6 | 4251.6 | 3758.0 | 188.9 | 315.1 | 4049.0 |
| korce | medium | 139.8 | 118.0 | 195.9 | 5.0 | 6.3 | 0.7 | 548.6 | 648.8 | 1184.2 | 155.6 | 240.8 | 1322.0 |

\* llvmpipe (LLVM 20.1.2, 256 bits) (software rasteriser: relative only)
