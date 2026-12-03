-- The agent's database user, for the STAGING Supabase project only (specs/001-skeleton/plan.md, "The agent's
-- database user"; tasks.md, task 11). Never run this on production: production has no such role.
--
-- nudge_agent can read and write the app's tables (the public schema), cannot create, change or drop any table,
-- schema or other lasting part of the database's structure (no DDL), and has no access to the auth schema, where
-- Supabase keeps accounts. Prisma's migration history is read-only to it. It is never a member of another role, so
-- it inherits nothing. Like every role, it can still make temporary tables, which vanish when it disconnects.
--
-- This file holds no password. The role is created unable to log in; the founder turns login on and sets the
-- password in the dashboard (Database -> Roles) and keeps it in 1Password (ops/staging/README.md).
--
-- Run it in the staging project's SQL editor, after the first staging deploy (so Prisma's migration history
-- exists to lock). The editor runs as postgres, the same role that runs our migrations, which matters for the
-- "future tables" grants below. It is safe to run again: it creates only what's missing, re-applies every grant
-- and revoke, and ends with a check whose expected values are in the README.

-- The role: no login yet, no admin powers, inherits nothing. Re-runs leave it as it is (Supabase's postgres
-- isn't a superuser, so it can't re-assert some of these); the check at the end reports any drift.
do $$
begin
  if not exists (select from pg_roles where rolname = 'nudge_agent') then
    create role nudge_agent nologin noinherit nocreatedb nocreaterole;
  end if;
end
$$;

-- No memberships: a member of another role (anon, authenticated, postgres...) would gain its privileges.
do $$
declare
  granted_role name;
begin
  for granted_role in
    select g.rolname from pg_auth_members m join pg_roles g on g.oid = m.roleid
    where m.member = 'nudge_agent'::regrole
  loop
    execute format('revoke %I from nudge_agent', granted_role);
  end loop;
end
$$;

-- No new schemas in this database.
do $$
begin
  execute format('revoke create on database %I from nudge_agent', current_database());
end
$$;

-- The app's tables: read and write, today's and future ones, but never create, alter, drop or truncate.
grant usage on schema public to nudge_agent;
revoke create on schema public from nudge_agent;
grant select, insert, update, delete on all tables in schema public to nudge_agent;
grant usage, select on all sequences in schema public to nudge_agent;
-- Tables and sequences the migrations create later (they run as this same role, postgres).
alter default privileges in schema public grant select, insert, update, delete on tables to nudge_agent;
alter default privileges in schema public grant usage, select on sequences to nudge_agent;

-- Prisma's migration history is schema bookkeeping, not app data: read-only. It exists only after the first
-- staging deploy, which is why the script runs after it; the check below says if it's missing.
do $$
begin
  if to_regclass('public._prisma_migrations') is not null then
    revoke insert, update, delete, truncate on public._prisma_migrations from nudge_agent;
  end if;
end
$$;

-- Supabase's accounts (the auth schema): nothing is granted there, and the auth schema belongs to Supabase's own
-- role, so postgres couldn't change its grants anyway. The check below proves nudge_agent can't use it.

-- The check. Every column must show the value given in ops/staging/README.md, step 3.
select
  current_user as run_as,
  exists (select from pg_default_acl d, aclexplode(d.defaclacl) a
          where d.defaclrole = current_user::regrole and d.defaclnamespace = 'public'::regnamespace
            and d.defaclobjtype = 'r' and a.grantee = r.oid and a.privilege_type = 'INSERT') as future_tables_granted,
  to_regclass('public._prisma_migrations') is not null as migration_history_exists,
  r.rolcanlogin as can_log_in,
  r.rolsuper or r.rolcreatedb or r.rolcreaterole or r.rolreplication or r.rolbypassrls as has_admin_powers,
  exists (select from pg_auth_members m where m.member = r.oid) as is_member_of_a_role,
  has_schema_privilege('nudge_agent', 'public', 'USAGE') as can_use_app_tables,
  has_schema_privilege('nudge_agent', 'public', 'CREATE') as can_create_tables,
  has_database_privilege('nudge_agent', current_database(), 'CREATE') as can_create_schemas,
  -- By catalog id, not by name: looking a name up inside auth needs access to auth, which postgres may not have.
  coalesce((select has_schema_privilege('nudge_agent', n.oid, 'USAGE')
            from pg_namespace n where n.nspname = 'auth'), false) as can_use_auth,
  coalesce((select has_table_privilege('nudge_agent', c.oid, 'SELECT')
            from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'auth' and c.relname = 'users'), false) as can_read_accounts,
  case when to_regclass('public._prisma_migrations') is null then false
       else has_table_privilege('nudge_agent', 'public._prisma_migrations', 'INSERT, UPDATE, DELETE, TRUNCATE')
       end as can_write_migration_history
from pg_roles r
where r.rolname = 'nudge_agent';
