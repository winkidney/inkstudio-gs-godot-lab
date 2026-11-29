# Ink-native 与 GDGS：像素风高斯泼溅在 Godot 里的两种渲染器

知识笔记（2026-11-29，来自 inkstudio-gs-godot-lab 实验）。实现细节和过程记录见同目录上一级的 `agent-project-notes.md`。

## 背景

- **Ink Studio**（siliconjungle/shapeshift-labs-ink-studio，MIT）：JavaScript 工具包。先用 SDF 雕刻物体，再把表面"烘焙"成像素风高斯 splat，自带 CPU 渲染器、动画、粒子、天气和骨骼。它能导入 3DGS（PLY/SPZ），但不能导出。
- **GDGS**（ReconWorldLab/godot-gaussian-splatting，MIT，v3.3.0）：Godot 的 3DGS 插件。
- **Ink-native**：本实验为在 Godot 里还原 Ink 画面而写的渲染器，由 MultiMesh 实例和自定义 splat 着色器组成。不是 Ink Studio 自带的东西。
- 本实验把 Ink 自带的 10 个场景导出为 3DGS PLY 和若干附属文件，在 Godot 4.7 里用两种渲染器各渲染一遍，再和 Ink 自己的 CPU 渲染逐格比较。

## Ink 的 splat 和标准 3DGS 有什么不同

| | 标准 3DGS（照片训练） | Ink 的 splat（雕刻烘焙） |
|---|---|---|
| 来源 | 从照片优化得到，常见几十万到几百万个 | SDF 表面采样得到，每个场景 2 万到 13 万个 |
| 数据 | 位置、尺度、旋转、opacity、球谐系数 | 每个 splat 16 个 float：位置、density、对称协方差、打包的 RGB（调色板色）、kind 标志、动画参数 |
| 透明度 | `opacity·exp(−½m²)`，边缘柔和 | `g = density·exp(−½m²)`。density ≥ 1 为"实心"：`0.99·smoothstep(.38,.62,g)`，接近硬边；否则为 `min(.99, g)`；m² > 9 截断 |
| 合成 | 按深度排序后在线性空间做 alpha 混合 | 实心 splat 近者覆盖；混合公式 `col = c·a + col·(1−a)` 直接作用在 0–1 的 sRGB 值上 |
| 最终画面 | 混合结果就是成品 | 混合之后还有一整套**像素阶段**：低分辨率网格、调色板量化、抖动、雾、天空、反射、AO、描边和墨线、玻璃折射、ramp 着色 |

结论：Ink 场景里很大一部分"长相"，不在 splat 数据里，而在它的渲染器里。

## 两个渲染器的设计初衷与目标

**GDGS：把拍出来的 3DGS 场景放进 Godot**
- 面向从照片训练出的 3DGS 资产，规模可到几百万点。README 展示了约 600 万点的房间扫描。
- 支持读取多种格式：`.ply`、`.compressed.ply`、`.splat`、`.sog`、glb、usdz。
- 能和普通 Godot 网格混合渲染，并按场景深度互相遮挡。
- 还能从点云生成碰撞体、做重打光。
- 有两个后端：Compute（按 tile 精确排序）和 Raster（能跑在移动端和 Compatibility 渲染器上）。

**Ink-native：在 Godot 里复刻 Ink 的 CPU 渲染器**
- 第一个目标是画面和 Ink 对齐。本实验的验收线是 10 个场景都达到 ≥ 0.95。
- 支持 Ink 的动态内容：动画行、骨骼蒙皮、雨雪、天气、相机轨迹。
- 能接上深度做后处理，比如 AO、描边、墨线。
- 能按视角实时计算的效果就实时算，不预先烘焙：雾、水面反射、深度雾。
- 核心判断：实心 splat 本来就是硬边，所以用深度测试加 alpha 裁剪就能得到正确遮挡，不需要 3DGS 那样的全局排序。

## 区别

