import type { App } from 'firebase-admin/app';
import { getMessaging } from 'firebase-admin/messaging';
import type { Logger } from 'pino';

export interface PushMessage {
  title: string;
  body: string;
  data?: Record<string, string>;
}

export interface PushProvider {
  readonly name: 'log' | 'fcm';
  /** Sends to the given device tokens; returns tokens the provider reported as invalid. */
  send(tokens: string[], message: PushMessage): Promise<{ invalidTokens: string[] }>;
}

/** Development provider: logs instead of sending. In-app notification history still works. */
export class LogPushProvider implements PushProvider {
  readonly name = 'log' as const;
  constructor(private readonly logger: Logger) {}
  async send(tokens: string[], message: PushMessage) {
    if (tokens.length) this.logger.info({ tokens: tokens.length, title: message.title }, 'push (log provider)');
    return { invalidTokens: [] };
  }
}

/** Firebase Cloud Messaging via the Admin SDK (needs a service account). */
export class FcmPushProvider implements PushProvider {
  readonly name = 'fcm' as const;
  constructor(private readonly app: App) {}

  async send(tokens: string[], message: PushMessage) {
    if (tokens.length === 0) return { invalidTokens: [] };
    const res = await getMessaging(this.app).sendEachForMulticast({
      tokens,
      notification: { title: message.title, body: message.body },
      data: message.data,
      android: { priority: 'high', notification: { channelId: 'order_updates' } },
    });
    const invalidTokens: string[] = [];
    res.responses.forEach((r, i) => {
      const code = r.error?.code;
      if (code === 'messaging/registration-token-not-registered' || code === 'messaging/invalid-registration-token') {
        invalidTokens.push(tokens[i]!);
      }
    });
    return { invalidTokens };
  }
}
