# 多平面嵌套蒙版与传统 Gaussian

两级隔离组各自投影，读取清晰的透明度。平面模糊发生在蒙版裁切之后，主画面外的画稿在有机会通过模糊进入画面时仍保留。先有保留工程的对照：完整画外形状、将嵌套蒙版解析为等价纯色块、错误地先裁掉画外形状。两种镜头均用相同的画面坐标和独立的高斯积分参考。

```bash
out=$(mktemp -d)
ANIMUSE_GAUSSIAN_EVIDENCE="$out" bash ProjectedMatteTests/run.sh
CHROMIUM=/path/to/chromium python3 ProjectedMatteTests/gaussian_pixels.py "$out"
python3 CompositedMatteTests/metal_kernel_host.py
```

第一步可用 Swift 6.2 兼容 Swift 5，生成可编辑工程、独立 SVG 和 13 帧压缩包。第二步需要 NumPy、Pillow、Playwright 和 Chromium，读取实际输出，核对解析高斯积分、真实画外贡献、同一时间回跳和序列去包。第三步是从生产 Metal 源提取的采样公式在 CPU 上执行，包含四种扩边距离；不是 Metal 或 MPS 实机验收。Apple 验收 `testSharpMatteOverscanAffectsReceiverGaussianOnly` 需要 Xcode 与 Metal。

## 双眼传统高斯与实际文件复验

继续使用上面生成的 `$out`（新的空目录）。需要 FFmpeg、librsvg 和 Cairo，检查运行程序写出的 TIFF 及 MOV，不依赖预先烘焙的样图。

```bash
bash Tools/StereoRender/build.sh "$out/animuse-stereo"
python3 ProjectedMatteTests/stereo_gaussian_pixels.py "$out" "$out/animuse-stereo" "$out/eyes"
```

- 构造隐藏的近、远两块蒙版，经嵌套隔离和组内隐加，裁到 16 米的红色平面。焦点在 13 帧内从 16 米切换到 5 米。每眼使用实际的视差，先解合成透明度，再对接收平面离焦。工程保存不会保留临时眼位。
- Python 依据每块图稿自己的深度与眼距推导视差，独立积分矩形和斜轴梯形的 Gaussian 面积；读回全部 13 帧的左右眼 TIFF、并排 MOV，并检查七种 TIFF 布局、独立 Alpha 通道、交换眼序、零眼距、半幅、四分之三画幅和删除画外来源的反例。双眼光栅化时为滤镜扩展最外层视口，最后裁切。小半径在参考光栅内存允许时最多用 4 倍线性采样，再平均预乘颜色，不影响用户 SVG 的原始画幅。
- Apple 验收 `testPerEyeGaussianMatteRetainsExteriorAndFocusInMetal` 交替读取左右眼、改变焦点再回跳，独立检查画面外贡献与内侧蒙版视差。Linux 复验只覆盖原生 Swift 控制器、CPU 公式与 librsvg/Cairo 参考光栅，不能替代 iOS Metal/MPS 实机，也不说明所有 Moho 功能已对齐。
- 摄影光圈、快门、智能骨骼驱动的虚化、文字/粒子组合来源、像素外扩、真网格、分层 PSD 等边界不变。网页拒绝 Gaussian 组合，不用清晰图冒充结果；可用受支持的纯矢量 SVG，或原生单眼或立体输出。
