// The chat's answer as the AI writes it (tell.ts, Form): one object with every field, and the fields its kind doesn't
// use left empty. `answer` gives the kind and the fields that kind uses.
export const formAnswer = (answer: { kind: string } & Record<string, unknown>) => ({
  answer: { talk: "", cards: [], refs: [], ideas: [], words: "", ...answer },
});
