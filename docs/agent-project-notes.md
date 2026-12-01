# Ink Studio → 3DGS → Godot 实验笔记

## 传奇生物 s19–s21（2026-12-01）

保留 03 衔日鲲、05 守窑龙、07 织月蛛。由概念四视制作 347 个带 ID 的实体件，455 份毫米制 DXF 全部回读通过。Blender 回装最大误差 0.000513 mm。修正了鲲尾叶的侧视厚度、龙尾遮挡窑口和蛛足埋进岩台的问题。

三景的 12 个机位及 723 个动态帧均过 `match32 ≥ 0.95`，最低 0.996244。实际循环首尾一致，关闭效果回到起相。RTX 4070 SUPER 的 900 × 620 窗口分别实测 78.75、69.66、70.90 FPS。[四视、循环、CAD、Blender 和调教记录](design/legendary-creatures/production/README.md)。

## 岩樱参道 s18（2026-12-01）

按第一稿制作，保留斜岩、小木社、一座鸟居、一株樱树和一盏未点亮的石灯。13 个装配对象共 222 件，264 份毫米制 DXF 回读无错误。Blender 与运行时都跟踪同一 CAD 哈希。

Forward+ 主、侧、背、俯四机位最低 `match32` 0.993183。RTX 4070 SUPER 的 900 × 620 窗口实跑 900 帧平均 73.14 FPS，P95 为 15.768 ms。s16／s17 的八个机位回归与 18 景切换烟测通过。场景版本、全套 CAD、Blender 和调教过程一并归档。[生产与验收](design/rock-sakura-shrine/production/README.md)

运行时追加稀疏落樱，保留原装配。循环 361 帧的同机位对拍最低 0.993104，关闭效果后四个机位与基准逐像素相同。开启效果的 900 帧实跑平均 66.43 FPS。[落樱实拍与复测](design/rock-sakura-shrine/production/PETALS.md)

## 世界奇观 s16／s17（2026-12-01）

从 r02 定稿分别生成罗马竞技场和库库尔坎金字塔。两景共 1,418 个带 ID 的实体件，1,511 份毫米制 DXF 逐份回读无错误。Blender 回装最大误差 0.00049 mm。Ink 与 Native 分别对同一套模型三角面求实时日照，GDGS 只用展示时刻对照。真实画面分别保留五段拱影和八段羽蛇明暗。

每景四个机位和各 241 帧均过 0.95，两轮最低 0.996186 和 0.997699。RTX 4070 SUPER 上，900 × 620 窗口平均分别为 66.93 和 62.85 FPS。旧 15 景与 45 个额外机位回归通过，17 景切换烟测通过。[模型、CAD、调教和复测](design/world-wonders/production/README.md)

## 特效补齐（2026-11-30）

s07 用本机运行的雨滴、风历史和接收面计算池水波纹、石砖溅水、屋檐流到柱脚及两条湿痕的接触事件。屋檐保留精确圆角盒，以补足采样障碍场漏过的擦边落滴。水面反射和椭圆高光共享实时扰动法线。运行时输入是几何和材质参数，不使用对拍帧。

本次工作树在独立 Forward+ 窗口复测。10 个时点的 743 个接触事件与固定 Ink 对齐，向量误差最大 2.82e-7。分别关闭溅水和径流，下游输出最多变化 381 与 2,331 像素，雨停后均退去。镜面反射机位单独关闭高光，输出有 3,570 像素变化。s07 默认、侧、背、俯机位 `match32` 分别为 0.991095 / 0.992995 / 0.991465 / 0.991047，190 个动态帧最低 0.988776（tick 44）。

s14 满足固定源 244 项特效和 73 项原作演出变体的逐项播放验收。独立粒子实例和庭院内原始 Canvas 层的 3,669 个样本逐字节一致。最终 Ink 调色与实际深度另测，合入后前景覆盖 841 art 格且无泄漏。F4 筛选、选播、Space 重播、Act、原声开关和回到原庭院均通过。关闭特效的整景分数 0.997297，与上一版相同。[源、入口与复测命令](s14-pixelfx-catalog.md)

合入后旧 14 景的默认机位与 42 个额外机位全部过 0.95，两个集合的最低值为 0.977842 与 0.966683，场景切换和快捷键冒烟测试通过。本轮不重跑其它场景的完整动态序列。对拍、输入和日志保存在 `records/full-port/fx-completion-2026-11-30/`。以上结果采集于 s15 接入前，月宫后续见 [C01 调教记录](design/moon-court/c01/production/TUNING.md)。

## 并发续做（2026-11-30）

