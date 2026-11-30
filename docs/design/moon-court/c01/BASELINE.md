# 桂岛环水 · 逐对象 CAD 与拆件

以 C01-A01 定稿基准为输入。总装几何不变，满月、远山和薄雾仍按定稿图验收。这里拆到当前试体的全部 468 个最小件，没有把树冠包络、瓦片纹理或兔毛假称为已经雕出的细模。

## 怎么查

从 `index.html` 进入 P01–P13 中的任一对象。每个对象都有自己的 3D 装配 CAD、带尺寸的五向投影 CAD、拆件状态 CAD、带标注的拆件图，并有铺开全部编号零件的图纸。分件状态只用于看结构，回装请用装配文件或清单坐标。

| 文件或目录 | 用法 |
| --- | --- |
| `objects/Pxx/assembled.dxf` | 对象独立 3D 网格 CAD，每个最小件是独立装配块，坐标以对象原点为基准。 |
| `objects/Pxx/projections.dxf` | 毫米制 2D 技术投影，顶、正、背、左、右同尺度，按编号分层。 |
| `objects/Pxx/exploded.dxf` | 与拆件图同姿态的 3D CAD。用清单中的拆件偏移逆移可回到装配位置。 |
| `objects/Pxx/cad.svg`、`exploded.png` | 分开审看尺寸与拆件轴测。轴测图钉指到对应功能组实际可见的零件上。 |
| `objects/Pxx/plate-*.svg` | 把该对象的所有零件不遮挡地铺开，适合点数。每页图形单独缩放，不能拿像素当尺寸。 |
| `objects/Pxx/parts/Pxx-NNN.dxf` | 单件独立 3D CAD。布局 `PART_DRAWING_MM` 内另有顶、正、右尺寸。 |
| `objects/Pxx/parts/Pxx-NNN.svg` | 单件三视图、装配轴向包围尺寸和世界定位。 |
| `parts.csv`、`manifest.json` | 每一件的 ID、功能组、材质分类、包围尺寸、世界位置、拆件位移。 |
| `c01-object-parts.blend` | 按编号分 Collection 的可编辑装配试体。Blender 单位为米，CAD 为毫米。 |

例如 P09 三段瓦顶分别拆成瓦面包络、主脊和脊头，共 12 件。P12 檐灯拆为底座、发光罩、顶盖和吊杆。P03 的环岸石径与栏杆下有 166 件，铺排成 7 页。P02 水面标高体本身是单件，保留独立 CAD、投影和位置，没有人为再切件。

## 坐标与验收

场景 X 向右，Y 向后，Z 向上。世界坐标与原 C01-A01 共用。每个对象、每个零件的本地原点在其装配轴包围盒的底面中心。把单件本地网格加上该件世界坐标即可回装。对象 CAD 中块位置为该件世界原点减去对象世界原点。拆件文件再加三轴偏移。尺寸是装配世界轴的包围尺寸而非旋转斜件的下料尺寸。

整包回读 507 份 DXF，组装与逆拆回装均对照冻结网格检查，13 份拆件轴测和 26 页铺排覆盖全部 468 个编号。验证数据见 `verification.json`。这是游戏场景的构图与拆装基准，不是施工图或高精度零件制造模型。

## 复现

源文件与定稿校验值收在 `data/`，无外部项目依赖。绘图需同一台机器的 Python 3.12、NumPy、Shapely 2.1、ezdxf 1.4.3、Pillow 和 Noto CJK 字体。出图用 Blender 5.2 的 Workbench。

```sh
python3 source/build_objects.py
blender -b --factory-startup --disable-autoexec --python-exit-code 3 --python source/render_objects.py
python3 source/publish.py
blender -b --factory-startup --disable-autoexec c01-object-parts.blend --python-exit-code 3 --python source/verify_blend.py
python3 source/pack.py
```
