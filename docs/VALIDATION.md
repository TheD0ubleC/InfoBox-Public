# 验证记录

InfoBox 1.0.0+8。Flutter 3.47.8 / Dart 3.13.7。Windows 通过格式、静态分析和 85 项核心及控件测试。范围包括加密存储、备份恢复、后台草稿、离线图标、保号提醒、排序、卡面编辑、扫描结果解析与校验提示、四种堆叠、卡组织分组、收纳包和默认页面。使用 Flutter 内置渲染截图核对界面。

公开源代码从经过检查的源码快照开始。iPhone 相机授权、实卡识别率和不同光照下的效果需要真机验证。

## 卡片展示与 OCR 回归（1.0.0+11）

Windows 格式、静态分析、88 项测试和 Debug 构建通过。Flutter 内置测试验证横竖屏展示、12° 限幅、拖动、减少动态效果、后台恢复、材质保存及加密备份恢复。

[macOS 只测试工作流](https://github.com/TheD0ubleC/InfoBox-Public/actions/runs/46183221259)运行 Apple Vision 和 Dart 解析，8 张程序绘制的虚构卡片全部通过。样图与对应的 Vision 输出见 [测试产物](https://github.com/TheD0ubleC/InfoBox-Public/actions/runs/46183221259/artifacts/15279095450)。测试复现凸字重叠造成的数字组重复和斜拍造成的分组断裂，修复后保留原样图。下载后的识别结果在 Windows 复跑同样通过。实时取景、对焦及运动传感器仍需 iPhone 真机核对。

[iOS 构建](https://github.com/TheD0ubleC/InfoBox-Public/actions/runs/46183217546)通过，源码 `86715786ce66c6fdd0365cb556cb9d6550ff15d8`。已验证 IPA 完整性、iPhoneOS arm64、最低 iOS 15.0、相机与运动权限声明及 SHA-256 `d0c22df2f2960641da89f928954814b7bb3e0c694e587949f2347cf214a7cfdf`。IPA 需签名后安装。

## 自动扫描与全部卡堆（1.0.0+12）

Windows 格式、静态分析、91 项测试和 Debug 构建通过。控件测试验证结果页显示完整卡号、校验失败提示、填写确认、直接点开每张卡、按发卡机构/卡组织/卡类型分组，以及卡堆原地展开和进入新页面。

[macOS OCR 测试](https://github.com/TheD0ubleC/InfoBox-Public/actions/runs/46188323616)的 10 张虚构样图全部通过，新增两种带客服电话和无标签姓名的复杂版式。样图触发了 Vision 同时返回完整卡号和被其覆盖的数字组的问题，合并时用原始观察框的位置消重。Windows 复跑相同 Vision 输出通过。摄像头取景、自动结束和实卡识别率仍需真机验证。

[iOS 构建](https://github.com/TheD0ubleC/InfoBox-Public/actions/runs/46188890088)通过，源码 `ee28f0082e347dbcd4386cac8dcb22545022bd7e`。已验证 IPA 完整性、iPhoneOS arm64、最低 iOS 15.0、自动扫描原生通道及 SHA-256 `e17fb2bacf0892cbf4eefb11199539fccd3021390a49edcd9a86e095135f77ba`。IPA 需签名后安装。