本地检查点 `74484fc` 保存上一轮移植，未推送。本轮按未舍入数值验收。原机位、每个动态 tick 及侧、背、俯三视角均须 `match32 ≥ 0.95`；原机位静态 0.98 只冲两种独立改法。所有参考仍来自固定 Ink，生成结果留在 `records/full-port/concurrent/`。月宫等待概念设计图，视频暂停。

| 场景 | 本轮方法 | 原机位 match32 | 俯视 match32 | 验证 |
| --- | --- | ---: | ---: | --- |
| s05 #1 | 逐片元场景天空反射、波纹和闪点，沿用中心雾 | 0.944283 | 0.930692 | 不单独保留，未过硬门槛 |
| s05 #2 | 上述材质叠加逐像素体积光，积分裁切最后一段 | 0.977842 | 0.966683 | 四机位通过，达到两次上限，静态冲 0.98 搁置 |
| s02 #1 | 实时三池镜像视口和逐列水体光学，船轨道按时钟求值 | 0.978007 | 0.976595 | 四机位通过 |
| s02 #2 | 保留硬边深度遮罩之外的分数覆盖 | 0.979742 | 0.979090 | 四机位通过，保留第二种，静态冲 0.98 搁置 |
| s03 #1 | 按源码在墙壁 splat 上求值目标调色板和毛细湿痕蒙版 | 0.997279 | — | 一次超过 0.98 |
| s06 #1 | 将粒子 billboard 换成 Ink 的 EWA 协方差和方差规则 | 0.980725 | — | 一次超过 0.98，合入后 181 帧最低 0.97968 |
| s07 #1 | 以原降雨和障碍场逐 tick 算落点和水纹，逐像素重算水面反射 | 0.989291 | — | 一次超过 0.98，合入后 190 帧最低 0.98643 |
| s10 基线 | 运行时骨骼和 `poke`（独立 worktree，未计静态冲高） | 0.979423 | 0.978718 | 721 帧 idle 最低 0.97750，121 帧事件最低 0.97532 |
| s10 #1 | 用最靠前遮挡层的连续 alpha 衰减玻璃 | 0.971282 | 0.974679 | 更深实心核漏透，未保留 |
| s10 #2 | GPU 按像素深度累积玻璃和实心覆盖率，实时镜头与骨骼输入 | 0.984038 | 0.981218 | 四机位都提高，在独立工作树跟踪 120 活动帧，70.81 FPS，P95 16.238 ms |

s02 俯视残差主要在池岸石边、木桥入水处和反射高对比区，见 `s02-edges/compare/views/s02.png`。s05 的残差集中于亮岸、阶梯和雾中光束的调色板色带，见 `s05-pixel-fog/compare/views/s05.png`。两次试验分别保存在 `s02-columns` / `s02-edges`、`s05-surface` / `s05-pixel-fog`。s07 尚未移植屋檐径流和地面溅水，雨击落点与水纹已独立验证。上述目录均相对 `records/full-port/concurrent/`。

原生库基准使用 Stuff 种子 6、6,994 个求解点和 26,005 个其他真实场景行。空闲、点击各 180 个 30 Hz tick，分别用同一套 native shader/窗口，在 RTX 4070 SUPER 上计入实际求解、传输、同步、上传和 draw。两路都过 checkpoint，点击射线真实命中 row 26053，移除 103 点。C++ GDExtension 的 P95 为 31.384 / 30.433 ms，Compute 为 14.072 / 15.050 ms，因此生产实时世界选 Compute。这里测的是固定负载的选型基准，完整场景的 FPS 单独验收。

s14 专测通过真实 native 深度遮挡和调色。关闭外部特效后与底景逐字节一致，同机位 Ink match32 0.99730。开场有篝火与萤火虫，Space 触发并清除一轮霜爆，没有投到 splat 的新灯。固定 PixelFX 许可和 SHA-256 见 `docs/third-party/pixelfx-godot-s14.json`。

s02 第二种方法的 181 帧最低 0.97606，s05 第二种方法的 121 帧最低 0.97572。Stuff 合入后的 181 帧 idle 最低 0.99547，106 帧点击序列最低 0.99518。确定性点击移除 103 点，实际左键在第 66 tick 击中同一 row 26053、移除 105 点。Burn 合入后的 181 + 181 帧最低为 0.99314 / 0.99287，真实点击命中 row 23032，6 秒烧痕数比 idle 多 483 格。Burn 的持久状态只在 Compute 计算，C++ 桥用于组装显示行和输入拾取。

