import { PanelMaterial } from '../common/LightMaterial'
import { PaletteColors } from '../common/Theme'

interface Project {
  name: string
  description: string
  attribution: string
  url: string
}

const REFERENCES: Project[] = [
  { name: 'LinYu', attribution: 'yehu-imei / LinYu Contributors  ·  MIT',
    description: '短信登录、附近设备发现与校园账单接口的实现参考。',
    url: 'https://github.com/yehu-imei/linyu' },
  { name: 'muguang · 沐光', attribution: 'Ranxian / LinYu Contributors  ·  MIT',
    description: '充值金额与支付方式查询、订单签名及支付宝支付流程的实现参考。',
    url: 'https://github.com/Ranxian/muguang' },
  { name: 'ArkUI', attribution: 'OpenHarmony  ·  Apache-2.0',
    description: '鸿蒙版的界面组件、布局与动画。',
    url: 'https://gitee.com/openharmony/arkui_ace_engine' },
  { name: 'Hypium', attribution: 'OpenHarmony  ·  Apache-2.0',
    description: '鸿蒙版使用的单元测试框架。',
    url: 'https://gitee.com/openharmony/testfwk_arkxtest' },
]

const ANDROID_PROJECTS: Project[] = [
  { name: 'AndroidLiquidGlass / Backdrop', attribution: 'Kyant  ·  Apache-2.0',
    description: '提供液态玻璃的背景采样、模糊、折射与高光效果。',
    url: 'https://github.com/Kyant0/AndroidLiquidGlass' },
  { name: 'AndroidX / Jetpack', attribution: 'Android Open Source Project  ·  Apache-2.0',
    description: 'Compose 界面与动画、Activity、Lifecycle、WorkManager、CameraX、AppCompat 和 Security Crypto。',
    url: 'https://github.com/androidx/androidx' },
  { name: 'Material Components for Android', attribution: 'Google  ·  Apache-2.0',
    description: 'Material 界面组件与 Android 主题基础。',
    url: 'https://github.com/material-components/material-components-android' },
  { name: 'Material Design Icons', attribution: 'Google  ·  Apache-2.0',
    description: '应用中使用的开源界面图标。',
    url: 'https://github.com/google/material-design-icons' },
  { name: 'Noto Serif CJK', attribution: 'Adobe / Google / Noto contributors  ·  SIL OFL 1.1',
    description: '安卓版欢迎诗句使用的宋体字形子集。',
    url: 'https://github.com/notofonts/noto-cjk' },
  { name: 'Kotlin / kotlinx.coroutines', attribution: 'JetBrains and contributors  ·  Apache-2.0',
    description: '应用语言、协程、异步任务与状态流。',
    url: 'https://github.com/Kotlin/kotlinx.coroutines' },
  { name: 'OkHttp / Okio', attribution: 'Square and contributors  ·  Apache-2.0',
    description: '网络请求、连接复用、超时取消与底层 I/O。',
    url: 'https://github.com/square/okhttp' },
  { name: 'Haze', attribution: 'Chris Banes  ·  Apache-2.0',
    description: '兼容系统上的背景模糊和玻璃材质。',
    url: 'https://github.com/chrisbanes/haze' },
  { name: 'Tink', attribution: 'Google  ·  Apache-2.0',
    description: 'AndroidX Security 使用的加密基础库，保护本机账号配置。',
    url: 'https://github.com/tink-crypto/tink' },
  { name: 'Gradle / Android Gradle Plugin', attribution: 'Gradle / Android Open Source Project  ·  Apache-2.0',
    description: '应用构建、资源处理与发布工具。',
    url: 'https://github.com/gradle/gradle' },
  { name: 'JUnit', attribution: 'JUnit contributors  ·  EPL-1.0',
    description: '协议、状态与账单逻辑的本地测试工具。',
    url: 'https://github.com/junit-team/junit4' },
]
const KITS: Project[] = [
  { name: '支付宝 HarmonyOS SDK', attribution: '', description: '用于充值时调用支付宝收银台，点击查看服务商的隐私说明。',
    url: 'https://opendocs.alipay.com/common/02kiq3' },
  { name: '华为 Scan Kit', attribution: '', description: '用于扫描设备二维码，点击查看华为统一扫码服务介绍。',
    url: 'https://developer.huawei.com/consumer/cn/hms/huawei-scankit/' }
]

@Component
export struct OpenSource {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @StorageProp('appearanceMaterialType') material: string = 'adaptive'
  open: (url: string) => void = () => {}

  @Builder
  private Projects(items: Project[]) {
    ForEach(items, (item: Project) => {
      Column({ space: 10 }) {
        Row({ space: 10 }) {
          Text(item.name).fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.colors.primary).layoutWeight(1)
          SymbolGlyph($r('sys.symbol.arrow_up_right')).fontSize(18).fontColor([this.colors.accent])
        }.width('100%')
        Text(item.description).fontSize(14).lineHeight(22).fontColor(this.colors.secondary)
        if (item.attribution) {
          Text(item.attribution).fontSize(11).fontColor(this.colors.secondary)
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding(20)
      .attributeModifier(new PanelMaterial(this.material, this.colors))
      .accessibilityDescription('打开 ' + item.name + ' 的项目链接').onClick(() => this.open(item.url))
    }, (item: Project) => item.url)
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Text('这些开源项目为沐芳提供了灵感与技术支持。点击项目可查看源码与许可。')
          .fontSize(14).lineHeight(23).fontColor(this.colors.secondary)
        this.Projects(REFERENCES)
        Text('安卓端使用的项目').fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.colors.primary)
        this.Projects(ANDROID_PROJECTS)
        Text('其他开发套件').fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.colors.primary)
        this.Projects(KITS)
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: 24 })
    }.width('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }
}
