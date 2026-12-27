// Tests scripts/testflight-notes.mjs against a stand-in GitHub and a stand-in App Store Connect.
// Run: node --test scripts/test-testflight-notes.mjs
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fit, noticeOf, partsOf, run } from './testflight-notes.mjs';

const REMINDERS = 'apps/ios/Sources/Reminders/RemindersTray.swift';
const CHAT = 'apps/ios/Sources/Chat/ChatSheet.swift';
const pr = (number, title, paths, more = {}) => ({
  number, title, headRefName: 'branch', body: '', isCrossRepository: false,
  files: { nodes: paths.map((path) => ({ path })) }, ...more,
});
const notice = (words) => ({ body: `## In one sentence\n\nWords.\n\n## What you'll notice in the app\n\n${words}\n\n## Why\n\nMore.` });
const build = (version, note, processingState = 'VALID') => ({ version, note, processingState });

/**
 * Runs the script for a build of commit "new". "commits" maps "from...to" to the commits GitHub lists, oldest first:
 * "1a" and "1b" are commits of pull request 1, and "byhand" has none.
 */
async function notesFor({ version = '7.1', builds = [[build(version)]], commits = {}, prs = [], open = [], locale = 'en-US' }) {
  const asked = { compared: [], waits: 0, comparedBeforeWaiting: 0 };
  const gh = (args) => {
    if (args[0] === 'graphql') {
      const query = args.at(-1);
      if (query.includes('states: OPEN')) return [{ data: { repository: { pullRequests: { nodes: open } } } }];
      const answers = [...query.matchAll(/(c\w+): object\(oid: "(\d+)?\w*"\)/g)].map(([, name, number]) =>
        [name, { associatedPullRequests: { nodes: prs.filter((each) => each.number === Number(number)) } }]);
      return { data: { repository: Object.fromEntries(answers) } };
    }
    const [, range, page] = args[0].match(/compare\/(.+)\?per_page=100&page=(\d+)$/);
    if (page === '1') asked.compared.push(range);
    const all = commits[range] ?? [];
    const listed = all.slice((page - 1) * 100, page * 100);
    return { total_commits: all.length, commits: listed.map((sha) => ({ sha, commit: { message: `Commit ${sha}\n\nBody` } })) };
  };
  const apple = async (method, path, body) => {
    if (method !== 'GET') return void Object.assign(asked, { method, path, body });
    if (path.startsWith('/v1/apps?')) {
      return { data: ['app.staging', 'app'].map((bundleId) => ({ id: bundleId, attributes: { bundleId, primaryLocale: locale } })) };
    }
    assert.match(path, /filter\[app\]=app&sort=-uploadedDate/);
    const now = builds[Math.min(asked.waits, builds.length - 1)];
    const notes = now.filter((each) => each.note !== undefined);
    return {
      data: now.map(({ version, note, processingState }) => ({
        id: `build-${version}`, attributes: { version, processingState },
        relationships: { betaBuildLocalizations: { data: note === undefined ? [] : [{ id: `note-${version}` }] } },
      })),
      included: notes.map(({ version, note }) => (
        { type: 'betaBuildLocalizations', id: `note-${version}`, attributes: { locale: 'en-US', whatsNew: note } })),
    };
  };
  asked.note = await run({
    bundleId: 'app', version, sha: 'new', repo: 'o/r', firstSince: 'first', runUrl: 'https://run', gh, apple,
    wait: async () => {
      if (asked.waits++ === 0) asked.comparedBeforeWaiting = asked.compared.length;
    },
    summary: (text) => void (asked.summary = text),
  });
  return asked;
}

