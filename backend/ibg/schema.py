"""One statement per entry so the list runs through any driver."""

STATEMENTS = [
    """create table if not exists users (
         name text primary key,
         role text not null default 'staff' check (role in ('admin', 'staff')),
         pin_salt text,
         pin_hash text,
         invite_salt text,
         invite_hash text,
         invite_until float8
       )""",
    "alter table users add column if not exists avatar text",
    "alter table users add column if not exists admin_salt text",
    "alter table users add column if not exists admin_hash text",
    """create table if not exists people (
         name text primary key,
         notes text not null default '',
         created_by text not null default '',
         created_at float8 not null default 0
       )""",
    "create unique index if not exists people_name_ci on people (lower(name))",
    """create table if not exists entries (
         id text primary key,
         type text not null check (type in ('income','loan','payment','expense')),
         date date not null,
         who text not null default '',
         amount integer not null check (amount >= 0 and amount <= 1000000000),
         note text not null default '',
         created_by text not null,
         created_at float8 not null,
         voided boolean not null default false,
         voided_by text,
         voided_at float8,
         seq bigint generated always as identity
       )""",
    "alter table entries add column if not exists replaces text",
    "create index if not exists entries_date on entries (date)",
    # Every add, change and removal, with the before and after, so the owner can see who did what.
    """create table if not exists activity (
         id bigint generated always as identity primary key,
         at float8 not null,
         actor text not null,
         action text not null check (action in ('add', 'edit', 'delete')),
         entry_id text not null,
         new_id text,
         before text,
         after text,
         summary text not null default '',
         notify boolean not null default false,
         emailed boolean not null default false,
         email_error text
       )""",
    "alter table activity drop constraint if exists activity_action_check",
    "alter table activity add constraint activity_action_check check (action in ('add', 'edit', 'delete', 'admin'))",
    "create index if not exists activity_at on activity (at desc)",
    "create table if not exists settings (k text primary key, v text not null)",
    "create table if not exists throttle (k text primary key, fails integer not null default 0, until_ms float8 not null default 0)",
    # What the model predicted, kept so it can be checked against what really happened.
    """create table if not exists forecasts (
         kind text not null check (kind in ('day', 'month')),
         target text not null,
         made_on date not null,
         predicted integer not null,
         low integer not null default 0,
         high integer not null default 0,
         trained_days integer not null default 0,
         created_at float8 not null,
         primary key (kind, target, made_on)
       )""",
    # One row per training run: how much data it had and how it scored on the past.
    """create table if not exists model_runs (
         id bigint generated always as identity primary key,
         ran_at float8 not null,
         ran_on date not null,
         trained_days integer not null,
         first_day date,
         last_day date,
         backtest_days integer not null default 0,
         backtest_accuracy float8,
         live_days integer not null default 0,
         live_accuracy float8,
         stage text not null,
         note text not null default ''
       )""",
    # Costs that come every month (rent), used only for the month outlook.
    """create table if not exists recurring (
         id bigint generated always as identity primary key,
         name text not null,
         amount integer not null check (amount > 0),
         day_of_month integer not null default 1 check (day_of_month between 1 and 28),
         active boolean not null default true,
         created_at float8 not null
       )""",
    # Loans carried over from before a fresh start. Only the admin page reads this; the app never sees it.
    """create table if not exists legacy_debts (
         id text primary key,
         who text not null,
         amount integer not null check (amount > 0),
         original integer not null,
         loan_date date not null,
         note text not null default '',
         created_by text not null,
         created_at float8 not null,
         carried_on date not null
       )""",
    # The books are never erased: no deleting, and only the "void" fields may ever change.
    """create or replace function entries_no_delete() returns trigger language plpgsql as $$
       begin raise exception 'Entries are never deleted. Void them instead.'; end $$""",
    "drop trigger if exists entries_block_delete on entries",
    "create trigger entries_block_delete before delete on entries for each row execute function entries_no_delete()",
    """create or replace function entries_only_void() returns trigger language plpgsql as $$
       begin
         if new.id <> old.id or new.type <> old.type or new.date <> old.date or new.who <> old.who
            or new.amount <> old.amount or new.note <> old.note or new.created_by <> old.created_by
            or new.created_at <> old.created_at or (old.voided and not new.voided) then
           raise exception 'Entries cannot be edited. Void and re-enter instead.';
         end if;
         return new;
       end $$""",
    "drop trigger if exists entries_block_edit on entries",
    "create trigger entries_block_edit before update on entries for each row execute function entries_only_void()",
]
