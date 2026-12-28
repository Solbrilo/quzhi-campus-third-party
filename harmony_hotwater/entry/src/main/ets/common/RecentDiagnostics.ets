import type http from '@ohos.net.http'
import { systemDateTime } from '@kit.BasicServicesKit'

// Only fixed codes and monotonic timestamps enter this process-local buffer.
export enum DiagnosticEvent {
  START = 'START',
  SCAN = 'SCAN',
  SCAN_EMPTY = 'SCAN_EMPTY',
  SCAN_FOUND = 'SCAN_FOUND',
  SCAN_ERROR = 'SCAN_ERROR',
  PAIR = 'PAIR',
  PAIR_MISSING = 'PAIR_MISSING',
  PAIR_INVALID = 'PAIR_INVALID',
  PAIR_OK = 'PAIR_OK',
  PAIR_ERROR = 'PAIR_ERROR',
  AUTH_EXPIRED = 'AUTH_EXPIRED',
  LOGIN_REQUEST = 'LOGIN_REQUEST',
  LOGIN_SAVE = 'LOGIN_SAVE',
  LOGIN_SAVED = 'LOGIN_SAVED',
  LOGIN_ERROR = 'LOGIN_ERROR',
  LOGIN_SAVE_ERROR = 'LOGIN_SAVE_ERROR',
  OPEN = 'OPEN',
  CLOSE = 'CLOSE',
  REFRESH = 'REFRESH',
  SUCCESS = 'SUCCESS',
  PENDING = 'PENDING',
  WARNING = 'WARNING',
  NETWORK_ERROR = 'NETWORK_ERROR',
  HTTP_ERROR = 'HTTP_ERROR',
  ERROR = 'ERROR',
  SETTLED = 'SETTLED',
  BILLS_ERROR = 'BILLS_ERROR'
}

class EventStamp {
  time: number
  event: DiagnosticEvent

  constructor(time: number, event: DiagnosticEvent) {
    this.time = time
    this.event = event
  }
}

export class RecentDiagnostics {
  private static events: EventStamp[] = []

  static record(event: DiagnosticEvent, now: number = systemDateTime.getUptime(systemDateTime.TimeType.STARTUP)): void {
    RecentDiagnostics.events.push(new EventStamp(now, event))
    if (RecentDiagnostics.events.length > 40) RecentDiagnostics.events.shift()
  }

  static async trackHttp(request: Promise<http.HttpResponse>): Promise<http.HttpResponse> {
    try {
      const response = await request
      if (response.responseCode < 200 || response.responseCode >= 300) {
        RecentDiagnostics.record(DiagnosticEvent.HTTP_ERROR)
      }
      return response
    } catch (error) {
      RecentDiagnostics.record(DiagnosticEvent.NETWORK_ERROR)
      throw error as Error
    }
  }

  static snapshot(api: number, now: number = systemDateTime.getUptime(systemDateTime.TimeType.STARTUP)): string {
    const lines: string[] = ['API ' + api]
    for (const stamp of RecentDiagnostics.events) {
      const elapsed = now - stamp.time
      if (elapsed >= 0 && elapsed <= 900000) lines.push('-' + Math.floor(elapsed / 1000) + 's ' + stamp.event)
    }
    return lines.join('\n')
  }

  static clear(): void {
    RecentDiagnostics.events = []
  }
}
