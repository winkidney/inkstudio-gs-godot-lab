# s14 全量 PixelFX 目录

选择 s14 后按 F4。可以按名字、分类或 ID 筛选，选中后立即播放。关闭目录后按空格重放，目录内用 Replay，Stop 结束并清掉效果，Courtyard 恢复原有篝火、萤火虫与空格触发霜爆。带原作者角色演出的条目可以切 Act。Sound 默认关，开启后重放即可听到固定版本的原声。固定源中 179 项有声，原作者标为静音的效果不补造声音。离开场景、切到 GDGS 或关闭特效都会释放播放实例和音频。

可用 CLI 直接打开任一条目。以下命令依赖 README 的场景生成与 Godot 导入步骤。

```sh
godot --path godot -- --only s14 --fx moves/holy-smite --fx-act
```

## 源与接入边界

源是 PixelFX 仓库固定版本 `88eeaaf3033987843265eb81f6061510c0dd664d` 的 Godot Particle 版，244 个效果场景、73 个附带角色演出，以及有源声音。它本身已经是旧 JS 像素效果的原生粒子重做。这里还原的是固定 Particle 源里实际制作出的节点、时间和效果，不把它误报为与旧 JS 版任意条件逐像素一致。

`docs/third-party/pixelfx-godot-catalog.json` 记录 244 个 ID、完整运行时文件 SHA-256 和 Godot 4.7.2 两处无算术变化的 shader include 命名兼容。根 LICENSE 和 NOTICE、声音说明与作者素材一同保留，不依赖上游编辑器插件或构建器。无参数只校验当前文件，指定本地源仓路径则按 pin 复原。

```sh
python3 -I -B tools/sync_pixelfx_catalog.py
python3 -I -B tools/sync_pixelfx_catalog.py ../pixelfx-godot
```

原三项庭院效果与可搜索目录是两个模式。目录按需加载一个源场景，分开读取原始有序颜色与覆盖率。后者排除原 2D additive 写入的伪不透明 alpha，保留真正 2D 局部发光，同时不把光投到 splat。两个通道共用同一个 2D 粒子世界和时钟，在一张有真实深度的板上合成回原生 Ink 艺术视口，由原有像素网格与调色板量化输出。世界中的机位、实体遮挡和调色板会改变最终画面，目录条目的原始 2D 源层与最终庭院画面是不同验收对象。

## 验收

固定源逐条实跑覆盖 244 项特效、73 项原作演出变体。独立实例与庭院内原始 Canvas 的 3,669 个采样帧逐字节相同。合入工作区后再次通过 F4 筛选、重播、原声和旧三项用例，前景遮挡 841 个 art 格且无泄漏。关特效后与 Ink 原机位的 `match32` 为 0.997297491，与上一版相同。本地记录在 `records/full-port/fx-completion-2026-11-30/s14/`。

必须使用 Forward+ 窗口，不用 headless 替代画面。可在独立 Xvfb 会话进行。先用旧 s14 用例验证原三项、空间遮挡与关特效不改底景，再逐项采样，与独立固定源实例比较原始 Canvas 像素。生产场景同时检查真实庭院可见、源动画变化传到庭院、结束或停播、Space 重放，以及关特效后底景逐字节恢复。

```sh
out="$PWD/records/full-fx/all"
godot --path godot --script "$PWD/tests/check_s14_fx.gd"
godot --path godot --script "$PWD/tests/check_s14_catalog_controls.gd" -- --only s14 --still
godot --disable-vsync --fixed-fps 30 --path godot --script "$PWD/tests/check_s14_catalog.gd" -- \
  --only s14 --still --fx-check-acts --fx-check-images --fx-check-out "$out" > "$out.log" 2>&1
python3 -I -B tools/check_pixelfx_catalog_report.py "$out/report.json" --engine-log "$out.log"
```

每项后立即写出 `cases.jsonl`。中止或个别失败时可以用 `--fx-cases category/id,category/next` 和另一个输出目录重跑。汇总命令接收多个报告，后面的记录覆盖相同 ID 和演出类型，不会把缺项计算为通过。源、目标同时漏渲染时也可能逐字节相同，因此每批同时检查 Godot stderr，shader 或脚本错误会让该批无效。截图与实跑 JSON 只进 `records/`，不提交到源代码仓库。
