# Ink Studio → 高斯泼溅 → Godot 实验

用开源像素 splat 工具 [Ink Studio](https://github.com/siliconjungle/shapeshift-labs-ink-studio)（MIT）的 10 个不同风格场景，
导出为标准 3DGS PLY，在 Godot 4.7 里用 [GDGS](https://github.com/ReconWorldLab/godot-gaussian-splatting)（MIT，已打补丁）渲染，
并补上 Ink 的像素后处理、雨雪粒子与天气循环、动画、雾与体积光、精灵贴片和骨骼动画。
默认的 Ink-native 路径也用于逐项移植 Ink 的实时行为和像素规则。GDGS 仍可用 R 切换对照。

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

初始基线与 Ink CPU 渲染对比（同一帧、同一机位），10 个场景的 match32 为 0.952–0.996。
Ink-native 的实心 splat 用深度测试与 alpha scissor，软行单独排序。雾随视角实时计算。当前全移植进度、对拍数据和未达标场景见 [实验笔记](docs/agent-project-notes.md)。

## 帧对拍

需要 Python 3、NumPy 和 Pillow。Godot 截图需要 Forward+ 图形会话。以 s08 为例，193 帧覆盖 6.4 秒周期和回到起相的那一帧。

```sh
run="$PWD/records/full-port/s08-cycle"
node tools/ink-frames.cjs vendor/ink-studio/examples/fourth-gate.js "$run/ink" --scene s08 --t 3 --frames 193 --fps 30
godot --path godot -- --frames "$run/ink/manifest.json" "$run/godot"
python3 -I tools/sidebyside.py "$run/ink" "$run/godot" "$run/compare"
python3 -I tests/check_gate_cycle.py "$run/godot"
```

Godot 从参考清单取具体 tick，自行求出该帧的机位。对比拒绝缺帧、错场景和错机位，写出逐帧分数与最差帧差异图。静态验收可用 `tools/compare.py --threshold 0.98`，门槛按未舍入分数判断。Ink 模拟参考支持 `--posed`、`--events` 和 `--state`，其中点击及状态导出目前仅在 Ink 侧用于参考。

额外机位可按 Godot 记录的相机在 Ink 上重拍。`--bench` 分列 splat、辅助视口、窗口渲染时间和实际帧间隔。

```sh
run="$PWD/records/full-port/views"
godot --path godot -- --capture "$run/godot" --views
node tools/ink-views.cjs "$run/godot/views.json" "$run/ink"
python3 -I tools/compare.py "$run/godot" "$run/compare" --view-refs "$run/ink" --threshold 0.98
```

Ink 示例和移植算法保留原署名。[Ink Studio MIT 许可证](docs/third-party/ink-studio-LICENSE.txt)

本地产物（不入库）：`records/compare/`（对比图与分数）、`records/views/`（新视角）、`records/tour/inkstudio-gs-godot-tour.mp4`（60 s 巡览）、
`records/sidebyside/ink-vs-godot.mp4`（30 s，左 Ink CPU 逐帧渲染、右 Godot，同机位同时刻）。
