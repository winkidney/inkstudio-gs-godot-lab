# Ink Studio → 3DGS → Godot 实验笔记

## 管线
1. Ink Studio（MIT，`vendor/ink-studio`）场景 `build(seed)` 得到 world；有动画的场景用 1/30 s 固定步长推进到 `--t` 后冻结。
2. `tools/export-ply.cjs` 把 world.data（每 splat 16 float：`[x,y,z,density][c00,c01,c02,rgb][c11,c12,c22,kind][phase,speed,range,extra]`）
   写成标准 3DGS binary PLY：协方差 Jacobi 特征分解 → `scale_*`(log σ) + `rot_*`(w,x,y,z)；packedRGB（R 在低字节，已是烘焙光照后的调色板色）→ `f_dc`。
3. 同一帧调用 Ink `render()`：取美术像素尺寸 `px`、最终调色板（含 look 额外色）和参考图 `records/ink-ref/sNN.ppm`。
4. `world.spriteSurfaces`（草地、齿轮盘面、铭牌等 3D 像素贴片）另存 `sprites.rgba` + `sprites.bin`（x,y,z,u,v 三角形列表），Godot 里建 ArrayMesh（unshaded、nearest、alpha scissor）。
5. Godot：GDGS `GaussianSplatNode` 渲染到低分辨率 SubViewport（900×620 / px），`pixel_post.gdshader` 做调色板量化 + 4×4 Bayer dither。

## 关键映射（已验证）
- Ink 不透明度不是标准高斯：`g = density·exp(-½m²)`；`density ≥ 1` 为 solid，alpha = `.99·smoothstep(.38,.62,g)`（硬边）；否则 `min(.99,g)`；`m² > 9` 截断。来源 `src/contribution-rules.js`、`cli/render.js`。
- 默认导出把 density 编码进 opacity：solid → `0.5 + density/8`，非 solid → `density/2`；GDGS 两个后端的着色器加了 `ink_alpha` 解码（`tools/gdgs-ink-alpha.patch`）。所以这些 PLY 只能用本项目的 GDGS 副本渲染。
- `--soft` 导出为普通 3DGS（σ 放大到 Ink 硬边半径、opacity=density），可用于上游 GDGS 或其他查看器，但边缘发虚。
- GDGS 导入时把点云按 float32 均值重心化且不保存该值；导出器记录 `style.json.center`，Godot 端把节点放回该位置。
- GDGS 对单位变换的节点自动绕 Z 转 180°（COLMAP 约定）；Ink 已是 Y-up，加载后重设变换。
- Ink 相机：eye = target + dist·[cos p·sin y, sin p, cos p·cos y]，垂直 FOV 38°；与 Godot `look_at` 一致（splatId 实测误差 < 1 美术像素）。

## 场景（tools/export-all.sh）
s01 flooded-shrine · s02 water-garden · s03 wet-spillway · s04 rooms-and-caves · s05 lighthouse-mist ·
s06 lantern-squall(t=2) · s07 rain-cistern(t=2) · s08 fourth-gate(t=3，齿轮由动画渐显) · s09 gear-lantern · s10 cabinet(t=2)。
淘汰：celestial-estuary、starfall-window、red-spring——主体是绘制背景/天空，不是 splat。

## 已知差异
- 未移植：Ink 的大气层/雾（lighthouse-mist 的雾罩、雨雪粒子的运动学位置）、水面反射（water-garden 池水）、轮廓线、Ink 的 ramp-aware dither。
- 只导出单帧；Ink 的 motion kinds（phase/speed/range）与 anim 系统未在 Godot 中驱动。
