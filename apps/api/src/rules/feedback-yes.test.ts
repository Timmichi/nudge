import { describe, expect, it } from "vitest";
import { feedbackYes } from "./feedback-yes.js";

const OFFER = "I don't know that one. Want to send it as feedback?";

const QUESTION = "Can I share a promise with Noah?";
const after = (nudge: string) => [{ from: "you" as const, text: QUESTION }, { from: "nudge" as const, text: nudge }];

// Spec 010, "Answers about Nudge itself": a yes to the offer sends the question before it. Break: a yes read as a yes to
// something else Nudge asked, or a message with more to say cut down to a yes.
describe("feedbackYes, a yes to sending your question as feedback", () => {
  it.each(["yes", "Yes!", "yes please", "sure", "ok", "yeah, go ahead", "Send it.", "please do", "yes please send it", "Yes, please go ahead", "yeah sure", "yes, send it as feedback", "yes 👍"])("takes %s as a yes", (text) => {
    expect(feedbackYes(text, after(OFFER))).toBe(QUESTION);
  });

  it.each(["no", "yes, and dinner with Noah Friday", "yes but not that", "what?", "!", ""])("leaves %j to Nudge", (text) => {
    expect(feedbackYes(text, after(OFFER))).toBeNull();
  });

  it.each([
    "Want me to make a promise with Noah, or send that as feedback?",
    "Do you want to plan something with Noah? Or send that as feedback?",
    "Want to send that as feedback? You can also text Noah yourself.",
    "Do you want to plan something with Noah?",
    "Want to send it as feedback and plan dinner with Noah Friday?",
    "Want to send it as feedback, then plan dinner?",
    "Here it is as feedback. Change anything you like, then send it.",
  ])("leaves a yes to Nudge after: %s", (nudge) => {
    expect(feedbackYes("yes", after(nudge))).toBeNull();
  });

  it.each(["Do you want to send that as feedback?", "I can't tell. Would you like to send this as feedback?", "Want me to send it to the makers as feedback?", "Do you want to send the question as feedback to the makers?", "Want me to send it to the Nudge team as feedback?", "Would you like me to send it as feedback?", "Do you want to send the question as feedback so the makers can see it?", "Do you want to send it as feedback to the Nudge makers? If so, I'll send your question as it is."])("knows the offer in other words: %s", (nudge) => {
    expect(feedbackYes("yes", after(nudge))).toBe(QUESTION);
  });

  it("leaves it to Nudge when feedback was offered before, since the last message may only ask about the offer", () => {
    expect(feedbackYes("yes", [...after(OFFER), { from: "you", text: "What does that do?" }, { from: "nudge", text: "It goes to the people who make Nudge. Want to send it as feedback?" }])).toBeNull();
  });

  it("leaves it to Nudge when the earlier offer named the makers, or your last message answered a question", () => {
    expect(feedbackYes("yes", [...after("Want to send it as feedback to the makers?"), { from: "you", text: "What does that do?" }, { from: "nudge", text: OFFER }])).toBeNull();
    expect(feedbackYes("yes", [...after("Share it how?"), { from: "you", text: "so he sees it on his phone" }, { from: "nudge", text: OFFER }])).toBeNull();
  });

  it("needs Nudge's offer right before it", () => {
    expect(feedbackYes("yes", [])).toBeNull();
    expect(feedbackYes("yes", [...after(OFFER), { from: "you", text: "hm" }])).toBeNull();
  });
});
