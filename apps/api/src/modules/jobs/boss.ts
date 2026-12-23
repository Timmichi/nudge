import { PgBoss } from "pg-boss";

export interface Jobs {
  running(): boolean;
  stop(): Promise<void>;
  // Asks for Notes' reading call for this person (READ_LINES_JOB).
  readSoon(userId: string): Promise<void>;
}

// The wipe of Recently deleted (F4). It runs every hour, so each promise is gone within the hour its owner's day 31
// starts; the job itself decides by each person's own date.
export const WIPE_JOB = "wipe-recently-deleted";

// The nightly nudges (F5), every hour at :05 UTC: each run prepares the people whose day starts within the hour, so
// India's half-hour zone is prepared at 2:35 its time, and a missed run is caught up by the next.
export const NUDGES_JOB = "make-nudges";

// Settling (F7), every hour at :15 UTC: each person's days whose time is up, as it stands (rules/checkin.ts). A day
// ends at 3 AM local, so it settles within the hour after, and a check-in closes within the hour after its 12 hours.
export const SETTLE_JOB = "settle-days";

// Reminders' pings (specs/012-reminders), every minute: each run sends the pings due, so one comes within a minute of
// its time.
export const PINGS_JOB = "send-pings";

// Notes' reading call (specs/015-notes, "Reading a line"): a job per person, asked for after a save and after Allow.
// At most one a minute: the first ask in a minute runs within seconds, a second waits for the next minute, and more are
// dropped (pg-boss's debounce, keyed by person). Never retried by pg-boss: lines left unread are read on the next ask.
export const READ_LINES_JOB = "read-lines";
const READ_EVERY_SECONDS = 60;
const READ_AT_ONCE = 5;

// pg-boss runs in the same Postgres as the app (spec section 5), keeping its tables in its own "pgboss" schema. Its
// jobs are the hourly wipe (`wipe`), the nightly nudges (`makeNudges`) and settling (`settle`); a run that fails is
// tried again by the next hour's; each minute the pings (`sendPings`), a failed run caught up by the next minute's; and
// Notes' reading call and its lines' numbers when asked (`readLines`, true when lines are left for another run, which it
// then asks for).
export async function startJobs(
  connectionString: string,
  onError: (error: Error) => void,
  wipe: () => Promise<unknown>,
  makeNudges: () => Promise<unknown>,
  settle: () => Promise<unknown>,
  sendPings: () => Promise<unknown>,
  readLines: (userId: string) => Promise<boolean>,
): Promise<Jobs> {
  const boss = new PgBoss({ connectionString, application_name: "nudge-api-jobs", max: 2 });
  let running = false;
  const readSoon = async (userId: string): Promise<void> => {
    await boss.sendDebounced(READ_LINES_JOB, { userId }, { group: { id: userId } }, READ_EVERY_SECONDS, userId);
  };
  boss.on("error", onError);
  boss.on("stopped", () => {
    running = false;
  });
  await boss.start();
  try {
    await boss.createQueue(WIPE_JOB);
    await boss.schedule(WIPE_JOB, "0 * * * *");
    await boss.work(WIPE_JOB, async () => {
      await wipe();
    });
    // One run at a time, never retried by pg-boss (the next hour's run catches up), and allowed most of the hour: a
    // night when Claude is slow can take a while, and a second run alongside would pay for the same calls again.
    await boss.createQueue(NUDGES_JOB, { policy: "singleton", retryLimit: 0, expireInSeconds: 55 * 60 });
    await boss.schedule(NUDGES_JOB, "5 * * * *");
    await boss.work(NUDGES_JOB, async () => {
      await makeNudges();
    });
    await boss.createQueue(SETTLE_JOB, { policy: "singleton", retryLimit: 0, expireInSeconds: 55 * 60 });
    await boss.schedule(SETTLE_JOB, "15 * * * *");
    await boss.work(SETTLE_JOB, async () => {
      await settle();
    });
    // One run at a time and never retried by pg-boss: the next minute's run picks up what this one left. A run cut off
    // after 5 minutes leaves its pings claimed, and they're sent again after 5 (reminders/pings.ts).
    await boss.createQueue(PINGS_JOB, { policy: "singleton", retryLimit: 0, expireInSeconds: 5 * 60 });
    await boss.schedule(PINGS_JOB, "* * * * *");
    await boss.work(PINGS_JOB, async () => {
      await sendPings();
    });
    await boss.createQueue(READ_LINES_JOB, { retryLimit: 0, expireInSeconds: 5 * 60 });
    // A few people at once, so one slow call doesn't hold up everyone's tags (from /code-review), and one at a time
    // per person (their group), so a slow call and the next minute's never read the same lines twice.
    await boss.work<{ userId: string }>(READ_LINES_JOB, { localConcurrency: READ_AT_ONCE, groupConcurrency: 1 }, async (asked) => {
      for (const job of asked) if (await readLines(job.data.userId)) await readSoon(job.data.userId);
    });
  } catch (error) {
    // A queue that half started isn't left polling the database; if stopping fails too, that's reported and the
    // first error is the one thrown.
    await boss.stop().catch(onError);
    throw error;
  }
  running = true;
  return {
    running: () => running,
    stop: () => boss.stop(),
    readSoon,
  };
}
