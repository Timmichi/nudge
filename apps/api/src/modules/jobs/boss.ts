import { PgBoss } from "pg-boss";

export interface Jobs {
  running(): boolean;
  stop(): Promise<void>;
}

// The wipe of Recently deleted (F4). It runs every hour, so each promise is gone within the hour its owner's day 31
// starts; the job itself decides by each person's own date.
export const WIPE_JOB = "wipe-recently-deleted";

// The nightly nudges (F5), every hour at :05 UTC: each run prepares the people whose day starts within the hour, so
// India's half-hour zone is prepared at 2:35 its time, and a missed run is caught up by the next.
export const NUDGES_JOB = "make-nudges";

// pg-boss runs in the same Postgres as the app (spec section 5), keeping its tables in its own "pgboss" schema. Its
// jobs are the hourly wipe (`wipe`) and the nightly nudges (`makeNudges`); a run that fails is tried again by the next
// hour's. Reminders add theirs later.
export async function startJobs(
  connectionString: string,
  onError: (error: Error) => void,
  wipe: () => Promise<unknown>,
  makeNudges: () => Promise<unknown>,
): Promise<Jobs> {
  const boss = new PgBoss({ connectionString, application_name: "nudge-api-jobs", max: 2 });
  let running = false;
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
  };
}
