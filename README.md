# Ink Studio → 高斯泼溅 → Godot 实验

用开源像素 splat 工具 [Ink Studio](https://github.com/siliconjungle/shapeshift-labs-ink-studio)（MIT）的示例，
导出为标准 3DGS PLY，在 Godot 4.7 里用 [GDGS](https://github.com/ReconWorldLab/godot-gaussian-splatting)（MIT，已打补丁）渲染，
并补上 Ink 的像素后处理、雨雪粒子与天气循环、动画、雾与体积光、精灵贴片和骨骼动画。
默认的 Ink-native 路径也用于逐项移植 Ink 的实时行为和像素规则。GDGS 仍可用 R 切换对照。

## 解压后直接运行

用 Godot **4.7.2**（Forward+）打开 `godot/project.godot`，等待首次导入后运行工程。下载包已经包含导出的素材，不需要 Node.js 或重新导出。共有 21 个场景，按 ←/→ 切换，左键拖动环绕，按 O 自动运镜。

s11–s13 的实时物理演示只随包提供 **Linux x86-64** 原生库。这份库需要 glibc 2.38 或更新版本，其他平台未提供对应的实时物理包。若需重编原生库或重新导出素材，见下文。原作署名和第三方许可见 [第三方许可](docs/third-party/README.md)。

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
| s10 | cabinet | 夜柜小兽（实时骨骼、点击） |
| s11 | burn | 火势蔓延、霜与持续烧痕 |
| s12 | idol | 石像断裂、滚落与持久碎块 |
| s13 | stuff | 果冻、蛋糕、沙和水共用一个 MPM 求解器 |
| s14 | fx-courtyard | 篝火、萤火虫、霜爆及 244 项 PixelFX 目录 |
| s15 | moon-court | 圆形月宫、桂岛、玉兔与实时池水反射 |
| s16 | rome-colosseum | 椭圆拱廊、残墙断面与实时拱影 |
| s17 | kukulcan | 九层金字塔、阶梯侧壁与实时羽蛇日照 |
| s18 | rock-sakura-shrine | 石阶、斜岩、小木社与单株春樱箱庭 |
| s19 | sun-bearing-whale | 铜色落日、云谷与双尾截光剪影 |
| s20 | kiln-guardian-dragon | 岩窑、露出的炭床与守炉龙 |
| s21 | moon-weaver-spider | 月石织蛛、八足落点与三根丝弦 |

## 从源码重新导出

重新导出需要 Node.js ≥18 和 `tools/bootstrap.sh` 拉取的固定版本依赖。只有重编 Linux x86-64 原生库时才需要支持 C++20 的工具链。

在项目根目录运行：

```sh
tools/bootstrap.sh                          # 克隆固定版本的 Ink Studio / GDGS 到 vendor/
tools/export-all.sh                         # 导出场景与静态运行时输入到 godot/assets/
bash native/mpm_cpu/build.sh                 # 用本机 Godot 4.7.2 和 C++ 编译 Burn 的 native 显示桥与 CPU 基准候选
godot --headless --path godot --import      # 导入 PLY
godot --path godot                          # 打开场景浏览器
```

浏览器操作：←/→ 切换场景，左键拖拽环绕、滚轮缩放、右键平移、F 复位，O 自动运镜，P 像素后处理开关，
↑/↓ 像素尺寸，R 在 Ink-native（默认）与 GDGS 渲染器之间切换。

在支持交互的场景短按左键操作，拖拽仍然环绕。s14 在 Native 下用 Space 触发一轮霜爆，F4 打开 [PixelFX 目录](docs/s14-pixelfx-catalog.md) 并按名称选播，Space 重放已选效果。`--capture` 和 `--frames` 默认关闭外部特效，以便和 Ink 对拍。

单独打开月宫可用 `godot --path godot -- --only s15 --still`。Native 保留实时倒影、落花涟漪和玉兔动作，GDGS 用于静态对照。[月宫定稿、CAD 和生产模型](docs/design/moon-court/c01/README.md)。

单独查看世界奇观可用 `godot --path godot -- --only s16,s17 --still`。Native 每次从建筑几何求日照，GDGS 用于同机位定格。两景保留毫米制逐件 CAD 与可编辑 Blender 装配。[世界奇观生产与质检](docs/design/world-wonders/production/README.md)。

单独查看岩樱参道可用 `godot --path godot -- --only s18 --still`。场景使用第一稿紧凑构图和固定春日。Native 默认显示少量落樱，`--no-fx` 可关掉。[预览、完整 CAD、Blender 和质检](docs/design/rock-sakura-shrine/production/README.md)。

查看传奇生物可用 `godot --path godot -- --only s19,s20,s21 --still`。Native 下每景有一段 8 秒循环。四视实拍、逐件 CAD 与可编辑 Blender 装配见 [传奇生物箱庭](docs/design/legendary-creatures/production/README.md)。

制作视频素材用 [`--showreel` 导演模式](docs/showreel.md)。它用独立的原生 16:9 像素画格录制 60 FPS，可导出 1080p 预览和分离音轨，不改变对拍窗口或场景。

## 结果

上一轮独立克隆同机位复测中，14 个原机位、42 个侧背俯视及 2,839 个动态帧均达到 `match32 ≥ 0.95`。三个实时世界使用 GPU Compute，在 RTX 4070 SUPER 的 900×620 整景复测均达到平均 60 FPS。GDGS 继续保留作渲染对照。视频暂停。

逐场景帧率、实际输入、差异图索引与 0.98 冲高记录见 [实验笔记](docs/agent-project-notes.md)。

## 帧对拍

需要 Python 3、NumPy 和 Pillow。Godot 截图需要 Forward+ 图形会话。以 s08 为例，193 帧覆盖 6.4 秒周期和回到起相的那一帧。

```sh
run="$PWD/records/full-port/s08-cycle"
node tools/ink-frames.cjs vendor/ink-studio/examples/fourth-gate.js "$run/ink" --scene s08 --t 3 --frames 193 --fps 30
godot --path godot -- --frames "$run/ink/manifest.json" "$run/godot"
python3 -I tools/sidebyside.py "$run/ink" "$run/godot" "$run/compare"
python3 -I tests/check_gate_cycle.py "$run/godot"
```

Godot 从参考清单取具体 tick，自行求出该帧的机位。对比拒绝缺帧、错场景和错机位，写出逐帧分数与最差帧差异图。静态和动态按未舍入分数验收，硬门槛为 0.95。0.98 是原机位静态的冲高目标。`--posed` 可对拍运行时骨骼。`--events` 的射线重放走与鼠标相同的 `poke` 路径，并记录实际命中。`--state` 输出 Ink 的参考数据，不供运行时回放。

额外机位可按 Godot 记录的相机在 Ink 上重拍。`--bench` 分列 splat、辅助视口、窗口渲染时间和实际帧间隔。

```sh
run="$PWD/records/full-port/views"
godot --path godot -- --capture "$run/godot" --views
node tools/ink-views.cjs "$run/godot/views.json" "$run/ink"
python3 -I tools/compare.py "$run/godot" "$run/compare" --view-refs "$run/ink" --threshold 0.95 --view-threshold 0.95
godot --disable-vsync --path godot -- --bench "$run/bench.json"
```

## 许可

- **项目自有代码**使用 MIT，版权属擦玻璃的阿毛，见 [LICENSE](LICENSE)。
- **七个自制盆景（s15–s21）的美术**，包括概念图、模型、Blender 文件、CAD、拆件图和导出的像素点数据，采用 CC BY-NC 4.0。署名「擦玻璃的阿毛」，仅限非商业性使用，见 [LICENSE-ART.md](LICENSE-ART.md)。
- **第三方**不受上述美术许可约束。Ink Studio 的示例和 s01–s14 导出数据保留其 MIT 许可与原署名。GDGS 和 Patch 的 pixelfx 也保留各自的 MIT 许可与署名，见 [第三方许可](docs/third-party/README.md)。

s14 保留三项庭院特效，并接入固定版本的全量 PixelFX 目录。原始效果层对拍与 Ink 庭院的调色、深度和播放验收分开记录。[PixelFX 来源与校验清单](docs/third-party/pixelfx-godot-catalog.json)

本地产物（不入库）：`records/compare/`（对比图与分数）、`records/views/`（新视角）、`records/tour/inkstudio-gs-godot-tour.mp4`（60 s 巡览）、
`records/sidebyside/ink-vs-godot.mp4`（30 s，左 Ink CPU 逐帧渲染、右 Godot，同机位同时刻）。