| | GDGS | Ink-native |
|---|---|---|
| 设计对象 | 标准 3DGS | Ink 的雕刻 splat |
| 绘制方式 | compute 光栅化，按 tile 排序后混合 | MultiMesh 四边形，顶点阶段做 EWA 协方差投影；实心用深度测试 + 裁剪，软 splat 在 CPU 排序后混合 |
| 颜色 | 球谐系数（随视角变化） | 调色板色；雾、反射、深度雾实时计算 |
| 混合空间 | 线性 | sRGB，与 Ink 一致 |
| 写深度 | 否 | 实心 splat 写深度 |
| 投影 | 只支持透视 | 透视和正交 |
| 动态数据 | 静态资源，导入后不变 | 每帧换 buffer、GPU 蒙皮、粒子 |
| 与 Ink 的相似度（match32） | 0.736–0.974 | 0.952–0.996 |
| 10 场景同屏（529,930 splat，900×620，RTX 4070 SUPER） | 1.4–1.9 ms | 约 1.0 ms |

match32 的含义：同一帧、同一机位，在 Ink 的美术网格上逐格比较，颜色最大通道差不超过 32/255 的格子所占比例。

## 局限

**用 GDGS 渲染 Ink 场景时**
- **不把 splat 深度写回 Godot 的深度缓冲**。AO、描边、墨线这些依赖深度的后处理都做不了。它在透明阶段之前合成，所以之后画的半透明物体会盖到前景 splat 上面。
- **在线性空间混合**，发光线、玻璃、烟、光柱都会偏亮。
- **只支持透视投影**。正交相机下 splat 不显示，只能用长焦透视近似，残余的透视会让贴图的像素相位错开。
- **数据静态**。视角相关的效果只能按作者机位预先烘焙，换个视角就会出现色块。
- 为了渲染 Ink 的数据，必须给它打补丁：解码 Ink 的透明度、半径改为 3σ、关闭加载时的渐显动画、低通方差改为 0.15。打过补丁后，这份副本不再和上游兼容。

**Ink-native**
- 只认 Ink 的数据，不能渲染扫描得到的 3DGS。那类资产仍然要用 GDGS。
- 软 splat 只是近似排序：相机移动时每 2 帧在 CPU 上重排一次。几千个没问题；如果有几十万个半透明 splat，会成为瓶颈。
- 场景加载时用 GDScript 逐行组装 buffer，较慢；动画帧全部常驻内存。
- sRGB 合成模式下，同一视口里的 Godot 普通材质会显示错误。
- 全部是 unshaded 材质，不响应 Godot 的灯光。
- 还没移植：玻璃折射偏移、PIX 逐像素 ramp 着色、折痕和边界墨线、反射场景天空的水面反射。

## 逆向得到的 Ink 渲染规则

都按源码移植，没有从 Ink 的成品图反烘焙颜色。下面按带来的提升排列：

1. **投影低通方差 0.15 px²**（`cli/render.js` 的 `filterVariance`），而不是 3DGS 的 0.3。s04 从 0.979 提到 0.996。
2. **sRGB 空间合成**。用一个全局着色器参数 `ink_srgb_space`，让所有材质直接输出 sRGB 值，最后的后处理再解码。s08 从 0.945 提到 0.964，s10 从 0.74 提到 0.875。
3. **在最近两种调色板色之间做有序抖动**，本来就是调色板色的像素不动。s01 达到 0.952，s10 再加约 0.03。
4. **天空渐变**（`sky-environment.js` 的 `atmosphere()`）：地平线以上按 sqrt(h)，以下按 clamp(−3h)。s05 从 0.931 提到 0.954。
5. **降水**：
   - 截图时冻结在导出那一刻；
   - 摆动减去初始偏移，即 `sin(…) − sin(φ·40)`；
   - 漂移等于风速对时间的积分 W(t) − W(t−age)，风取自天气轨道。
   s06 从 0.894 提到 0.954，s07 从 0.92 提到约 0.95。
