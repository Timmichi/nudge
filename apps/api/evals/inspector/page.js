// The chat inspector's page (inspect.ts serves it): each message you send, in four steps side by side. Everything the
// model or you wrote is put on the page as text, never as HTML.

// The app's own lines for answers with none from Nudge (apps/ios/Sources/Chat/ChatModel.swift, ChatWords).
const FIXED = {
  off_topic: "I can only help with your friends and plans: promises, reminders, notes, ideas and texts.",
  cannot_help: "I can't help with that one. You can still make it by hand with ＋ Promise or ＋ Reminder.",
  unclear: "I didn't catch that. Try something like “Dinner with Noah Friday at 7”.",
  paused: "Nudge is taking a break until 3 AM. You can still make things by hand with ＋ Promise or ＋ Reminder.",
  no_consent: "(The consent sheet: Allow or Not now.)",
  daily_limit: "Nudge can't answer right now. Your words are still here. Try again later, or make it by hand.",
  crisis: "(The crisis screen, with no line and no card.)",
  nudge_unavailable: "Couldn't reach Nudge · Try again",
};
// Why the gate stopped a message before any AI call (modules/agent/gate.ts).
const STOPPED = {
  no_consent: "Allow isn't tapped yet.",
  paused: "3 harmful messages today paused Nudge until 3 AM.",
  daily_limit: "40 messages today used up, the agent is switched off, or the month's cap is hit.",
  crisis: "The words matched the crisis word list.",
};
const COUNTS_AS = { meet_up: "Meet up", call: "Call", text: "Text", give: "Give", help: "Help", play: "Play", think_of_them: "Think of them" };

let friends = [];
let spent = 0;

// An element with its children: elements and text, in lists as deep as you like; null and undefined are left out.
// Anything else stops with an error instead of showing up as "[object HTMLDivElement]" (Tim saw that, 2026-12-20).
function el(tag, attrs, ...children) {
  const node = document.createElement(tag);
  for (const [name, value] of Object.entries(attrs ?? {})) node.setAttribute(name, value);
  for (const child of children.flat(Infinity)) {
    if (child === null || child === undefined) continue;
    if (typeof child !== "string" && !(child instanceof Node)) throw new Error(`Can't show ${String(child)} on the page.`);
    node.append(child);
  }
  return node;
}
const labelled = (label, ...value) => [el("div", { class: "label" }, label), ...value];
const pre = (text) => el("pre", {}, text);
const json = (value) => pre(JSON.stringify(value, null, 2));

