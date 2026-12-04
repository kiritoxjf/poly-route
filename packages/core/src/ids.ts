/** Branded ULID ids + generator (data-model-v0.3 §9). */

import { z } from "zod";

const ULID_RE = "[0-9A-HJKMNP-TV-Z]{26}";

export const idSchema = <P extends string>(prefix: P) =>
  z
    .string()
    .regex(new RegExp(`^${prefix}_${ULID_RE}$`))
    .brand<P>();

export const ProviderId = idSchema("prv");
export const ModelId = idSchema("mdl");
export const GroupId = idSchema("grp");
export const MemberId = idSchema("gmr");
export const ChatId = idSchema("cht");
export const MessageId = idSchema("msg");
export const SkillId = idSchema("skl");
export const PluginId = idSchema("plg");
export const AssistantId = idSchema("ast");
export const DeviceId = idSchema("dev");
export const KeyId = idSchema("key");
export const ToolCallId = idSchema("tc");

export type ProviderId = z.infer<typeof ProviderId>;
export type ModelId = z.infer<typeof ModelId>;
export type GroupId = z.infer<typeof GroupId>;
export type MemberId = z.infer<typeof MemberId>;
export type ChatId = z.infer<typeof ChatId>;
export type MessageId = z.infer<typeof MessageId>;
export type SkillId = z.infer<typeof SkillId>;
export type PluginId = z.infer<typeof PluginId>;
export type AssistantId = z.infer<typeof AssistantId>;
export type DeviceId = z.infer<typeof DeviceId>;
export type KeyId = z.infer<typeof KeyId>;
export type ToolCallId = z.infer<typeof ToolCallId>;

const ENCODING = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

function encodeTime(ms: number, len: number): string {
  let t = ms;
  let out = "";
  for (let i = len; i > 0; i--) {
    out = ENCODING[t % 32] + out;
    t = Math.floor(t / 32);
  }
  return out;
}

function encodeRandom(len: number): string {
  const bytes = new Uint8Array(len);
  crypto.getRandomValues(bytes);
  let out = "";
  for (let i = 0; i < len; i++) {
    const b = bytes[i] ?? 0;
    out += ENCODING[b % 32];
  }
  return out;
}

/** Crockford ULID (26 chars), no dependency. */
export function ulid(now = Date.now()): string {
  return encodeTime(now, 10) + encodeRandom(16);
}

export function newId<P extends string>(prefix: P): `${P}_${string}` & z.BRAND<P> {
  return `${prefix}_${ulid()}` as `${P}_${string}` & z.BRAND<P>;
}

export const newProviderId = () => newId("prv");
export const newModelId = () => newId("mdl");
export const newGroupId = () => newId("grp");
export const newMemberId = () => newId("gmr");
export const newChatId = () => newId("cht");
export const newMessageId = () => newId("msg");
export const newSkillId = () => newId("skl");
export const newPluginId = () => newId("plg");
export const newAssistantId = () => newId("ast");
export const newDeviceId = () => newId("dev");
export const newKeyId = () => newId("key");
export const newToolCallId = () => newId("tc");
