import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { buffer } from '@kit.ArkTS'
import { CampusSession, readable } from './CampusClient'
import { JsonRow, rows, field } from './CampusData'
import { HotWaterStore } from './HotWaterStore'

export class Letter {
  id: string = ''
  key: string = ''
  title: string = ''
  time: string = ''
  summary: string = ''
  body: string = ''
  revision: number = 0
  options: JsonRow[] = []
  deadline: number = 0
  promptAt: number = 0
}

// Render remote markup as native text only. Keep headings quoted later in the article.
export function messageText(raw: string): string {
  return raw.slice(0, 24000).replace(/<(head|script|style)\b[^>]*>[\s\S]*?<\/\1\s*>/gi, '')
    .replace(/<br\s*\/?>|<\/(?:p|div|li|h[1-6])\s*>/gi, '\n').replace(/<[^>]*>/g, '')
    .replace(/&nbsp;|&#160;/gi, ' ').replace(/&lt;/gi, '<').replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"').replace(/&#39;|&apos;/gi, "'").replace(/&amp;/gi, '&').trim()
}

function compact(text: string): string {
  return text.replace(/[\s\u200b\ufeff]+/g, '')
}

function dateKey(text: string): string {
  return compact(text).replace(/^(发布时间|发布日期|发布于|时间|日期)[：:]?/, '')
    .replace('T', '').replace(/[\/年月]/g, '-').replace('日', '').replace(/(\d{2}:\d{2}):00$/, '$1')
}

export function messageBody(text: string, title: string, time: string): string {
  const lines = text.trim().split(/\r?\n/)
  const heading = compact(title)
  const date = dateKey(time)
  let removedTitle = false
  let removedTime = false
  let i = 0
  for (; i < lines.length; i++) {
    const line = compact(lines[i])
    if (!line) continue
    if (!removedTitle && line === heading) removedTitle = true
    else if (!removedTime && date && dateKey(line) === date) removedTime = true
    else if (!removedTitle && !removedTime && heading && date && line.startsWith(heading) &&
      dateKey(line.slice(heading.length)) === date) {
      removedTitle = true
      removedTime = true
    } else break
  }
  return lines.slice(i).join('\n').trim()
}

export function campusLetters(data: Object, account: string): Letter[] {
  const result: Letter[] = []
  const seen = new Set<string>()
  rows(data).forEach((item: JsonRow) => {
    const m = new Letter()
    m.id = field(item, 'pushId')
    if (!m.id) return
    m.time = field(item, 'pushTime')
    m.key = [account, m.id, m.time].join(':')
    if (seen.has(m.key)) return
    seen.add(m.key)
    m.title = field(item, 'pushTitle') || '校园通知'
    m.summary = messageText(field(item, 'pushContent'))
    m.body = messageBody(messageText(field(item, 'fullContent')) || m.summary, m.title, m.time)
    result.push(m)
  })
  return result
}

export function announcements(payload: JsonRow, now: number): Letter[] {
  const server = Number(payload['now'])
  const result: Letter[] = []
  rows(payload['notices']).slice(0, 100).forEach((data: JsonRow) => {
    const m = new Letter()
    m.id = field(data, 'id')
    m.revision = Number(data['revision'])
    const starts = Number(data['starts'])
    const expires = Number(data['expires'])
    if (!/^[a-f0-9]{24}$/.test(m.id) || !Number.isInteger(m.revision) || m.revision <= 0 ||
      !(starts <= server && server < expires) || data['enabled'] === false) return
    m.key = 'system:' + m.id + ':' + m.revision
    const pushes = Number(data['pushes'])
    m.promptAt = now + (Number.isFinite(pushes) ? pushes - server : 0) * 1000
    m.deadline = now + (expires - server) * 1000
    if (Array.isArray(data['options'])) m.options = rows(data['options']).slice(0, 8)
    m.title = field(data, 'title').slice(0, 120)
    m.body = messageText(field(data, 'body'))
    m.summary = m.body.slice(0, 150)
    m.time = new Date((starts + 28800) * 1000).toISOString().slice(0, 16).replace('T', ' ')
    result.push(m)
  })
  return result
}

// System notices have their own push schedule. Campus history is silent on the
// first successful sync for each account, including when that sync returns no rows.
export function nextPrompt(list: Letter[], read: string[], shown: string[], campusKnown: string[] | undefined,
  now: number): Letter | undefined {
  const fresh = list.filter((m: Letter) => !read.includes(m.key) && !shown.includes(m.key))
  return fresh.find((m: Letter) => m.revision > 0 && m.promptAt <= now && now < m.deadline) ??
    fresh.find((m: Letter) => m.revision === 0 && campusKnown !== undefined && !campusKnown.includes(m.key))
}

export class Inbox {
  list: Letter[] = []
  read: string[] = []
  error: string = ''
  private session: CampusSession = new CampusSession()
  private store: HotWaterStore
  private baseline?: string[]
  private shown: string[] = []

  current(): boolean {
    return this.session.current()
  }

  prompt(): Letter | undefined {
    if (!this.current()) return undefined
    return nextPrompt(this.list, this.read, this.shown, this.baseline, Date.now())
  }

  async rememberPrompt(m: Letter): Promise<void> {
    if (!this.current() || this.shown.includes(m.key)) return
    this.shown = this.shown.concat(m.key).slice(-1000)
    await this.store.setOption('prompted', JSON.stringify(this.shown), () => this.current())
  }

  constructor(store: HotWaterStore) {
    this.store = store
  }

  cancel(): void {
    this.session.cancel()
  }

  async load(): Promise<void> {
    await this.session.load(this.store)
    const c = this.session.config
    const letters: Letter[] = []
    const account = [c.projectId, c.accountId, c.userId].join(':')
    let campusLoaded = false
    if (c.hasAccount()) {
      try {
        const data = await this.session.data('/project/push/list')
        letters.push(...campusLetters(data, account))
        campusLoaded = true
      } catch (error) {
        this.error = '校园消息 · ' + readable(error)
      }
    }
    try {
      letters.push(...announcements(await this.session.notices(), Date.now()))
    } catch (error) {
      this.error += '  系统公告暂时无法同步'
    }
    const saved = JSON.parse(await this.store.option('read', '[]')) as string[]
    this.session.check()
    this.read = saved
    this.shown = JSON.parse(await this.store.option('prompted', '[]')) as string[]
    if (campusLoaded) {
      const key = 'campus_baseline_' + account
      const baseline = await this.store.option(key)
      this.session.check()
      if (baseline) {
        this.baseline = JSON.parse(baseline) as string[]
      } else {
        const keys = letters.filter((m: Letter) => !m.revision).map((m: Letter) => m.key)
        await this.store.setOption(key, JSON.stringify(keys), () => this.current())
      }
    }
    this.session.check()
    this.list = letters.sort((a: Letter, b: Letter) => b.time.localeCompare(a.time))
  }

  mark(items: Letter[]): Promise<void> {
    this.read = Array.from(new Set(this.read.concat(items.map((m: Letter) => m.key)))).slice(-1000)
    return this.store.setOption('read', JSON.stringify(this.read), () => this.session.current())
  }

  async respond(m: Letter, choice: JsonRow, text: string): Promise<void> {
    if (!m.revision || Date.now() >= m.deadline) throw new Error('expired')
    // Independent pseudonym per notice. Never include campus identity in a response.
    const key = 'notice_' + m.id
    let token = await this.store.option(key)
    if (!token) {
      token = buffer.from(cryptoFramework.createRandom().generateRandomSync(32).data).toString('hex')
      await this.store.setOption(key, token, () => this.session.current())
    }
    const body: JsonRow = { 'id': m.id, 'revision': m.revision, 'token': token,
      'option': field(choice, 'id'), 'text': choice['input'] === true ? text.trim() : '' }
    await this.session.notices(JSON.stringify(body))
    await this.store.setOption('sent_' + m.key, '1', () => this.session.current())
  }
}
