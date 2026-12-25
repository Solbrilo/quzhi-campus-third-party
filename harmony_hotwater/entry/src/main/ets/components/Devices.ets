import { PaletteColors } from '../common/Theme'
import { RecentDiagnostics, DiagnosticEvent } from '../common/RecentDiagnostics'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { ble, common as bt } from '@kit.ConnectivityKit'
import { QrCodeParser } from '../common/QrCodeParser'
import { CampusSession, CampusError, readable } from '../common/CampusClient'
import { HotWaterStore } from '../common/HotWaterStore'
import { field, row } from '../common/CampusData'

export class Heater {
  code: string = ''
  label: string = ''
}

@Component
export struct Devices {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Prop onboarding: boolean = false
  renamed: (alias: string) => void = () => {}
  @State editing: string = ''
  configure: () => void = () => {}
  scan: () => void = () => {}
  select: (code: string) => void = () => {}
  private session: CampusSession = new CampusSession()
  private store?: HotWaterStore
  private scanner?: ble.BleScanner
  private timer: number = -1
  private token: number = 0
  private favoritesKey: string = ''
  @State scanning: boolean = false
  @State busy: boolean = false
  @State status: string = ''
  @State found: ble.ScanResult[] = []
  @State saved: Heater[] = []
  @State label: string = ''
  @State code: string = ''

  aboutToAppear(): void {
    this.store = new HotWaterStore(this.getUIContext().getHostContext() as common.Context)
    this.load(this.store).catch(() => this.status = '未能加载收藏')
  }

  aboutToDisappear(): void {
    this.session.cancel()
    this.stop()
  }

  private async load(store: HotWaterStore): Promise<void> {
    await this.session.load(store)
    const config = this.session.config
    if (!config.hasAccount()) {
      this.status = '请先登录后收藏或查找设备'
      return
    }
    this.favoritesKey = 'favorites_' + config.projectId + '_' + config.userId + '_' + config.accountId
    const list = JSON.parse(await store.option(this.favoritesKey, '[]')) as Heater[]
    this.session.check()
    this.saved = list
    this.code = config.snCode
    this.label = list.find((item: Heater) => item.code === this.code)?.label || ''
  }

  private async save(code: string, name: string): Promise<void> {
    if (!this.store || !this.favoritesKey || this.busy || !QrCodeParser.normalizeSnCode(code)) return
    this.busy = true
    try {
      const list = this.saved.filter((item: Heater) => item.code !== code)
      if (name) list.unshift({ code: code, label: name })
      await this.store.setOption(this.favoritesKey, JSON.stringify(list.slice(0, 20)), () => this.session.current())
      this.session.check()
      this.saved = list.slice(0, 20)
      this.editing = ''
      if (code === this.code) this.renamed(name)
    } catch (error) {
      this.status = '收藏更新失败'
    } finally {
      this.busy = false
    }
  }

  private stop(): void {
    this.token++
    this.scanning = false
    clearTimeout(this.timer)
    const scanner = this.scanner
    this.scanner = undefined
    if (!scanner) return
    try {
      scanner.off('BLEDeviceFind')
      scanner.stopScan().catch(() => {})
    } catch (error) {}
  }

