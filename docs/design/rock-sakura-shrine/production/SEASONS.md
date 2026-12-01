# 岩樱参道 · 四季延时

实装保留 R01-A01 的原装配、箱庭机位和远景。夏绿、秋红、冬雪使用独立季节资源。没有改原 CAD、Blender、PLY、原生静态 splat 或旧落樱配方。Native 浏览循环播放。在导演模式，只有选了 `performance: shrine_seasons` 的 s18 镜头才播放四季，不影响旧时间轴和 Ink 对拍。

| 时段 | 画面 |
| --- | --- |
| 0–0.75 s | 原版春樱、原照明和原落樱，首帧从原春相位 0 开始 |
| 0.75–2.36 s | 春瓣从树冠卷向右方并落到阶上，六组冠簇错时转绿 |
| 2.36–3.52 s | 暂停在夏绿，让观众看清树冠和阶面 |
| 3.52–5.42 s | 秋色从后到前推来，秋叶落到岩肩与踏步 |
| 5.42–8.43 s | 冠簇退去，原树枝露出。积雪先上瓦、后上踏面，真实遮挡；不作空中降雪 |
| 8.43–9.60 s | 低处先融、屋面最后露瓦，9.40 秒起恢复精确的原春相位 0 |

原生画格 480×270，9.6 秒，60 FPS，最近邻整数四倍输出 1920×1080。新物件使用同一 3D 视口、深度和像素调色。夏绿七色只在夏相有效，秋冬仍走原色表，没有软泛光或场景外贴片。

## 复跑

从仓库根目录运行。季节数据用 Node 和 CAD ZIP 重建，风轨迹用 Python 和 NumPy。见[季节表和雪资源](SEASONS-DATA.md)及[风轨迹](../../../../tools/s18_wind.md)。

```sh
rtk proxy node tools/export-ply.cjs scenes/rock-sakura-shrine.js godot/assets/s18 --t 0
rtk proxy godot --headless --path godot --import
rtk proxy godot --path godot -- --only s18 --still
rtk proxy godot --path godot --fixed-fps 60 -- --only s18 \
  --showreel "$PWD/tools/showreel-shrine.json" "$PWD/records/s18-take"
rtk proxy python3 tools/showreel.py bundle records/s18-take --rgb-master
```

附加 `--no-fx` 保留与旧版相同的关闭效果行为。原 `--frames` 不播放四季，仍跑旧落樱。在本轮验收目录 `records/showreel/gate-07-s18-formal/`，可用 `python3 -B tests/check_s18_season_reel.py <目录> --with-video` 重审调色板、两遍录制、首尾、老版逐帧回归和整数放大。硬件为 RTX 4070 SUPER，在实显 900×620 环境下分别使用 `--only s18 --still --bench <path.json>` 与追加 `--no-fx` 跑完整循环。
