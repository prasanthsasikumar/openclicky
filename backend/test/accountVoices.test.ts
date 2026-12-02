import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { ACCOUNT_VOICE_IDS, DEFAULT_ACCOUNT_VOICE_ID, accountVoiceId } from "../src/accountVoices.js";

const list = JSON.parse(readFileSync(new URL("../../config/account-voices.json", import.meta.url), "utf8")) as {
  default: string; voices: { id: string }[];
};

describe("account voices", () => {
  it("keeps a voice that is on the list", () => {
    expect(accountVoiceId("SAz9YHcvj6GT2YYXdXww")).toBe("SAz9YHcvj6GT2YYXdXww");
  });

  it("falls back to Sarah for anything off the list", () => {
    expect(DEFAULT_ACCOUNT_VOICE_ID).toBe("EXAVITQu4vr4xnSDxMaL");
    for (const requested of ["21m00Tcm4TlvDq8ikWAM", undefined, 42, ""]) {
      expect(accountVoiceId(requested)).toBe(DEFAULT_ACCOUNT_VOICE_ID);
    }
  });

  it("matches config/account-voices.json", () => {
    expect([...ACCOUNT_VOICE_IDS]).toEqual(list.voices.map((v) => v.id));
    expect(list.default).toBe(DEFAULT_ACCOUNT_VOICE_ID);
    expect(ACCOUNT_VOICE_IDS).toHaveLength(16);
  });
});
