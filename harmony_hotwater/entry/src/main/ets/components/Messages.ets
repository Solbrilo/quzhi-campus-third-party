import { PaletteColors } from '../common/Theme'
import { PanelMaterial, LightMaterial } from '../common/LightMaterial'
import { PageHeading } from './NativeControls'
import { common } from '@kit.AbilityKit'
import { Letter, Inbox } from '../common/Inbox'
import { field, JsonRow } from '../common/CampusData'
import { HotWaterStore } from '../common/HotWaterStore'

@Component
export struct Messages {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @StorageProp('appearanceMaterialType') material: string = 'adaptive'
  @Prop signedIn: boolean
  @Prop motion: boolean
  initialInbox?: Inbox
  initialKey: string = ''
  @Link showingDetail: boolean
  @State selected: number = -1
  @State sending: boolean = false
  @State responseError: string = ''
  private filters: string[] = ['全部消息', '校园消息', '系统公告']
  private listScroller: Scroller = new Scroller()
  back: () => void = () => {}
  changed: (unread: boolean) => void = () => {}
  login: () => void = () => {}
  private store?: HotWaterStore
  private inbox?: Inbox
  @State items: Letter[] = []
  @State read: string[] = []
  @State detail: Letter = new Letter()
  @State filter: number = 0
  @State reply: string = ''
  @State note: string = ''
  @State sent: boolean = false
  @State busy: boolean = false

  aboutToAppear(): void {
    this.store = new HotWaterStore(this.getUIContext().getHostContext() as common.Context)
    const inbox = this.initialInbox
    const letter = inbox?.list.find((m: Letter) => m.key === this.initialKey)
    if (inbox && inbox.current() && letter) {
      this.inbox = inbox
      this.items = inbox.list
      this.read = inbox.read
      this.note = inbox.error
      this.open(letter)
    } else {
      this.load()
    }
  }

  aboutToDisappear(): void {
    this.inbox?.cancel()
    this.inbox = undefined
  }

  private async load(): Promise<void> {
    if (!this.store || this.busy) return
    this.busy = true
    this.note = ''
    this.inbox?.cancel()
    const inbox = new Inbox(this.store)
    this.inbox = inbox
    try {
      await inbox.load()
      if (this.inbox !== inbox) return
      this.items = inbox.list
      this.read = inbox.read
      this.note = inbox.error
      this.changed(this.hasUnread())
    } catch (error) {
      if (this.inbox === inbox) this.note = '暂时无法同步，请稍后重试'
    } finally {
      if (this.inbox === inbox) this.busy = false
    }
  }

  private async mark(items: Letter[]): Promise<void> {
    const inbox = this.inbox
    if (!inbox || this.busy) return
    try {
      await inbox.mark(items)
      if (inbox !== this.inbox) return
      this.read = inbox.read
      this.changed(this.hasUnread())
    } catch (error) {
      if (this.inbox === inbox) this.note = '未能保存已读状态'
    }
  }

  private async open(m: Letter): Promise<void> {
    if (this.busy || this.sending || this.showingDetail) return
    this.detail = m
    this.reply = ''
    this.selected = -1
    this.sent = false
    this.responseError = ''
    this.getUIContext().animateTo({ duration: this.motion ? 240 : 0, curve: Curve.EaseOut }, () => {
      this.showingDetail = true
    })
    this.mark([m])
    if (!m.options.length) return
    try {
      const saved = await this.store?.option('sent_' + m.key)
      if (this.inbox && this.detail.key === m.key && saved === '1') this.sent = true
    } catch (error) {
      this.responseError = '未能读取回复状态'
    }
  }

  private needsInput(): boolean {
    return this.detail.options[this.selected]?.['input'] === true
  }

  private async send(): Promise<void> {
    const choice = this.detail.options[this.selected]
    const inbox = this.inbox
    if (!choice || !inbox || this.sending || (this.needsInput() && !this.reply.trim())) return
    this.sending = true
    this.responseError = ''
    try {
      await inbox.respond(this.detail, choice, this.reply)
      if (inbox !== this.inbox) return
      this.sent = true
      this.selected = -1
      this.reply = ''
    } catch (error) {
      if (this.inbox === inbox) this.responseError = '未确认回复，公告可能已结束，请刷新后重试'
    } finally {
      this.sending = false
    }
  }

  private filtered(): Letter[] {
    return this.items.filter((m: Letter) => !this.filter || (this.filter === 2) === !!m.revision)
  }

  private hasUnread(): boolean {
    return this.items.some((m: Letter) => !this.read.includes(m.key))
  }