// Break: a change filed under the wrong heading, such as server work listed as something to look for in the app.
test('each change goes under what its pull request says you would notice', async () => {
  const { note } = await notesFor({
    commits: { 'first...new': ['1a', '1b', '2', '3', '4', '5', 'byhand'] },
    prs: [
      pr(1, 'Oldest', [REMINDERS], notice('- Reminders: a long tray\n  scrolls.')),
      pr(2, 'Two', [REMINDERS], notice('Nothing (server only).')),
      pr(3, 'Three', [CHAT], notice('Nothing moves when a friend joins.')),
      pr(4, 'Four', [CHAT], notice('<!-- One plain line. -->')),
      pr(5, 'Five', ['apps/api/src/rules/day.test.ts', 'docs/copy.md', 'apps/ios/UITests/ChatTests.swift']),
    ],
  });
  assert.equal(note, [
    "What you'll notice\n- Nothing moves when a friend joins. (#3)\n- Reminders: a long tray scrolls. (#1)",
    'Other changes\n- Four (#4)', 'Behind the scenes\n- Commit byhand\n- Five (#5)\n- Two (#2)',
    'Full list: https://run\nVersion: new',
  ].join('\n\n'));
});

// Break: Reminders looks finished while a Reminders fix is still open, or a stranger's pull request gets into the note.
test('work still in progress shows for the parts this build changes, and no others', async () => {
  const { note, summary } = await notesFor({
    commits: { 'first...new': ['1', '2'], 'new...main': ['6'] },
    prs: [pr(1, 'Tray', [REMINDERS]), pr(2, 'Repeats: change a repeating promise', [CHAT]), pr(6, 'Reminders: merged since', [REMINDERS])],
    open: [
      pr(12, 'Reminders: from a fork', [REMINDERS], { isCrossRepository: true }), pr(11, 'Chat: other part', [CHAT]),
      pr(10, 'Reminders: the spec', ['specs/012-reminders/spec.md']), pr(9, 'Reminders: nine', [REMINDERS]),
      pr(8, 'Eight', [REMINDERS]), pr(7, 'Seven', [REMINDERS]),
      pr(5, 'Repeating: the card', [CHAT]), pr(4, 'Promises: the pencil', [CHAT]),
    ],
  });
  const top = 'Still in progress, not in this build\n\nReminders\n- Reminders: merged since (#6, in the next build)\n' +
    '- Reminders: nine (#9)\n- Eight (#8)\n';
  const repeats = 'Promises\n- Promises: the pencil (#4)\n\nRepeats\n- Repeating: the card (#5)';
  assert.ok(note.includes(`${top}- and 1 more\n\n${repeats}\n\nFull list`), note);
  assert.ok(summary.includes(`${top}- Seven (#7)\n\n${repeats}\n\nVersion`), summary);
});

// Break: changes go missing when an upload was skipped, left without a note, or rejected by Apple, even later on.
test('the list starts at the last note on a build that reached TestFlight', async () => {
  const older = [
    build('6.2'), build('6.1', 'Version: 6666666', 'PROCESSING'), build('5.1', 'Version: 5555555', 'INVALID'),
    build('4.1', 'x\nVersion: abc1234'),
  ];
  const { compared } = await notesFor({ builds: [[build('8.1', 'Version: 8888888'), build('7.1'), ...older]] });
  assert.deepEqual(compared, ['abc1234...new', 'new...main']);
  assert.deepEqual((await notesFor({})).compared, ['first...new', 'new...main']);
});

// Break: attempt 10 of an upload is read as attempt 1, so the list starts at the wrong build.
test('attempt 10 of an upload comes after attempts 2 and 9', async () => {
  const tried = [build('123.10', 'Version: aaaaaaa'), build('123.9', 'Version: 9999999'), build('123.2', 'Version: 2222222')];
  assert.equal((await notesFor({ version: '123.10', builds: [tried] })).compared[0], '9999999...new');
  assert.equal((await notesFor({ version: '123.2', builds: [tried] })).compared[0], 'first...new');
});

