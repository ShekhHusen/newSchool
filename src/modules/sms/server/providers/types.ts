/**
 * Provider-neutral SMS adapter (D-016, ARCHITECTURE §12). Messaging features only use
 * this interface; a named adapter for a chosen provider can be added without changing them.
 */
export type SendInput = {
  /** 98XXXXXXXX */
  to: string;
  text: string;
  /** Our message id: sent along so a provider that supports it can refuse a duplicate. */
  ref: string;
};

export type SendResult =
  | { ok: true; providerId: string | null }
  /** retry: false for a permanent refusal (bad number, wrong key), true for busy / down. */
  | { ok: false; error: string; retry: boolean };

export type DeliveryStatus = "sent" | "delivered" | "failed";

export interface SmsProvider {
  send(message: SendInput): Promise<SendResult>;
  /** Ask the provider for the delivery status (providers without webhooks). */
  status?(providerId: string): Promise<DeliveryStatus | null>;
  /** Credits left, when the provider tells. */
  balance?(): Promise<{ credits: number } | null>;
}
