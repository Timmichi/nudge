import { PgBoss } from "pg-boss";

export interface Jobs {
  running(): boolean;
  stop(): Promise<void>;
}

// The wipe of Recently deleted (F4). It runs every hour, so each promise is gone within the hour its owner's day 31
// starts; the job itself decides by each person's own date.
export const WIPE_JOB = "wipe-recently-deleted";

// pg-boss runs in the same Postgres as the app (spec section 5), keeping its tables in its own "pgboss" schema. Its
// one job so far is the hourly wipe (`wipe`); a run that fails is tried again by the next hour's. Daily nudge
// generation and reminders add theirs later.
export async function startJobs(
  connectionString: string,
  onError: (error: Error) => void,
  wipe: () => Promise<unknown>,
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
