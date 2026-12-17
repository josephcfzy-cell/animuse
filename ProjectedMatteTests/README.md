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
- 摄影高斯、文字/粒子组合来源、像素外扩、真网格、分层 PSD 等边界不变。网页拒绝 Gaussian 组合，不用清晰图冒充结果；可用受支持的纯矢量 SVG，或原生单眼或立体输出。

## 双眼、高斯与快门的组合复测

```bash
ANIMUSE_STEREO_TEMPORAL_EVIDENCE="$PWD/temporal-eyes" bash ProjectedMatteTests/run.sh
STEREO_OPTIMIZATION=-Onone bash Tools/StereoRender/build.sh "$PWD/animuse-stereo"
python3 ProjectedMatteTests/stereo_temporal_pixels.py "$PWD/temporal-eyes" "$PWD/animuse-stereo" "$PWD/temporal-pixel-readback"
```

核心控制器用只接受单眼原始画面的假光栅回调记录**实际导出器**调用的时间和眼位。覆盖原工程帧率、PAL / NTSC 逐行及隔行，验证跨切镜限制、第一眼缓冲保留、失败清理、独立扩边和 UHD 单眼预检。Python 通过实际 CLI 解码 TIFF、MOV，用闭式高斯矩形积分（偏航使用梯形截面数值积分）及独立时间积分核对，不用 `Pose` 或 Metal 的像素当答案。可用 `ANIMUSE_STEREO_MATTE_AGENT` 运行 StudioChat 测试生成真实对话和 Agent 保存的封包目录，作为 Python 的可选第四个参数。注册的 `testStereoGaussianMatteShutterKeepsIndependentEyeAndTime` 仍须在 Apple Metal 上另行运行。

## 智能骨虚化：同一眼位由清晰进入虚化，再反向核对

```sh
root=$(mktemp -d)
ANIMUSE_DIAL_MATTE_EVIDENCE="$root/models" bash ProjectedMatteTests/run.sh
ANIMUSE_DIAL_MATTE_CHAT="$root/chat" bash StudioChatTests/run.sh
STEREO_OPTIMIZATION=-Onone bash Tools/StereoRender/build.sh "$root/stereo"
python3 ProjectedMatteTests/dial_pixels.py "$root/models" "$root/stereo" "$root/pixels" "$root/chat"
```

固定 8 米焦面、16 米接收平面、双眼基线 380 毫米；两级蒙版来源各有自己的深度，包含画面外的图稿。仅改变拨杆的角度。平行和透视镜头均检查 13 帧逐眼 TIFF，并另验 360° 快门的子帧。Python 直接对两块矩形做高斯积分，比较错误眼位、基础强度不变的反例、正向开与反向关的画面，独立读回对话与 Agent 生成的原生工程输出。最后一个目录可省略，此时仅检查直接构造的文档。Apple 验收 `testSmartBlurMatteReallocatesOnZeroCrossingInMetal` 在乱序帧与不同眼位下对照静态镜头，须在支持 Metal 的设备另行执行。


## 有限光圈交叉深度复核

```sh
root=$(mktemp -d)
ANIMUSE_PROJECTED_PUPIL_EVIDENCE="$root/models" bash ProjectedMatteTests/run.sh
STEREO_OPTIMIZATION=-Onone bash Tools/StereoRender/build.sh "$root/animuse-stereo"
python3 ProjectedMatteTests/pupil_pixels.py "$root/models" "$root/animuse-stereo" "$root/readback"
```

平行和针孔镜头，2.5 / 8 / 14 米三个深度，两级嵌套来源，圆形和旋转的三叶瞳孔，三个实际 f/ 值。独立 Python 先按薄透镜方程推导每只眼和各深度位置，再用等面积样本积分每条射线的嵌套矩形覆盖。对照错误模型：先平均各层后才应用蒙版、只移动接收层、用另一眼、冻住 f 值。交叉核对的是实际 CLI 归档中的 TIFF，并验交换眼序。Apple 验收 `testFinitePupilReprojectsEachDeepMatteInMetal` 独立运行，参考光栅不替代 iOS 实机。


## 有限光圈 × 联合曝光复核

```sh
root=$(mktemp -d)
ANIMUSE_PUPIL_SHUTTER_EVIDENCE="$root/models" bash ProjectedMatteTests/run.sh
STEREO_OPTIMIZATION=-Onone bash Tools/StereoRender/build.sh "$root/stereo"
FRAME_OPTIMIZATION=-Onone bash Tools/FrameRender/build.sh "$root/mono"
python3 ProjectedMatteTests/pupil_shutter_pixels.py "$root/models" "$root/stereo" "$root/readback" "$root/mono"
```

