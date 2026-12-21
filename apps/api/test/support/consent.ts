import type pg from "pg";
import { CONSENT_VERSION } from "../../src/modules/me/users.js";

// Allow on the consent sheet's current words (specs/010-nudge-agent, decision 8), set straight in the database for
// tests that aren't about consent. The consent tests go through POST /v1/agent/consent.
export const allowAi = (db: pg.Pool, userId: string) =>
  db.query("update users set agent_consent_at = now(), agent_consent_version = $2 where id = $1", [userId, CONSENT_VERSION]);
