# 月宫 C01-A01

定稿为 [圆形水院](c01-concept.png)。圆形石基保留完整外缘，左拱桥接桂岛，后方回廊与月阁相连，只留一只玉兔。满月、蓝色远山与薄雾属于独立的气氛层。石基直径 12 m，池水标高 0.65 m。整体造型和尺度按定稿，未见的背侧是从单张概念图推定的游戏场景结构。

## 冻结与回装

[总装多视图](reference/c01-multiview.png) · [总装拆件](reference/c01-exploded.png) · [尺寸与定位](data/c01-datum.json) · [逐件清单](parts.csv) · [CAD 回读](cad-rebuild.json)

先冻结设计图、毫米制装配网格与 468 个编号，再建运行时模型。C01 独立工作树重建了 507 份 DXF，回读无审计错误，逐件复位后最大坐标差为 9.10 × 10⁻¹³ mm。水面 P02 是有独立装配坐标的标高件，运行时用水体列和镜面替代实体。

| 对象 | 最小件 | 五向 CAD | 拆件轴测 |
| --- | ---: | --- | --- |
| P01 圆形石基 | 2 | [查看](reference/P01/cad.svg) | [查看](reference/P01/exploded.png) |
| P02 静水面 | 1 | [查看](reference/P02/cad.svg) | [查看](reference/P02/exploded.png) |
| P03 环岸石径与石栏 | 166 | [查看](reference/P03/cad.svg) | [查看](reference/P03/exploded.png) |
| P04 前入口台阶 | 24 | [查看](reference/P04/cad.svg) | [查看](reference/P04/exploded.png) |
| P05 桂岛台地 | 11 | [查看](reference/P05/cad.svg) | [查看](reference/P05/exploded.png) |
| P06 左侧单孔拱桥 | 63 | [查看](reference/P06/cad.svg) | [查看](reference/P06/exploded.png) |
| P07 后沿回廊 | 48 | [查看](reference/P07/cad.svg) | [查看](reference/P07/exploded.png) |
| P08 右侧小殿 | 61 | [查看](reference/P08/cad.svg) | [查看](reference/P08/exploded.png) |
| P09 三段瓦顶 | 12 | [查看](reference/P09/cad.svg) | [查看](reference/P09/exploded.png) |
| P10 桂花树 | 31 | [查看](reference/P10/cad.svg) | [查看](reference/P10/exploded.png) |
| P11 玉兔 | 10 | [查看](reference/P11/cad.svg) | [查看](reference/P11/exploded.png) |
| P12 檐下暖灯 | 4 | [查看](reference/P12/cad.svg) | [查看](reference/P12/exploded.png) |
| P13 景石与岸草 | 35 | [查看](reference/P13/cad.svg) | [查看](reference/P13/exploded.png) |

## 重建可编辑 CAD 包

源数据保存在本目录，不依赖上游场景。将本目录的 `data/`、`source/`、两张 `c01-*.png` 和 `BASELINE.md` 复制到独立工作目录，另把 `BASELINE.md` 拷贝为 `README.md`，再按 [基准包说明](BASELINE.md) 的顺序生成 DXF、Blender 试体和浏览索引。完整拆件包也可直接在本机打开 `records/moon-concepts/c01-object-cad/index.html`，该生成目录不随 Git 分发。

[原始冻结网格](data/c01-mesh-data.json) 和 [逐件装配与逆拆坐标](manifest.json) 是生产模型的尺寸基准。审图不依赖 Blender 项目、生成出来的 Splat 或 Godot 资源。

## 生产源和运行

[可编辑 Blender 装配、s15 运行与复验](production/README.md)
