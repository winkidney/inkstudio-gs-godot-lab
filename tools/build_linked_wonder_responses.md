# 斗兽场与顶殿的 PixelFX 局部响应

读原场景的 Native、太阳表面行、BVH 和 CAD，生成可重建的局部受光和世界空间粒子。输入都锁定装配哈希，受光图集保持原 splat 行号，一行对应一个 RGBA8 texel。RGB 存三个受光权重，A 是砂地焦痕。作用范围由实际法线、灯点距离、三角面遮挡和对应部件共同决定，原场景几何、底景和太阳时间轴不变。

- 斗兽场雷击锚定 `[0.42,0.47,0.12]`。射线命中 P02-001，砂面实高 0.435 m。首击 f81，f98 和 f111 回击包络分别为首击的 55% 和 34%。33 粒火星共 71 次砂地接触。焦痕仅在 P02-001，持续到镜头末尾。
- 顶殿按 `[0,5.970,0]` 拉起环和柱的受光，P20 顶殿及半径 3.40 m 内的上三层踏面、短边和四侧上段踏步是唯一接收件。f123–131 为主峰，f177 从环边开始放散屑。52 粒分别落在北、西、南、东四组踏步，每组 13 粒。羽蛇栏墙不接收这层光，法阵只由自己的镜头开关触发。

```sh
dst="$PWD/records/showreel/gate-08-pixelfx-formal/arena-summit"
rtk proxy env PYTHONDONTWRITEBYTECODE=1 NUMBA_CACHE_DIR=/tmp/ink-linked-fx-numba \
  OPENBLAS_NUM_THREADS=1 python tools/build_linked_wonder_responses.py --evidence "$dst"
rtk proxy env PYTHONDONTWRITEBYTECODE=1 NUMBA_CACHE_DIR=/tmp/ink-linked-fx-numba \
  OPENBLAS_NUM_THREADS=1 python tests/check_linked_wonder_responses.py \
  --evidence "$dst" --report "$dst/response-audit.json"
rtk proxy env XDG_DATA_HOME="$dst/xdg-data" godot --headless --path godot \
  --script "$PWD/tests/check_linked_wonder_responses.gd" -- "$PWD/scenes/linked-fx-data"
```

生成需 Python、NumPy、Numba 和导出的 s16／s17 场景。默认读取已有 CAD 验收目录，若本机没有此目录，先按奇观生产文档用 `tools/wonders_cad.py s16 --geometry-only` 和 `s17 --geometry-only` 从冻结装配生成。指定单一 `--program` 时也可传入带正确哈希的 `--cad` JSON 或 CAD ZIP。

60 Hz 粒子输出用 120 Hz 步进计算接触和反弹。测试复查图集行数、填充、SHA、受光件范围、全部接触和相邻轨迹中心的实体穿透。两个图集和轨迹独立重建逐字节一致。最终成片、变化像素范围和实时 FPS 另用正式导演路径复验。
