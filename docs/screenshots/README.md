# Android 界面截图

早期图片于 2026-11-06、2026-11-08、2026-11-12 与 2026-11-14 使用 Android API 36 模拟器拍摄，来自当前开发源码中的真实 Compose 组件。主题预览、自定义主题和关于应用来自 4.0.0；欢迎页、关于应用与开源支持于 11 月 14 日更新为“沐芳”。设备、余额、账单、连接状态及充值套餐均为离线演示数据，不包含实际账号，也不会发送登录、开关水或支付请求。

模拟器截图分辨率为 720 × 1600。两个 README 使用此目录；网站已使用前六张截图。

4.1.3 的「查看新功能」使用 Android API 36 模拟器实拍图。前三页用潮汐主题分别拍摄浅色和深色的 `modes`（使用码）、`home`（热水开关）、`favorites`（常用设备）和 `receipt`（本次扣款）页面。第四页可切换「使用码」和「热水开关」，分别展示澄空主题的小尺寸组件，轻点预览可查看多尺寸全图。设置 → 显示与外观 → 桌面小组件提供相同入口。

应用内图片位于 `android_hotwater/app/src/main/res/drawable-nodpi/whats_new_*.webp`。全图去掉了系统状态栏和导航栏，`_detail` 为对应页面的局部裁剪，`_dark` 表示深色模式。图片使用离线示例数据，随应用打包。首页模式切换仅切换预览，不会改变用户设置。

| 文件 | 页面与主题 |
| --- | --- |
| android-home-tide.png | 用水首页 · 潮汐浅色 |
| android-bills.png | 月度账单 · 澄空浅色 |
| android-recharge.png | 半屏充值 · 澄空浅色 |
| android-home-ember.png | 用水首页 · 余晖浅色 |
| android-home-mono.png | 用水首页 · 墨序深色 |
| android-open-source.png | 开源支持 · 潮汐浅色 |
| android-theme-preview.png | 带手机外壳的主题预览 · 花卉自定义背景 |
| android-theme-custom.png | 与主页同比例的固定手机预览与编辑卡片 |
| android-home-custom.png | 使用提供的花卉背景图片的主页 |
| android-widgets.png | 桌面小组件 · 浅色模式 |
| android-widgets-overview.png | 2×1、2×2、2×3、4×1、4×2 小组件深浅色对照 |
| android-widgets-resized.png | 3×1、3×2 与 4×4 小组件拉伸效果 |
| android-about.png | 关于应用半屏页 · 潮汐浅色 |
| android-welcome-chinese.png | 欢迎页 · 李白《沐浴子》宋体竖排，左侧小字署名 |
| android-update-highlights.png | 4.1.3 新功能首屏 · 澄空浅色 |
| android-widgets-use-code.png | 1×1 快速看码、2×1 使用码与浴室、2×2 使用码与余额 · 澄空深浅色对照 |
| android-update-widgets.png | 全新小组件介绍页 · 澄空深浅色对照 |
| android-widget-picker.png | 新功能与设置中的使用码添加入口 |

小组件以「澄空」为基准，效果图由 API 36 模拟器中实际应用的 RemoteViews 离线绘制，背景和模式标题为展示排版。运行 `widgets` 示例时会将各尺寸透明 PNG 写入 Debug 应用缓存目录，文件名为 `widget-*.png`。组件的实际可用宽高取决于桌面网格和边距。

## 复现

`DocumentationPreviewActivity` 只编译进 Debug，Release 不包含该演示入口。它直接复用应用的页面、主题、标题栏和底栏，不读取保存的账号配置。

构建并安装 Debug APK 后，在自己的测试设备或模拟器运行：

```powershell
adb shell am start -W -n cn.qzxy.hotwater.debug/cn.qzxy.hotwater.DocumentationPreviewActivity --es screen home --es palette tide
```

`screen` 支持 `home`、`modes`、`favorites`、`receipt`、`feedback`、`bills`、`recharge`、`opensource`、`settings`、`theme`、`welcome`、`update`、`custom`、`widgets`，`palette` 支持项目中的主题标识（如 `sky`、`tide`、`ember`、`mono`、`custom`）。主题页可交互选主题；设置页可进入关于应用；`welcome` 展示中文分段欢迎动画，`update` 展示升级功能半屏页。添加 `--ez dark true` 可拍摄深色模式。更换参数前用 `adb shell am force-stop cn.qzxy.hotwater.debug` 关闭预览。

使用 `adb exec-out screencap -p` 采集画面；Windows 上应通过 Python `subprocess` 写入二进制文件，避免旧版 PowerShell 的重定向改变 PNG 字节。运行示例入口不会验证真实设备控制、学校套餐或充值到账。

`custom` 和 `widgets` 搭配 `--es palette custom` 使用提供的示例背景。主题页使用 `--es screen theme --es palette custom --ez showcaseBackground true`，可拖动图片、调节模糊和色轮。背景素材仅在 Debug 中作为截图输入，Release 仅包含压缩后的展示截图，不覆盖用户背景。
