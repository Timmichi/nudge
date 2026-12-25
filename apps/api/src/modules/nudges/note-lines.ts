// The note lines that could be a nudge tonight (specs/015-notes, "Nudges from notes, overnight"), per friend: lines
// tagged to them dated `day` (a week on its first day; never a month), and undated lines first written in the 3 days
// before it, so an undated one waits at most 3 nights. Never a lasting fact, a line marked "Nudge won't use this" or in
// a marked note, a Me line, a line on a page in Recently deleted, a line with crisis words, or one whose key was ever
// made; nothing when a promise or reminder with that friend sits within a day of the event (not a repeating reminder: a
// daily one is always that near). At most 10 a friend: dated first, then the newest.
import { soundsLikeCrisis } from "../../rules/crisis.js";
import type { DateSpan, LineDate } from "../../rules/line-dates.js";
import { noteKey } from "../../rules/nudges.js";
import type { Db } from "../ai/calls.js";

export interface NoteCandidate {
  key: string;
  friendId: string;
  lineId: string;
  text: string;
  writtenOn: string;
  // Its date that is `day`, or null for an undated line.
  on: LineDate | null;
}

const MOST_A_FRIEND = 10;
// An undated line is looked at on the 3 nights after the day it was written, then dropped.
const UNDATED_NIGHTS = 3;

interface Row {
  friend_id: string;
  line_id: string;
  text: string;
  written_on: string;
  starts_on: string | null;
  ends_on: string | null;
  span: DateSpan | null;
  state: string | null;
}

// $1 the user, $2 tonight's day, $3 the undated nights. A line's event is its date, or tonight's day when undated.
const CANDIDATES = `
  select t.friend_id::text, l.id::text as line_id, l.text, l.written_on::text,
         d.starts_on::text, d.ends_on::text, d.span, d.state
  from note_lines l
  join notes n on n.id = l.note_id and n.user_id = l.user_id and n.deleted_at is null and not n.wont_use
  join note_tags t on t.line_id = l.id and t.user_id = l.user_id and t.state in ('you', 'auto')
  join friends f on f.id = t.friend_id and f.user_id = l.user_id and f.deleted_at is null
  left join lateral (
    select x.starts_on, x.ends_on, x.span, x.state from note_line_dates x
    where x.line_id = l.id and x.user_id = l.user_id and x.state <> 'removed' and x.span <> 'month' and x.starts_on = $2::date
    order by x.place limit 1) d on true
  cross join lateral (select coalesce(d.starts_on, $2::date) as event_on) e
  where l.user_id = $1
    and l.known is null
    and l.about_me is distinct from 'you' and l.about_me is distinct from 'auto'
    and (d.starts_on is not null or (
      l.written_on between $2::date - $3::int and $2::date - 1
      and not exists (select 1 from note_line_dates x where x.line_id = l.id and x.user_id = l.user_id and x.state <> 'removed')))
    and not exists (select 1 from bubble_members m where m.user_id = $1
                    and m.nudge_key = 'note:' || t.friend_id || ':' || l.id || ':' || coalesce(d.starts_on::text, 'undated'))
    and not exists (select 1 from bubble_members p join bubbles b on b.id = p.bubble_id
                    where p.user_id = $1 and p.friend_id = t.friend_id and b.kind = 'promise' and b.deleted_at is null
                      and p.state <> 'cancelled' and b.day between e.event_on - 1 and e.event_on + 1)
    and not exists (select 1 from reminders r where r.user_id = $1 and r.friend_id = t.friend_id and r.deleted_at is null
                      and r.regular_id is null
                      and coalesce(r.happens_on, r.day) between e.event_on - 1 and e.event_on + 1)
  order by f.created_at, f.id, (d.starts_on is null), l.written_on desc, n.created_at desc, l.position desc`;

export async function noteCandidates(db: Db, userId: string, day: string): Promise<NoteCandidate[]> {
  const rows = (await db.query<Row>(CANDIDATES, [userId, day, UNDATED_NIGHTS])).rows;
  const count = new Map<string, number>();
  return rows.flatMap((row): NoteCandidate[] => {
    const taken = count.get(row.friend_id) ?? 0;
    if (taken >= MOST_A_FRIEND || soundsLikeCrisis(row.text)) return [];
    count.set(row.friend_id, taken + 1);
    const on =
      row.starts_on === null || row.span === null
        ? null
        : { startsOn: row.starts_on, endsOn: row.ends_on, span: row.span, sure: row.state !== "guessed" };
    return [
      {
        key: noteKey(row.friend_id, row.line_id, on?.startsOn ?? null),
        friendId: row.friend_id,
        lineId: row.line_id,
        text: row.text,
        writtenOn: row.written_on,
        on,
      },
    ];
  });
}
