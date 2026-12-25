# 沐芳 HarmonyOS NEXT 应用

沐芳是趣智校园的第三方客户端，使用 ArkTS、ArkUI、Network Kit 和 Scan Kit。当前源码版本为 `4.1.4 (4001004)`。工程的兼容 SDK 为 `6.1.0(23)`，目标 SDK 为 `26.0.0`。

[仓库总览](../README.md) · [项目介绍](https://nebularive.top/project-qzxy-hotwater.php) · [Gitee Releases](https://gitee.com/Solbrilo/quzhi-campus-third-party/releases)

## 当前功能

- **用水**。使用短信验证码或密码登录。学校采用键盘使用码时可跳过绑定，直接查看使用码和浴室空闲情况。需要手机开关水时可从附近设备或扫码绑定热水器，收藏常用设备。蓝牙用于发现设备，绑定和开关热水需要联网。
- **账单**。按月或按年查看消费，关水后可查看本次扣款。「修改水价」按学校保存本地估算单价，默认每升 0.027 元，不影响实际结算。
- **钱包与消息**。可查看余额、选择学校提供的支付宝充值套餐、查看校园消息和系统公告。付款后请刷新余额核对到账。
- **设置**。可管理账户、首页双模式、主题和反馈。选择「附带最近日志」只对本次反馈生效。配置导入导出见[配置备份说明](#配置导入导出)。
- **桌面入口**。长按应用图标可进入浴室、使用码或账单。服务卡片支持 `1×2`、`2×2`、`2×4` 和 `4×4` 四种规格，默认 `2×2`。

## 登录实现

密码登录时，客户端向趣智校园发送表单请求，以下为请求格式示例。

```text
POST https://v3-api.china-qzxy.cn/user/login
version=<客户端协议版本>
phoneSystem=harmonyos
telephone=<手机号>
password=<MD5(UTF-8 密码) 的大写十六进制末 10 位>
type=0
```

该格式依据项目中的 Charles 抓包验证文件校准。登录成功后只保存热水接口需要的账号字段：

- 同一手机号重新登录保留已有 `snCode` 和 MAC。
- 切换手机号时清除旧账号的设备码和 MAC。
- `loginCode` 更新不会被误判为切换账号，也不会清除仍在使用的订单状态。

## 扫码绑定

支持的二维码示例：

```text
KLCXKJ-Water,M,C47F0EDA85D8
```

应用校验 `KLCXKJ-Water` 前缀和非空类型字段，取最后一个字段，移除冒号并转为大写，最终要求得到 12 位十六进制 `snCode`。

扫码页按需请求 `ohos.permission.CAMERA`。拒绝权限后页面会保留恢复入口；也可以返回配置页手动填写。扫描器会随页面显隐执行初始化、启动、停止和释放，防止离开页面后继续占用相机。

## 新手引导

1. 在欢迎页轻点「快速开始」，按提示登录自己的趣智校园账号。
2. 选择附近的热水器，或轻点「扫码配对」。只用使用码时可选择「跳过绑定，进入首页」。
3. 绑定成功后轻点「立即开始」。在「设置 → 显示与外观」里可调整「首页显示双模式」。

更新后可通过「看看新变化」了解双模式、常用设备和关水扣款，也可以在「关于应用」中重新查看。

## 配置导入导出

配置页可以导入或导出 JSON 配置备份。导出文件固定命名为 `hotwater_config.json`，不会在文件名中包含手机号等账号信息；导入时会校验文件格式和必需字段，再用当前设备信息补全运行时配置。

配置文件包含登录凭据和设备信息，只应在自己的设备上保存和导入，不应提交到仓库或公开分享。

## 打开与运行

1. 使用 DevEco Studio 打开当前目录。
2. 确认已安装工程要求的 HarmonyOS SDK。
3. 为发布构建准备本机签名文件：复制 `signing.local.example.json` 为 `signing.local.json`，再填写本机 `.p12`、`.cer`、`.p7b` 的路径及其口令。该文件和签名材料已被 Git 忽略，绝不能提交。
4. 选择 `entry` 模块，构建并安装到真机或模拟器。

`signing.local.json` 仅在 Release 构建时必需；未配置时，Release 构建会明确失败，避免意外产出未签名包。Debug 构建不读取该文件。

Scan Kit 实扫与权限设置返回流程建议在 HarmonyOS 真机上验收。

## 测试与构建

项目未提交固定机器路径的 `hvigorw` 包装脚本。可以从 DevEco Studio 执行测试与构建，也可以在 PowerShell 中调用 DevEco 自带的 Ohpm 与 Hvigor。将 `$deveco` 改为本机安装目录：

```powershell
$deveco = 'D:\DevEco Studio'
$env:NODE_HOME = Join-Path $deveco 'tools\node'
$env:DEVECO_SDK_HOME = Join-Path $deveco 'sdk'
$ohpm = Join-Path $deveco 'tools\ohpm\bin\ohpm.bat'
$env:JAVA_HOME = Join-Path $deveco 'jbr'
$env:Path = "$env:JAVA_HOME\bin;$env:NODE_HOME;$env:Path"
$node = Join-Path $env:NODE_HOME 'node.exe'
$hvigor = Join-Path $deveco 'tools\hvigor\bin\hvigorw.js'

& $ohpm install
& $node $hvigor --mode module -p product=default test --no-daemon --no-incremental --parallel
& $node $hvigor --mode module -p product=default -p buildMode=release assembleHap --no-daemon --no-incremental --parallel
```

使用默认产品构建时，签名产物通常位于以下路径。实际路径以当前构建输出为准。

```text
entry/build/default/outputs/default/entry-default-signed.hap
```

本地测试覆盖登录、校园数据、主题、反馈、服务卡片和余额结算等逻辑。Gitee 正式发布时，标签使用 `v4.1.4`，附件命名为 `hotwater-harmony-v4.1.4.hap`。

## 已知边界

- `loginCode` 失效后，从配置页重新进入登录页即可刷新。
- 相机权限被永久拒绝时，需要按扫码页提示进入系统设置恢复，或手动填写 `snCode`。
- 自动化测试不替代真实账号登录、学校二维码实扫、权限拒绝后恢复和窄屏视觉验收。