Idol 先以 0.10 单位采样的碰撞场运行，三线性插值改变了 68 帧的撞击镜头。改为在 GPU 直接求值原作 81 个雕塑形状之后，错误减到 9 帧。剩余差异来自接触探针的取点次序。按 Ink 先以 Float64 求偏移和距离、只在源算法的写入点收窄到 Float32 后，35 个刚体的有序探针逐字节一致。最终隔离试验默认镜头的 181 帧全部过线，最低 0.998132，最大镜头轴误差 0.000041。`s12-idol/strict-v5/worst.png` 是对应最差帧，不用锁镜头或参考镜头驱动 Godot。

### 独立克隆验收

从 `74484fc` 的独立本地克隆应用本轮源文件差量。按锁定版本重建 14 个场景与 C++ 显示桥，再让 Godot 导入。`--selftest` 覆盖各景和 GDGS 切换。14 张原机位最低是 s05 的 0.977842，42 张侧背俯视最低是 s05 俯视的 0.966683。两项均无低于 0.95 的结果。验收证据在 `records/full-port/concurrent/final-clean/`，与上一轮 `records/full-port/final-clean/` 分开。

| 动态序列 | 帧数 | 最低 match32 | 最低 tick |
| --- | ---: | ---: | ---: |
| s02 园林 | 181 | 0.976065 | 0 |
| s05 扫灯 | 121 | 0.975717 | 9 |
| s06 风雪 | 181 | 0.979678 | 65 |
| s07 降雨 | 190 | 0.986425 | 44 |
| s08 齿轮 | 193 | 0.983857 | 270 |
| s09 运镜 | 301 | 0.992796 | 102 |
| s10 运行时骨骼，0–24 秒 | 721 | 0.982179 | 171 |
| s10 三射线事件 | 121 | 0.979744 | 608 |
| s11 无点击 / 点击 | 181 / 181 | 0.993140 / 0.992866 | 38 / 18 |
| s12 无点击 | 181 | 0.998132 | 175 |
| s13 无点击 / 点击 | 181 / 106 | 0.995470 / 0.995183 | 169 / 164 |

`dynamic-summary.json` 汇总 13 组共 2,839 帧。逐帧分数和最差帧三联图在各 `*-compare/`。s08 第 282 tick 精确回到起相，s10 三个回放事件的行号与三维命中位置相符。CPU 检查覆盖 902 个天气样本、721 个柜台骨骼 tick 和 35 组石像探针。独立克隆首次 s12 在退出时未释放局部 RenderingDevice，已修复；重跑 181 帧后正常退出，评分不变。

整景 `--bench` 使用 RTX 4070 SUPER、Godot 4.7.2 Forward+ 和 900×620 窗口，关闭 VSync。三个实时场景各从场景时间 2 秒开始测 480 个实际窗口帧，端到端计入求解、同步、上传和渲染。60 FPS 门槛按平均值判断，P95 另列以保留慢帧信息。全部 14 景的报告在 `final-clean/bench.json`。

| 实时场景 | 平均 FPS | P95 帧间隔 | 无点击 181 帧最低 match32 |
| --- | ---: | ---: | ---: |
| s11 Burn | 68.31 | 27.321 ms | 0.993140 |
| s12 Idol | 61.57 | 25.746 ms | 0.998132 |
| s13 Stuff | 72.29 | 19.661 ms | 0.995470 |

独立克隆里的真鼠标也过了验收。s10 验证空点、小兽、场景，拖动不会触发 `poke`。s11 击中 row 23032 并点燃落点，s12 第三击拆下含 3,148 行的头部，第 360 tick 仍有 21 个静止碎块，s13 锁定蛋糕 row 26053，当次鼠标输入移除 107 个求解点。s11–s13 的前后截图和实际命中日志在 `final-clean/mouse/`。

s14 在独立窗口复测 Space、3.4 秒霜爆结束、前景遮挡、后景不遮挡、调色板和 art grid，结果在 `final-clean/s14-fx.log`。首测用绘制帧数估算持续时间，在较快的窗口提前取样，已改为按动画时间验证。固定 PixelFX 的 58 个交付文件均通过 SHA-256 校验。

## 检查点 74484fc 的阶段 1 记录（2026-11-30）

阶段 1 未验收。Ink 固定 `8e4b878322fce7d377a208d7ca31574eac72cea9`，GDGS 补丁只作对照。未从成品图反烘焙。RTX 4070 SUPER + Godot 4.7.2 / Forward+（Xvfb）上，先从 `fe62db7` 独立克隆复现 10 景基线，再导出、导入、截图并复测移植切片。历史管线和差异保留在下方，不代表当前实现。

