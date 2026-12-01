# W02-A02 · 库库尔坎金字塔

获批的 B 组已替换唯一入口 `s17`。保留原 12 × 12 m 底盘 P01 两件和九层阶台。阶台层高 449–502 mm，净退台 208–294 mm。阶梯、连续栏墙和蛇首按同一读图标尺配合。栏墙外面为竖直的试验近似，保留每跑 45 级踏步。这是按测绘资料归一化的箱庭，不是遗址点云复原。

[测绘读数和归一化](survey-profile.json) · [可编辑 Blender](W02-A02.blend) · [总装多视图](multiview.svg) · [总拆件](exploded.svg) · [逐件坐标和偏移](parts.csv) · [逐件 DXF 和图纸索引](../../../../../records/world-wonders/final-s17/cad/W02-A02/index.html) · [完整 CAD 包](../../../../../records/world-wonders/final-s17/W02-A02-cad.zip)

## 春分光路和镜头

日光取 2026-03-20 当地时 `UTC−06:00` 的几何太阳高度、方位，按遗址北轴转换到装配坐标。GPU 和 Ink CPU 都用建筑真实三角面求遮挡，亮斑不是预烘遮罩。环境底光和天空填光一起降到原来的 0.72 倍，保留基准直射色与方向。最后 4° 太阳高度内渐隐直射强度，低于几何地平线不再直射。背景远景不参与投影。

[单景时间轴](../../../../../tools/showreel-s17.json) 使用 480×270 内画格和 60 FPS。太阳表从当地 16:00 起按分钟采样，旧表 16:45 以后的采样角度保持不变。前 1.4 秒全景推进，随后 2.6 秒固定在北阶近景，把当地 16:37–16:58 的进光变化压缩呈现。同机位实扫中，连续高光约从 16:40 起随台阶投影移动分开，在 16:40、16:47、16:52、16:54、16:58 分别辨出 1、2、3、4、7 段。16:58 在成片第 240 帧，太阳真方位 264.390°、几何高度 14.894°。继续保持近景 2.3 秒，之后退至全景并推到 18:03 收光。

`--no-fx` 仍基于 W02-A02、0.72 填光和 16:58 固定日照，不受导演表扩充影响。`--wonder-no-sun` 才关闭直射，不能用它代替基准。常规浏览保留独立 8 秒测试循环。

[最新逐段实扫和成片证据](../../../../../records/showreel/gate-08/s17-progress/review.md) · [首次验收的高潮 480×270](evidence/formal/climax-480.webp) · [450×310 预览](evidence/formal/climax-450.webp) · [填光前后](evidence/formal/ambient-comparison.webp) · [原验收数值](evidence/formal/quality.json)

## 重建与复核

CAD 使用 NumPy、Shapely 2.1 和 ezdxf 1.4.3。Blender 与 Godot 工具版本见[本轮验收记录](../../../../../records/showreel/gate-06-s17-formal/acceptance.md)。

```sh
rtk proxy python3 -B tools/wonders_cad.py s17
rtk proxy blender -b --factory-startup --disable-autoexec -noaudio --python-exit-code 7 --python tools/wonders_model.py -- s17
rtk proxy blender -b --disable-autoexec -noaudio records/world-wonders/final-s17/model/W02-A02/W02-A02.blend --python-exit-code 7 --python tools/wonders_model.py -- s17 --verify
rtk proxy node tests/check_wonders_sun.cjs records/world-wonders/final-s17/geometry.json
rtk proxy node tools/export-ply.cjs scenes/kukulcan.js godot/assets/s17 --t 0
rtk proxy godot --headless --path godot --import
rtk proxy godot --path godot --fixed-fps 60 -- --showreel "$PWD/tools/showreel-s17.json" "$PWD/records/s17-new-take"
rtk proxy python3 -B tools/showreel.py bundle "$PWD/records/s17-new-take" --rgb-master
```

W02-A01 旧版只保留在 Git 和 [记录目录](../../../../../records/showreel/gate-06-s17-formal/archive/)。B 组首次验收的 [独立试验记录](../../../../../records/showreel/gate-05-s17-b-geometry/acceptance-stage1.md) 和证据未覆盖。
