# 局部 SVG 复用与原生可编辑实例

在严格的静态原画入口（SVGScene.Options.strictArtwork=true）使用 defs 里的有名 g、单个原语或 symbol。引用仅可写 href="#id" 或在根绑定标准命名空间的 xlink:href="#id"。允许先引用后声明与无环嵌套。每个 use 克隆为独立、持久的原生层组，可在该份上改颜色、点、位置、时间轴，不是位图，不与另一个实例联动。实例具有 id 时，最外层保留该语义名；定义内部 id 变成各副本本地可编辑名称，并按现有规则消除重名。不会保存资源指针或在播放时解释 SVG。

```xml
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 60">
  <defs>
    <g id="bamboo"><path d="M0 8 Q8 -5 21 5 Q10 17 0 8Z"/></g>
  </defs>
  <use id="left" href="#bamboo" x="8" y="18" fill="#547465"/>
  <use id="right" href="#bamboo" x="67" y="23" transform="rotate(12 70 29)" fill="#87967F"/>
</svg>
```

* 作用于 use 的变换先包住 x/y 位移；被引用元素自己的显式样式优先于实例传入的 fill/stroke/color。允许普通实例 opacity、数字 x/y 和严格支持的变换。use 不接受任意 CSS 样式、变形、跨文档链接、外部图像或级联变量。普通 g/原语没有可缩放视窗；不要给这些 use 写 width/height，改用 transform。group 透明度与继承型填充/描边透明度并非同一件事：复用文件的组上不能用 fill-opacity/stroke-opacity，请在实际图元设置它们。
* symbol 的 viewBox 配合 use 上明确正数 width/height，可用默认 xMidYMid meet 或 none；非零原点、各向缩放、居中留白按视窗换算。默认 overflow=hidden：把实际 viewing rectangle（包括 meet 留白）建为原生矩形裁切，而不是悄悄让溢出绘制。显式 overflow=visible 不截断。没有 viewBox 的 symbol 只在显式 overflow=visible 且不指定视窗宽高时接受。嵌套裁切/复合蒙版、自定义其它对齐或 slice 不在本功能范围。仅支持由 defs 直接定义的局部对象；不把普通可见图层 id 当模板。允许在分组绘制阶段私有 defs 中提前放入合法的局部图案。暂未用到的图案单独进行一次同样有界的静态原生校验；未引用的图层不写入工程，循环/外链/非法几何也不会因为暂未使用被放过。被引用的模板必须确实画出几何。
* 工作量限制：源和物化后分别 ≤1 MiB、≤4096 元素、深度 <32，物化后 ≤2048 图元、原有 65,536 几何命令预算不变。暂未用到的模板另有同上界的验证预算，不挤占真实画面放置数。最多 64 个局部模板、256 次实际放置（含嵌套放置）、8 级引用；最多 32 种生成视窗裁切并服从原有 clip/paint 预算。仅在这类输入里保留标识符前缀 __animuse_use_viewport_。拒绝递归、悬空引用、外链、脚本、实体、超预算/不支持的视窗，整个导入事务回滚。本次不增加 gradientTransform、userSpaceOnUse 渐变、滤镜、CSS 动画或完整 SVG 支持。
* 独立实例不是可链接的 symbol 编辑库；编辑一份不会更新其他份。验收不声称已在 iPhone 或 Metal 上正片试映。

验收：`ArtPipelineTests/build-probe.sh /tmp/animuse-probe`（可通过 SWIFTC 指定 Swift），然后 `python3 -B SVGUseTests/check.py /tmp/animuse-probe`。比较原 SVG 与实际 ProjectFile 保存重开后的原生渲染；用原生关键帧在一个实例上切换显隐并位移，对照独立原文件渲染和兄弟组不变性。还校验 256 正例与非法输入事务拒绝。需要 Linux/Swift、Python、NumPy、librsvg/Cairo，不制作 IPA 或使用在线模型。
