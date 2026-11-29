# InfoBox

Flutter 本地资料保险库，仅银行卡、邮箱、手机号三个分类。无账户、后端、云数据库或自动同步。Windows 用于开发预览，iOS 为目标平台。

## Windows 启动与调试

已验证工具链：Flutter 3.47.8 / Dart 3.13.7，Windows，Visual Studio C++ 桌面组件。

```powershell
flutter pub get
flutter run -d windows
# 普通 Windows 布局
flutter run -d windows --dart-define=DEVICE_PREVIEW=false
```

默认 iPhone 15 Pro Max 逻辑尺寸 430 × 932，安全区域上 59、下 34，模拟状态栏、Dynamic Island 和 Home Indicator，依据窗口等比缩放。鼠标、键盘、热重载 `r`、热重启 `R`、DevTools 和断点使用常规 Flutter 流程。VS Code 启动配置已包含两种 Windows 模式。

预览借鉴相邻 Aster 的固定画布 + MediaQuery + FittedBox 思路，仅保留独立包装层，不引入设备模拟或窗口管理依赖。iOS 不应用此包装层。

**Windows 认证为模拟实现，只能使用虚构资料。** 数据仍以 AES-GCM 加密，开发密钥由 flutter_secure_storage 的 Windows DPAPI 实现保存；这不能提供真实的用户身份验证。

## 功能

- 三类资料的全部要求字段；分类、搜索、添加、详情、编辑、删除确认、关联条目。全部页面使用统一的中文 Cupertino 布局和内置 Noto Sans SC 字体，明暗主题；页面、分类、弹层、展开、复制反馈统一使用 280ms S 曲线（.65, 0, .35, 1），支持减少动态效果。
- iOS 首次启动和锁定后可自动请求 Face ID / Touch ID，支持 iPhone 锁屏密码回退。「设置 → 解锁」可选择锁定间隔或不锁定。切回时保留当前页面，若已锁定则在验证后恢复。系统重启应用时也能在验证后恢复 24 小时内已写入的加密编辑草稿。草稿独立于正式资料和备份，保存、退出编辑或手动锁定会清理草稿。所有锁定间隔都遮挡任务切换预览。
- 银行卡按真实比例展示。默认隐藏卡号中间 8 位和 CVV，解锁后可直接显示，20 秒后或切离应用时恢复遮挡。敏感字段复制和编辑已有银行卡仍需认证。编辑时卡号明文输入，安全码可切换显示。卡面底色与文字颜色支持色板和 HEX，实时预览。可独立开关、拖动五个字段及调整位置、宽度和字号，也可选择三种布局预设。
- iOS 的「扫描卡片」支持 VisionKit 实时取景、拍照和相册。实时扫描在多次读到一致且通过 Luhn 校验的卡号后自动打开结果页，显示完整卡号供核对。照片结果可提示校验失败，CVV 仍手填。识别在本机完成，优先使用卡号和持卡人标签，并筛掉客服电话和卡面标语。iOS 16 或更新版本中支持实况文本的设备可使用实时扫描，其余设备可拍照。
- 银行卡默认按完整卡面叠放。点露出的卡边即可原地展开该卡，再点卡面进入详情，点卡片下方的箭头收起。设置可切换不堆叠或按分组堆叠，分组卡堆支持原地展开或进入新页面。可按发卡机构、卡组织、卡类型或手动收纳包分组。收纳包与显示偏好随加密备份保存。
- 在银行卡详情点按卡面可进入全屏展示。亮面反光、磨砂细纹和拉丝金属随倾斜改变光照，也可保留原样。材质随卡保存及备份，横屏时可从侧边切换。iOS 根据设备姿态最多倾斜 12°，也可拖动卡面。开启系统减少动态效果时保持水平。
- 官方卡面和 Logo 手动导入、替换、移除、缩放与位置裁剪；加密保留原图。支持 JPEG/PNG/WebP，最大 12 MiB、2400 万像素。不猜测运营商品牌。
- 邮箱和手机号可输入 HTTPS 站点链接，点击获取声明的 favicon / apple-touch-icon，支持 PNG、JPEG、WebP、ICO 等栅格格式；不使用第三方图标聚合服务，不发送条目资料。图标下载后加密保存，离线可用；网络/证书/格式不受支持时保留手动导入。
- 245 个国家/地区的可搜索区号列表；国际区号和本地号码独立存储，粘贴国际号码可拆分；列表和详情一键复制不含国际区号的号码。邮箱列表也支持一键复制。
- 手机号标题前使用随应用内置的 SVG 国旗，区号与号码展示为 `+81 9000000000`；不改变规范存储或无区号复制结果。共享区号、地区不明的旧资料不猜测国旗。
- 银行卡标题位于卡面上方，全部列表优先列出银行卡；卡面可选无衬线、宋体、等宽字体，支持整卡字体、单字段覆盖及常规/中等/半粗/粗体，字体设置随加密条目保存，旧布局自动沿用默认字体。
- 整卡及单字段支持粗细、斜体和继承设置，字重通过变量字体的 `wght` 轴真实渲染；切换布局预设保留文字样式。Visa、Mastercard、JCB、Amex、银联、Discover 使用内置真实 SVG 图标，默认透明底，可选透明/原标/圆角/描边并调整大小、位置和宽度，保存后重新打开保留设置。透明版保留品牌本身的颜色与内部白色图案，去除外部底板。
- 25 组邮箱服务商预设、常见后缀及别名，选择后保留本地用户名，可自定义服务商和域名。选择预设不自动联网。

