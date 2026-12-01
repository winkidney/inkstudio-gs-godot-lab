# s20 守窑龙 · 吐息点窑

本次增加 8 秒动作，不改 L05-A01 的 CAD、窑口、烟口、底盘、尾巴或静态泼溅。旧 Ink 对拍仍走原始的呼吸路径。普通 Native 浏览会循环这段演出，导演时间轴需显式选择 `performance: kiln_breath`。旧时间轴不受它影响。

## 动作

| 时间 | 镜头 | 动作 |
| --- | --- | --- |
| 0–1.90 s | 正前 3/4 全景 | 原相位起步，抬头，拉开颈部和窑的距离，瞄准窑口 |
| 1.90–3.167 s | 同方向近景 | 张口，火从嘴口变成宽焰，收束进入窑口，前溅火星落到盘面再弹开 |
| 3.167–4.27 s | 全景 | 窑门再亮时原烟口喷出火舌和火星，火光打到龙颚、胸口和炉缘 |
| 4.27–8.00 s | 同一全景 | 火势回落，火星熄灭，头颈落回原位，恢复旧呼吸相位 |

火焰在 3D 深度缓冲内绘制，只用 s20 已有的火色与全局量化、抖动。没有后期辉光。窄火芯穿过原窑口，外焰在外部扩宽后退入原开口。受光按四个动作相位预计算 CAD 射线遮挡，再随演出插值。火星用 120 Hz 固定步进与旧装配求交，并按 60 FPS 记录。

## 实装与复跑

1. 从项目根运行 `python3 tools/s20_rig/export_cage.py --out records/showreel/gate-06-s20-rig`。原 CAD 回读、固定安装接合与连续碰撞的许可范围见 [动作笼说明](../../../tools/s20_rig/README.md)。
2. 运行下列命令生成数据包、导出并复核。需要 NumPy、Numba、SciPy、Pillow 和 Node。首次用图形 Godot 导入新资源。

```sh
rig=records/showreel/gate-06-s20-rig/builder-compat
out=records/showreel/gate-06-s20
rtk proxy env NUMBA_CACHE_DIR=/tmp/ink-s20-numba OPENBLAS_NUM_THREADS=1 \
  python3 tools/build_kiln_performance.py --poses "$rig/poses.f32" --pose-manifest "$rig/poses.json" \
  --out scenes/legendary-data/s20/performance --proof "$out/geometry.json"
rtk proxy node tools/export-ply.cjs scenes/kiln-guardian-dragon.js godot/assets/s20 --t 0
rtk proxy python3 -B tests/check_kiln_performance.py
```

3. 使用 Godot 跑 `--fixed-fps 60 -- --only s20 --showreel <绝对路径>/tools/showreel-kiln.json <空输出目录>`；用 `tools/showreel.py bundle <输出目录> --rgb-master` 输出 1080p60。在相同引擎和 GPU 上执行两次，用 `tools/showreel.py compare` 对比帧哈希。
4. 启动参数 `--only s20 --still --bench <输出 JSON>` 测 900×620 动画，另加 `--no-fx` 跑独立的关特效样本。用 `--only s20 --no-fx --views --capture <输出目录>` 验证与 b74b261 的五张原捕获是否逐像素一致。

本次验收证据在 `records/showreel/gate-06-s20/`。`tests/check_kiln_performance.py --record <证据目录>` 会复核调色板、同机位变化量、循环首尾和无特效基准。s20 旧背脊方块留给第一批统一质检，本步不改背脊、翼、尾或窑。
