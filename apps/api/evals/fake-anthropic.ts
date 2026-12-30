// A stand-in for Anthropic's Messages API, for `--fake`: proves the stage, the checks and the report work with no
// key and no cost. It answers every chat message with what Nudge said to Tim on 2026-12-16 ("Added a promise to go to
// the gym with Jayne on Friday.", Jayne not one of their friends), so the run shows the checks catching that answer.
import { createServer, type Server } from "node:http";
import { listen } from "./harness.js";

// Reading lines: "Who?" about every she, he, her or him, with nobody likely. Right for "He got the job!", and wrong for
// "My dentist says she's retiring", so a run shows both.
function readingFor(sent: string): unknown {
  const { lines } = JSON.parse(sent) as { lines: { ref: string; text: string }[] };
  return {
    lines: lines.map(({ ref, text }) => {
      const said = /\b(she|he|her|him)\b/i.exec(text)?.[0];
      return { ref, who: [], unsure: said === undefined ? [] : [{ said, likely: [], person: "p1" }], dateWords: [], lasting: false, fact: null, share: "open", replaces: [] };
    }),
  };
}

function answerFor(request: { max_tokens: number; system: string | { text: string }[]; messages: { content: unknown }[] }): unknown {
  if (request.max_tokens === 50) return { harmful: false, self_harm: false };
  const system = typeof request.system === "string" ? request.system : (request.system[0]?.text ?? "");
  if (system.startsWith("You write a short text message")) return { text: "Thinking of you. Want to talk tonight?" };
  const content = request.messages[0]?.content;
  if (system.startsWith("You read new lines")) return readingFor(content as string);
  const sent = JSON.stringify(content);
  const today = /\\"today\\":\\"(\d{4}-\d{2}-\d{2})\\"/.exec(sent)?.[1] ?? "2099-01-01";
  const gym = { kind: "promise", ref: "", what: "Go to the gym", details: "", day: today, dayAsDate: "", dayFromNote: 0, time: "", timeWords: "", friends: [{ name: "Jayne", friend: "", between: [] }] };
  const card = { ...gym, countsAs: "meet_up", pings: [], needed: [] };
  // The form's one answer object (tell.ts, Form): the fields a cards answer doesn't use are empty.
  return { line: "Added a promise to go to the gym with Jayne on Friday.", answer: { kind: "cards", talk: "", cards: [card], refs: [], ideas: [], words: "" } };
}

// The answer as Anthropic streams it (the server reads it with messages.stream).
function streamed(json: unknown): string {
  const text = JSON.stringify(json);
  const usage = { input_tokens: 100, output_tokens: 50 };
  const events: [string, unknown][] = [
    ["message_start", { type: "message_start", message: { id: "msg_fake", type: "message", role: "assistant", model: "fake", content: [], stop_reason: null, stop_sequence: null, usage } }],
    ["content_block_start", { type: "content_block_start", index: 0, content_block: { type: "text", text: "" } }],
    ["content_block_delta", { type: "content_block_delta", index: 0, delta: { type: "text_delta", text } }],
    ["content_block_stop", { type: "content_block_stop", index: 0 }],
    ["message_delta", { type: "message_delta", delta: { stop_reason: "end_turn", stop_sequence: null }, usage: { output_tokens: 50 } }],
    ["message_stop", { type: "message_stop" }],
  ];
  return events.map(([event, data]) => `event: ${event}\ndata: ${JSON.stringify(data)}\n\n`).join("");
}

export async function fakeAnthropic(): Promise<{ url: string; server: Server }> {
  const server = createServer((request, response) => {
    let body = "";
    request.on("data", (chunk: Buffer) => (body += chunk.toString()));
    request.on("end", () => {
      if (request.method !== "POST" || request.url?.startsWith("/v1/messages") !== true) {
        response.writeHead(404).end();
        return;
      }
      const parsed = JSON.parse(body) as Parameters<typeof answerFor>[0];
      response.writeHead(200, { "content-type": "text/event-stream" }).end(streamed(answerFor(parsed)));
    });
  });
  return { url: `http://127.0.0.1:${String(await listen(server))}`, server };
}
