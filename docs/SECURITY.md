# 安全与备份格式

状态：首版实现，可测试；未经过独立安全审计。Windows 调试运行和 Dart 测试已验证；iOS 原生代码已在macOS/Xcode 26.6完成未签名Release编译（见VALIDATION.md）。签名、安装与真机安全行为仍待验证。

## 本机保险库

使用 cryptography 2.9.0 的 AES-256-GCM，32 字节 CSPRNG 密钥、12 字节随机 nonce、16 字节认证标签；本地 AAD 为 `InfoBox.local.v1`。不自行实现密码学算法。

iOS 认证使用 `.deviceOwnerAuthentication`；Keychain 使用 `.userPresence`、`kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly`，关闭同步。无设备密码、认证取消或 Keychain 错误时拒绝解锁，没有明文或模拟回退。Windows 仅模拟认证，以 DPAPI 保护独立开发密钥。

系统认证遵循 [Apple LocalAuthentication 流程](https://developer.apple.com/documentation/localauthentication/logging-a-user-into-your-app-with-face-id-or-touch-id)，在可用时自动请求 Face ID/Touch ID，并允许设备密码回退。应用启动及锁定后的后台返回请求验证，取消不循环提示，手动锁定不立即重新打开；设置中可关闭自动请求。后台锁定间隔可配置，未超时和不锁定模式不会重复要求认证。后台锁定同时 invalidate 尚未结束的 LAContext，所有解锁、再次验证、密码设置结果检查会话代次。

## iPhone 系统锁屏密码

解锁和敏感操作都使用 `.deviceOwnerAuthentication`：默认优先生物认证，系统弹窗的回退按钮为「使用 iPhone 密码」。设备密码输入、失败限速及校验均由 iOS 管理，InfoBox 不提供密码输入框，不读取、保存或修改 iPhone 锁屏密码。Face ID不可用时由系统改用设备密码，没有独立App解锁密码或模拟密码验证。此行为依据 [Apple policy文档](https://developer.apple.com/documentation/localauthentication/lapolicy/deviceownerauthentication)；当前仍须在真机确认实际弹窗与Keychain访问行为。

设置保留自动解锁、后台锁定偏好和系统认证状态。`infobox.access.v1` 的安全存储记录现为version=2，含automatic及可选lockAfterSeconds设置（旧记录缺省为0）；仍使用设备限定的Keychain passcode属性、sync=false。旧version=1若包含App密码包装包，读取时不使用它解密；先通过系统认证取得原设备密钥，并成功读取原保险库，然后提交仅含偏好的v2记录，移除旧包及其尝试计数。失败/取消保留原配置；迁移写入失败不发布会话，允许重试；检查会话代次防止后台锁定后的迟到结果重新打开保险库。迁移不改设备密钥或保险库快照，不承诺物理擦除历史存储副本。

Windows仍只提供独立开发认证，不具备真实Face ID或iPhone系统密码，界面不伪造此能力。备份加密口令与设备认证独立，仍需用户单独设置，以便在另一台设备恢复；备份不包含自动解锁偏好、Keychain记录或设备密钥。遗失所有设备认证能力时，需要在可用设备或新安装中用独立备份口令恢复。

## 加密文件

Application Support 下 `vault/`（Windows 为 `development-vault/`）包含 `vault.0.enc` / `vault.1.enc` 两份完整认证密文，内部存 generation。交替写新一代，保留上一有效快照。iOS 原子写及 Complete 文件保护，目录排除系统备份；Windows flush 后发布新会话。中断可回退一代，损坏全部时拒绝解锁。旧快照可能包含删除前密文；删除不等于物理擦除，导出的历史备份不受影响。

原图、裁剪参数、资料、关系、设置和修订历史统一加密，无明文缩略图缓存。iOS 图片从 PHPicker / 原位文件 URL 读入内存，不在应用缓存写私人图片。用户原文件、系统相册、文件提供方缓存不由 InfoBox 管理。

## 会话与隐私

inactive时通过iOS原生窗口及Flutter实色层遮挡，并移除被遮挡内容的可访问性语义。后台锁定策略默认为立即，可选30/60/300秒或不锁定；正时间间隔既设置尽力执行的Timer，也在前台返回时检查截止时间，避免系统挂起Timer后绕过锁定。未超时/不锁定时会话及页面保留在内存；不锁定不会清除DEK/数据，是用户明确选择的持续解锁策略，隐私遮挡仍生效。iOS挂起可能推迟定时任务，不能承诺在后台精确时刻擦除内存。

到达锁定条件时销毁路由/表单、清除主会话DEK及图片缓存；先捕获导航位置、页面滚动/筛选、未保存表单与原图、导入预览选择，使用当前设备DEK和随机nonce进行AES-256-GCM加密，AAD为InfoBox.session-resume.v1。只在RAM保存密文，不写保险库/临时文件/备份。加密任务短期持有独立DEK副本与序列化字节，finally尽力清零；系统挂起及Dart字符串/引擎副本不保证即时擦除。密文快照上限72MiB，捕获/加密失败仍锁定。

解锁取得原设备DEK并读库后才解密恢复。编辑表单恢复已填内容，CVV重新隐藏。临时弹窗和选择器回到父页面。所有异步密钥及解密结果检查会话代次。连续hidden/paused事件只执行一次后台捕获，取消认证后再次后台保留已加密的恢复信息。

为恢复被iOS重启的编辑页，当前表单另存一份 `editor.enc`。它使用设备DEK、独立随机nonce及 `InfoBox.editor-checkpoint.v1` AAD，iOS沿用原子写入、Complete文件保护与系统备份排除。输入停顿时和离开前台时更新，包含表单值和预览图，至多20 MiB。只在验证及读库成功后尝试恢复，24小时后拒绝恢复并在读到过期草稿时尝试删除。保存、退出编辑及手动锁定尝试清理草稿文件。正式保险库和 `.itvault` 不包含草稿。若进程在写入完成前被中止，最多恢复最近一次完成的记录。编辑过的原条目若已更新或删除，或新草稿已保存为条目，则忽略该旧草稿。

解锁完成时一次性发布DEK、保险库和待恢复页面；通知排程回调结束前不发布半完成的会话。若在恢复首帧前再次进入后台，优先重新加密尚未被导航消费的原快照，不能用空导航栈覆盖。回前台时若上次解锁仍在收尾，等待其结束后再处理本次自动验证；取消验证不循环重试。

解锁后可直接查看完整卡号和 CVV，显示后 20 秒或切离应用时重新遮挡。复制敏感字段或编辑已有银行卡仍需系统验证。iOS 剪贴板 localOnly + 30 秒 expirationDate，清除前比较 changeCount。Windows 仅尽力清除仍与自身复制内容相同的剪贴板，不能控制系统剪贴板历史。

银行卡列表/卡面与默认详情按用户选择仅遮挡卡号中间 8 位，前后数字会显示；这不是完整遮挡。编辑输入框按产品要求明文显示卡号，CVV 可手动切换。卡面五个字段的开关仅影响展示，不删除原始数据；布局参数与条目一起加密、导出和同步。

iOS 扫描拍照或通过系统相册选择照片，由 Vision 在本机处理。应用不保存扫描原图或完整识别文本，不上传也不记录识别内容。相册中的原有照片由系统管理。识别结果先确认再填表，只有用户保存表单才写入正式保险库。已填表单继续使用同一套加密草稿机制。校验位仅用于提示核对，无法验证发卡状态。CVV 不从扫描结果填入。

只有用户点击获取图标时才访问输入的 HTTPS 站点和其声明的图标 URL；没有后台查询、图标聚合服务，也不向请求附加银行卡、邮箱或手机号资料。保留 TLS 证书验证和响应/像素/超时限制；网络或证书失败不绕过校验、不制造替代 Logo。只接受可解码的栅格图标并转为 PNG 后加密保存，网页脚本与 SVG 不执行；大网页只读取有界 HTML 头部寻找图标。选择邮箱预设不触发联网。

框架和未处理异步异常只记录固定脱敏提示，没有崩溃上传服务。Dart 字符串、Flutter 引擎、系统输入法、解码及备份 isolate 内存由运行时管理，无法保证全部副本立即零化。调试器、被攻陷的系统、拍照不在保护范围；当前未实现阻止系统截屏/录屏，不宣传该能力。

## `.itvault` v1

```text
4 bytes   ASCII ITV1
4 bytes   big-endian uint32 JSON header length
N bytes   UTF-8 JSON header（作为 AES-GCM AAD）
...       AES-GCM ciphertext
16 bytes  GCM tag
```

Header：`format=InfoBox.itvault`、`version=1`、`kdf=argon2id`、`memoryKiB=65536`、`iterations=3`、`parallelism=1`、`salt`（16 字节 base64）、`nonce`（12 字节 base64）、`cipher=AES-256-GCM`。Argon2id 派生 32 字节密钥；盐与 nonce 每次重新随机生成。固定 v1 参数白名单在派生前验证；文件最大 64 MiB，header 最大 2048 字节。

载荷是版本化 JSON，包含原图 base64、条目、关系、设置、修订与墓碑。备份口令使用 UTF-8，不裁剪/归一化，导出至少 12 个 Unicode 字符。设备密钥不进入备份。Face ID/Keychain 不能代替遗失的备份口令。

先完整认证与结构校验，再预览，再提交一个新加密快照。解密/版本/校验/写入失败不发布新库。UUID 去重，修订祖先识别单向更新；并发编辑/删除必须选版本，不按设备时间自动覆盖。解决冲突时记录双方祖先，避免重复冲突。完全替换恢复备份设置；合并保留本机提醒和主题。

## 通知

用公历日期而非毫秒计算天数；本地墙钟排程，最近 64 条优先。解锁、保存、导入、设置和回前台更新。通知只显示通用保号提示，不含号码或机构；权限被拒绝则显示真实状态。无 APNs 或后台常驻依赖。免费签名过期、系统关闭通知、时区变化或未补排均不能保证送达。

## iOS 必须验证

1. 已完成Mac未签名编译；仍需签名安装，实际验证Swift通道、UIScene生命周期和iOS插件运行行为。
2. Face ID 成功/失败/取消/设备密码回退、自动请求开关和后台返回；Face ID拒绝或不可用时系统锁屏密码回退；无密码、移除密码、Keychain 出错时失败关闭；后台认证不能复活会话。
3. 系统弹窗「使用 iPhone 密码」回退；旧App密码配置迁移后仅系统验证可解锁。移除设备锁屏密码、重装和恢复到另一设备后的行为须真机验证。
4. Keychain 设备限定/同步关闭/userPresence，以及 Complete protection、锁屏读取失败和 excludeFromBackup。
5. 系统认证、相册/文件选择、任务切换器的遮挡和恢复；剪贴板本机/到期行为及不误清除其他内容。
6. 不同照片/文件提供方图片导入，检查应用 Caches/Tmp 无明文私人图片。
7. 通知未决定/允许/拒绝、实际投递、完成/删除后取消、退出/重启/夏令时/时区、免费签名过期与超 64 条补排。
8. 两台设备的不同 Keychain 密钥互相恢复，图片/关系/删除/并发冲突完整；错误口令、损坏和写入失败不破坏原库。

参考：[cryptography](https://pub.dev/documentation/cryptography/latest/cryptography/)、[Apple Keychain 与 Face ID](https://developer.apple.com/documentation/localauthentication/accessing-keychain-items-with-face-id-or-touch-id)、[Flutter UIScene](https://docs.flutter.dev/release/breaking-changes/uiscenedelegate)。