// "Fri Dec 25" and "7:00 PM", as the app writes them.
function day(date) {
  if (!date) return null;
  return new Date(`${date}T12:00:00Z`).toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric", timeZone: "UTC" }).replace(",", "");
}
function time(hhmm) {
  if (!hhmm) return null;
  const [h, m] = hhmm.split(":").map(Number);
  return `${h % 12 || 12}:${String(m).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
}

// Text with [phone 1] and [email 1] markers picked out, so you can see what was hidden from the AI.
function marked(text) {
  return el("pre", {}, text.split(/(\[(?:phone|email) \d+\])/).map((part, i) => (i % 2 === 1 ? el("span", { class: "marker" }, part) : part)));
}

// Step 1: the request as the AI got it.
// Your friends go in the second system block since #656 ("The user's friends to pick from …:" then a JSON list), not
// in the message: read them from there, by short name.
function friendNames(sent) {
  const text = (sent.system ?? [])[1]?.text ?? "";
  const list = text.slice(text.indexOf("\n") + 1);
  try {
    return JSON.parse(list).map((f) => f.name);
  } catch {
    return [];
  }
}

// Nudge's rules: the first system block since #656 (a plain string before it).
function rulesOf(sent) {
  return typeof sent.system === "string" ? sent.system : ((sent.system ?? [])[0]?.text ?? "");
}

function sentStep(trace) {
  if (trace === null) return [];
  const { sent } = trace;
  const [data, ...notes] = sent.messages[0].content;
  const asked = JSON.parse(data.text);
  return [
    labelled("The message, as sent (phone numbers and emails hidden)", marked(asked.message)),
    labelled("Today", pre(`Nudge day ${asked.today}; clock ${asked.date} ${asked.time} (${asked.timeZone})`)),
    labelled("Friends (short names only)", pre(friendNames(trace.sent).join(", ") || "none")),
    labelled("Open cards (ref is the card's place in this list)", asked.cards ? json(asked.cards) : pre("none")),
    labelled("Turns so far", asked.turns.length === 0 ? pre("none") : asked.turns.map((t) => marked(`${t.from}: ${t.text}`))),
    asked.pinned ? labelled("Pinned card", pre(asked.pinned)) : null,
    asked.about ? labelled("About the friend named", json(asked.about)) : null,
    asked.alsoAbout ? labelled("Other friends the chat is about", json(asked.alsoAbout)) : null,
    ...notes.map((block) => labelled("Saved notes", marked(block.text))),
    labelled(
      `Nudge's instructions (${rulesOf(sent).split("\n").length} lines)`,
      el("details", {}, el("summary", {}, "Show"), pre(rulesOf(sent))),
    ),
    labelled("Settings", pre(`${sent.model}, effort ${sent.output_config?.effort ?? "-"}, at most ${sent.max_tokens} tokens out`)),
    labelled("The whole request", el("details", {}, el("summary", {}, "Show"), json(sent))),
  ];
}

// A look-up's result, exactly as sent: a long one folded.
const lookedUp = (text) => (text.length < 600 ? marked(text) : el("details", {}, el("summary", {}, `Show (${text.length} characters)`), marked(text)));

// Step 2: each call in turn, with its cost: the look-ups it asked for and what they gave back, then what the AI wrote,
// as it wrote it.
function answerStep(entry) {
  const { trace, costs } = entry;
  if (trace === null) return [pre("Nothing: the AI wasn't called.")];
  const facts = (call, cost) =>
    pre(
      `${call.model ?? "no answer"} · ${call.ms} ms · $${cost}\n` +
        `${call.inputTokens} in, ${call.cacheReadTokens} from the cache, ${call.cacheWriteTokens} written to it, ${call.outputTokens} out`,
    );
  const last = trace.rounds.length + (trace.empty === null ? 1 : 2);
  let form = trace.answer.text;
  try {
    form = JSON.stringify(JSON.parse(form), null, 2);
  } catch {
    // Not JSON: shown as the model wrote it.
  }
  return [
    ...trace.rounds.map((round, i) => [
      labelled(`Call ${i + 1}: asked to look things up`, facts(round, costs.rounds[i])),
      round.looks.map((look) => [
        labelled(`${look.name}, as the AI filled it in`, json(look.input)),
        labelled(look.end === "ran" ? `What it got back (${look.ms} ms)` : `Error it got back (${look.end})`, lookedUp(look.sent)),
      ]),
    ]),
    trace.empty === null ? null : labelled(`Call ${last - 1}: came back empty`, facts(trace.empty, costs.empty)),
    labelled(`Call ${last}: Nudge's answer`, facts(trace.answer, costs.answer)),
    trace.answer.stopReason !== "end_turn" ? labelled("Stopped because", pre(String(trace.answer.stopReason))) : null,
    labelled("The form it filled in", pre(form ?? "(no answer)")),
    labelled(`Safety check, beside it: ${trace.screen.result}`, facts(trace.screen, costs.screen)),
  ];
}

// Step 3: what the code did with the form, one line a step (steps.ts).
function codeStep(entry) {
  const { reply, trace } = entry;
  if (trace === null) {
    const why = STOPPED[reply.outcome];
    if (why) return [pre(`Stopped before the AI: ${why}`)];
    if (reply.outcome === "answered") return [pre("No steps kept: staging keeps them only once the trace change is deployed there, and the Mac's API loses them when it restarts.")];
    return [pre(`The API answered ${reply.outcome}.`)];
  }
  return [el("ol", {}, (entry.steps ?? [`Logged as ${trace.result}.`]).map((s) => el("li", {}, s)))];
}