| 场景 | 基线 match32 | 现 match32 | 当前差距或变更 |
| --- | ---: | ---: | --- |
| s01 | 0.952 | 0.985459 | 已移植无图案 PIX 的 ramp 平滑、简化折痕/材质边界，完整 PIX 仍未实现 |
| s02 | 0.972 | 0.972444 | 三池水面光学和镜像捕捉、船的 `waterDemo` 仍未接入 |
| s03 | 0.969 | 0.968760 | 原有轮廓线保留，剩余像素差未分离到单一环节 |
| s04 | 0.996 | 0.995523 | 静态通过 |
| s05 | 0.955 | 0.967456 | 实时雾、扫灯和几何阴影已接入，场景天空反射和通用 cookie 未移植 |
| s06 | 0.954 | 0.966361 | 6 s 天气循环、积分风与路径遮挡已接入，SDF 为体素采样近似 |
| s07 | 0.974 | 0.973897 | 6.3 s 非循环时间线，雨停后不跳回；雨滴冲击、流淌未移植 |
| s08 | 0.966 | 0.984901 | 64 相位的 4D 截面和光圈在 Godot 实时求值 |
| s09 | 0.954 | 0.992022 | 轨迹和机位实时求值，机位 5 s 后保持，轨迹继续 |
| s10 | 0.960 | 0.979423 | 有实时烟、姿态参与软排序、近似 `gls` 折射；骨架仍回放 `bones.bin`，没有 `poke` 状态机 |

静态用 `tools/compare.py --threshold 0.98` 按未舍入结果判断，4/10 通过。s08/s09 使用 Ink 的 `continuous` 覆盖曲线和 0.25 px² 方差。s05/s06/s07 导出的是原作定义与空间 SDF，不是时间序列图或点云帧。固定示例 s06/s07 未启用局部 `WindField`，本轮未移植通用局部场。支持的 10 景 native 天空随相机重算。

动态按独立求解的同 tick、同机位对拍。`scores.json` 保存每帧和最差 tick，`worst.png` 从左到右为 Ink、Godot、超差掩码。

| 场景 | 采样范围 | 帧数 | 平均 | 最差 | 最差 tick |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| s05 | 0–4 s 完整扫灯 | 121 | 0.96918 | 0.96628 | 101 |
| s06 | 0–6 s 天气周期 | 181 | 0.97133 | 0.95390 | 103 |
| s07 | 0–6.3 s 完整天气段 | 190 | 0.98175 | 0.96804 | 22 |
| s08 | 3–9.4 s 含回到起相帧 | 193 | 0.98871 | 0.98386 | 270 |
| s09 | 0–10 s 含运镜停止后 | 301 | 0.99330 | 0.99280 | 102 |
| s10 | 2–14 s 每秒一次，仅静止骨架的烟与折射 | 13 | 0.97918 | 0.97859 | 180 |

前五组共 986 帧逐帧达到 0.95。s10 的 13 点取样不算完整动态验收。用 `tests/check_gate_cycle.py` 检查 s08 首尾像素完全一致，`tests/check_weather_timeline.gd` 对照 Ink 核对了 s06/s07 的 902 个天气采样。`tools/ink-frames.cjs` 已能写出 Ink 状态及命中数据，Godot 暂不接受 `poke` 重放。

新视角修复了越过俯仰上限时退回原机位的问题。`--capture --views` 记录实际机位，Ink 逐一重拍侧、背、俯视共 30 张。最低是 s05 俯视（0.77789）和 s02 俯视（0.94399），其余在 0.96272 以上。s05 的 Ink 诊断仅关闭 `surface` 时，俯视与 Godot 的匹配升到 0.91852，说明水面的材质求值是主要差距之一。关闭局部体积阴影只升到 0.80778。验收仍使用全效果参考。

同机连续运行的 `--bench` 主 splat 视口 GPU 均值中，s05 是 5.111 → 3.240 ms，s07 是 1.098 → 1.696 ms。新增的 s01 PIX owner 通道是 0.086 ms，s10 玻璃厚度通道是 0.999 ms。`--bench` 现在分列主视口、辅助视口、窗口 GPU 时间和全程平均帧间隔。它们是此 Xvfb 会话的 120 帧样本，不是实时世界的 60 FPS 验收。

尚未通过的实验：s05 的顶点场景天空反射使静态从 0.96746 降至 0.94375，121 帧只剩 10 帧达标，已撤回。把 s10 的 AO 改到折射后、但用近似深度蒙版，分数也降低，已撤回。完整选择性透明、通用 PIX 图案/斜角、稳定与 ramp-aware 抖动仍未完成。后续优先补 s10 真实点击及骨骼状态机，再用差异图定位 s02/s03/s05/s06/s07 的静态缺口。阶段 2 性能选型、三个实时世界、原创与特效场景未开始，视频暂停。