  private async search(): Promise<void> {
    this.stop()
    const token = this.token
    this.status = ''
    RecentDiagnostics.record(DiagnosticEvent.SCAN)
    this.scanning = true
    this.found = []
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      const permissions = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(context,
        ['ohos.permission.ACCESS_BLUETOOTH'])
      if (token !== this.token) return
      if (permissions.authResults[0] !== 0) throw new CampusError('未允许蓝牙访问，可改用扫码绑定')
      const scanner = ble.createBleScanner()
      this.scanner = scanner
      scanner.on('BLEDeviceFind', (report: ble.ScanReport) => {
        if (token !== this.token || !this.session.current()) return
        report.scanResult.forEach((item: ble.ScanResult) => {
          if (!/KLCXKJ-Water/i.test(item.deviceName)) return
          this.found = this.found.filter((old: ble.ScanResult) => item.deviceId !== old.deviceId)
            .concat([item]).sort((a: ble.ScanResult, b: ble.ScanResult) => b.rssi - a.rssi).slice(0, 30)
        })
      })
      await scanner.startScan([{}])
      if (token !== this.token) {
        await scanner.stopScan()
        return
      }
      this.timer = setTimeout(() => {
        this.stop()
        RecentDiagnostics.record(this.found.length ? DiagnosticEvent.SCAN_FOUND : DiagnosticEvent.SCAN_EMPTY)
        if (!this.found.length) this.status = '未发现附近热水器，请靠近后重试或扫码'
      }, 12000)
    } catch (error) {
      if (token !== this.token) return
      this.stop()
      RecentDiagnostics.record(DiagnosticEvent.SCAN_ERROR)
      this.status = '无法搜索，请检查蓝牙开关和权限，或改用扫码'
    }
  }

  private async pair(item: ble.ScanResult): Promise<void> {
    this.stop()
    const address = item.address
    if (!address || address.addressType !== bt.BluetoothAddressType.REAL) {
      this.scan()
      return
    }
    this.busy = true
    try {
      RecentDiagnostics.record(DiagnosticEvent.PAIR)
      const data = row(await this.session.data('/device/info/mac', { 'macAddress': address.address }))
      if (data['isBle'] === true || Number(data['isBle']) === 1) throw new CampusError('该设备需要趣智校园蓝牙直连')
      const rawCode = field(data, 'snCode') || field(data, 'deviceSnCode')
      const code = QrCodeParser.normalizeSnCode(rawCode)
      if (!code) {
        RecentDiagnostics.record(rawCode ? DiagnosticEvent.PAIR_INVALID : DiagnosticEvent.PAIR_MISSING)
        throw new CampusError('学校未返回设备码，请扫码绑定')
      }
      RecentDiagnostics.record(DiagnosticEvent.PAIR_OK)
      AlertDialog.show({ title: '切换热水器？', message: field(data, 'deviceName') + '  ·  ' + code.slice(-4),
        primaryButton: { value: '取消', action: () => {} },
        secondaryButton: { value: '切换', action: () => {
          if (this.session.current()) this.select(code)
        } } })
    } catch (error) {
      RecentDiagnostics.record(DiagnosticEvent.PAIR_ERROR)
      this.status = readable(error)
    } finally {
      this.busy = false
    }
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        if (!this.onboarding && (this.code || this.saved.length)) {
          Column({ space: 10 }) {
            Row() {
              Text('常用设备').layoutWeight(1).fontSize(16).fontWeight(FontWeight.Medium)
              if (this.code && !this.saved.some((item: Heater) => item.code === this.code)) {
                Button('收藏当前设备').fontSize(14).buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent).onClick(() => {
                  this.editing = this.code
                  this.label = ''
                })
              }
            }.width('100%')
            ForEach(this.saved, (item: Heater) => {
              Row({ space: 8 }) {
                Column({ space: 4 }) {
                  Text(item.label).fontSize(15)
                  Text((item.code === this.code ? '当前设备' : '切换到此设备') + ' · ' + item.code.slice(-4))
                    .fontSize(12).fontColor(this.colors.secondary)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start).enabled(item.code !== this.code)
                .onClick(() => this.select(item.code))
                Button('编辑').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent).onClick(() => {
                  this.editing = item.code
                  this.label = item.label
                })
              }.width('100%').height(56)
            })
            if (this.editing) {
              TextInput({ text: this.label, placeholder: '设备别名 · ' + this.editing.slice(-4) })
                .maxLength(24).onChange((v: string) => this.label = v)
              Row() {
                if (this.saved.some((item: Heater) => item.code === this.editing)) {
                  Button('移除').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.error)
                    .onClick(() => this.save(this.editing, ''))
                }
                Blank()
                Button('取消').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent).onClick(() => this.editing = '')
                Button('保存').backgroundColor(this.colors.accent).fontColor(this.colors.onAccent).enabled(!!this.label.trim()).onClick(() => this.save(this.editing, this.label.trim()))
              }.width('100%')
            }
          }.width('100%').padding(16).borderRadius(22).backgroundColor(this.colors.card)
        }
        Column({ space: 12 }) {
          Row({ space: 8 }) {
            Text('附近设备').fontSize(16).fontWeight(FontWeight.Medium).layoutWeight(1)
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.qrcode')).fontSize(20).fontColor([this.colors.accent])
            }.width(44).height(44).buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).accessibilityText('扫码添加')
              .onClick(() => this.scan())
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(20).fontColor([this.colors.accent])
            }.width(44).height(44).buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).accessibilityText('重新扫描附近设备')
              .enabled(!this.scanning).onClick(() => this.search())
          }.width('100%')
          Text(this.status || (this.scanning ? '正在扫描附近设备…' : '蓝牙用于查找设备，绑定和开关热水需要联网。'))
            .width('100%').fontSize(13).fontColor(this.colors.secondary)
          Button(this.scanning ? '停止搜索' : '扫描附近设备').backgroundColor(this.colors.accent).fontColor(this.colors.onAccent).width('100%').height(48)
            .onClick(() => this.scanning ? this.stop() : this.search())
          ForEach(this.found, (item: ble.ScanResult) => {
            Row() {
              Text(item.deviceName + '  ·  ' + item.rssi + ' dBm').layoutWeight(1)
              Button(item.address?.addressType === bt.BluetoothAddressType.REAL ? '核对设备' : '扫码确认')
                .buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent).onClick(() => this.pair(item))
            }
          })
        }.width('100%').padding(16).borderRadius(22).backgroundColor(this.colors.card)
        if (!this.onboarding) {
          Row({ space: 10 }) {
            Button('扫码配对').layoutWeight(1).height(48).buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).onClick(() => this.scan())
            Button('手动配置').layoutWeight(1).height(48).buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).onClick(() => this.configure())
          }.width('100%')
        }
      }.width('100%').padding(this.onboarding ? 0 : 20).enabled(!this.busy)
    }.width('100%').align(Alignment.Top)
  }
}
