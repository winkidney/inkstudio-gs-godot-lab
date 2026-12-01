# s18 春风和秋叶

春风只吹一次，从 R01-A01 樱冠外缘发射，沿右侧净空回卷到石阶和岩台。秋叶也从原花冠出发，沿下降曲线到裸露的踏面和石肩。两组都用固定种子和 60 Hz 步长逐段检查原 CAD 三角面。落点取第一处真实碰撞，春瓣还会弹起再触地。冬季开始时依次清除已着地的叶片。

运行时加载的是 XYZ 轨迹、寿命和接触法线，不是图片。折叠的双面叶片使用原生 3D 深度和像素调色，无镜头绑定。关闭整段四季演出时，本模块既不更新也不显示。CAD、原落樱和旧场景数据不变。

在仓库根目录运行。生成器需要 Python 和 NumPy。

```sh
wind="$PWD/records/showreel/gate-07-s18-formal/wind"
rtk proxy mkdir -p "$wind"
rtk proxy env PYTHONDONTWRITEBYTECODE=1 OPENBLAS_NUM_THREADS=1 \
  python tools/s18_wind.py --evidence "$wind/trajectory.json"
rtk proxy env PYTHONDONTWRITEBYTECODE=1 OPENBLAS_NUM_THREADS=1 \
  python tests/check_s18_wind.py --evidence "$wind/trajectory.json" --report "$wind/cad-trajectory-audit.json"
rtk proxy env XDG_DATA_HOME="$wind/xdg-data" godot --headless --path godot \
  --script "$PWD/tests/check_s18_wind.gd"
```

实际轨迹有 192 瓣春樱、174 片秋叶。春风的 34 处首碰含 12 处石阶，17 瓣再次触地。秋叶有 99 片落在岩肩、75 片落在踏面，4.52 秒时 151 片已落、22 片在空中。共回读 208 处首碰，所有相邻输出中心的直线段未穿过 CAD。按 480×270 的主镜头投影实际折叠顶点，风头 96.35% 的粒子最长方向在 1–3 像素格内。几何投影与无头时间检查不代替成片视觉和实时帧率验收。
