# 衔日鲲动态壁纸

Linux x86_64，面向 KDE Plasma 6 / Wayland，单屏、单人。s19 美术资源为「擦玻璃的阿毛」创作，按 [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/) 分发。壁纸加入头部跟随，默认启用 s19 的 `whale_eclipse` 演出，保留浮尘、体积光和阴影。原始场景资产未改。

## 启动和校准

- 解压发布包，在 KDE Wayland 会话运行 `./launch.sh`。它启动原生 Wayland 预览，摄像头默认取 `/dev/video0`，可以用 `--camera /dev/v4l/by-id/…-video-index0` 选择稳定节点。
- 启动后正视屏幕并保持约一秒。首次捕获 24 个有效样本后，以中位数校准。重新启动即可重新校准。
- 无配置时使用 **原地转头**（`turn`）。左右转头看两侧，抬头和低头看上下，前后挪动不改变取景。默认转头约 ±29°、俯仰约 ±23° 达到满幅。
- **宽幅侧移**（`translate`）用实际左右位置驱动水平视差，保留抬头和低头看上下，不叠加头部升降或左右转头。左右各约 2.7 个校准眼宽达到满幅。前后位移默认不影响取景，可在这档单独调节。
- 正视时保留原构图。两档默认每侧可探索约为基准画面宽度 40%、高度 32% 的范围，斜向极限会合并限幅。壁纸使用额外的天空补光、岩面反光和有深度的薄雾与浮尘，普通 s19 演出不受影响。
- `./launch.sh --wallpaper-mode translate` 为本次运行选择侧移档。`./launch.sh --synthetic` 依次模拟转头、俯仰、宽幅侧移和失追，不开摄像头。`./launch.sh --no-camera` 只播放居中的 s19。退出窗口会停止后端并释放设备。
- 后端依赖 KDE 的 `org.freedesktop.ScreenSaver` 和系统 `gdbus` 查询锁定状态。锁屏或无法确认状态时不采集。短暂丢脸时保留视角，持续失追才平滑回中。动画不会暂停。
- 本机发布包包含追踪模型和 Python 运行时。无需 pip 或联网，仍需兼容的 Linux 系统、Wayland 和 Vulkan 驱动。

## Plasma 桌面