界面只保留操作与必要状态，不显示开发提示、宣传语、实现说明或重复按钮。平台能力边界见本说明和安全文档。Windows 与 iOS 共用相同页面、字体、间距和动效；系统授权、输入法等平台原生界面仍由各系统提供。字体源自 Google Fonts，许可保留在 `assets/fonts/OFL.txt`。
- 邮箱复制；运营商品牌与底层网络独立；支持 SIM/eSIM、无套餐保号、手动截止日期或最后操作日 + 周期自动计算。
- 手机号列表直接显示保号剩余天数（含当天和逾期），默认按截止日期排序。粘贴带空格或括号的号码也能搜索。
- 银行卡、邮箱和手机号分类各自可调整顺序。点击顶部排序按钮，拖动条目后点「完成」。自定义顺序也用于「全部」并包含在加密备份中。合并保留本机已自定义的顺序，替换使用备份内的顺序。
- 邮箱服务商选择页显示 24 个离线品牌图标，优先采用 SVG。选择预设会为邮箱条目附上对应图标，也可移除或替换。自定义图片仍随备份加密保存。
- 完成保号更新日期并重排提醒；有周期则从今天重算，无周期则清空已完成的手动截止日期，等待设定下一次日期。
- `.itvault` 在同一个加密文件内保存导入的卡面原图、邮箱和运营商 Logo，以及裁剪参数。设置和导入预览显示备份包含的图片数量。
- 提前 30/7/1 天默认提醒，可配置 0–3650 天、最多 16 个偏移及 HH:mm 时间。iOS 最近 64 条本地通知优先排程，显示真实权限与待发送数量；Windows 仅预览排程。
- AES-256-GCM 加密双快照；条目、原图、关系、设置和修改历史均加密。写入失败保留当前会话，启动恢复最新有效快照。
- `.itvault` 独立口令导出、完整性/版本校验、新增/更新/冲突预览、完全替换或合并，冲突逐条选本机/导入版本。UUID、修订祖先和删除墓碑参与手动同步；导入后重新用当前设备密钥加密。

## 结构

```text
lib/app/                    应用控制器、导航、主题、共享 UI
lib/features/cards/         卡面和裁剪显示
lib/features/entries/       三类字段规则、表单、列表、详情
lib/features/settings/      主题、通知、备份、导入预览
lib/core/models.dart        与 UI 无关的模型和日期逻辑
lib/core/card_design.dart   卡面布局与中间八位遮挡规则
lib/core/contacts/          区号、号码拆分、邮箱预设、站点图标
lib/core/security/          AES-GCM、设备认证、剪贴板接口
lib/core/storage/           加密双快照和失败恢复
lib/core/backup/            Argon2id 格式、校验、合并冲突
lib/core/notifications/     日期排程及平台适配
lib/core/device_preview/    Windows iPhone 独立包装层
ios/Runner/                 认证、Keychain、文件保护、图片、通知、隐私遮挡
test/                       核心、异常、表单、预览测试
```

## iOS 构建与限制

