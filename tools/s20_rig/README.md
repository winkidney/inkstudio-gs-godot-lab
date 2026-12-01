# s20 守窑龙动作笼

火柱入窑时的头、下颌与火向量沿用灰模。仅修正活动颈部，CAD、尾巴、窑和原关节锚点均不改。脚本从 L05-A01 的 CAD ZIP 直接回读并核对 SHA-256，不读取灰模交付目录或渲染帧。

在项目根目录运行。需要 Python 3、NumPy、SciPy、Numba。为保证文件可校验，生产构建不使用随机数。

```sh
rtk proxy env PYTHONDONTWRITEBYTECODE=1 NUMBA_CACHE_DIR=/tmp/s20-rig-numba \
  OPENBLAS_NUM_THREADS=1 python tools/s20_rig/test_s20_rig.py
rtk proxy env PYTHONDONTWRITEBYTECODE=1 NUMBA_CACHE_DIR=/tmp/s20-rig-numba \
  OPENBLAS_NUM_THREADS=1 python tools/s20_rig/export_cage.py --out records/showreel/gate-06-s20-rig
```

- 输出 `cage.json`、`cage.f32`、`fire-route.json`、`pose-audit.json` 和构建器使用的 `builder-compat/poses.{json,f32}`。单位是 CAD 米，轴序 XYZ（Z 向上），每分量小端 Float32。第 0/480 帧是逐顶点原休息姿态。
- 481 个 60 FPS 帧样本 + 11 个子帧改道关键点，共 492 个连续关键点，去重后 313 行。按 `key_times` 线性插值，不能略过中间子帧。正式版本的紧凑笼 SHA-256 为 `ba6067d1e4ca7a9cf89c2f481111ea1d0c9b3d608a7f71ef15bd634b7c6df3e9`。
- 灰模在约 1.320–1.3705 的编排时钟区间把鼻侧的 70 个顶点全部包进颈管，出入时才有可计算的表面交线。颈口现在绕鼻侧壳退让，鼻侧件不移动。两块下颈片在各自切向坐标平移 7.32、3.81 cm，前段侧颈片平移 2.32 cm。三块保持刚体，不会为了肉眼看起来没问题而裁去任何三角面。
- 连续检查使用端点扫掠 BVH 和三角面间固定分离轴。每条通过的分离轴在两个端点、同一符号方向上都保留大于 2 µm 间隙，顶点线性插值时同样成立。不能证明安全的区间加入实际求值的中间姿态，再检查子区间。另以 240 Hz 对实装的 1,921 个插值位置做三角面和接合检查，并在鼻侧旧问题区间额外做 428 个双射线奇偶检查。
- 排除项仅为结构本身的接合。固定下颈到肩、前肢保持原三角面对数。颈片可接触各自肋位两侧一环，原头骨、下颌、喉部件可接触原颈口范围。下颌只与原来三块相邻头件共享有意接合。共享顶点的相邻颈管面按同一张网处理，随刚体同步的头件不改变原接合。其余活动件与固定件、颈片互相之间、非邻接颈管面、鼻侧与颈管均参与检查。角尖探出盘缘接受的是约 1.91 秒的投影外伸，不豁免穿过任何实体。
