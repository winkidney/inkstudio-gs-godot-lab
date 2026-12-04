# 衔日鲲动态壁纸

Linux x86_64，面向 KDE Plasma 6 / Wayland，单屏、单人。s19 美术资源为「擦玻璃的阿毛」创作，按 [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/) 分发。壁纸加入头部跟随，默认启用 s19 的 `whale_eclipse` 演出，保留浮尘、体积光和阴影。原始场景资产未改。

## 启动和校准

- 解压发布包，在 KDE Wayland 会话运行 `./launch.sh`。它启动原生 Wayland 预览，摄像头默认取 `/dev/video0`，可以用 `--camera /dev/v4l/by-id/…-video-index0` 选择稳定节点。
- 启动后正视屏幕并保持约一秒。首次捕获 24 个有效样本后，以中位数校准。侧移驱动主要视差，姿态只做少量补偿。重新启动即可重新校准。
- `./launch.sh --synthetic` 使用可重复的轨迹，不开摄像头。 `./launch.sh --no-camera` 只播放居中的 s19。退出窗口会停止后端并释放设备。
- 后端依赖 KDE 的 `org.freedesktop.ScreenSaver` 和系统 `gdbus` 查询锁定状态。锁屏或无法确认状态时不采集。没有有效姿态时自动回中，动画不停。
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

`make wallpaper` 会复用本机 `/tmp/ink-wallpaper-deps` 下已有的追踪环境与模型。若放在别处，用 `WALLPAPER_PYTHON` 和 `WALLPAPER_MODEL` 指定 Python 与模型文件。可覆盖 `WALLPAPER_CAMERA`、`WALLPAPER_RESOLUTION` 和 `WALLPAPER_PORT`，默认分别为 `/dev/video0`、`1280x720` 和 `49385`。

需要单独调试时，可运行 `godot --display-driver wayland --rendering-method forward_plus --path godot -- --wallpaper`，另一个终端运行 `python3 tools/wallpaper/tracker.py --synthetic`，或指定 `--model /path/to/face_landmarker.task` 接真人摄像头。

构建使用 Python 3.12、Godot 4.7.2 及匹配的 Linux 导出模板、rsync、uv。下载固定的 [Face Landmarker float16 v1](https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task)。构建脚本校验模型 SHA256。

```sh
uv venv --python 3.12 /tmp/ink-wallpaper-build
uv pip sync --python /tmp/ink-wallpaper-build/bin/python tools/wallpaper/requirements.txt
tools/wallpaper/build.sh /tmp/ink-wallpaper-release /path/to/face_landmarker.task /tmp/ink-wallpaper-build/bin/python
```

`build.sh` 在临时工程中只打包 s19 场景数据，发布物为 Linux x86_64 压缩包及 SHA256。用与目标系统兼容的发行版构建，不能假设 Linux 二进制跨任意 glibc 版本运行。发布前应在没有 Python 的目标系统离线解包验证。

UDP 默认端口为 49385，仅监听 IPv4 回环。包为 UTF-8 JSON，字段为 `v=1`、生产者的 16 字符 `session`、递增 `seq`、布尔 `valid`，以及有效包中的 `x/y/z/yaw/pitch`（-1 到 1）。无效包或 300 ms 无数据开始回中。两端可各自指定相同端口（Godot 用 `--pose-port`，追踪器用 `--port`）。
