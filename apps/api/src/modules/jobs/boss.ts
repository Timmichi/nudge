import { PgBoss } from "pg-boss";

export interface Jobs {
  running(): boolean;
  stop(): Promise<void>;
}

// pg-boss runs in the same Postgres as the app (spec section 5). Phase 1 starts it with no jobs;
// daily nudge generation and reminders add theirs later. It keeps its tables in its own "pgboss" schema.
export async function startJobs(connectionString: string, onError: (error: Error) => void): Promise<Jobs> {
  const boss = new PgBoss({ connectionString, application_name: "nudge-api-jobs", max: 2 });
  let running = false;
  boss.on("error", onError);
  boss.on("stopped", () => {
    running = false;
  });
  await boss.start();
  running = true;
  return {
    running: () => running,
    stop: () => boss.stop(),
  };
}
