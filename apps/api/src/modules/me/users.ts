import type pg from "pg";
import type { HideableKind } from "../../rules/stars.js";

// Settings › Notifications (specs/012-reminders, spec 9 and 10): the evening review and Due today (stillOpen*),
// each with its switch and time (HH:MM), and Last day for your flame (checkInWarningOn), the flame's two's switch.
export interface Notifications {
  reviewOn: boolean;
  reviewAt: string;
  stillOpenOn: boolean;
  stillOpenAt: string;
  checkInWarningOn: boolean;
}

// A new account's, as the table's defaults (migration 0019).
export const DEFAULT_NOTIFICATIONS: Notifications = {
  reviewOn: true,
  reviewAt: "20:00",
  stillOpenOn: true,
  stillOpenAt: "18:00",
  checkInWarningOn: true,
};

// Which consent sheet words an Allow has to be on today (specs/010-nudge-agent, "Fixed words"): 1 before talk first, 2
// with it, 3 since the chat is sent what's saved about each friend. Raise it with the app's AgentConsentSheet.version
// whenever AgentConsentSheet.message changes, and everyone is asked again.
export const CONSENT_VERSION = 3;

// Whether a users row allowed today's words: an Allow on older words counts as no Allow, so the chat answers
// no_consent and the app shows the sheet with the new words.
export const CONSENTED_SQL = `coalesce(agent_consent_version >= ${String(CONSENT_VERSION)}, false)`;

// Voyage AI (Notes search by meaning) needs the first words that name it. A check of its own, so raising CONSENT_VERSION
// for words about something else doesn't move it (specs/015-notes, "Searching notes").
export const SEARCH_CONSENT_VERSION = 3;
export const SEARCH_CONSENTED_SQL = `coalesce(agent_consent_version >= ${String(SEARCH_CONSENT_VERSION)}, false)`;

// "What are you hoping for?" in the first setup (specs/019-first-setup, "What gets saved").
export const hopeChoices = ["closer", "steady", "back", "words", "gentle", "else"] as const;
export type Hope = (typeof hopeChoices)[number];

export interface Account {
  id: string;
  timeZone: string;
  // Empty when never asked.
  hopes: Hope[];
  // Next day's pretend days (specs/006-nudges "The rules"); todayFor adds them. Always 0 in production.
  daysAhead: number;
  // Allow on the consent sheet's current words (specs/010-nudge-agent, decision 8): checked by the chat, tidying, Text
  // drafts, rerolls and the nightly nudge ideas ("What Allow covers").
  agentConsent: boolean;
  // Allow on words that name Voyage AI, so a line about a friend may go to it.
  searchConsent: boolean;
  // Nudge paused for you until then (3 harmful messages in a Nudge day, decision 9); null when it never was.
  agentPausedUntil: Date | null;
  notifications: Notifications;
  // The ways to catch up you turned off (specs/022-ways-to-catch-up). Pray for them until you turn it on.
  hiddenKinds: HideableKind[];
}

// What PATCH /v1/me can change. Left out, a setting stays as it was.
export interface SettingsChange {
  notifications?: { [K in keyof Notifications]?: Notifications[K] | undefined } | undefined;
  hiddenKinds?: HideableKind[] | undefined;
}

// Your account row. Only these routes read or write it, and always by your own id: no query here takes an id
// from the request body or the URL, so one account can never reach another's row.
export interface UserStore {
  find(id: string): Promise<Account | null>;
  // Makes the account the first time, updates its time zone after that. `now` is when the app last opened: Nudge's
  // review and due-today notifications go quiet 72 hours after it (specs/012-reminders, spec 9). Without `hopes` the
  // ones saved stay.
  saveTimeZone(id: string, timeZone: string, now: Date, hopes?: Hope[]): Promise<Account>;
  // Changes only the settings given; null when you have no account yet.
  saveSettings(id: string, changes: SettingsChange): Promise<Account | null>;
  // Deletes your account row and, through ON DELETE CASCADE, every row of yours. Deleting an account that's
  // already gone is fine.
  remove(id: string): Promise<void>;
  // Allow on the consent sheet, with the version of the words the app showed, or Not now (null); false when you have
  // no account yet.
  saveConsent(id: string, allowed: number | null, now: Date): Promise<boolean>;
}

// pretendDays: staging and the Mac read days_ahead; production never does, so a value there could never move its days.
export function createUserStore(pool: pg.Pool, { pretendDays = false } = {}): UserStore {
  const columns = `id, time_zone as "timeZone", hopes, ${pretendDays ? "days_ahead" : "0"} as "daysAhead",
    ${CONSENTED_SQL} as "agentConsent", ${SEARCH_CONSENTED_SQL} as "searchConsent", agent_paused_until as "agentPausedUntil",
    json_build_object('reviewOn', review_on, 'reviewAt', to_char(review_at, 'HH24:MI'), 'stillOpenOn', still_open_on,
      'stillOpenAt', to_char(still_open_at, 'HH24:MI'), 'checkInWarningOn', check_in_warning_on) as notifications, hidden_kinds as "hiddenKinds"`;
  return {
    async find(id) {
      const result = await pool.query<Account>(`select ${columns} from users where id = $1`, [id]);
      return result.rows[0] ?? null;
    },
    async saveTimeZone(id, timeZone, now, hopes) {
      const result = await pool.query<Account>(
        `insert into users (id, time_zone, opened_at, hopes) values ($1, $2, $3, coalesce($4::text[], '{}'))
         on conflict (id) do update set time_zone = excluded.time_zone, opened_at = excluded.opened_at,
           hopes = coalesce($4::text[], users.hopes)
         returning ${columns}`,
        [id, timeZone, now, hopes ?? null],
      );
      const row = result.rows[0];
      if (row === undefined) throw new Error("saving the account returned no row");
      return row;
    },
    async saveSettings(id, { notifications: c = {}, hiddenKinds }) {
      const result = await pool.query<Account>(
        `update users set review_on = coalesce($2, review_on), review_at = coalesce($3::time, review_at),
           still_open_on = coalesce($4, still_open_on), still_open_at = coalesce($5::time, still_open_at),
           check_in_warning_on = coalesce($6, check_in_warning_on), hidden_kinds = coalesce($7::text[], hidden_kinds)
         where id = $1 returning ${columns}`,
        [id, c.reviewOn ?? null, c.reviewAt ?? null, c.stillOpenOn ?? null, c.stillOpenAt ?? null, c.checkInWarningOn ?? null, hiddenKinds ?? null],
      );
      return result.rows[0] ?? null;
    },
    async remove(id) {
      await pool.query("delete from users where id = $1", [id]);
    },
    async saveConsent(id, allowed, now) {
      // Not now clears both.
      const result = await pool.query("update users set agent_consent_at = $2, agent_consent_version = $3 where id = $1", [
        id,
        allowed === null ? null : now,
        allowed,
      ]);
      return result.rowCount === 1;
    },
  };
}