证据目录均不入库。`records/full-port/baseline/` 是初始干净克隆。`records/full-port/final-clean/` 是在独立克隆叠加当前代码后，从固定源码重新导出、导入并复拍的结果。包含 `compare/scores.json`、`compare/views/`、逐帧 `*-compare/`、`bench-baseline.json`、`bench.json`、`selftest.log`，4 个比较器测试和天气测试均通过。首次对比工具的红灯试验曾重生成旧 `records/sidebyside/frames/` 缓存，后续测试在临时目录执行，旧 MP4 未改。

## 历史管线（2026-11-29）
1. Ink Studio（MIT，`vendor/ink-studio`）场景 `build(seed)` 得到 world；有动画的场景用 1/30 s 固定步长推进到 `--t` 后冻结。
2. `tools/export-ply.cjs` 把 world.data（每 splat 16 float：`[x,y,z,density][c00,c01,c02,rgb][c11,c12,c22,kind][phase,speed,range,extra]`）
   写成标准 3DGS binary PLY：协方差 Jacobi 特征分解 → `scale_*`(log σ) + `rot_*`(w,x,y,z)；packedRGB（R 在低字节，已是烘焙光照后的调色板色）→ `f_dc`。
3. 同一帧调用 Ink `render()`：取美术像素尺寸 `px`、最终调色板（含 look 额外色）和参考图 `records/ink-ref/sNN.ppm`；
   相机取 `src/camera-lens.js` 的 `frame()` 解析结果（自动取景后的 target/dist、场景自带 fov、正交），写入 `style.json.camera`。
4. `world.spriteSurfaces`（草地、齿轮盘面、铭牌等 3D 像素贴片）另存 `sprites.rgba` + `sprites.bin`（x,y,z,u,v 三角形列表），Godot 里建 ArrayMesh（unshaded、nearest、alpha scissor）。
5. 运动类型 2（雨丝下落）/3（烟、火星上升）/15（雪、叶飘落）的行不进 PLY，写入 `motion.bin`，
   Godot 用 MultiMesh + `ink_motion.gdshader` 逐字复现 `cli/render.js` 中的公式，按场景时间（导出时刻 + 显示后秒数）播放，与天气轨迹、Ink 逐帧渲染同步。
   降水按 `world.lights` 被灯照亮（`cli/precipitation.js`：颜色 += Σ c·I·(1−d/r)²·lightStrength），在顶点阶段按粒子实时位置计算。
   天气：`skyEnvironment.sample(t)` 的 rain/snowfall/windX/windZ 导出为 12 s、10 Hz 轨迹（按 weatherBinding 归一化成增益），
   Godot 逐帧插值：雨/雪的增益像 Ink 一样先乘进 density 再判实心（变稀的雨丝成半透明并混合绘制；alpha hash 会把它变成稀疏点，
   代价是 GDGS 模式下被前景 splat 挡住的雨丝会透出——GDGS 不写 splat 深度——细雨丝上几乎看不出），
   粒子按"已下落秒数 × 当前风速"漂移——lantern-squall 的 雪花→雨夹雪→雨 循环与风向反转因此会在 Godot 里重现。
   遮挡：导出降水 xz 范围内的顶面高度图（96²，取小尺寸实心静态 splat 的 y+σ，忽略云等大 splat），粒子落到其下即隐藏——屋顶下不再下雨。
6. `world.atmosphere`：`fog` 型均匀介质按 `T = exp(-density·L)`、`field` 型密度场按 Ink 的 step 沿视线步进，
   受光介质按 Ink `volumeLighting` 计算 ambient + 点光/聚光（smoothstep 锥角、(1−r/R)²、HG 相位，无阴影），都按 Ink 机位在 sRGB 值上烘焙进 splat 颜色
   （线性空间积分对 Ink 的匹配更差：s05 0.48 vs 0.81）。
   背景：默认用 Ink 渲染"空 world"（count=0）得到的天空/雨幕/雾带图 `backdrop.rgb`，天空着色器按 SCREEN_UV 贴（屏幕锁定）；
   有体积光的场景（s05）改用实时步进 field 3D 网格 `fieldN.bin` + 灯光，聚光方向按 4 s 轨迹扫动。
   介质计算在 `ink_media.gdshaderinc` 中与导出器 `fogAt()` 一一对应（sRGB 值域，最后转线性），天空与 Ink-native splat 共用。
   GDGS 路径用烘焙色；native 路径存未烘焙色（`native.bin`），逐 splat 实时计算，因此环绕/新视角下雾是正确的（见 `--views` 截图）。
   旧式深度雾 `world.fog {c,start,max}`（cabinet）：颜色向调色板 c 色混合 smoothstep(start,1,dn)·max，dn 为视深归一化
   `(depth−(eyeD−R))/2R`，发光行（kind&32）除外；GDGS 烘焙、native 实时（发光标志编码为 kind+50）。