公开版本的构建产物在 [iOS 构建工作流](https://github.com/TheD0ubleC/InfoBox-Public/actions/workflows/ios.yml) 中下载。IPA 未签名，iOS 相机及 Face ID 仍需真机验证。


GitHub Actions 的 `Build iOS (unsigned)` 在 macOS 26 / Xcode 上构建固定 Flutter 3.47.8 的 arm64 Release，执行格式、静态分析和平台独立核心测试。推送 `main` 的源码变更或手动运行工作流即可触发。下载 `infobox-ios-unsigned` artifact 获取 `InfoBox-unsigned.ipa`、SHA-256 和构建信息；IPA 未签名，需自行签名后安装。Windows 预览的完整控件/截图测试继续在 Windows 执行。

Runner 的 Debug / Profile / Release 已统一配置 Keychain entitlements。实际设备运行仍需选择自己的 Team、签名和 provisioning profile；工作流不保存或使用 Apple 账户及签名材料。

需要 Mac、兼容当前 Flutter 的 Xcode / iOS SDK、Apple 签名配置、iOS 15+ 设备。使用 `flutter doctor` 检查工具链：

```sh
flutter pub get
flutter build ios --debug --no-codesign
open ios/Runner.xcworkspace
# 在 Xcode 中配置 Runner 的 Team 和 Bundle ID 后
flutter run -d <iphone-device-id>
```

Swift 通道已接入 LocalAuthentication（生物识别或设备密码）、带 userPresence 的 ThisDeviceOnly Keychain、Complete 文件保护及排除系统备份、UserNotifications、本机带过期时间的剪贴板和后台隐私遮挡。iOS 图片通过 PHPicker / 原位文件选择直接读入内存，应用不写明文图片缓存。

本机没有 macOS/Xcode；iOS 已通过远程 Xcode 编译，尚未真机运行，不能视为已通过安全验收。需要验证 Face ID 回退/取消、Keychain 与文件属性、后台快照遮挡、照片和文件提供方、通知实际投递、签名过期及跨设备恢复。详见 [安全说明](docs/SECURITY.md)。

免费 Apple ID 的 7 天签名过期后的本地通知不能作为可靠保证；无 APNs 或后台常驻依赖，仍需保留其他保号提醒。超过 64 条需再次打开 App 补排；更改时区后也请打开检查。

首版整库快照适合个人资料量，上限约 63 MiB 明文、1 万条记录；不支持大型图片库、多进程并发写或恶意文件回滚防护。Dart/系统内存不能保证所有历史字符串立即零化；当前未实现阻止系统截屏或录屏。未经过独立安全审计。

## 检查

macOS CI 在编译 IPA 前会生成虚构卡片图，经实际的 Apple Vision 和 Dart 解析检查卡号、有效期、持卡人和校验结果。手动运行 `Build iOS (unsigned)` 时勾选 `tests_only`，可单独运行检查并下载虚构样图。iPhone 实时取景和对焦仍需在设备上验证。

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter test test/ui_review_test.dart
flutter build windows --debug
```

测试覆盖加密随机性/篡改/错误密钥、磁盘重启及图片密文、写入中断、生产 Argon2id 参数备份往返/错误口令/截断/恶意参数、跨设备重新加密、导入失败原文件不变、同步/删除冲突、闰年/月末、提醒去重与时间、锁定竞态、三类表单增改删、解锁后显示和自动遮挡敏感字段、卡面自定义配色、预览尺寸/安全区/缩放命中和明暗无溢出。

应用首次为空库。无真实个人资料或个人图片。测试卡号和设备密钥仅在运行时临时生成，不写入源码；临时测试文件结束后清理。

仅 Windows Debug 可用的显式一次性重置命令（会替换当前保险库的全部条目和两份加密快照）：

```powershell
flutter run -d windows --dart-define=RESET_DEMO_DATA=true
```

生成银行卡、手机号、邮箱各 3 条虚构资料，邮箱使用 `.invalid` 域，号码不可用于真实通信。重置后应退出并按普通命令重新启动，避免带重置参数热重启再次替换。常规启动不会添加用例或删除资料。区号数据来源和许可见 [THIRD_PARTY.md](THIRD_PARTY.md)。

视觉验证使用 Flutter 内置控件控制、渲染和截图，不使用桌面 UI 自动化。全页浅色/深色截图输出到 `build/review/v2/`。
