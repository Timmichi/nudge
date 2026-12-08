import { PgBoss } from "pg-boss";

export interface Jobs {
  running(): boolean;
  stop(): Promise<void>;
}

// The nightly wipe of Recently deleted (F4), at 4 AM UTC; the job itself decides by each person's own date.
export const WIPE_JOB = "wipe-recently-deleted";

// pg-boss runs in the same Postgres as the app (spec section 5), keeping its tables in its own "pgboss" schema. Its
// one job so far is the nightly wipe (`wipe`); daily nudge generation and reminders add theirs later.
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
  await boss.createQueue(WIPE_JOB);
  await boss.schedule(WIPE_JOB, "0 4 * * *");
  await boss.work(WIPE_JOB, async () => {
    await wipe();
  });
  running = true;
  return {
    running: () => running,
    stop: () => boss.stop(),
  };
}