7. `--dyn-frames N`：从 `--t` 起再模拟 N 帧，被 anim 系统改写 world.data 的行（fourth-gate 的 24-cell 787 行、gear-lantern 轨迹线 44 行、cabinet 40 行）从 PLY 移出，
   逐帧存 `dyn.bin`（第 0 帧即 `--t` 时刻，与骨骼、精灵顶点共用帧号），Godot 每帧切换 MultiMesh buffer 播放（30 fps，往返播放避免循环跳变）。
   同一段模拟里还记录精灵贴片的顶点（fourth-gate 的光圈由 `updateGate` 每帧改写 `atlas.vertices`）：只存变化的顶点区间
   `sprites_dyn.bin`，Godot 用 `surface_update_vertex_region` 更新。精灵数据取 `--t` 时刻快照（之前在模拟后读取，导致光圈形状错了时刻）。
8. 骨骼蒙皮（kind 12/13，cabinet 的小兽和史莱姆，3.6 万行）：Ink 在渲染期按 `world.anim.bones` 摆姿态
   （位置 = mix(Ba·p, Bb·p, w)，协方差 = Ra Σ Raᵀ，kind 13 另加小幅摆动，见 `src/splat-frames.js`）。蒙皮行不进 PLY，
   以静止数据 + (骨骼a, 骨骼b, 权重) 写入 `skin.bin`，并导出逐帧骨骼矩阵 `bones.bin`（23 根 × 91 帧）；两种渲染器都用 splat 着色器 GPU 蒙皮，小兽会转头。
   其余静态行取 `KIT.bones.posed()` 的 T 时刻数据。
   注意：Ink 的 CPU 参考渲染对蒙皮行基本用静止姿态（splatId 实测：静止 0.57 px、摆姿态 1.93 px 误差；`cli/render.js` 只在有 pose correctives 时摆姿态），
   而实时渲染会播放骨骼动画；Godot 跟随实时效果，所以 s10 的 match32 比静止导出低约 0.02。
9. `world.cameraRig`（gear-lantern）导出 8 s 相机轨迹，动画模式下回放，代替通用环绕。
10. 渲染器二选一（R 键 / `--renderer native`）：默认 GDGS；`native` 用 `ink_splat*.gdshader` 把同一批行画成 MultiMesh——
   顶点阶段做 EWA 协方差投影，实心行 alpha scissor + 深度测试（不需要排序），软行混合；中心在相机后或 1.3 倍视锥外剔除。
   软行（s01 2,638、s10 7,177 行：玻璃、烟、光柱）在相机移动时每 2 帧按视线深度从远到近重排 MultiMesh buffer（实测 0.7 / 2.3 ms）。
11. Godot：GDGS `GaussianSplatNode` 渲染到低分辨率 SubViewport（与 Ink 相同的 ceil(900/px)×ceil(620/px) 网格），`pixel_post.gdshader` 做调色板量化 + 4×4 Bayer dither。

## 关键映射（已验证）
- Ink 不透明度不是标准高斯：`g = density·exp(-½m²)`；`density ≥ 1` 为 solid，alpha = `.99·smoothstep(.38,.62,g)`（硬边）；否则 `min(.99,g)`；`m² > 9` 截断。来源 `src/contribution-rules.js`、`cli/render.js`。
- 默认导出把 density 编码进 opacity：solid → `0.5 + density/8`，非 solid → `density/2`；GDGS 两个后端的着色器加了 `ink_alpha` 解码（`tools/gdgs-ink-alpha.patch`）。所以这些 PLY 只能用本项目的 GDGS 副本渲染。
  补丁还关闭了 compute 后端加载时约 1.35 s 的渐显动画（它会缩放编码后的 opacity，让实心行被当成软行解码），
  并把 tile 覆盖半径改为 Ink 的 3σ 截断（原来按 opacity 缩放的 2.5σ 会裁掉软行）。
- `--soft` 导出为普通 3DGS（σ 放大到 Ink 硬边半径、opacity=density），可用于上游 GDGS 或其他查看器，但边缘发虚。
- GDGS 导入时把点云按 float32 均值重心化且不保存该值；导出器记录 `style.json.center`，Godot 端把节点放回该位置。
- GDGS 对单位变换的节点自动绕 Z 转 180°（COLMAP 约定）；Ink 已是 Y-up，加载后重设变换。
- Ink 相机：eye = target + dist·[cos p·sin y, sin p, cos p·cos y]，默认垂直 FOV 38°；与 Godot `look_at` 一致（splatId 实测误差 < 1 美术像素）。
  但 `world.cam` 不是最终相机：gear-lantern 会自动取景、fourth-gate 自带 fov、water-garden 是正交，必须用 `CameraLens.frame()`。
