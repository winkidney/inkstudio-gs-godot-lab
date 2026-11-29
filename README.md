# Ink Studio → 高斯泼溅 → Godot 实验

用开源像素 splat 工具 [Ink Studio](https://github.com/siliconjungle/shapeshift-labs-ink-studio)（MIT）的 10 个不同风格场景，
导出为标准 3DGS PLY，在 Godot 4.7 里用 [GDGS](https://github.com/ReconWorldLab/godot-gaussian-splatting)（MIT，已打补丁）渲染，
并补上 Ink 的像素后处理、雨雪粒子与天气循环、动画、雾与体积光、精灵贴片和骨骼动画。

| 编号 | 场景 | 风格 |
| --- | --- | --- |
| s01 | flooded-shrine | 青绿石质遗迹 |
| s02 | water-garden | 正交等距园林 |
| s03 | wet-spillway | 灰石水道 |
| s04 | rooms-and-caves | 陶土迷宫 |
| s05 | lighthouse-mist | 雾夜灯塔（旋转光束） |
| s06 | lantern-squall | 雪夜灯笼亭 |
| s07 | rain-cistern | 雨中水池 |
| s08 | fourth-gate | 霓虹齿轮与 24-cell |
| s09 | gear-lantern | 仪器灯笼（相机运镜） |
| s10 | cabinet | 夜柜小兽（骨骼动画） |

## 运行

```sh
tools/bootstrap.sh                          # 克隆固定版本的 Ink Studio / GDGS 到 vendor/
tools/export-all.sh                         # 导出 10 个场景到 godot/assets/
godot --headless --path godot --import      # 导入 PLY
godot --path godot                          # 打开场景浏览器
```

浏览器操作：←/→ 切换场景，左键拖拽环绕、滚轮缩放、右键平移、F 复位，O 自动运镜，P 像素后处理开关，
↑/↓ 像素尺寸，R 在 Ink-native（默认）与 GDGS 渲染器之间切换。

## 结果

与 Ink 自己的 CPU 渲染对比（同一帧、同一机位），10 个场景的 match32（默认 native 渲染器）为 0.935–0.996，其中 9 个 ≥ 0.95、10 个 ≥ 0.90。
Ink 的实心 splat 是硬边的：补丁后的 GDGS 和不需要排序的 Ink-native MultiMesh 渲染器得到几乎相同的画面，后者在多数场景更快，
并且雾是逐 splat 实时计算的，换视角也正确。详细映射、数据表与已知差异见 `docs/agent-project-notes.md`。

本地产物（不入库）：`records/compare/`（对比图与分数）、`records/views/`（新视角）、`records/tour/inkstudio-gs-godot-tour.mp4`（60 s 巡览）、
`records/sidebyside/ink-vs-godot.mp4`（30 s，左 Ink CPU 逐帧渲染、右 Godot，同机位同时刻）。