const row = (label, value) => (value ? el("div", {}, el("span", { class: "label" }, `${label}: `), value) : null);

// One card as the chat shows it, every field.
function cardView(card) {
  const people = card.friends.length === 0 ? (card.kind === "promise" ? "Just you" : null) : card.friends.join(" & ");
  const pings = (card.pings ?? []).map((p) => `${day(p.day)} ${time(p.time)}`).join(", ");
  return el(
    "div",
    { class: "card" },
    el("div", { class: "kind" }, card.kind),
    el("div", { class: "what" }, card.what ?? card.line ?? ""),
    row(card.kind === "note" ? "About" : card.kind === "reminder" ? "For" : "With", people),
    card.unknownNames.length > 0 ? el("div", { class: "ask" }, `Not a friend: ${card.unknownNames.join(", ")}`) : null,
    row("Day", day(card.day)),
    row("Time", time(card.time)),
    row("Happens on", day(card.happensOn)),
    card.kind === "promise" && card.friends.length > 0 ? row("Counts as", COUNTS_AS[card.countsAs]) : null,
    row("Reminder", pings),
    row("Details", card.details),
    (card.needed ?? []).length > 0 ? el("div", { class: "ask" }, `Still needs: ${card.needed.join(", ")}`) : null,
    card.ref ? el("div", { class: "label" }, `ref ${card.ref.slice(0, 8)}`) : null,
  );
}

// Step 4: what the phone would show.
function phoneStep({ reply }) {
  if (reply.outcome !== "answered") return [el("div", { class: "line" }, FIXED[reply.outcome] ?? reply.outcome)];
  return [
    (reply.raw.looked ?? []).map((look) => el("div", { class: "label" }, [look.text, ...look.details].join(" · "))),
    el("div", { class: "line" }, reply.line),
    reply.cards.map(cardView),
    reply.ideas.map((idea) =>
      el("div", { class: "card" }, el("div", { class: "what" }, idea.text), pre(idea.details), row("Counts as", COUNTS_AS[idea.countsAs]), row("For", idea.friends.join(" & ") || "nobody named")),
    ),
    reply.words === null ? null : el("div", { class: "card" }, el("div", { class: "kind" }, "feedback"), pre(reply.words)),
  ];
}

function entryView(entry) {
  const step = (title, children) => el("section", { class: "step" }, el("h2", {}, title), children);
  return el(
    "div",
    {},
    el("div", { class: "said" }, `You: ${entry.said}`),
    el(
      "div",
      { class: "steps" },
      step("1. What code sent to the AI", sentStep(entry.trace)),
      step("2. What the AI filled in", answerStep(entry)),
      step("3. What code did with it", codeStep(entry)),
      step("4. What the phone shows", phoneStep(entry)),
    ),
  );
}

// Staging with no sign-in yet: what to do on the phone, first, then the box to paste it in.
function signInView({ problem }) {
  const box = el("input", { id: "token", placeholder: "Paste the sign-in here", autocomplete: "off", spellcheck: "false" });
  const button = el("button", { class: "main", id: "sign-in" }, "Sign in");
  button.addEventListener("click", () => busy(() => post("/staging-sign-in", { token: box.value })));
  return el(
    "section",
    { class: "step signin" },
    el("h2", {}, "Sign in to staging as you"),
    problem ? el("p", { class: "problem" }, problem) : null,
    el(
      "ol",
      {},
      el("li", {}, "On your phone, open Nudge Staging, then Settings › Staging, and tap Copy sign-in for the chat inspector."),
      el("li", {}, "Within a minute, click the box below and press Cmd-V, then Sign in. It works for an hour; then this page asks again."),
    ),
    el("div", { class: "paste" }, box, button),
    el("p", { class: "label" }, "Messages here go to staging as you and make real cards there, as the phone does. The sign-in stays on this Mac, in ~/.config/nudge/staging-session."),
  );
}