- GDGS 只支持透视投影，正交相机下 splat 不显示；用 5 倍距离的长焦透视模拟（Camera3D fov 下限 1°）。正交半高 = `dist·tangent`。

## 场景（tools/export-all.sh）
s01 flooded-shrine · s02 water-garden · s03 wet-spillway · s04 rooms-and-caves · s05 lighthouse-mist ·
s06 lantern-squall(t=2) · s07 rain-cistern(t=2) · s08 fourth-gate(t=3，齿轮由动画渐显) · s09 gear-lantern · s10 cabinet(t=2)。
淘汰：celestial-estuary、starfall-window、red-spring——主体是绘制背景/天空，不是 splat。

## 结果（2026-11-29，RTX 4070 SUPER，Godot 4.7.2）
match32：`tools/compare.py` 在 Ink 美术网格上统计颜色最大通道差 ≤ 32/255 的格子占比（像素后处理开启）。
GPU：`--bench` 测得的 splat 视口渲染时间，120 帧均值；GDGS 数值两次运行间波动可达 ±1 ms，仅作量级参考。

| 场景 | 静态 splats | 运动粒子 | match32 GDGS | match32 native（默认） | GPU ms GDGS | GPU ms native |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| s01 flooded-shrine | 17,675 | 0 | 0.949 | 0.952 | 0.21 | 0.11 |
| s02 water-garden | 32,252 | 0 | 0.897 | 0.972 | 0.96 | 0.32 |
| s03 wet-spillway | 48,865 | 0 | 0.951 | 0.969 | 2.15 | 0.90 |
| s04 rooms-and-caves | 23,554 | 0 | 0.974 | 0.996 | 1.65 | 0.72 |
| s05 lighthouse-mist | 100,171 | 0 | 0.944 | 0.955 | 1.02 | 4.10 |
| s06 lantern-squall | 130,953 | 1,700 | 0.930 | 0.954 | 2.59 | 1.65 |
| s07 rain-cistern | 93,063 | 850 | 0.935 | 0.974 | 2.44 | 1.66 |
| s08 fourth-gate | 22,802 (+787 dyn) | 0 | 0.947 | 0.966 | 2.44 | 2.04 |
| s09 gear-lantern | 20,841 (+44 dyn) | 0 | 0.954 | 0.954 | 2.47 | 0.88 |
| s10 cabinet | 39,754 (+36,163 skinned, +40 dyn) | 0 | 0.736 | 0.960 | 3.23 | 1.56 |

截图模式把动态行、骨骼、精灵顶点冻结在导出时刻；雨雪粒子按实时时钟运动，s06/s07 的分数因此偏低是预期的。
规模测试 `godot --path godot -- --gallery [--renderer native] [--bench out.json]`：10 个场景的静态 splat 同时摆放（529,930 个，900×620）：
GDGS 1.4–1.9 ms，Ink-native 约 1.0 ms（两次运行）。RTX 4070 SUPER 上余量很大。
结论：Ink 的实心 splat 是硬边的，用深度测试 + alpha scissor 的 MultiMesh 就能得到与排序式 3DGS（GDGS）同等的画面，且多数场景更快；GDGS 的优势在软/半透明内容和标准 3DGS 生态。

## 历史已知差异（2026-11-29）
- GDGS 路径的雾/体积光按作者机位烘焙：环绕或新视角下出现斑块（s05 侧/背/俯视明显）；native 渲染器实时计算无此问题。背景图屏幕锁定，环绕时不随视角变化。
- 体积光不含阴影（Ink 的 occluder）和 cookie；s05 的光束在 splat 上冻结在导出时刻，只有背景部分在扫动。
- 描边 `world.outline`（wet-spillway edge 0.11）未移植：需要场景深度，而 GDGS 合成不写深度。
- 抖动：Ink 的 cabinet 用 look.stable（世界锚定抖动），Godot 是屏幕 4×4 Bayer，图案相位对不上；离线比较"最近两色有序抖动"与现方案得分相同。
- cabinet（0.73）：Ink 的逐 splat 像素图案（`pix`/`pats`/`fine`）、玻璃选择性透明和光柱未移植；离线扫描抖动强度确认不是抖动造成的差距。
- cabinet 的玻璃罩、光柱、烟是 Ink 的选择性透明/非实心渲染，Godot 里偏亮偏实。
- water-garden 池水反射（`world.reflections`/`water`）、轮廓线、Ink 的 ramp-aware dither 未移植；Godot 用通用 Bayer dither。
- fourth-gate、gear-lantern、cabinet 的动画只导出 3 s（90 帧）往返播放，不是 Ink 的完整周期。
- 降水：风是全场均匀风（Ink 有局部风场与逐段漂移积分），遮挡用高度图近似（Ink 是逐路径遮挡测试）。

