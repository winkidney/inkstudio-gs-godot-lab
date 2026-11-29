# 构建与运行

在本目录执行。需要 Node ≥18、Godot 4.7（Forward+）、Python3 + Pillow（仅对比图）。

- `tools/bootstrap.sh`：按 `tools/vendor.lock` 克隆 Ink Studio 与 GDGS 到 `vendor/`。
- `tools/export-all.sh`：10 个场景 → `godot/assets/sNN/`（PLY、style.json、sprite 图集）+ `records/ink-ref/sNN.ppm`。
- `godot --headless --path godot --import`：导入 PLY（导出后必须执行）。
- `godot --path godot`：场景浏览器（←/→ 切换，左键拖拽环绕/滚轮缩放/右键平移，F 复位，P 像素后处理，O 自动运镜，↑/↓ 像素尺寸，R 切换 GDGS / Ink-native 渲染器）。
- `godot --path godot -- --selftest`：模拟全部快捷键的冒烟测试；`--renderer native` 可加到任一模式。
- `godot --path godot -- --capture "$PWD/records/godot" [--views]`：逐场景截图后退出（需要显示环境；`--views` 加拍侧/背/俯视）。
- `python3 -I tools/compare.py`：生成 `records/compare/` 对比图（Ink CPU | Godot 像素 | Godot raw）与 `scores.json`。
- `godot --path godot -- --bench "$PWD/records/bench.json"`：逐场景测 splat 视口渲染时间；`--gallery` 把 10 个场景同屏测规模。
- `godot --path godot --write-movie "$PWD/records/tour/tour.avi" --fixed-fps 30 -- --tour 6`：每场景环绕 6 s 录屏。
- 动态对比：`node tools/ink-frames.cjs <scene> records/inkmotion/sNN --t T`（见 export-all.sh 的 T）→ `--write-movie records/godotmotion/f.png --fixed-fps 15 -- --tour 3 --still` → `python3 -I tools/sidebyside.py`。

`godot/addons/gdgs` 是打过补丁的 GDGS v3.3.0（见 `tools/gdgs-ink-alpha.patch`），不要用上游覆盖。
设计与已知差异见 `docs/agent-project-notes.md`。
