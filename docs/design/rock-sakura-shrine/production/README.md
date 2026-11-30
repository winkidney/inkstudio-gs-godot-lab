# 岩樱参道 · 第一稿生产版

**R01-A01 / s18**，2026-12-01。保留第一稿的紧凑底座、双段石阶、斜岩、单开间小木社、一株樱树和一盏未点亮的石灯。没有采用第二稿的扩地、大社殿或沿路四灯。

本页记录第一稿装配基准。运行时效果另见[落樱](PETALS.md)。

![Godot Forward+ 像素实拍](evidence/s18.webp)

[第一稿原图](../concepts/r01/rock-sakura-shrine.png) · [侧视](evidence/s18-side.webp) · [背视](evidence/s18-back.webp) · [俯视](evidence/s18-top.webp) · [Blender 预览](evidence/s18-blender.webp) · [同机位对拍](evidence/s18-compare.webp)

## 装配与制作记录

- [制作基准](BASELINE.md) · [全套 CAD 与拆件 ZIP](R01-A01-cad.zip) · [可编辑 Blender 模型](R01-A01.blend)
- 从 ZIP 中打开 `R01-A01/index.html`。总装放五向图、组装和拆件 DXF。13 个对象各有单独五向、拆件和组装图，222 个实体同时有独立三视和 DXF。`parts.csv` 按 ID 记录毫米制定位、包围尺寸、拆件偏移和回装路径。
- 初版灰模显示，机位裁了岩顶和右侧花冠，支承墙把两段石阶分成了两座孤岛。修订先补阶侧四块承托岩和岩隙背板，再放宽正交取景。屋顶补板贴合屋面曲线，消除了出现在瓦面上的木条。花冠改成相互咬合的大体块，避免压成多层薄片。修订后重新生成、回读全部 CAD，再从冻结几何重建 Blender。
- Godot 用 450 × 310 像素网格承接 140,585 个带零件 ID 的表面样本。减少高频纹理，靠岩面切角、檐影和花冠分层辨认轮廓。远山下移并减弱边缘对比，空气层保持在模型背后，不盖住底座。

## 实测

| 验收项 | 当前结果 |
| --- | --- |
| CAD | 13 个装配对象，222 个封闭实体，264 份 DXF 无错误，最大回读偏差小于 0.000001 mm |
| Blender | 222 个 ID 一一对应，坐标最大差 0.000496 mm |
| CAD 参道探针 | 下段 5 级、上段 9 级，中央通道 28 个取样点均落在对应踏面上且无遮挡 |
| 主／侧／背／俯视 `match32` | 0.993183 / 0.997168 / 0.998007 / 0.993857，投影皆未裁切箱庭 |
| 固定春日 | Native 从 19,166 个装配三角形求日照，日照开关改变 50,439 个像素格，窗口左边背景区不变。0 至 8 秒每秒取样 1 次，9 张 Native 截图逐像素相同 |
| 整景性能 | RTX 4070 SUPER，Forward+，900 × 620，900 帧平均 73.14 FPS，P95 15.768 ms |
| 回归 | GDGS 静态对照已实拍，s16／s17 八个机位回归和 18 景切换及快捷键烟测通过。s16／s17 再生成的几何与原文件逐字节相同 |

分数衡量 Ink 和 Native 的同机位像素一致性，不是概念图复刻分数。此处记录的基准未加入落樱。石灯未加发光，场景没有昼夜循环或玩家物理。艺术验收仍以实拍观感为准。

[CAD 回读](cad-check.json) · [Blender 复开核对](model-check.json) · [几何遮挡取样](sun-proof.json) · [关闭直射光对照](evidence/s18-no-sun.webp) · [验收数值](delivery.json)

## 启动与复测

已有导出资源时，从仓库根目录运行。左键拖拽环绕，F 回到原机位，R 切换 GDGS。

```sh
godot --path godot -- --only s18 --still
```

重做生产资产需要项目的 Ink 依赖、Python 的 NumPy／Shapely ≥2.1／ezdxf，以及 Blender 5.2。CAD 回读成功才会进入模型构建。

```sh
python3 -B tools/shrine_cad.py
blender -b --factory-startup --disable-autoexec -noaudio --python-exit-code 7 --python tools/shrine_model.py -- --preview
blender -b records/rock-sakura-shrine/model/R01-A01/R01-A01.blend --disable-autoexec -noaudio --python-exit-code 7 --python tools/shrine_model.py -- --verify
node tools/export-ply.cjs scenes/rock-sakura-shrine.js godot/assets/s18 --t 0
godot --headless --path godot --import
```

本轮实拍在 X11 隔离会话完成。原图、视角清单、关闭直射光与 GDGS 对照、9 张稳定性样本以及基准日志位于 `records/rock-sakura-shrine/final/`。`tests/check_shrine.py` 会核对 CAD → Blender → 运行时哈希、像素对拍、参道、实拍和性能数据。`iterations/v1/` 保留初版裁切及大气修订前的画面。
