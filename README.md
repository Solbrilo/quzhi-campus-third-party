# 沐芳

沐芳是趣智校园的第三方客户端，提供 Android 与 HarmonyOS NEXT 原生应用。可以在手机上开关热水，也可以查看使用码，在热水器键盘上输入。支持哪种方式由学校和设备决定。

[下载安装包](https://gitee.com/Solbrilo/quzhi-campus-third-party/releases) · [项目介绍](https://nebularive.top/project-qzxy-hotwater.php) · [Gitee 仓库](https://gitee.com/Solbrilo/quzhi-campus-third-party) · [GitHub 镜像](https://github.com/Solbrilo/quzhi-campus-third-party)

**当前源码版本**为 Android 4.1.4（33）和 HarmonyOS NEXT 4.1.4（4001004）。两个平台独立发布，可下载的版本和安装包以 [Gitee Releases](https://gitee.com/Solbrilo/quzhi-campus-third-party/releases) 为准。

## 第一次使用

登录自己的趣智校园账号后，按学校的设备类型选择用水方式。

| 设备类型 | 操作步骤 |
| --- | --- |
| 有数字键盘，使用 8 位使用码 | 跳过绑定，无需填写设备码。在首页选择「使用码」，查看或领取使用码，再到热水器上输入。 |
| 支持手机开关热水 | 从附近设备列表选择热水器，或扫描设备二维码。绑定后在「热水开关」中操作，用完后记得关水。 |

- 在「设置 → 显示与外观」里可切换「首页显示双模式」。使用码可用于消费，请勿向他人透露。
- 蓝牙用于发现附近的热水器。绑定设备、从应用开关热水和同步账单都需要联网。
- 关水后等待账单同步，再核对「本次扣款」。在 Android 上还可轻点扣款提示查看详情。
- 学校未提供用水量时，可在「账单 → 修改水价」设置估算单价，默认每升 0.027 元。水价按学校保存在本机，实际扣款以学校账单为准。

## 应用截图

以下为 Android 模拟器截图，使用演示设备、余额和账单，不包含真实账号。充值截图中的金额为演示套餐，实际可选金额由学校提供。

| 用水 · 潮汐 | 月度账单 | 半屏充值 |
| :---: | :---: | :---: |
| ![潮汐主题的用水首页](docs/screenshots/android-home-tide.png) | ![服务器账单与费用用水量汇总](docs/screenshots/android-bills.png) | ![选择金额并使用支付宝充值](docs/screenshots/android-recharge.png) |

| 余晖 · 浅色 | 墨序 · 深色 | 开源支持 |
| :---: | :---: | :---: |
| ![余晖主题首页](docs/screenshots/android-home-ember.png) | ![墨序主题首页](docs/screenshots/android-home-mono.png) | ![开源项目与许可列表](docs/screenshots/android-open-source.png) |

| 主题预览 | 自定义主题 | 关于应用 |
| :---: | :---: | :---: |
| ![带手机外壳的主题预览](docs/screenshots/android-theme-preview.png) | ![自定义主题与编辑入口](docs/screenshots/android-theme-custom.png) | ![关于应用半屏页面](docs/screenshots/android-about.png) |

| 中文欢迎 | 桌面小组件 | 更新功能展示 |
| :---: | :---: | :---: |
| ![沐芳莫弹冠与浴兰莫振衣宋体竖排](docs/screenshots/android-welcome-chinese.png) | ![澄空主题的热水开关与余额小组件](docs/screenshots/android-widgets.png) | ![更新后的半屏功能展示](docs/screenshots/android-update-highlights.png) |

## 桌面快捷入口

### Android 小组件

打开「设置 → 显示与外观 → 桌面小组件」，或在「关于应用 → 查看新功能」的最后一页选择组件。轻点尺寸按钮并在系统弹窗中确认。若桌面不支持应用内添加，可长按桌面空白处，在小组件列表中找到「沐芳」。

| 用水方式 | 可直接添加的尺寸 | 用途 |
| --- | --- | --- |
| 使用码 | 1×1、2×1、2×2 | 依次提供快速看码、查看浴室空闲情况和查看最近同步的余额。真实码值仅在应用内显示。 |
| 热水开关 | 2×1、2×2 | 滑动开关或带余额的控制面板。长按可调整大小，支持的尺寸取决于桌面网格。 |

| 使用码小组件 · 深浅色效果 | 新功能页与设置中的添加入口 |
| --- | --- |
| ![使用码小组件的三种尺寸](docs/screenshots/android-widgets-use-code.png) | ![切换用水模式后选择尺寸并添加小组件](docs/screenshots/android-widget-picker.png) |

[查看热水开关与余额组件](docs/screenshots/android-widgets-overview.png) · [查看拉伸效果](docs/screenshots/android-widgets-resized.png) · [Android 使用与构建说明](android_hotwater/README.md)

### HarmonyOS NEXT 服务卡片

在桌面添加沐芳服务卡片，可查看余额和操作热水开关。长按应用图标还可打开浴室、使用码或账单。详见 [HarmonyOS 使用与构建说明](harmony_hotwater/README.md)。

## 日常功能

- 收藏常用热水器并起名，换设备时可直接选择。使用码模式下可按楼层查看浴室空闲情况。
- 在账单页按月或按年汇总费用和用水量。部分账单未同步时，汇总可能不完整。
- 从首页钱包选择学校提供的充值套餐，使用支付宝支付。返回后先核对余额和支付记录，避免重复充值。
- 在消息页查看校园消息和系统公告，在设置中管理账户、主题、通知与问题反馈。

## 平台与目录

| 平台 | 当前范围 | 入口 |
| --- | --- | --- |
| Android 8.0+ | Kotlin / Jetpack Compose，桌面小组件、快捷设置磁贴和用水通知 | [android_hotwater](android_hotwater/) |
| HarmonyOS NEXT | ArkTS / ArkUI，服务卡片和桌面快捷方式 | [harmony_hotwater](harmony_hotwater/) |
| Windows / Python | 从自己的 Charles 抓包提取配置，用于兼容、接口验证与调试 | [qzxy_hotwater.py](qzxy_hotwater.py) |

## 构建与验证

Android 使用 JDK 17、Android SDK 36 和项目自带 Gradle Wrapper：

```powershell
cd android_hotwater
.\gradlew.bat :app:assembleDebug
.\gradlew.bat :app:testDebugUnitTest
```

Debug 安装包位于 `android_hotwater/app/build/outputs/apk/debug/app-debug.apk`。Release 需要本机签名配置；不要提交 `local.properties` 或签名材料。HarmonyOS 的工具链与签名步骤见 [HarmonyOS README](harmony_hotwater/README.md)。

界面截图的离线复现方法见 [截图说明](docs/screenshots/README.md)。单元测试和模拟器截图不能替代真实设备、学校账号或充值到账验证。

## 数据与隐私

- 密码与短信验证码只在内存中参与登录或账户修改请求，不写入配置；Android 账号配置使用加密存储。
- 账号或设备切换会隔离旧订单和异步请求。关水后的待结算记录会继续同步，避免将未确认金额当作零消费。
- JSON 配置备份含运行凭据，只应保存在自己的设备上；抓包、签名材料和本地配置不应公开分享。
- 应用按日、月及版本统计匿名活跃安装数。具体收集范围见各端应用内隐私政策。
- 提交反馈时，可单次勾选「附带最近日志」。日志仅包含本次运行最近 15 分钟内最多 40 条操作事件、相对时间、系统 API 级别等诊断信息。请勿在反馈正文中填写密码、使用码或其他凭据。
- 充值由趣智校园下单、支付宝完成支付。余额与到账状态以服务端为准。

## 开源参考

| 项目 | 本项目中的用途 | 许可 |
| --- | --- | --- |
| [LinYu](https://github.com/yehu-imei/linyu) | 短信登录、附近设备发现与账单接口参考 | MIT |
| [muguang · 沐光](https://github.com/Ranxian/muguang) | 充值套餐、订单签名与支付宝支付流程参考 | MIT |
| [AndroidLiquidGlass / Backdrop](https://github.com/Kyant0/AndroidLiquidGlass) | 液态玻璃背景采样、模糊、折射和高光 | Apache-2.0 |

许可与归属说明见 [THIRD_PARTY_NOTICES](android_hotwater/THIRD_PARTY_NOTICES.md)，也可在应用的“设置 → 关于应用 → 开源支持”查看项目入口。[与 muguang 的功能对比](android_hotwater/docs/muguang-comparison.md)记录了能力差异与参考范围。

本项目是第三方实现，与学校、设备运营方及趣智校园官方无隶属关系。账户、退款与设备运营问题请联系学校或官方客服。
