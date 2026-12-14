# 可编辑几何形状

在图层面板点 **添加 → 绘制几何形状**。选择矩形、椭圆、三角形、多边形、星形、箭头或螺旋线；设画布坐标、宽高、笔宽和填描颜色。可以锁成等宽等高；边数、尖角、圈数以及箭杆／星形内半径按类型出现。原道具及粒子素材菜单保留。

插入产生一个可撤销的矢量图层；它不是 PNG。用点编辑、骨骼绑定或图层关键帧继续制作。预览和插入使用同一生成器；螺旋由开放三次曲线构成，不能误填成实心饼。草稿开启后工程若变化，旧草稿不得写入。创建完成后节点可编辑，形状参数不保留为独立的再编辑历史；属于基础几何预设，不代表复刻 Moho 所有形状工具、网格建点或画布交互。

```sh
mkdir -p build/geometry
ANIMUSE_GEOMETRY_OUTPUT="$PWD/build/geometry" bash GeometryPresetTests/run.sh
python3 GeometryPresetTests/pixels.py build/geometry   # Linux：Chromium、Playwright、Pillow
```

测试生成含七种形状的项目包、独立 SVG 和离线网页；移动一个原始锚点用独立 SVG 的真实像素确认。AppleAcceptance 清单另有同入口界面和 Metal 像素测试；仅列入不表示已在设备上跑过。