  @Builder
  private Toolbar() {
    Row({ space: 8 }) {
      Select([{ value: '全部消息' }, { value: '校园消息' }, { value: '系统公告' }])
        .value(this.filters[this.filter]).selected(this.filter).font({ size: 14 })
        .fontColor(this.colors.accent).backgroundColor(this.colors.control).borderRadius(20).height(44)
        .selectedOptionFontColor(this.colors.accent).selectedOptionBgColor(this.colors.soft)
        .onSelect((index: number) => {
          this.filter = index
          this.listScroller.scrollTo({ xOffset: 0, yOffset: 0 })
        })
      Blank()
      Button('全部已读').height(48).padding({ left: 12, right: 12 }).fontSize(13)
        .backgroundColor(this.colors.soft).fontColor(this.hasUnread() ? this.colors.accent : this.colors.secondary)
        .enabled(!this.busy && this.hasUnread()).onClick(() => this.mark(this.items))
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(20).fontColor([this.colors.accent])
      }.width(48).height(48).backgroundColor(this.colors.control).accessibilityText('刷新消息')
      .attributeModifier(new LightMaterial(this.material, true)).enabled(!this.busy && !this.sending)
      .onClick(() => this.load())
    }.width('100%')
  }

  @Builder
  private MessageCard(m: Letter) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Text(m.title).fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.colors.primary).layoutWeight(1)
        if (!this.read.includes(m.key)) {
          Row().width(8).height(8).borderRadius(4).backgroundColor(this.colors.error).accessibilityText('未读')
        }
      }.width('100%')
      Text((m.revision ? '系统公告' : '校园消息') + ' · ' + m.time).fontSize(12).fontColor(this.colors.secondary)
      if (m.summary) {
        Text(m.summary).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontSize(13).fontColor(this.colors.secondary)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(18)
    .attributeModifier(new PanelMaterial(this.material, this.colors)).onClick(() => this.open(m))
  }

  @Builder
  private MessageList() {
    Column({ space: 18 }) {
      PageHeading({ title: '消息', back: this.back })
      this.Toolbar()
      if (this.note) {
        Text(this.note).fontSize(13).fontColor(this.colors.warning)
      }
      if ((!this.signedIn || this.note.includes('登录')) && this.filter !== 2) {
        Text('登录后可查看校园消息。').fontColor(this.colors.secondary)
        Button('登录').backgroundColor(this.colors.accent).fontColor(this.colors.onAccent)
          .width('100%').height(48).onClick(() => this.login())
      }
      if (this.busy) {
        Text('正在同步消息…').fontSize(12).fontColor(this.colors.secondary)
      } else if (!this.filtered().length) {
        Text('暂无消息').fontColor(this.colors.secondary)
      }
      List({ space: 12, scroller: this.listScroller }) {
        ForEach(this.filtered(), (m: Letter) => {
          ListItem() {
            this.MessageCard(m)
          }.backgroundColor(Color.Transparent)
        }, (m: Letter) => m.key)
      }.layoutWeight(1).width('100%').scrollBar(BarState.Off).contentEndOffset(24)
    }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
    .enabled(!this.showingDetail).visibility(this.showingDetail ? Visibility.Hidden : Visibility.Visible)
  }

  @Builder
  private Responses() {
    Column({ space: 10 }) {
      Text(this.sent ? '已提交回复，可重新选择修改' : '你的回应').fontSize(13).fontColor(this.colors.secondary)
      ForEach(this.detail.options, (choice: JsonRow, index: number) => {
        Button({ type: ButtonType.Normal }) {
          Text(field(choice, 'label')).fontSize(14).fontColor(this.selected === index ? this.colors.accent : this.colors.primary)
        }.width('100%').padding(14).borderRadius(18)
        .backgroundColor(this.selected === index ? this.colors.soft : this.colors.control)
        .border({ width: 1, radius: 18, color: this.selected === index ? this.colors.accent : Color.Transparent })
        .enabled(!this.sending).onClick(() => {
          if (this.selected !== index) this.reply = ''
          this.selected = index
          this.responseError = ''
        })
      })
      if (this.needsInput()) {
        TextArea({ text: this.reply, placeholder: '请输入你的想法' }).maxLength(1000).enabled(!this.sending)
          .backgroundColor(this.colors.input).fontColor(this.colors.primary).placeholderColor(this.colors.secondary)
          .onChange((value: string) => this.reply = value)
        Text(this.reply.length + '/1000 · 请勿填写账号、手机号或密码').fontSize(11).fontColor(this.colors.secondary)
      }
      if (this.responseError) {
        Text(this.responseError).fontSize(12).fontColor(this.colors.error)
      }
      Button(this.sending ? '提交中…' : '提交').width('100%').height(48)
        .backgroundColor(this.colors.accent).fontColor(this.colors.onAccent)
        .enabled(!this.sending && this.selected >= 0 && (!this.needsInput() || !!this.reply.trim()))
        .onClick(() => this.send())
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private Detail() {
    Column({ space: 18 }) {
      PageHeading({ title: '消息详情', back: this.back })
      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 8 }) {
            Text(this.detail.title).fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.colors.primary)
            Text(this.detail.time).fontSize(12).fontColor(this.colors.secondary)
          }.width('100%').alignItems(HorizontalAlign.Start)
          Text(this.detail.body || '此消息暂无正文。').lineHeight(25).fontSize(15)
            .fontColor(this.colors.primary).copyOption(CopyOptions.LocalDevice)
          if (this.detail.options.length) {
            this.Responses()
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(18).margin({ bottom: 24 })
        .attributeModifier(new PanelMaterial(this.material, this.colors))
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%').backgroundColor(this.colors.background)
    .transition(TransitionEffect.translate({ x: '100%' }).animation({ duration: this.motion ? 240 : 0, curve: Curve.EaseOut }))
  }

  build() {
    Stack() {
      this.MessageList()
      if (this.showingDetail) {
        this.Detail()
      }
    }.width('100%').height('100%').backgroundColor(this.colors.background)
  }
}