1. 在 KDE 的壁纸设置里，通过「获取新壁纸插件」安装 [Application Wallpaper](https://store.kde.org/p/2318884/)，或按[上游说明](https://invent.kde.org/dos/plasma-wallpaper-application)安装 `net.dosowisko.PlasmaApplicationWallpaper` 及 QtWayland Compositor QML 模块。
2. 壁纸类型选 **Application**，命令填写发布目录下启动脚本的绝对路径，例如 `/home/me/ink-wallpaper-linux-x86_64/launch.sh --hosted`。保持 **Allow input** 关闭。可以先加 `--synthetic` 验证视差，看到正常画面后再移除该参数使用摄像头。
3. 要恢复原壁纸，在同一设置界面切回原壁纸类型和图像。不要将此命令设成锁屏壁纸或登录自启。
4. 若预览正常但桌面没有画面，检查 QtWayland 模块、宿主日志和 Vulkan 驱动。QtWayland 的 DMA-BUF 变量必须配置在宿主进程而不是 Godot 客户端。不要仅为调试修改全局会话环境。降低运行分辨率可在启动命令里传 `--resolution 1280x720`，但在桌面模式下宿主可能按屏幕尺寸重配客户端。

## 备用方案：独立渲染帧桥

若 Application Wallpaper 的嵌套 QtWayland 无法建立 Vulkan 交换链，安装包内的 `plasma-frame`（`kpackagetool6 -t Plasma/Wallpaper -i ./plasma-frame`），并执行 `./launch.sh --bridge`。先试效果可加 `--synthetic`。

在 Plasma 壁纸设置中选择 **Ink Wallpaper Frame Bridge**，填入启动器打印的绝对帧路径。Godot 在独立的虚拟 KWin 中保持 Vulkan Forward+，输出 1280×720 的最新场景帧到用户运行时 tmpfs。壁纸层异步读取，相机帧不会写入此目录。此路线仍需系统的 `kwin_wayland` 和 `dbus-run-session`，不会修改当前用户的 KWin 配置。停止时在启动终端按 Ctrl+C，再切回原壁纸。帧桥的 720p 输出不同于原生 1080p 壁纸。

## 本地开发和离线包

预先导出并导入 s19，在仓库根目录运行 `make wallpaper` 启动 Godot 预览和摄像头追踪，或运行 `make wallpaper-synthetic` 用模拟头动预览。关闭窗口会一起停止追踪器，不会改桌面壁纸。普通场景浏览器仍用 `godot --path godot`。

`make wallpaper WALLPAPER_MODE=translate` 为本次启动切到侧移档，也可显式指定 `turn`。省略启动参数时使用已保存模式，没有配置就用转头档。

`make wallpaper DEBUG=1` 或 `make wallpaper-synthetic DEBUG=1` 会在左上角显示 Head Tracking 文字，按 `F3` 开关右侧面板。在面板里可切换模式，并分别调整水平和垂直视域、死区、平滑等。切档会平滑过渡，不需要重新校准。

- `Stillness threshold` 控制头停住后多大的相对变化才重新带动镜头。默认 5%，按追踪输入量程计，设为 0 可关闭锁定。静止不必正对屏幕，HUD 的 `FILTER` 显示 `HOLD`、`FOLLOW` 或 `LOST`。
- `Whale size` 默认 `Fixed`，以启动后的首个预览画面为基准。最大化时鲸鱼不放大，周围会显示更多场景。窗口缩得比基准小时才缩小以保留构图。`Scale with window` 恢复原先随窗口缩放的行为。
- `Motion view widening` 单独控制头动时打开多少额外取景（0–30%，默认 6%），不改正视构图或左右、上下行程。极限机位仍保留最低的防裁切边距。

`Save` 写入两档的设置、当前模式和全局鲸鱼尺寸选项。`Reset defaults` 只恢复所选档的运行时默认值。

设置保存到 `${XDG_CONFIG_HOME:-$HOME/.config}/inkstudio-gs-wallpaper/tracking.cfg`，也可以通过绝对路径 `INK_WALLPAPER_CONFIG` 指定文件。旧版位置配置作为侧移档设置，启动模式仍默认转头。已有双档配置中，原来用满幅的轴升级到新满幅，设得更小的轴保持原值。普通预览和实际壁纸会在下次启动时读取同一份设置。发布包可用 `./launch.sh --wallpaper-debug` 调参。和 `--hosted` 或 `--bridge` 一起使用时只显示文字，不拦截桌面操作。HUD 的 Sample 是摄像头取帧返回后的样本年龄，不是头动到屏幕的总延迟。不会显示或保存摄像头画面。

`make wallpaper` 会复用本机 `/tmp/ink-wallpaper-deps` 下已有的追踪环境与模型。若放在别处，用 `WALLPAPER_PYTHON` 和 `WALLPAPER_MODEL` 指定 Python 与模型文件。可覆盖 `WALLPAPER_CAMERA`、`WALLPAPER_RESOLUTION` 和 `WALLPAPER_PORT`，默认分别为 `/dev/video0`、`1280x720` 和 `49385`。

需要单独调试时，可运行 `godot --display-driver wayland --rendering-method forward_plus --path godot -- --wallpaper`，另一个终端运行 `python3 tools/wallpaper/tracker.py --synthetic`，或指定 `--model /path/to/face_landmarker.task` 接真人摄像头。

从仓库根目录运行 `godot --headless --path godot --script res://wallpaper/test_head_pose.gd`，可回放两档的姿态噪声和丢帧。用比 1280×720 更大的 Wayland 屏幕可验证实际窗口尺寸变化。

```sh
godot --display-driver wayland --rendering-method forward_plus --resolution 1280x720 \
  --path godot --script "$PWD/tools/wallpaper/test_framing.gd" \
  -- --wallpaper --wallpaper-debug --pose-port 51201
```

构建使用 Python 3.12、Godot 4.7.2 及匹配的 Linux 导出模板、rsync、uv。下载固定的 [Face Landmarker float16 v1](https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task)。构建脚本校验模型 SHA256。

```sh
uv venv --python 3.12 /tmp/ink-wallpaper-build
uv pip sync --python /tmp/ink-wallpaper-build/bin/python tools/wallpaper/requirements.txt
tools/wallpaper/build.sh /tmp/ink-wallpaper-release /path/to/face_landmarker.task /tmp/ink-wallpaper-build/bin/python
```

`build.sh` 在临时工程中只打包 s19 场景数据，发布物为 Linux x86_64 压缩包及 SHA256。用与目标系统兼容的发行版构建，不能假设 Linux 二进制跨任意 glibc 版本运行。发布前应在没有 Python 的目标系统离线解包验证。

UDP 默认端口为 49385，仅监听 IPv4 回环。包为 UTF-8 JSON，字段为 `v=1`、生产者的 16 字符 `session`、递增 `seq`、布尔 `valid`，以及有效包中的 `x/y/z/yaw/pitch`（-1 到 1，`pitch` 向下为正）。可选的 `wide_x`（-1 到 1）用更宽的区间重新归一化，侧移档在旧包没有此字段时沿用 `x`。无效包或 300 ms 无数据开始回中。DEBUG 可附加 `debug` 对象，包含 `state`、取帧返回时的 Unix 毫秒 `sample_ms` 和推理耗时 `infer_ms`。两端可各自指定相同端口（Godot 用 `--pose-port`，追踪器用 `--port`）。
