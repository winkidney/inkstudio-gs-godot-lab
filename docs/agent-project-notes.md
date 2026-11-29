# Ink Studio → 3DGS → Godot 实验笔记

## 管线
1. Ink Studio（MIT，`vendor/ink-studio`）场景 `build(seed)` 得到 world；有动画的场景用 1/30 s 固定步长推进到 `--t` 后冻结。
2. `tools/export-ply.cjs` 把 world.data（每 splat 16 float：`[x,y,z,density][c00,c01,c02,rgb][c11,c12,c22,kind][phase,speed,range,extra]`）
   写成标准 3DGS binary PLY：协方差 Jacobi 特征分解 → `scale_*`(log σ) + `rot_*`(w,x,y,z)；packedRGB（R 在低字节，已是烘焙光照后的调色板色）→ `f_dc`。
3. 同一帧调用 Ink `render()`：取美术像素尺寸 `px`、最终调色板（含 look 额外色）和参考图 `records/ink-ref/sNN.ppm`；
   相机取 `src/camera-lens.js` 的 `frame()` 解析结果（自动取景后的 target/dist、场景自带 fov、正交），写入 `style.json.camera`。
4. `world.spriteSurfaces`（草地、齿轮盘面、铭牌等 3D 像素贴片）另存 `sprites.rgba` + `sprites.bin`（x,y,z,u,v 三角形列表），Godot 里建 ArrayMesh（unshaded、nearest、alpha scissor）。
5. 运动类型 2（雨丝下落）/3（烟、火星上升）/15（雪、叶飘落）的行不进 PLY，写入 `motion.bin`，
   Godot 用 MultiMesh + `ink_motion.gdshader` 逐字复现 `cli/render.js` 中的公式，实时动画（时间偏移 = 导出时刻）。
6. `world.atmosphere` 中 `fog` 型均匀介质：splat 颜色按 Ink 机位烘焙 `T = exp(-density·L)`；背景由 `ink_sky.gdshader` 用同一公式实时计算，
   并叠加 `skyEnvironment.defaults` 的天顶/地平/地面渐变。
7. Godot：GDGS `GaussianSplatNode` 渲染到低分辨率 SubViewport（900×620 / px），`pixel_post.gdshader` 做调色板量化 + 4×4 Bayer dither。

## 关键映射（已验证）
- Ink 不透明度不是标准高斯：`g = density·exp(-½m²)`；`density ≥ 1` 为 solid，alpha = `.99·smoothstep(.38,.62,g)`（硬边）；否则 `min(.99,g)`；`m² > 9` 截断。来源 `src/contribution-rules.js`、`cli/render.js`。
- 默认导出把 density 编码进 opacity：solid → `0.5 + density/8`，非 solid → `density/2`；GDGS 两个后端的着色器加了 `ink_alpha` 解码（`tools/gdgs-ink-alpha.patch`）。所以这些 PLY 只能用本项目的 GDGS 副本渲染。
- `--soft` 导出为普通 3DGS（σ 放大到 Ink 硬边半径、opacity=density），可用于上游 GDGS 或其他查看器，但边缘发虚。
- GDGS 导入时把点云按 float32 均值重心化且不保存该值；导出器记录 `style.json.center`，Godot 端把节点放回该位置。
- GDGS 对单位变换的节点自动绕 Z 转 180°（COLMAP 约定）；Ink 已是 Y-up，加载后重设变换。
- Ink 相机：eye = target + dist·[cos p·sin y, sin p, cos p·cos y]，默认垂直 FOV 38°；与 Godot `look_at` 一致（splatId 实测误差 < 1 美术像素）。
  但 `world.cam` 不是最终相机：gear-lantern 会自动取景、fourth-gate 自带 fov、water-garden 是正交，必须用 `CameraLens.frame()`。
- GDGS 只支持透视投影，正交相机下 splat 不显示；用 5 倍距离的长焦透视模拟（Camera3D fov 下限 1°）。正交半高 = `dist·tangent`。

## 场景（tools/export-all.sh）
s01 flooded-shrine · s02 water-garden · s03 wet-spillway · s04 rooms-and-caves · s05 lighthouse-mist ·
s06 lantern-squall(t=2) · s07 rain-cistern(t=2) · s08 fourth-gate(t=3，齿轮由动画渐显) · s09 gear-lantern · s10 cabinet(t=2)。
淘汰：celestial-estuary、starfall-window、red-spring——主体是绘制背景/天空，不是 splat。

## 结果（2026-11-29，RTX 4070 SUPER，Godot 4.7.2，GDGS Compute 后端）
`tools/compare.py` 的 match32：在 Ink 美术网格上，颜色最大通道差 ≤ 32/255 的格子占比；GPU 为 splat 视口的测得渲染时间（`--bench`）。

| 场景 | splats | 运动粒子 | match32 | GPU ms |
| --- | ---: | ---: | ---: | ---: |
| s01 flooded-shrine | 17,675 | 0 | 0.944 | 0.20 |
| s02 water-garden | 32,252 | 0 | 0.898 | 0.78 |
| s03 wet-spillway | 48,865 | 0 | 0.940 | 2.25 |
| s04 rooms-and-caves | 23,554 | 0 | 0.956 | 1.70 |
| s05 lighthouse-mist | 100,171 | 0 | 0.497 | 4.16 |
| s06 lantern-squall | 130,953 | 1,700 | 0.751 | 3.77 |
| s07 rain-cistern | 93,063 | 850 | 0.692 | 2.61 |
| s08 fourth-gate | 23,562 | 0 | 0.945 | 2.44 |
| s09 gear-lantern | 20,841 | 0 | 0.960 | 2.31 |
| s10 cabinet | 75,933 | 0 | 0.755 | 1.32 |

s06/s07 的分数受雨雪随机时刻影响；s05、s10 低分原因见下。

## 已知差异
- lighthouse-mist 的 `field` 体积雾（噪声、受光）未移植；用均匀盒近似会把画面洗白，已放弃。
- cabinet 的玻璃罩、光柱、烟是 Ink 的选择性透明/非实心渲染，Godot 里偏亮偏实。
- water-garden 池水反射（`world.reflections`/`water`）、轮廓线、Ink 的 ramp-aware dither 未移植；Godot 用通用 Bayer dither。
- s08/s09/s10 的 anim 系统（部件/骨骼姿态在渲染期施加，帧间 data 仅几十到几百行变化）未在 Godot 中驱动，只冻结单帧。
- s06/s07 的降水在 Ink 中还受风场 `precipitation.pose` 影响；Godot 用基础 kind 2/15 公式，无风偏。