真实项目包含 27 光线三叶瞳孔、光圈动画、两个独立移动的蒙版平面、四样本三角快门和镜头切点。滚动版另外启用负向扫描与中间蒙版局部时间固定。独立 NumPy 按各眼、各光线以及真实时刻计算矩形透明度，再用独立的行插值权重核对 TIFF。脚本比较故意漏掉切点、局部保持、眼位、快门或行扫描的反例。Swift 另外查证单一线性光累加器：先把每个时刻量化成 8 位再平均，会吞掉用来校准的半透明像素。Apple 验收 `testStereoPupilShutterPreservesEyeCutAndEditedLocalClockInMetal` 需另行运行。


## 有限入瞳的分组绘制顺序

```sh
root=$(mktemp -d)
ANIMUSE_PUPIL_ORDER_EVIDENCE="$root/models" bash ProjectedMatteTests/run.sh
STEREO_OPTIMIZATION=-Onone bash Tools/StereoRender/build.sh "$root/stereo"
FRAME_OPTIMIZATION=-Onone bash Tools/FrameRender/build.sh "$root/mono"
python3 ProjectedMatteTests/pupil_order_pixels.py "$root/models" "$root/stereo" "$root/readback" "$root/mono"
```

两个不同深度及原点的红／蓝平面在同一隔离组内竞争绘制顺序。命名的父组受两级隐藏蒙版裁切，光圈与画面位置在快门时段内变化。记录真实立体 TIFF，交叉检查平行与针孔、组内与相机全局规则；另编码真实中心眼 H.264 MP4。独立按每眼的物理光线原点、现场真实时刻及两级矩形覆盖计算线性 RGB 积分。错眼、静止时刻、固定中心眼顺序和仅按 Z 排序都不能重现屏幕颜色。单独的偏航、俯仰和滚转图再用逐像素光线与平面求交，检查把入瞳位移误用固定世界轴的反例。Apple 验收 `testPupilDistanceOrderRecomputesForEveryEyeInMetal` 另行执行。


## 有限光圈的投影蒙版外扩

```sh
root=$(mktemp -d)
ANIMUSE_PUPIL_GROW_EVIDENCE="$root/models" bash ProjectedMatteTests/run.sh
STEREO_OPTIMIZATION=-Onone bash Tools/StereoRender/build.sh "$root/stereo"
FRAME_OPTIMIZATION=-Onone bash Tools/FrameRender/build.sh "$root/mono"
python3 ProjectedMatteTests/pupil_grow_pixels.py "$root/models" "$root/stereo" "$root/readback" "$root/mono"
```

样例包含带三角快门和滚动扫描的平行／针孔镜头、两级组合成外扩、内部反相试样，以及原本全在左边界之外的白色模版。独立 Python 按实际眼位和子帧推导矩形像素覆盖，逐层做九邻域最大值，然后才反相、乘透明度及积分。另测错误的提前裁边、遗漏其中一级以及先反相后外扩，真实地触发像素差异。桌面参考光栅必须原始画幅 1×；半幅请求在发布前失败。Apple 验收 `testPupilMaskExpansionSamplesOutsideCanvasInMetal` 要在支持的设备另行运行。

### 八项混合栈与 Agent 工程

沿用上面的 `$root` 与编译结果，执行：

```sh
ANIMUSE_PUPIL_STACK_AGENT="$root/chat" bash StudioChatTests/run.sh
python3 ProjectedMatteTests/pupil_grow_pixels.py "$root/models" "$root/stereo" "$root/stack" --compound "$root/chat"
python3 ProjectedMatteTests/pupil_grow_pixels.py "$root/chat" "$root/stereo" "$root/movie" --compound-movie "$root/mono"
```

仅运行第二行时可省略最后的聊天工程目录。第三行把 Agent 重开后的草案实际编码为 H.264，逐帧检查中心眼像素。八项栈含两个组合成来源和六个不同深度的独立原始矢量；两级蒙版外扩、原始填充与普通笔触模式、加减相交、反相、快门切点及滚动扫描同时启用。读取两眼 TIFF 后逐像素检查，并验证丢失第二页、换序、漏掉任一原始外扩均可被区分。传入 Agent 目录时，另将实际 Agent 草案重开后输出的针孔双眼画面与原生编辑结果逐像素比较。此处不运行 Apple Metal。

