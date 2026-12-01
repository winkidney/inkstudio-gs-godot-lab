# 岩樱参道 R01-A01 · 四季资源契约

季节表和积雪覆盖保留原场景装配。源是已验收的 CAD 归档和已提交的 s18 采样面，生产包不依赖 `records/`、Blender 回放或试算截图。静态表包含檐、阶和露天石面的积雪。运行时少量落雪另从这些真实的露天承接面取点，不改变静态雪层。

## 文件布局

`scenes/rock-sakura-shrine-data/seasons/manifest.json` 记录 CAD 和表面 SHA-256，描述纹理布局、六组树冠、雪层以及三份压缩数据。文件 SHA 均指解压后的原始字节。

| 文件 | 解压后布局 | 用法 |
| --- | --- | --- |
| `colors.rgba.gz` | RGBA8，512×825。每季一层 512×275，依次夏、秋、冬 | 行号与原 native 的 140,585 个 splat 一致。取 `row = INSTANCE_CUSTOM.x - 1`，`x = row % 512`，`y = row / 512 + (season - 1) × 275`，按整数读取。RGB 是原生太阳表使用的预量化 sRGB 字节，A 是可见性。仅冬季的 P12 树冠隐藏。 |
| `groups.r8.gz` | R8，512×275。行号同上，不加季节偏移 | 0 是固定材质，1–6 为六组实际 CAD 树冠，可按风向错开换叶和退场。原 P11 枝干始终保留。 |
| `snow.f32.gz` | 6,492 条原生 17-f32、little-endian | 和原 splat 相同的位置、协方差、密度和颜色字段。kind 为 2000（continuous）。`+14` 是积雪露出阈值，`+15` 接收面类别（1 瓦、2 踏面、3 其他），`+16` 保留为 0。雪层独立开关和深度测试，不写入原 native。 |

第 0 相不进 atlas，直接复用原太阳表和原可见性。夏绿 7 色只在导演的夏季过渡和停顿参与相同的 palette/dither 后处理。秋红、冬雪继续使用原色表。不要对 atlas 再做颜色空间转换，也不要线性过滤相邻的不同 CAD 行。

换季日照用原模型的定向三角遮挡，角度分别为夏 `(-12°,70°)`、秋 `(37°,32°)`、冬 `(-72°,24°)`。冬季用删除树冠的真实 CAD 加速结构求日光和向上遮挡，未移动其余物件。积雪只铺在表面法线朝上、有天空路径的接收面。实际厚度偏移 3.5–9.8 cm。2,122 条在瓦面（其中神社 P08 有 1,906 条），2,346 条在台阶和檐前踏面，另有 2,024 条在露天岩面、灯顶与枝干。屋顶的阈值全部早于踏面。反向退出同一阈值时先清掉踏面的雪，最后露屋面。

## 复建与回读

在本仓库根运行。只需 Node 和可读取 ZIP 的 `unzip`（也可用 Python `zipfile` 将同一个 `mesh.json` 输出到 stdin）。`--check` 不写项目，可在干净检出上执行。

```sh
unzip -p docs/design/rock-sakura-shrine/production/R01-A01-cad.zip R01-A01/mesh.json \
  | node tools/s18_seasons.cjs --check
node tests/check_s18_seasons.cjs
```

用 `--build` 原地重建，或加 `--out <目录>` 隔离重建。`--native godot/assets/s18/native.bin` 进一步逐行核对旧的坐标、原太阳索引和未换季色。源 CAD `18dc3070…` 的 140,585 行均与原生资源同序，421,755 个坐标分量、421,755 个春 RGB 分量都精确一致。原生文件 SHA-256 为 `ab8bbf0e09dbb53a0a2700c963040c9b5f78449772d855a2426ab8d59ea0463f`。重建器回读确认解压数据与从源即刻重算的字节相同。

`node tools/s18_seasons_preview.cjs records/showreel/gate-07-s18-formal/data/cpu` 从实际资源包出三机位 CPU 静帧及 palette 输出核验。它只覆盖静态季节输入，不代表运行时春末逐帧回切、动画碰撞、动态指标或 RTX 性能验收。