6. **表面反射层**（`surface-look.js` 的 `reflection()`）：按反射线高度选天空色或地面色，`smooth(0,.8)` 混合，权重是菲涅耳 `f0+(1−f0)(1−n·v)^5`。s07 达到 0.974。
7. **真正的正交投影**（Jacobian 去掉深度项）。s02 从 0.914 提到 0.972。
8. **骨骼姿态**：Ink 的 CPU 渲染器只在存在 pose correctives 时才摆骨骼姿态。截图按静止姿态画，实时播放时照常蒙皮。s10 从 0.903 提到 0.935。
9. **旧式描边** `world.outline` 和 `look.ink` 轮廓墨线。s03 从 0.959 提到 0.964。
10. **屏幕空间 AO** `world.ao`：取 8 个采样点，`0.08 < dd < 3` 时累加，颜色乘 `1−k·min(1, occ/4)`。s10 从 0.935 提到 0.960。

**试过但没用的**：实心 splat 排序后混合、全分辨率渲染后按不同相位重采样、让发光行不受雾影响、墨线画在远侧、移植场景天空反射。这些都已撤回。

## 最终数据（10 个场景）

| 场景 | 风格 | GDGS | Ink-native |
|---|---|---:|---:|
| s01 flooded-shrine | 青绿石质遗迹 | 0.949 | 0.952 |
| s02 water-garden | 正交等距园林 | 0.897 | 0.972 |
| s03 wet-spillway | 灰石水道 | 0.951 | 0.969 |
| s04 rooms-and-caves | 陶土迷宫 | 0.974 | 0.996 |
| s05 lighthouse-mist | 雾夜灯塔 | 0.944 | 0.955 |
| s06 lantern-squall | 雪夜灯笼亭（天气循环） | 0.930 | 0.954 |
| s07 rain-cistern | 雨中水池 | 0.935 | 0.974 |
| s08 fourth-gate | 霓虹齿轮与 24-cell | 0.947 | 0.966 |
| s09 gear-lantern | 仪器灯笼（相机运镜） | 0.954 | 0.954 |
| s10 cabinet | 夜柜小兽（骨骼动画） | 0.736 | 0.960 |

## 视频素材索引（都在 `records/`，不入库）

**成片与截图**
- `sidebyside/ink-vs-godot.mp4`：30 秒，左边 Ink CPU 逐帧渲染，右边 Godot，同机位、同时刻，每个场景 3 秒。
- `tour/inkstudio-gs-godot-tour.mp4`：60 秒巡览，每个场景环绕 6 秒。
- `compare-native/`、`compare-gdgs/`：三联对比图（Ink | Godot 像素后处理 | Godot 原始），加 `scores.json`。
- `views/`、`views-native/`：侧面、背面、俯视的新视角截图（GDGS 烘焙雾和 native 实时雾的差别）。
- `gallery/`：10 个场景同屏截图和计时。
- `ink-ref/`：Ink 的参考帧（PPM）。`inkmotion/`：Ink 逐帧渲染序列。

**怎么重新录制**
- `godot --path godot -- --capture <dir> [--views] [--renderer gdgs|native]`：截图。
- `--tour 6`、`--tour 3 --still`（配合 `--write-movie`）：录屏。
- `--gallery [--bench out.json]`：同屏规模测试。
- `--bench out.json`：逐场景计时。
- `tools/compare.py`：对比图和分数。
- `tools/sidebyside.py`：左右对比视频。
- 误差热力图：对 Ink 参考帧和截图求逐格差，大于 32/255 的标白（实验中用 Python 临时生成，可按需做成脚本）。

**可做 MG 动画的概念**
- splat 的 16 个 float；
- 3DGS 的软边与 Ink 的 smoothstep 硬边对比；
- 线性混合与 sRGB 混合；
- GDGS 的 tile 排序与 Ink-native 的深度测试；
- 风速积分漂移；
- 菲涅耳反射；
- 屏幕空间 AO 的 8 个采样点。