### 同组矢量与有限光圈

仍沿用上面的模型与参考 CLI：

```sh
ANIMUSE_PUPIL_ROUTED_AGENT="$root/chat" bash StudioChatTests/run.sh
python3 ProjectedMatteTests/pupil_grow_pixels.py "$root/models" "$root/stereo" "$root/routed" --routed "$root/chat"
```

并行与针孔镜头各有左右眼、快门采样与双级隔离组。校验普通矢量在内部减去透明度，不把其原图、独立深度或描边偷换成组的外层效果。独立像素反例包括错误平面、描边算入、忽略扩边和顺序错置。Agent 工程可选，与独立本地编辑保存的项目逐像素交叉验证。

### 平行入瞳下的 PNG Alpha

用上面的同一套模型目录与参考 CLI：

```sh
ANIMUSE_PUPIL_PNG_AGENT="$root/chat" bash StudioChatTests/run.sh
python3 ProjectedMatteTests/pupil_grow_pixels.py "$root/models" "$root/stereo" "$root/plates" --plates-verify "$root/chat"
```

实际嵌入两张 RGB 相反、Alpha 相同的 PNG。参考 CLI 从真实文件输出两眼 TIFF，逐像素对照两种颜色和 Agent 保存的草案。独立模型按真实左右眼及入瞳偏移做双线性 Alpha 采样，再做九邻域最大值；错误的亮度采样、漏掉外扩、挪去别的深度都会改变结果。伪造正确 CRC 但压缩内容无效的 PNG，在准备阶段失败，不会产出归档。Apple Metal 验收单独执行。

### 八项既有蒙版的局部修订

```sh
ANIMUSE_MATTE_PATCH_AGENT="$root/chat" bash StudioChatTests/run.sh
python3 ProjectedMatteTests/pupil_grow_pixels.py "$root/models" "$root/stereo" "$root/matte-edits" --revisions "$root/chat"
```

逐眼读回完整原栈、只改权重、只改顺序三个工程及两份可选的 Agent 工程。独立公式单独计算加减的先后及 0.24 权重；每个新项目必须保留未受影响的真实像素并在相应区域产生变化。Agent 必须检查前后两页，错误来源、错时间、整栈重写和漏掉权重均不可提交。

### 隐藏 PNG 胶片的固定整数角与镜像配准

暂不编译时，只执行独立数值与源码约束检查：`python3 -B ProjectedMatteTests/oblique_contract.py`。已安装 librsvg 和 Cairo 的 Linux 主机可加 `--cairo`，独立检验原 PNG 的斜角与边缘透明度，不运行应用。下列原生、Agent、像素和 Metal 用例需在统一编译时另行运行。

    ANIMUSE_PLATE_REGISTER_AGENT="$root/chat" bash StudioChatTests/run.sh
    python3 ProjectedMatteTests/pupil_grow_pixels.py "$root/models" "$root/stereo" "$root/plate-registration" --registration "$root/chat"

独立像素参考在每只眼和快门子帧，反解固定旋转、源 X/Y 镜像、原枢轴和单独透明度，再取九点最大值。比较四个直角和无镜像、仅 X、仅 Y、双轴的十六种设置，另加 37°、45°、131°、359° 四种斜角。生成真实 TIFF 后，十二种实际变换必须彼此可区分；等价的设置必须产生同样的完整光学 Alpha 片段。检测镜像顺序颠倒、漏单轴、枢轴误用和忽略平移关键帧的反例。可选的十九个 Agent 草案必须逐像素匹配原生 TIFF。CRC 正确但不能解码的 37°、90°、180° 胶片仍不得发布。


### 静态四分之一像素定位

    ANIMUSE_PLATE_REGISTER_AGENT="$root/chat" bash StudioChatTests/run.sh
    python3 ProjectedMatteTests/pupil_grow_pixels.py "$root/models" "$root/stereo" "$root/plate-offset" --offset "$root/chat"

同源使用四个刻意非整数的正负位移，逐眼比较原画及移动后 TIFF。独立 Alpha 参考以画布轴的位移反解带局部镜像、直角或 37° 旋转和已知 XY 行进的 PNG；直接检测漏走、像素取整和错误的局部方向。Agent 归档必须逐像素匹配原生 TIFF，无法解码的 PNG 在导出前拒绝。
