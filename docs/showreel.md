# Showreel 导演模式

用时间轴录制可重复的 Godot 实拍。导演模式的相机和像素后处理都直接渲染到 16:9 画格，既不裁旧窗口，也不拉伸。推荐 480×270 或 640×360，分别最近邻放大 4 倍或 3 倍到 1920×1080。普通浏览及 `--frames` 对拍继续使用原有画幅。

## 录制与导出

需要已导入场景的 Godot Forward+ 图形会话。打包使用有 libx264 的 FFmpeg。

```sh
reel="$PWD/records/showreel/my-take"
godot --disable-vsync --fixed-fps 60 --path godot -- \
  --showreel "$PWD/tools/showreel-sample.json" "$reel"
python3 -I -B tools/showreel.py bundle "$reel" --rgb-master
```

Godot 在一个空目录写原生画格的 PNG 序列及其 SHA-256、相机、场景时钟和事件清单。引擎参数 `--fixed-fps 60` 必须放在 `--` 前，现有粒子与 AnimationPlayer 才会按相同的固定时间步推进。导演不响应浏览器的鼠标和热键。

打包生成编辑器兼容的 `preview.mp4`（H.264 / AAC），以及独立的 48 kHz PCM `audio.wav`。可选的 `master-rgb.mp4` 保留整数放大后的原色，不做色度抽样，并用 ALAC 保留 48 kHz PCM 的每个采样。普通预览只用于观看，不拿编码后的颜色做逐像素验收。

同一工程、设备和时间轴再从新进程写到另一个空目录。比较器重新计算两遍的 PNG 哈希，同时核对每帧相机和已执行事件。

```sh
python3 -I -B tools/showreel.py compare "$take_a" "$take_b" "$report_json"
```

## 时间轴

参考 [示例 JSON](../tools/showreel-sample.json)。每个镜头用 `scene`、与导入场景一致的 `seed` 及整数 `frames` 锁定输入，帧编号从 0 开始。

- `clock.start` 和 `clock.rate` 控制场景相对起相的秒数和倍速。无此字段时按正常速度播放，`rate: 0` 可定住场景。s17 的导演日照镜头使用 16:00 起算的真实太阳分钟；例如 58 对应 16:58。联动特效另走从镜头零帧起算的 60 Hz 时钟，所以法阵能独立播放而把日照留在 17:30。
- `camera` 写相对于原机位的关键帧，`yaw`、`pitch` 用度，`zoom` 大于 1 时拉远，`pan` 是世界坐标的目标偏移。可用 `hold` 指定驻留帧数。同镜头也可改用 `orbit`。它从指定偏航角开始，以 45° 为一站，按 `hold_frames` 和 `move_frames` 走八站。不额外补一帧重复的起点。
- `events` 按镜头内的帧号顺序编排。此版本的画面事件是现有 s14 的 `frost_nova`，`take` 指定原有效果的种子偏移。`sound` 只接受本项目固定 PixelFX 声音库的 `effect` 和 `phase`，可设 `gain_db`。每个 60 FPS 帧对应 800 个采样，音轨从清单里的触发帧对齐，不录系统声音。
- `sound_clip` 使用工程音效清单登记并锁定哈希的短音效。填写 `clip` ID，可设 `gain_db` 和 `pan`，声像范围为 −1（左）到 1（右）。
- 加 `--no-fx` 可关闭旧特效和时间轴事件，仍保留取景时间轴。与历史画面做像素对照时，使用各自原有的 900×620 录制入口，不比较不同宽高比的图片。

## 第一批镜头

- [庭院霜爆](../tools/showreel-courtyard.json) 只改变取景，保留原效果与起拍。[主体环绕机位](../tools/showreel-framing-orbits.json) 分别适配庭院和守窑龙各角度的正交高度。
- [羽蛇日照](../tools/showreel-s17.json)、[守窑龙](../tools/showreel-kiln.json)、[岩樱四季](../tools/showreel-shrine.json) 保持独立可录。
- [PixelFX 三景联动](../tools/showreel-linked-fx.json) 明确选择 `moon_fireworks`、`arena_lightning` 和 `summit_cast`。不设 `performance` 时仍是旧场景。三景重新导出时一并核对受光表对应的 `native.bin` SHA-256。月宫使用原池面反射，斗兽场和法阵只照明各自有限的接收面。视觉板不播放音轨，由 `events` 统一混入原 OGG。

`--only s15 --linked-fx moon_fireworks --still --bench <path.json>` 可在普通 900×620 窗口测持续演出，s16 和 s17 可换成对应的联动名称。加 `--no-fx` 跑对照。s17 关特效时沿用 B 几何的固定 16:58 基准。

## 第二批镜头

第二批按镜头的 `performance` 明确选择。`fx_clock` 控制演出相位，单位为秒，从镜头零帧起独立于 `clock`。支持固定相位另拍机位。普通浏览、原对拍及未选择这些演出的时间轴继续走旧场景。

| 镜头 | 演出名 | 独立时间轴 |
| --- | --- | --- |
| s15 月出、双灯、玉兔捣药 | `moonrise` | [月出](../tools/showreel-moonrise.json) |
| s16 拱影扫过、火把接力 | `arena_daynight` | [斗兽场日夜](../tools/showreel-arena-daynight.json) |
| s19 鲲绕场、遮日和回光 | `whale_eclipse` | [衔日鲲](../tools/showreel-whale-eclipse.json) |
| s21 拨弦、露珠和萤火撞网 | `spider_harp` | [织月蛛](../tools/showreel-spider-harp.json) |

月出和双烟花分别成镜，火把接力和落雷分别成镜。月出仍用 C01 的真实池镜，鲲的光束复用 s05 介质积分，日夜和丝弦的局部照明通过原 CAD 几何定位，统一在原艺术画格调色。

在普通窗口单独运行第二批演出时使用 `--only s21 --performance spider_harp --still`，追加 `--bench <path.json>` 记录至少 900 帧墙钟吞吐。再加 `--no-fx` 可用同机位测底景。导演模式不用 `--performance` 命令行参数，直接从对应时间轴读取选择。

斗兽场四个点火短音效在 f148、f170、f192、f214 依次触发，无持续燃烧音。素材来自 [工程音效清单](../godot/audio/showreel/manifest.json)，可用 `python3 -I -B tools/torch_sfx.py <已创建的输出目录>` 复建。

运行 `python3 -I -B tests/check_torch_audio.py` 可对照火把实际触发帧验证混音偏移和关特效静音。可重复追加 `--take <已打包 RGB 母版的 s16 录制目录>`，直接解码 ALAC 核对成片是否与 PCM 逐样本一致。

## 连续运镜和角落字幕

从已验收的各景时间轴生成连续运镜，不覆盖原镜头、场景时钟或音效触发帧。鲲鹏巡日从遮日转到顺光侧，月宫在移镜中连续过渡桂岛近景的补光。输出目录不入库。

```sh
review="$PWD/records/showreel/review"
python3 -I -B tools/showreel_review.py "$review"
godot --disable-vsync --fixed-fps 60 --path godot -- \
  --showreel "$review/review-axis.json" "$review/take"
```

`review-groups.json` 记录录制分段，`review-captions.json` 保存名称、看点和字幕位置。左上是编号，文字通常在左下，羽蛇镜头放到右下避开阶脚。安装 Pillow 后，传入 `--cjk-font`（Noto Sans CJK 可变字体）和 `--mono-font`（Noto Sans Mono Bold）的文件路径可另外输出透明字幕 PNG。字体、成片与原场景录制素材不随脚本生成或内置。
