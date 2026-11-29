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
6. `world.atmosphere`：`fog` 型均匀介质按 `T = exp(-density·L)`、`field` 型密度场按 Ink 的 step 沿视线步进（受光场只计 `volumeLighting.ambient`），
   都按 Ink 机位烘焙进 splat 颜色；背景由 `ink_sky.gdshader` 实时计算（field 先采样成 3D 网格 `fieldN.bin`），并叠加 `skyEnvironment.defaults` 渐变。
7. `--dyn-frames N`：从 `--t` 起再模拟 N 帧，被 anim 系统改写的行（fourth-gate 的 24-cell、gear-lantern 轨迹线、cabinet 小兽）从 PLY 移出，
   逐帧存 `dyn.bin`，Godot 每帧切换 MultiMesh buffer 播放（30 fps 循环）。
8. `world.cameraRig`（gear-lantern）导出 8 s 相机轨迹，动画模式下回放，代替通用环绕。
9. 渲染器二选一（R 键 / `--renderer native`）：默认 GDGS；`native` 用 `ink_splat*.gdshader` 把同一批行画成 MultiMesh——
   顶点阶段做 EWA 协方差投影，实心行 alpha scissor + 深度测试（不需要排序），软行混合；中心在相机后或 1.3 倍视锥外剔除。
10. Godot：GDGS `GaussianSplatNode` 渲染到低分辨率 SubViewport（900×620 / px），`pixel_post.gdshader` 做调色板量化 + 4×4 Bayer dither。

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

## 结果（2026-11-29，RTX 4070 SUPER，Godot 4.7.2）
match32：`tools/compare.py` 在 Ink 美术网格上统计颜色最大通道差 ≤ 32/255 的格子占比（像素后处理开启）。
GPU：`--bench` 测得的 splat 视口渲染时间，120 帧均值；GDGS 数值两次运行间波动可达 ±1 ms，仅作量级参考。

| 场景 | 静态 splats | 运动粒子 | match32 GDGS | match32 native | GPU ms GDGS | GPU ms native |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| s01 flooded-shrine | 17,675 | 0 | 0.944 | 0.941 | 0.20 | 0.10 |
| s02 water-garden | 32,252 | 0 | 0.898 | 0.915 | 0.85 | 0.36 |
| s03 wet-spillway | 48,865 | 0 | 0.940 | 0.938 | 2.26 | 0.87 |
| s04 rooms-and-caves | 23,554 | 0 | 0.956 | 0.961 | 1.17 | 0.85 |
| s05 lighthouse-mist | 100,171 | 0 | 0.755 | 0.755 | 2.69 | 2.94 |
| s06 lantern-squall | 130,953 | 1,700 | 0.759 | 0.766 | 1.91 | 2.78 |
| s07 rain-cistern | 93,063 | 850 | 0.697 | 0.701 | 2.75 | 0.76 |
| s08 fourth-gate | 22,802 (+787 dyn) | 0 | 0.861 | 0.861 | 3.27 | 2.31 |
| s09 gear-lantern | 20,841 (+44 dyn) | 0 | 0.957 | 0.959 | 2.64 | 0.88 |
| s10 cabinet | 75,917 (+40 dyn) | 0 | 0.750 | 0.747 | 1.37 | 1.77 |

s06/s07/s08 有动画，截图时刻与 Ink 参考帧不同，分数偏低是预期的。
结论：Ink 的实心 splat 是硬边的，用深度测试 + alpha scissor 的 MultiMesh 就能得到与排序式 3DGS（GDGS）同等的画面，且多数场景更快；GDGS 的优势在软/半透明内容和标准 3DGS 生态。

## 已知差异
- lighthouse-mist：field 雾已移植，但灯塔光束与灯光的内散射（`volumeLighting` 的 points/spots）未移植；雾按作者机位烘焙，环绕时略不匹配。
- rain-cistern 背景：Ink 的雨幕/天气渲染（weatherBinding、降水覆盖）让天空偏亮，Godot 里仍是深色 bg。
- cabinet 的玻璃罩、光柱、烟是 Ink 的选择性透明/非实心渲染，Godot 里偏亮偏实。
- water-garden 池水反射（`world.reflections`/`water`）、轮廓线、Ink 的 ramp-aware dither 未移植；Godot 用通用 Bayer dither。
- fourth-gate 齿轮盘面的同心环不是 splat（Ink 曲线渲染），未移植。动态帧为 3 s 循环，循环点可能跳变。
- s06/s07 的降水在 Ink 中还受风场 `precipitation.pose` 影响；Godot 用基础 kind 2/15 公式，无风偏。

## 验证方式
- `godot --path godot -- --selftest`：逐场景模拟全部快捷键（P/O/R/↑/↓/→），断言渲染器可见性与后处理状态。
- 干净克隆复现：`git clone` → `tools/bootstrap.sh` → `tools/export-all.sh` → import → capture，与工作区截图差异 < 0.6% 像素（雨雪场景因动画时刻不同约 3%）。