// Break: Apple refuses a second note in the same language, or gets one for the wrong build.
test('a build with a note has it replaced; one without gets a new one in the app\'s language', async () => {
  const again = await notesFor({ builds: [[build('7.1', 'Old words')]] });
  assert.deepEqual([again.method, again.path], ['PATCH', '/v1/betaBuildLocalizations/note-7.1']);
  assert.equal(again.body.data.attributes.whatsNew, again.note);
  assert.match(again.note, /^No new changes/);
  const first = await notesFor({ builds: [[build('7.1')]], locale: 'fr-FR' });
  assert.deepEqual([first.method, first.path, first.body.data.attributes.locale], ['POST', '/v1/betaBuildLocalizations', 'fr-FR']);
  assert.equal(first.body.data.relationships.build.data.id, 'build-7.1');
});

// Break: the note is lost because Apple takes a few minutes to list a build, or the job waits for ever.
test('it waits for the build to show up, and stops after 20 minutes', async () => {
  assert.equal((await notesFor({ builds: [[], [build('6.1')], [build('7.1')]] })).waits, 2);
  await assert.rejects(notesFor({ builds: [[]] }), /Build 7\.1 of app didn't show up/);
});

// Break: Promote's step stops at 15 minutes, because the lookups start only once Apple has listed the build. Or the
// list repeats a build whose note arrived during the wait.
test('it reads the changes while Apple lists the build, and again if the note before it arrives', async () => {
  const before = build('6.1', 'Version: 6666666');
  const { compared, comparedBeforeWaiting } = await notesFor({ builds: [[build('6.1')], [build('7.1'), before]] });
  assert.equal(comparedBeforeWaiting, 2);
  assert.deepEqual(compared, ['first...new', 'new...main', '6666666...new']);
});

// Break: a big release (Promote's first covers weeks) loses commits past GitHub's first page, or is too long to show.
test('a big release counts every change and still fits', async () => {
  const many = Array.from({ length: 230 }, (_, i) => pr(i + 1, `${'Réminder words '.repeat(12)}${i + 1}`, [REMINDERS, CHAT]));
  const { note, summary } = await notesFor({ commits: { 'first...new': many.map((each) => `${each.number}`) }, prs: many, open: many });
  assert.ok(Buffer.byteLength(note) <= 1800, note);
  assert.match(note, /- Réminder .*… \(#230\)\n[\s\S]*- and 22\d more\n[\s\S]*\nVersion: new$/);
  assert.equal(summary.match(/^- /gm).length, 460);
});

// Break: Apple refuses the whole note for one character it doesn't take.
test('characters Apple refuses come out', () => {
  const { body } = notice('Streak 🔥: <b>e\u{301}</b> \x60now\x60 👩‍👧 ❤️ 👍🏽 🇺🇸 ★ +80');
  const note = fit({ changes: [{ number: 1, title: 'x', headRefName: '', body, paths: [] }], later: [], footer: 'End' });
  assert.equal(note, "What you'll notice\n- Streak : b>é/b> now +80 (#1)\n\nEnd");
});

// Break: a pull request lands in the wrong part, so unfinished work hides. Titles and files are from real ones.
test('a pull request belongs to the parts its title opens with, else the one it mentions most', () => {
  const part = (title, headRefName, ...paths) => partsOf({ title, headRefName, paths }).join();
  assert.equal(part('Repeating promises: the card', 'repeat-card', CHAT), 'Promises,Repeats');
  assert.equal(part('Today: the reminders tray never covers Undo', 'reminder-tray-limit', REMINDERS), 'Today');
  assert.equal(part('Keep the cursor in sight as you type', 'notes-cursor', 'apps/ios/Sources/Notes/NoteField.swift'), 'Notes');
  assert.equal(part('Hide phone numbers in names', 'mask-names', 'apps/api/src/modules/ai/tell.ts'), 'Chat');
  assert.equal(part('CI: a second mirror', 'ci-postgres', '.github/workflows/ci.yml'), '');
  assert.equal(noticeOf('## Why\n\nNo such section.'), null);
});