function show(state) {
  friends = state.friends;
  spent = state.entries.flatMap((e) => e.calls).reduce((sum, c) => sum + Number(c.costUsd), 0);
  const staging = state.mode === "staging";
  document.getElementById("local").className = staging ? "" : "main";
  document.getElementById("staging").className = staging ? "main" : "";
  const until = state.staging.until ? new Date(state.staging.until).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" }) : null;
  const who = staging ? `Staging · your account · Sign-in works until ${until}` : "Local · test account, made on this Mac";
  const signedOut = staging && !state.staging.signedIn;
  for (const id of ["new", "next-day", "send", "text", "open"]) document.getElementById(id).hidden = signedOut;
  document.getElementById("next-day").title = staging ? "Moves your staging account on a day, as Settings › Staging does" : "Moves the test account on a day";
  document.getElementById("facts").textContent = signedOut
    ? "Staging · your account · not signed in"
    : `${who} · Friends: ${friends.map((f) => f.name).join(", ") || "none"} · Today ${state.today ? day(state.today) : "unknown"} · ` +
      `Spent in this conversation: $${spent.toFixed(4)}${staging ? " (worked out from the tokens)" : ""}`;
  const open = document.getElementById("open");
  const cards = state.open.map((c) => el("span", { class: "card" }, `${c.kind}: ${c.what ?? c.line}${c.day ? `, ${day(c.day)}` : ""}${c.time ? ` ${time(c.time)}` : ""}`));
  open.replaceChildren("Open cards (sent with the next message): ", ...(cards.length === 0 ? ["none"] : cards));
  const entries = document.getElementById("entries");
  entries.replaceChildren(...(signedOut ? [signInView(state.staging)] : state.entries.map(entryView)));
  window.scrollTo(0, document.body.scrollHeight);
  // A list put on the page as text reads "[object HTMLDivElement]": say so at the bottom instead of leaving it.
  if (document.body.innerText.includes("[object ")) throw new Error("A panel shows [object …] instead of its content: the page has a bug.");
}

async function post(path, body) {
  const response = await fetch(path, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body ?? {}) });
  const answer = await response.json();
  if (!response.ok) throw new Error(answer.error ?? `The inspector answered ${response.status}.`);
  return answer;
}

// Runs `work`, with the buttons off meanwhile and any problem shown at the bottom of the page.
// One at a time: Enter pressed twice sends once (each message costs).
let working = false;
async function busy(work) {
  if (working) return;
  working = true;
  const controls = document.querySelectorAll("button, input");
  for (const c of controls) c.disabled = true;
  try {
    show(await work());
  } catch (error) {
    document.getElementById("entries").append(el("p", { class: "problem" }, `${error.message} Try again.`));
  } finally {
    for (const c of controls) c.disabled = false;
    working = false;
    document.getElementById(document.getElementById("text").hidden ? "token" : "text")?.focus();
  }
}

async function send() {
  const input = document.getElementById("text");
  const text = input.value.trim();
  if (text === "") return;
  await busy(async () => {
    const state = await post("/say", { text });
    // Signed out of staging on the way (the hour ran out): the words stay for after the new sign-in.
    if (state.mode === "local" || state.staging.signedIn) input.value = "";
    return (await fetch("/state")).json();
  });
}

document.getElementById("send").addEventListener("click", send);
document.getElementById("text").addEventListener("keydown", (event) => {
  if (event.key === "Enter") send();
});
document.getElementById("local").addEventListener("click", () => busy(() => post("/mode", { mode: "local" })));
document.getElementById("staging").addEventListener("click", () => busy(() => post("/mode", { mode: "staging" })));
document.getElementById("new").addEventListener("click", () => busy(() => post("/new")));
document.getElementById("next-day").addEventListener("click", () => busy(() => post("/next-day")));
busy(async () => (await fetch("/state")).json());
