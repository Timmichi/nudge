# The agent's staging database user

`agent-role.sql` creates `nudge_agent` on the **staging** Supabase project only (specs/001-skeleton/plan.md, "The agent's database user"). It can read and write the app's tables, can't create, change or drop anything, and can't see the `auth` schema, where Supabase keeps accounts. Production never gets this role.

`test-agent-role.sh` proves that in a throwaway Postgres set up like Supabase (needs Docker); CI runs it too.

## Founder steps

Every password stays in Supabase and 1Password. None of it goes into chat, a file or the repo.

1. **Open the staging project.** In Supabase, open **`nudge-staging`** and check the project name at the top. Never do this in production.
2. **Run the script.** Go to **SQL Editor**, then **New query**. Paste the whole of `ops/staging/agent-role.sql` and click **Run**.
3. **Check the result.** The last result is one row. Every column must read **false**, except `can_use_app_tables`, which reads **true**. (`can_log_in` reads true only after step 4, if you run the script again later.) If any value differs, stop and tell Claude which one.
4. **Turn on login and set the password.** Go to **Database**, then **Roles**, and open **`nudge_agent`**.
   - Turn on **User can login**. A password field appears.
   - Click **Generate a password**, then copy it.
   - Save it in 1Password as a new item called **"Nudge staging agent database"**.
   - Save the role. Leave every other switch off.
   - If no password field appears, tell Claude rather than typing a password into the SQL editor: the editor keeps its history.
5. **Build the connection address, in 1Password only.**
   - In Supabase, click **Connect**, then **Direct**, choose method **Session pooler**, and copy the URI. It looks like `postgresql://postgres.ashfqjsvlgqandaqdvxq:[YOUR-PASSWORD]@aws-…pooler.supabase.com:5432/postgres`.
   - In the 1Password item, add a field **`STAGING_AGENT_DATABASE_URL`**. Make it that URI with two changes:
     - the user `postgres.ashfqjsvlgqandaqdvxq` becomes **`nudge_agent.ashfqjsvlgqandaqdvxq`**;
     - `[YOUR-PASSWORD]` becomes the new password, brackets removed.
   - If the password has symbols, generate one without them, or ask Claude how to encode them.
6. **When you want Claude to read staging,** start it from a terminal like this, so the address is only in that terminal:

   ```
   cd ~/Documents/github/nudge
   read -rs STAGING_AGENT_DATABASE_URL && export STAGING_AGENT_DATABASE_URL
   claude
   ```

   After the second line, paste the address from 1Password and press Enter. Nothing shows while you paste, and it isn't saved in your shell history.
7. **Run the script once more after the first staging deploy** (task 21b). That's when Prisma's migration history table first exists, and running again makes it read-only to `nudge_agent`. In step 3's row, `can_write_migration_history` must then read **false**.
