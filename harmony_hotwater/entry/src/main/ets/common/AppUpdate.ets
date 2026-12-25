import http from '@ohos.net.http'
import fs from '@ohos.file.fs'
import picker from '@ohos.file.picker'
import type common from '@ohos.app.ability.common'

export enum UpdateCheckState {
  IDLE = 0,
  UPDATE_AVAILABLE = 1,
  UP_TO_DATE = 2,
  NO_RELEASE = 3,
  INVALID_RELEASE = 4,
  FAILED = 5
}

export function harmonyPackageName(version: string): string {
  return 'hotwater-harmony-v' + version + '.hap'
}

export function isHarmonyPackageUrl(value: string, version: string): boolean {
  return /^\d+\.\d+\.\d+$/.test(version) &&
    value.split(/[?#]/)[0] === GITEE_PROJECT + '/releases/download/v' + version + '/' + harmonyPackageName(version)
}

export class HarmonyUpdateInfo {
  packageUrl: string = ''
  versionName: string = ''
  releaseNotes: string = ''
}

export class HarmonyReleaseLog {
  versionName: string = ''
  releaseNotes: string = ''
  releasedAt: string = ''
}

export class ReleaseLogFetchResult {
  success: boolean = false
  message: string = ''
  releases: HarmonyReleaseLog[] = []
}

export class UpdateCheckResult {
  state: UpdateCheckState = UpdateCheckState.IDLE
  message: string = ''
  update: HarmonyUpdateInfo | null = null
}

class GiteeReleaseFetchResult {
  success: boolean = false
  responseCode: number = 0
  message: string = ''
  releases: Object[] = []
}

export class GiteeUpdateRepository {
  async check(currentVersion: string): Promise<UpdateCheckResult> {
    const result = new UpdateCheckResult()
    const releasesResult = await this.fetchPublishedReleases(`QZXY-HotWater-Harmony/${currentVersion}`)
    if (!releasesResult.success) {
      if (releasesResult.responseCode === 404) {
        result.state = UpdateCheckState.NO_RELEASE
        result.message = '暂无已发布版本。'
      } else {
        result.state = UpdateCheckState.FAILED
        result.message = releasesResult.message
      }
      return result
    }

    return this.selectUpdate(releasesResult.releases, currentVersion)
  }

  selectUpdate(releases: Object[], currentVersion: string): UpdateCheckResult {
    const result = new UpdateCheckResult()
    if (!/^\d+\.\d+\.\d+$/.test(currentVersion)) {
      result.state = UpdateCheckState.FAILED
      result.message = '无法读取当前版本，请重新打开关于应用。'
      return result
    }
    const latest = this.findLatestHarmonyRelease(releases)
    if (!latest) {
      result.state = UpdateCheckState.NO_RELEASE
      result.message = '暂无已发布的 HarmonyOS 版本。'
      return result
    }

    const versionName = this.parseReleaseVersion(String(latest['tag_name'] ?? ''))
    if (versionName.length === 0) {
      result.state = UpdateCheckState.INVALID_RELEASE
      result.message = '远端 HarmonyOS 发行版标签必须使用 vX.Y.Z 格式。'
      return result
    }
    if (this.compareVersions(versionName, currentVersion) <= 0) {
      result.state = UpdateCheckState.UP_TO_DATE
      result.message = '当前已是最新版本。'
      return result
    }
    const packageUrl = this.findHarmonyPackageUrl(latest, versionName)
    if (!isHarmonyPackageUrl(packageUrl, versionName)) {
      result.state = UpdateCheckState.INVALID_RELEASE
      result.message = '当前 HarmonyOS 更新包尚未发布，已忽略。'
      return result
    }

    const update = new HarmonyUpdateInfo()
    update.packageUrl = packageUrl
    update.versionName = versionName
    update.releaseNotes = String(latest['body'] ?? '').trim()
    result.state = UpdateCheckState.UPDATE_AVAILABLE
    result.update = update
    result.message = `发现新版本 v${versionName}，保存后请在 HAP Store 中签名安装。`
    return result
  }

  async listReleaseLogs(): Promise<ReleaseLogFetchResult> {
    const result = new ReleaseLogFetchResult()
    const releasesResult = await this.fetchPublishedReleases('QZXY-HotWater-Harmony/ReleaseLogs')
    if (!releasesResult.success) {
      if (releasesResult.responseCode === 404) {
        result.message = '远端发行版列表不存在。'
      } else {
        result.message = releasesResult.message.replace('检查更新', '加载更新日志')
      }
      return result
    }

    if (releasesResult.releases.length === 0) {
      result.message = '远端暂无可显示的更新日志。'
      return result
    }
    result.releases = this.parseReleaseLogs(releasesResult.releases)
    result.success = result.releases.length > 0
    result.message = result.success ? '' : '远端发行版中的更新日志格式无效。'
    return result
  }

  private async fetchPublishedReleases(userAgent: string): Promise<GiteeReleaseFetchResult> {
    const result = new GiteeReleaseFetchResult()
    const client = http.createHttp()
    try {
      const response = await client.request(GITEE_RELEASES_URL, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 10000,
        readTimeout: 30000,
        usingProtocol: http.HttpProtocol.HTTP1_1,
        header: {
          Accept: 'application/json',
          'User-Agent': userAgent
        }
      })
      result.responseCode = response.responseCode
      if (response.responseCode < 200 || response.responseCode >= 300) {
        result.message = `检查更新失败：HTTP ${response.responseCode}`
        return result
      }

      const parsed = JSON.parse(String(response.result)) as Object
      if (!Array.isArray(parsed)) {
        result.message = '远端发行版列表格式无效。'
        return result
      }
      result.success = true
      result.releases = parsed as Object[]
      return result
    } catch (error) {
      result.message = '检查更新失败，请检查网络后重试。'
      return result
    } finally {
      client.destroy()
    }
  }

  /** Builds the changelog only from Gitee's published release entries. */
  private parseReleaseLogs(value: Object[]): HarmonyReleaseLog[] {
    const releases: HarmonyReleaseLog[] = []
    for (let index = 0; index < value.length; index++) {
      const source = this.publishedRelease(value[index])
      if (!source) {
        continue
      }
      const versionName = this.parseReleaseVersion(String(source['tag_name'] ?? ''))
      if (versionName.length === 0) {
        continue
      }
      const existingIndex = this.findVersionIndex(releases, versionName)
      if (existingIndex >= 0) {
        this.mergeRemoteRelease(releases[existingIndex], source)
        continue
      }
      const release = new HarmonyReleaseLog()
      release.versionName = versionName
      release.releaseNotes = String(source['body'] ?? '').trim()
      release.releasedAt = String(source['created_at'] ?? '').trim()
      releases.push(release)
    }
    releases.sort((left: HarmonyReleaseLog, right: HarmonyReleaseLog): number =>
      this.compareVersions(right.versionName, left.versionName)
    )
    return releases
  }

  private mergeRemoteRelease(target: HarmonyReleaseLog, source: Record<string, Object>): void {
    const body = String(source['body'] ?? '').trim()
    const publishedAt = String(source['created_at'] ?? '').trim()
    if (target.releaseNotes.trim().length === 0 && body.length > 0) {
      target.releaseNotes = body
    }
    if (target.releasedAt.trim().length === 0 && publishedAt.length > 0) {
      target.releasedAt = publishedAt
    }
  }

  private findVersionIndex(releases: HarmonyReleaseLog[], versionName: string): number {
    for (let index = 0; index < releases.length; index++) {
      if (releases[index].versionName === versionName) {
        return index
      }
    }
    return -1
  }

  private asRecord(value: Object | undefined): Record<string, Object> | null {
    if (typeof value !== 'object' || value === null || Array.isArray(value)) {
      return null
    }
    return value as Record<string, Object>
  }

  private publishedRelease(value: Object): Record<string, Object> | null {
    const release = this.asRecord(value)
    if (!release || release['prerelease'] === true || release['draft'] === true) return null
    return release
  }

  private findLatestHarmonyRelease(releases: Object[]): Record<string, Object> | null {
    let latest: Record<string, Object> | null = null
    let latestVersion = ''
    for (let index = 0; index < releases.length; index++) {
      const release = this.publishedRelease(releases[index])
      if (!release) {
        continue
      }
      const versionName = this.parseReleaseVersion(String(release['tag_name'] ?? ''))
      if (versionName.length === 0 ||
        !this.findHarmonyPackageUrl(release, versionName)) {
        continue
      }
      if (latest === null || this.compareVersions(versionName, latestVersion) > 0) {
        latest = release
        latestVersion = versionName
      }
    }
    return latest
  }

  private findHarmonyPackageUrl(release: Record<string, Object>, versionName: string): string {
    const rawAssets = release['assets']
    if (!Array.isArray(rawAssets)) {
      return ''
    }
    const assets = rawAssets as Object[]
    for (let index = 0; index < assets.length; index++) {
      const asset = this.asRecord(assets[index])
      if (!asset) {
        continue
      }
      const name = String(asset['name'] ?? '').trim()
      const url = String(asset['browser_download_url'] ?? '').trim()
      if (name === harmonyPackageName(versionName) && isHarmonyPackageUrl(url, versionName)) {
        return url
      }
    }
    return ''
  }

  private parseReleaseVersion(tag: string): string {
    const match = tag.trim().match(/^v(\d+)\.(\d+)\.(\d+)$/)
    if (!match || match.length < 4) {
      return ''
    }
    return `${match[1]}.${match[2]}.${match[3]}`
  }

  private compareVersions(left: string, right: string): number {
    const leftParts = left.split('.')
    const rightParts = right.split('.')
    for (let index = 0; index < 3; index++) {
      const difference = Number(leftParts[index]) - Number(rightParts[index])
      if (difference !== 0) {
        return difference
      }
    }
    return 0
  }
}

const GITEE_PROJECT = 'https://gitee.com/Solbrilo/quzhi-campus-third-party'
const GITEE_RELEASES_URL: string =
  'https://gitee.com/api/v5/repos/Solbrilo/quzhi-campus-third-party/releases?per_page=100&page=1'

// Reject login pages, truncated ZIPs and non-HAP downloads before asking for a destination.
// The system installer is responsible for validating the signature and update identity.
export function hasHapStructure(bytes: ArrayBuffer): boolean {
  const view = new DataView(bytes)
  const end = bytes.byteLength - 22
  if (end < 30 || view.getUint32(0, true) !== 0x04034b50 ||
    view.getUint32(end, true) !== 0x06054b50) return false
  let pos = view.getUint32(end + 16, true)
  if (pos + view.getUint32(end + 12, true) !== end) return false
  let moduleFound = false
  let codeFound = false
  while (pos + 46 <= end) {
    if (view.getUint32(pos, true) !== 0x02014b50) return false
    const length = view.getUint16(pos + 28, true)
    const next = pos + 46 + length + view.getUint16(pos + 30, true) + view.getUint16(pos + 32, true)
    if (next > end) return false
    if (length <= 32) {
      let name = ''
      for (let n = 0; n < length; n++) name += String.fromCharCode(view.getUint8(pos + 46 + n))
      if (name === 'module.json') moduleFound = true
      if (name === 'ets/modules.abc') codeFound = true
    }
    pos = next
  }
  return pos === end && moduleFound && codeFound
}

const MAX_HAP_BYTES = 50 * 1024 * 1024

export class DownloadProgress {
  received: number
  total: number
  percent: number

  constructor(received: number = 0, total: number = 0, verified: boolean = false) {
    this.received = received
    this.total = verified ? received : total
    // Reserve 100% for a complete, structurally valid HAP.
    this.percent = verified ? 100 : total > 0 ? Math.min(99, Math.floor(received * 100 / total)) : 0
  }

  sizeLabel(): string {
    const bytesPerMB = 1024 * 1024
    const received = (this.received / bytesPerMB).toFixed(2)
    return this.total > 0 ? received + ' / ' + (this.total / bytesPerMB).toFixed(2) + ' MB' :
      '已下载 ' + received + ' MB'
  }
}

export class UpdateDownload {
  private abort?: () => void
  private cancelled: boolean = false

  cancel(): void {
    this.cancelled = true
    this.abort?.()
  }

  async fetch(update: HarmonyUpdateInfo, progress: (value: DownloadProgress) => void): Promise<ArrayBuffer> {
    if (!isHarmonyPackageUrl(update.packageUrl, update.versionName) || this.cancelled) {
      throw new Error('无效的更新地址')
    }
    const client = http.createHttp()
    const chunks: Uint8Array[] = []
    let received = 0
    let total = 0
    let lastReport = 0
    let reportedTotal = 0
    const report = (): void => {
      const now = Date.now()
      if (now - lastReport < 100 && total === reportedTotal) return
      lastReport = now
      reportedTotal = total
      progress(new DownloadProgress(received, total))
    }
    try {
      await new Promise<void>((resolve, reject) => {
        let ended = false
        let accepted = false
        this.abort = () => reject(new Error('下载已取消'))
        client.on('headersReceive', (headers: Object) => {
          const fields = headers as Record<string, Object>
          const key = Object.keys(fields).find((name: string) => name.toLowerCase() === 'content-length')
          const length = key ? Number(fields[key]) : 0
          total = Number.isSafeInteger(length) && length > 0 ? length : 0
        })
        client.on('dataReceiveProgress', (info: http.DataReceiveProgressInfo) => {
          if (!this.abort || this.cancelled || !info || info.totalSize <= 0 || info.receiveSize <= 0) return
          total = info.totalSize
          report()
        })
        client.on('dataReceive', (chunk: ArrayBuffer) => {
          if (!this.abort || this.cancelled || !chunk.byteLength) return
          if (received + chunk.byteLength > MAX_HAP_BYTES) {
            reject(new Error('安装包过大'))
            return
          }
          chunks.push(new Uint8Array(chunk))
          received += chunk.byteLength
          report()
        })
        // The status promise and final stream event can arrive in either order.
        client.on('dataEnd', () => {
          ended = true
          if (accepted) resolve()
        })
        client.requestInStream(update.packageUrl, {
          method: http.RequestMethod.GET, usingCache: false, maxRedirects: 5,
          header: { 'Accept-Encoding': 'identity' }, connectTimeout: 15000, readTimeout: 120000
        }).then((code: number) => {
          if (code !== 200) {
            reject(new Error('下载请求失败'))
            return
          }
          accepted = true
          if (ended) resolve()
        }).catch((error: Error) => reject(error))
      })
      if (this.cancelled || !received || (total > 0 && total !== received)) throw new Error('安装包不完整')
      const data = new ArrayBuffer(received)
      const bytes = new Uint8Array(data)
      let offset = 0
      for (const chunk of chunks) {
        bytes.set(chunk, offset)
        offset += chunk.byteLength
      }
      if (!hasHapStructure(data)) throw new Error('没有取得完整的安装包')
      progress(new DownloadProgress(received, received, true))
      return data
    } finally {
      this.abort = undefined
      client.destroy()
    }
  }

  // A null result means the picker was cancelled. Keep only the display name, never the full URI.
  async save(context: common.Context, version: string, data: ArrayBuffer): Promise<string | null> {
    const options = new picker.DocumentSaveOptions()
    options.newFileNames = [harmonyPackageName(version)]
    const uris = await new picker.DocumentViewPicker(context).save(options)
    if (this.cancelled || !uris?.length) return null
    const file = await fs.open(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
    try {
      let offset = 0
      while (offset < data.byteLength) {
        const written = await fs.write(file.fd, offset ? data.slice(offset) : data)
        if (written <= 0) throw new Error('未写完安装包')
        offset += written
      }
      await fs.fsync(file.fd)
      try {
        return file.name
      } catch (error) {
        // Some document providers do not expose a name for the saved file.
        return ''
      }
    } finally {
      await fs.close(file)
    }
  }
}
