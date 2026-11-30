# 岩樱参道 · 落樱

[12 秒循环实拍 WebP](evidence/s18-petals.webp) · [单帧实拍](evidence/s18-petals-still.webp)

第一稿装配固定在 `1481ff4`。这次只增加运行时落樱，不变更 CAD、Blender、箱庭构图、日照或石灯。

## 调校与实现

花瓣从 CAD 花冠的下表面离开，按高度和时相错开发生。24 条轨迹分布在 12 秒内，同一时刻只有少量花瓣。用轻横风和不等速翻转表现飘落，粉色取四个相邻色阶。花瓣与实体共享深度，调整机位时树枝和岩面仍能遮住后方花瓣。

导出时，释放点从 P12 花冠的表面样本选取，再用装配的 19,166 个三角形沿轨迹查第一次接触。首段会撞回树冠的释放点不进入配方。接触后短暂停留并淡去，越出岩座的花瓣淡出。运行时按时钟求位置和方向，配方不存放逐帧位置或截图。Ink 与 Native 独立求值。GDGS 继续用于静态对照。

## 实测

- 360 tick 的循环含首尾共 361 帧。Ink／Native 最低 `match32` 0.993104，主、侧、背、俯四个机位也全部超过 0.99。首尾实拍一致，每帧效果改变 38–82 个像素格。
- 24 条轨迹里有 23 条触及装配几何。关闭落樱后，四个机位及主机位未像素化的画面均与基准逐像素一致。PLY、Native 静态数据和日照几何哈希保留。
- RTX 4070 SUPER，隔离 X11 会话，900 × 620 窗口各取 900 帧。落樱开启时平均 66.43 FPS，P95 17.85 ms。关闭时平均 65.34 FPS，P95 17.77 ms。这组结果用于确认整景仍超过平均 60 FPS，不用于估算亚毫秒级的单项开销。
- 18 景切换及快捷键烟测通过。s16／s17 的六个 Ink 额外机位与原记录逐字节一致。[验收数值](evidence/petals-qa.json)

## 查看与复测

从仓库根目录运行。`--still` 只固定镜头，落樱照常播放。追加 `--no-fx` 可对照提交前的无特效画面。

```sh
node tools/export-ply.cjs scenes/rock-sakura-shrine.js godot/assets/s18 --t 0
godot --headless --path godot --import
godot --path godot -- --only s18 --still
```

逐帧对拍从 tick 0 到 360，用相同的时钟，不锁定 Godot 到参考坐标。

```sh
trial="$PWD/records/rock-sakura-shrine/petals"
node tools/ink-frames.cjs scenes/rock-sakura-shrine.js "$trial/cycle/ink" --scene s18 --t 0 --frames 361 --fps 30
godot --path godot -- --frames "$trial/cycle/ink/manifest.json" "$trial/cycle/native"
python3 -I tools/sidebyside.py "$trial/cycle/ink" "$trial/cycle/native" "$trial/cycle/compare" --threshold .95
```

`tests/check_falling_sakura.py` 使用该记录目录和原版实拍，另核对四机位、关闭效果后的像素、循环首尾与开启落樱时的性能。
