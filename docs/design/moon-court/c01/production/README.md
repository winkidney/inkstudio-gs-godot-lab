# C01-A01 可编辑模型与 s15

[回到定稿基准](../README.md) · [Blender 源模型](c01-authored.blend) · [零件编号回读](model-check.json) · [调教过程和实机对照](TUNING.md)

Blender 中保留 13 个装配集合和全部 468 个原始 ID。531 个网格含原件与可独立调整的瓦脊、檐灯格与桂树细化件。新增细节仍归到原件编号，网格的原点保留冻结的装配坐标。P02-001 在 Blender 中仍是可编辑的水位体，在 Godot 中由 0.65 m 水位的实时光学层呈现。生产帧使用偏转 20° 的展示机位，使反射光路越过月阁侧方。定稿 CAD 及其多视图未改。

Ink 和 Godot 共用静态形体和参数，各自求解时间。静态 Splat 由模型真实三角面生成，不采样定稿 PNG 或已渲染的帧。天空和远山是背景层，满月是场景中的发光体，桂岛、月阁、檐灯和月盘由同一水面实时镜像。Native 下两朵落花以 30 Hz 求首碰，入水的第一朵产生受湿区裁剪的涟漪，第二朵落到桂岛即停止。兔耳、呼吸和回头也按同一周期实时求值。GDGS 只提供静态形体和水面颜色的对照，不执行 Native 的反射、落花或兔骨骼。

## 轮廓和留白

Splat 数据包使用第 2 版。矩形面去掉 CAD 三角剖分的对角线，再沿两个切向布置独立的高斯半径，边缘收紧覆盖。弧边、瓦、岩面和桂冠用真实三角面内的扫描行。CAD 和 Blender 装配几何不变。回廊下的暗部由屋顶几何遮挡求得，水面仍是实时镜面，压低反射强度以保留深蓝留白。

与冻结模型同机位分开测剪影，栏杆外溢由 3,174 个画格减到 611 个，回廊由 2,001 减到 315 个。两者在 CAD 内的覆盖均超过 99.8%。改前改后和两路验收数据在 `records/moon-readability/C01-A01/`。纯几何采样可用 `python3 -I -B tests/test_moon_surface.py` 验证。

## 复现

在项目根目录执行。常规导出读取已生成、带校验值的静态 Splat 数据，不依赖 Blender。

```sh
node tools/export-ply.cjs scenes/moon-court.js godot/assets/s15
godot --headless --path godot --import
godot --path godot -- --only s15 --still
```

修改 Blender 网格生成规则后可直接重建 Blender 文件和 Splat 输入。模型输出到 `records/moon-model/c01-authored.blend`，重建和回读都在 Blender 5.2.2 LTS 上验证。

```sh
blender -b --factory-startup --disable-autoexec -noaudio --python-exit-code 3 --python tools/moon-model.py
blender -b --factory-startup --disable-autoexec -noaudio records/moon-model/c01-authored.blend --python-exit-code 3 --python tests/verify_moon_model.py
```

以下检查使用固定版本 Ink、Godot 4.7.2 Forward+。最后三项需要可用的图形会话。

```sh
out="$PWD/records/moon-verify"
mkdir -p "$out"
node tests/make_moon_reference.cjs "$out/state.json"
godot --headless --path godot --script ../tests/check_moon_state.gd -- "$out/state.json"
python3 -I -B tests/render_moon_cycle.py "$out/ink" --jobs 4
godot --path godot -- --frames "$out/ink/manifest.json" "$out/godot" --only s15
python3 -I -B tools/sidebyside.py "$out/ink" "$out/godot" "$out/comp" --threshold .95
godot --path godot --script ../tests/check_moon_controls.gd -- --only s02,s15 --still --moon-evidence "$out/controls"
godot --disable-vsync --path godot -- --bench "$out/perf.json" --only s15 --still
```

场景对拍以 Ink 原生画格统计每个像素的最大通道差，`match32` 是差值不超过 32/255 的比例。它只衡量 Ink CPU 到 Godot 的移植一致性，不等于概念图复刻分数。角度变化后的瓦面、石岸、桂冠轮廓和反光宽度仍与概念图不同。本地验收图与两轮调整记录见 `records/moon-execution/C01-A01/`。
