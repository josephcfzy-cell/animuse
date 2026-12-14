# 镜头景深：从调焦到光圈动画

打开多平面镜头，展开「按摄影镜头计算离焦」。焦距 18–200 mm，静态光圈 f/1.2–22，感光面宽度 16–70 mm。焦距只标定离焦量，不会意外改变原有构图。旧工程默认保留原高斯。选圆形或 3–11 片叶片，调角度（±180°）和横纵比（0.5–2），点「应用镜头」。图示是积分采样点，不是背景贴图。

- **调焦**：给不同平面设不同的米制距离，给对焦轨写两个键。近处和远处穿过焦平面时，奇数叶片的光斑方向相反。
- **收光圈**：保持焦距与焦点不动。在播放头 0 秒输入 2，选线性，点「写入光圈帧」；在 1 秒输入 8 并写帧。半秒处应为 f/5。点标签跳转，长按删除。键帧优先于静态值；删完最后一键才回到静态光圈。重设镜头标定会保留光圈轨。「原高斯」只改光斑形状；「恢复传统景深」清除整个摄影镜头设定。
- **样例**：Lantern-Tide.animuse-pack 是可编辑的原创夜舟场景。用对应离线 HTML 查看近灯与远岸之间的焦点转移。它由 Swift 测试场景直接生成，不是 LLM 或 iPhone 端实录。AperturePull 只改变光圈，便于复验。

## 计算与调用

令 u 为物距、v 为对焦距离、f 为焦距（均按 mm），N 为播放头光圈，W 为画布宽度。传感器离焦圆直径 D = f² |u−v| / [N u (v−f)]，未变形半径为 D W / (2 × 感光面宽度)。原始等方差高斯 σ = 半径 / 2。沿用项目与输出的模糊上限；超限镜头不再严格按比例放大。

圆盘取 36 个等面积环扇区质心，多边形取 20–44 个等面积三角形质心。先等面积横纵拉伸，再整体旋转；子区域内未采到的方差用小高斯预滤近似。对同深度相邻绘层先合成，再对预乘颜色和透明度一起求平均。Metal 计算核与 HTML/SVG 算术滤镜使用同一组点。无随机抖动。播放开销随画布、模糊深度带数和采样数上升，大项目可先用原高斯。

应用与 AI 共用的 Swift 编辑入口（工程时长至少 1 秒）：

```swift
try PhotographicDepthEdit.apply(.lens(focalMM: 150, fNumber: 2, sensorMM: 36), in: &p)
try PhotographicDepthEdit.apply(.iris(blades: 6, angle: 45, squeeze: 2), in: &p)
try PhotographicDepthEdit.apply(.apertureKey(time: 0, fNumber: 2, ease: .linear), in: &p)
try PhotographicDepthEdit.apply(.apertureKey(time: 1, fNumber: 8, ease: .linear), in: &p)
let stop = p.camera.multiplane?.photoDefocus?.fNumber(at: 0.5)
```

无镜头时不会暗中添加光圈轨。写键吸附工程帧，删除必须匹配原时间，避免误删相邻高帧率键。光圈键支持内置缓动，不接受自定义贝塞尔。

## 复验与边界

运行 `bash CineIrisTests/run.sh` 检查几何、持久化、非法输入、动态光圈与导出。加 `IRIS_OUTPUT=/tmp/iris-proof IRIS_PIXELS=1` 保留产物并跑像素实验，需 Python、NumPy、Pillow、librsvg、Cairo 和 Node；再提供 `IRIS_BROWSER=/path/to/chromium` 与 Python Playwright 可测真实 HTML 投影与浏览器截图。

本轮 Swift 5,420 项断言通过。独立像素实验解码 16×16 测试光源，不读生成器的采样点或 σ，按均匀圆盘和正多边形解析二阶矩校验。Node 动画帧和独立 SVG 均以 librsvg 光栅化；另测离线 Chromium 138。129 组光源测量中，有限入瞳单轴二阶矩最大相对偏差 3.484%。另固定焦点 2 m，远处 20 m 光源在 f/2、5、8 的水平附加方差约 185.42、28.22、11.01 px²。该数字是测试图结果，不代表整部影片误差。

这是分层景深，不是逐像素深度光线追踪。没有场景遮挡重建、衍射、镜头畸变、HDR 光能或自动曝光联动；叶片数、角度和拉伸仍是静态参数。独立 SVG 不替代浏览器的透视变换。NativeTests/CineIrisAcceptanceTests.swift 已提供设备侧验收，Linux 结果不代替 Apple SDK 编译及 Metal 真机验证。
