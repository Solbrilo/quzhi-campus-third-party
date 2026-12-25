import { PaletteColors } from '../common/Theme'
import type common from '@ohos.app.ability.common'
import window from '@ohos.window'
import { LoginForm } from '../components/LoginForm'

@Entry
@Component
struct Login {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @StorageProp('statusBarHeight') statusBarHeight: number = 0
  @StorageProp('bottomSafeHeight') bottomSafeHeight: number = 0
  @StorageProp('appearanceDark') @Watch('setupImmersiveWindow') dark: boolean = false
  @State busy: boolean = false
  @State active: boolean = true

  onPageShow(): void {
    this.active = true
    this.setupImmersiveWindow()
  }

  onPageHide(): void {
    this.active = false
  }

  onBackPress(): boolean {
    return this.busy
  }

  private async setupImmersiveWindow(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      const win = await window.getLastWindow(context)
      const dark = this.dark
      await win.setWindowSystemBarProperties({
        statusBarColor: '#00FFFFFF',
        statusBarContentColor: dark ? '#F2F7FF' : '#11213B',
        navigationBarColor: '#00FFFFFF',
        navigationBarContentColor: dark ? '#F2F7FF' : '#11213B'
      })
    } catch (error) {
    }
  }

  build() {
    WithTheme({ theme: this.colors.nativeTheme() }) {
      Stack() {
        LoginForm({ busy: $busy, active: this.active, back: () => this.getUIContext().getRouter().back() })
      }.width('100%').height('100%')
      .padding({ left: 20, right: 20, top: 12 + this.statusBarHeight, bottom: 12 + this.bottomSafeHeight })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .backgroundColor(this.colors.background)
    }
  }
}
