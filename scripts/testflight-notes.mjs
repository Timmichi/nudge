#!/usr/bin/env node
// Fills in TestFlight's "What to Test" for the build just uploaded: what changed since the last build that reached
// TestFlight, and what is still in progress in the same parts of the app (specs/001-skeleton/plan.md, "TestFlight").
// Each note's last line names its commit, and the next build's note starts from there. The job's summary page gets
// the complete list.
// Usage (in a job, after the upload): node scripts/testflight-notes.mjs <bundle id> <build number> <commit>
//   ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8  the App Store Connect API key (App Manager)
//   GH_TOKEN                               reads this repo's commits and pull requests
//   FIRST_SINCE                            the commit to start from while no build has a note yet
import { execFileSync } from 'node:child_process';
import { createPrivateKey, sign } from 'node:crypto';
import { appendFileSync } from 'node:fs';
import { setTimeout as sleep } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

// The parts of the app, and how a title, branch or file path mentions each.
const PARTS = [
  ['Reminders', /remind/i],
  ['Chat', /chat|modules\/(ai|agent)\//i],
  ['Notes', /note/i],
  ['Promises', /promise/i],
  ['Friends', /friend/i],
  ['Streak and stars', /streak|stars/i],
  ['Nudges', /nudges/i],
  ['Today', /today/i],
  ['Coming up', /coming.?up/i],
  ['Repeats', /repeat/i],
  ['Settings', /settings/i],
];

const partsIn = (text) => PARTS.filter(([, words]) => words.test(text)).map(([name]) => name);

/** The parts a title opens with ("Repeating promises: …" has two), or else the one its title, branch and files name most. */
export function partsOf(pr) {
  const named = partsIn(pr.title.match(/^[^:]+(?=:)/)?.[0] ?? '');
  if (named.length > 0) return named;
  const mentions = [pr.title, pr.headRefName, ...pr.paths];
  const counts = PARTS.map(([name, words]) => [name, mentions.filter((text) => words.test(text)).length]);
  const [name, most] = counts.reduce((best, next) => (next[1] > best[1] ? next : best));
  return most > 0 ? [name] : [];
}

/** False for a change to tests, docs or tools only: nobody using Nudge gets anything from it. */
const changesApp = (pr) =>
  pr.paths.some((path) => /^apps\//.test(path) && !/\/(Tests|UITests|test|evals)\/|\.test\.ts$/.test(path));

/** The pull request's "What you'll notice in the app" line, or null if it has none. */
export function noticeOf(body) {
  const section = body.split(/^## /m).find((text) => /^What you.ll notice/i.test(text));
  if (!section) return null;
  const words = section.replace(/^.*/, '').replace(/<!--[\s\S]*?-->/g, '').replace(/^\s*[-*] /gm, '');
  return words.replace(/\s+/g, ' ').trim() || null;
}

// "Nothing", "None yet" and "Nothing (server only)", but not "Nothing moves when a friend joins".
const isNothing = (notice) => /^(nothing|none|n\/a)( yet)?\b(?! \w)/i.test(notice);

/** Apple refuses a note with emoji, symbols like "★", "<" or loose accents, so they come out. */
const plain = (text) =>
  text.normalize('NFC').replace(/[\p{Extended_Pictographic}\p{Emoji_Modifier}\p{Regional_Indicator}\p{So}\p{M}\p{Cf}<`]/gu, '').replace(/\s+/g, ' ').trim();

const shorten = (text, width) => (text.length <= width ? text : text.slice(0, width).replace(/\s+\S*$/, '') + '…');

const COMPLETE = { inBuild: Infinity, waiting: Infinity, width: Infinity };

/** The note, with at most size.inBuild changes in a list and size.waiting unfinished ones for each part. */
export function compose({ changes, later, footer }, size) {
  const list = (items, limit) => {
    const lines = items.slice(0, limit).map((item) => {
      const number = item.number ? ` (#${item.number}${item.merged ? ', in the next build' : ''})` : '';
      return `- ${shorten(plain(item.text), size.width)}${number}`;
    });
    const rest = items.length - lines.length;
    if (rest > 0) lines.push(lines.length > 0 ? `- and ${rest} more` : `- ${rest} not listed here`);
    return lines;
  };
  const section = (title, items) => (items.length > 0 ? [[title, ...list(items, size.inBuild)].join('\n')] : []);

  const noticed = [];
  const other = [];
  const behind = [];
  for (const pr of changes) {
    const notice = noticeOf(pr.body);
    if (notice && !isNothing(notice)) noticed.push({ ...pr, text: notice });
    else (notice || !changesApp(pr) ? behind : other).push({ ...pr, text: pr.title });
  }
  // Every part a title names counts here: "Repeats: change a repeating reminder" leaves Reminders unfinished too.
  const touched = new Set(changes.filter(changesApp).flatMap((pr) => [...partsOf(pr), ...partsIn(pr.title)]));
  const inProgress = later.filter(changesApp)
    .map((pr) => ({ ...pr, text: pr.title, part: partsOf(pr).find((name) => touched.has(name)) }));
  const unfinished = PARTS.flatMap(([name]) => {
    const items = inProgress.filter((pr) => pr.part === name);
    return items.length > 0 ? [[name, ...list(items, size.waiting)].join('\n')] : [];
  });
  return [
    ...(changes.length > 0 ? [] : ['No new changes: an earlier version again, or the same one rebuilt.']),
    ...section("What you'll notice", noticed),
    ...section('Other changes', other),
    ...section('Behind the scenes', behind),
    ...(unfinished.length > 0 ? ['Still in progress, not in this build', ...unfinished] : []),
    footer,
  ].join('\n\n');
}

/** The longest note under 1,800 bytes. Apple allows 4,000, but a developer reported long ones not showing. */
export function fit(parts) {
  const sizes = [[8, 3], [5, 3], [3, 2], [2, 1], [1, 1], [1, 0], [0, 0]];
  const notes = sizes.map(([inBuild, waiting]) => compose(parts, { inBuild, waiting, width: 140 }));
  return notes.find((note) => Buffer.byteLength(note) <= 1800) ?? notes.at(-1);
}

const FIELDS = 'number title headRefName body isCrossRepository files(first: 100) { nodes { path } }';
const readPr = ({ files, ...pr }) => ({ ...pr, paths: files.nodes.map((file) => file.path) });
const repository = (repo) => `repository(owner: "${repo.split('/')[0]}", name: "${repo.split('/')[1]}")`;

/** What changed from one commit to another, newest first: each commit's pull request once, or the bare commit. */
function changesBetween(gh, repo, from, to) {
  const commits = [];
  for (let page = 1, total = 1; commits.length < total; page++) {
    const answer = gh([`repos/${repo}/compare/${from}...${to}?per_page=100&page=${page}`]);
    total = answer.total_commits;
    if (total > 0 && answer.commits.length === 0) throw new Error(`GitHub listed ${commits.length} of ${total} commits.`);
    commits.push(...answer.commits);
  }
  commits.reverse();
  const changes = new Map();
  for (let at = 0; at < commits.length; at += 25) {
    const batch = commits.slice(at, at + 25);
    const asks = batch.map(({ sha }) =>
      `c${sha}: object(oid: "${sha}") { ... on Commit { associatedPullRequests(first: 1) { nodes { ${FIELDS} } } } }`);
    const answer = gh(['graphql', '-f', `query={ ${repository(repo)} { ${asks.join(' ')} } }`]).data.repository;
    for (const { sha, commit } of batch) {
      const [pr] = answer[`c${sha}`].associatedPullRequests.nodes;
      const bare = { title: commit.message.split('\n')[0], headRefName: '', body: '', paths: [] };
      changes.set(pr?.number ?? sha, pr ? readPr(pr) : bare);
    }
  }
  return [...changes.values()];
}

/** Open pull requests, newest first. Not a fork's: this repo is public, and anyone could put words in the note. */
function openPrs(gh, repo) {
  const query = `query($endCursor: String) { ${repository(repo)} {
    pullRequests(states: OPEN, first: 50, after: $endCursor, orderBy: {field: CREATED_AT, direction: DESC}) {
      pageInfo { hasNextPage endCursor } nodes { ${FIELDS} } } } }`;
  const pages = gh(['graphql', '--paginate', '--slurp', '-f', `query=${query}`]);
  const prs = pages.flatMap((page) => page.data.repository.pullRequests.nodes);
  return prs.filter((pr) => !pr.isCrossRepository).map(readPr);
}

/** The app's 50 newest builds at Apple, newest first, each with its notes. */
async function readBuilds(apple, app) {
  const { data, included = [] } = await apple('GET', `/v1/builds?filter[app]=${app.id}&sort=-uploadedDate&limit=50` +
    '&include=betaBuildLocalizations&limit[betaBuildLocalizations]=50');
  return data.map(({ id, attributes, relationships }) => ({
    id,
    ...attributes,
    notes: (relationships.betaBuildLocalizations.data ?? [])
      .map((ref) => included.find((each) => each.type === 'betaBuildLocalizations' && each.id === ref.id)),
  }));
}

/** The commit the last note before this version names. Versions are "<run>.<attempt>", so 123.10 comes after 123.9. A
 *  build counts once Apple accepts it: a rejected one never reaches a phone, so what it changed is still new. */
const lastNoted = (builds, version) => builds
  .filter((build) => build.version.localeCompare(version, 'en', { numeric: true }) < 0 && build.processingState === 'VALID')
  .flatMap((build) => build.notes)
  .map((note) => note.attributes.whatsNew?.match(/^Version: ([0-9a-f]{7,40})$/m)?.[1])
  .find(Boolean);

/** Writes the build's note at Apple and returns it. */
export async function run({ bundleId, version, sha, repo, firstSince, runUrl, gh, apple, wait, summary }) {
  const apps = await apple('GET', `/v1/apps?filter[bundleId]=${bundleId}`);
  const app = apps.data.find((each) => each.attributes.bundleId === bundleId);
  if (!app) throw new Error(`App Store Connect has no app ${bundleId}.`);
  const locale = app.attributes.primaryLocale;

  // Apple took 10 minutes to list the first build, so GitHub's slow lists are read first, not after that wait.
  let builds = await readBuilds(apple, app);
  const since = lastNoted(builds, version) ?? firstSince;
  let changes = changesBetween(gh, repo, since, sha);
  const merged = changesBetween(gh, repo, sha, 'main').map((pr) => ({ ...pr, merged: true }));
  const later = [...merged, ...openPrs(gh, repo)];

  const find = () => builds.find((each) => each.version === version);
  for (let tried = 1; !find(); tried++) {
    if (tried === 40) throw new Error(`Build ${version} of ${bundleId} didn't show up in App Store Connect.`);
    await wait(30_000);
    builds = await readBuilds(apple, app);
  }
  // The build before this one may have got its note, or Apple's yes, during the wait.
  const newest = lastNoted(builds, version) ?? firstSince;
  if (newest !== since) changes = changesBetween(gh, repo, newest, sha);

  const footer = `Version: ${sha.slice(0, 9)}`;
  summary(compose({ changes, later, footer }, COMPLETE));
  const whatsNew = fit({ changes, later, footer: `Full list: ${runUrl}\n${footer}` });
  const type = 'betaBuildLocalizations';
  const build = find();
  const note = build.notes.find((each) => each.attributes.locale === locale);
  if (note) {
    const { id } = note;
    await apple('PATCH', `/v1/${type}/${id}`, { data: { type, id, attributes: { whatsNew } } });
  } else {
    const relationships = { build: { data: { type: 'builds', id: build.id } } };
    await apple('POST', `/v1/${type}`, { data: { type, attributes: { locale, whatsNew }, relationships } });
  }
  return whatsNew;
}

/** A new pass for each request: Apple lets one last 20 minutes at most, and the wait for a build can be longer. */
function appleToken({ ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 }) {
  const now = Math.floor(Date.now() / 1000);
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const claims = { iss: ASC_ISSUER_ID, iat: now, exp: now + 300, aud: 'appstoreconnect-v1' };
  const words = `${encode({ alg: 'ES256', kid: ASC_KEY_ID, typ: 'JWT' })}.${encode(claims)}`;
  const key = { key: createPrivateKey(ASC_KEY_P8), dsaEncoding: 'ieee-p1363' };
  return `${words}.${sign('sha256', Buffer.from(words), key).toString('base64url')}`;
}

/** One request to Apple, tried three times: a passing network fault shouldn't cost the build its note. */
async function askApple(method, path, body) {
  for (let tried = 1; ; tried++) {
    try {
      const answer = await fetch(`https://api.appstoreconnect.apple.com${path}`, {
        method,
        headers: { authorization: `Bearer ${appleToken(process.env)}`, 'content-type': 'application/json' },
        body: body && JSON.stringify(body),
        signal: AbortSignal.timeout(30_000),
      });
      if (!answer.ok) throw new Error(`Apple answered ${answer.status} to ${method} ${path}: ${await answer.text()}`);
      return await answer.json();
    } catch (error) {
      if (tried === 3) throw error;
      await sleep(10_000);
    }
  }
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [bundleId, version, sha] = process.argv.slice(2);
  const { env } = process;
  for (const name of ['ASC_KEY_ID', 'ASC_ISSUER_ID', 'ASC_KEY_P8', 'FIRST_SINCE']) {
    if (!env[name]) throw new Error(`${name} isn't set.`);
  }
  const note = await run({
    bundleId, version, sha, repo: env.GITHUB_REPOSITORY, firstSince: env.FIRST_SINCE,
    runUrl: `${env.GITHUB_SERVER_URL}/${env.GITHUB_REPOSITORY}/actions/runs/${env.GITHUB_RUN_ID}`,
    gh: (args) => JSON.parse(execFileSync('gh', ['api', ...args], { encoding: 'utf8', maxBuffer: 2 ** 28 })),
    apple: askApple,
    wait: sleep,
    summary: (text) => appendFileSync(env.GITHUB_STEP_SUMMARY, `${text}\n`),
  });
  console.log(note);
}