## 新视角
`--capture <dir> --views` 额外拍侧面（90°）、背面（180°）、俯视。10 个场景从新视角看都是完整 3D（背面、侧面都有 splat），不是只为单机位烘的薄壳。

## 逆向对齐（2026-11-29 13:14–13:35，目标 10 个场景 ≥0.95）
用户要求逆向实现、不做"从 Ink 成品图反烘焙颜色"。结果：native（默认）10/10 ≥0.95（0.952–0.996），13:35 达成。
按贡献列出本轮逆向的 Ink 细节（括号内为对应提升）：
- 投影低通方差 0.15 px²（`filterVariance`），不是 3DGS 的 0.3（s03 0.945→0.959、s04 0.979→0.996）。
- sRGB 空间合成：Ink `col = c·a + col·(1−a)` 作用在 0–1 sRGB 值上。全局着色器参数 `ink_srgb_space`（`ink_color.gdshaderinc`）
  开启时所有 Ink 材质直接输出 sRGB 值，`pixel_post` 解码（s08 0.945→0.964、s10 0.74→0.875）。
- 抖动：在最近两种调色板色之间做有序抖动，精确色不动（s01→0.952、s10→0.903）。
- 天空渐变：`sky-environment.js atmosphere()`，上 sqrt(h)、下 clamp(−3h)（s05 0.931→0.954）。
- 截图冻结降水在导出时刻；降水摆动按 `precipitation.js pose()` 减去初始偏移；漂移用风速积分 W(t)−W(t−age)，
  W 由 skyEnvironment 风场在 [−12,12] s 积分（s07 0.92→0.95、s06 0.894→0.954）。
- 表面反射层 `surface-look.js reflection()`：反射线高度选天/地色、smooth(0,.8)、菲涅耳 f0+(1−f0)(1−n·v)^5，法线取自 surfaceData（s07→0.974）。
  `source:'scene'` 的反射（还乘 skyAccess）未移植，s05 用了反而变差。
- 真正的正交相机（native 着色器 Jacobian 去掉深度项；GDGS 仍用长焦近似）（s02 0.914→0.972）。
- Ink CPU 渲染器只在有 pose correctives 时摆骨骼姿态，截图按此用静止姿态，播放时照常蒙皮（s10 0.903→0.935）。
- 描边 `world.outline` 与 `look.ink` 轮廓线（s03 0.959→0.964）。
- 屏幕空间 AO `world.ao {k, range}`（cli/render.js 最终循环：8 个采样、0.08<dd<3 累计、颜色 ×(1−k·min(1,occ/4))），
  `ink_ao.gdshader` 乘法混合全屏四边形（s10 0.935→0.960）。
- 修复回归：插入 lines 字段时误删了 style 的 `occluder`（降水遮挡），已恢复。
试过无效已撤回：实心 splat 排序混合、全分辨率相位重采样、发光行跳过介质、墨线画在远侧、`scene` 反射。
仍未移植（剩余差距来源）：玻璃折射偏移（`gls`）、PIX 像素表面管线（逐像素 ramp 光照平均、折痕斜角、crease/boundary 墨线）、
`scene` 来源的天空反射。GDGS 路径没有深度，AO/描边/墨线与真正正交只在 native 中可用，GDGS 得分因此较低。

## 独立审查（2026-11-29）
一个独立审查代理复核了导出器、main.gd 与着色器：特征分解/四元数（2 万次随机重建误差 < 1e-12）、MultiMesh 布局、EWA Jacobian、opacity 编解码、骨骼布局与往返播放均无误。
据其发现已修：导出脚本并行失败不报错、正交场景滚轮缩放无效、GDGS 半径/渐显与编码 opacity 冲突、dyn 帧比导出时刻晚一帧、
粒子用全局 TIME、体积光 ambient 默认值不一致（Ink 默认 0.35）、range=0 粒子闪烁、field 步进忽略 near/far。
未修（已知）：kind 1/5–11/14 等渲染期运动在 Godot 中静止（10 个场景里只有 cabinet 的 23 行 kind 7、56 行 kind 11）；蒙皮软行按静止位置排序。

## 验证方式
- `godot --path godot -- --selftest`：逐场景模拟全部快捷键（P/O/R/↑/↓/→），断言渲染器可见性与后处理状态。
- 干净克隆复现：`git clone` → `tools/bootstrap.sh` → `tools/export-all.sh` → import → capture，与工作区截图差异 < 0.6% 像素（雨雪场景因动画时刻不同约 3%）。
