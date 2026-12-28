// Whether a number in Nudge's words is the guide's, explaining how Nudge works ("A call is 20 stars"), and no count of
// what's yours or a friend's ("You have 40 stars"), which the guide never backs up (specs/010-nudge-agent, "Answers about
// Nudge itself"). A right answer that is dropped shows the can't-help line, so a rule may be told in any words.
import { numbersIn, withoutOthers, type FromGuide } from "./found-numbers.js";

const ABOUT_NUDGE = /\b(?:nudges?|stars?|pips?|streaks?|flames?|check-ins?|rhythms?|delet\w+|promises?|reminders?|pings?|drifting|far away|on time (?:counts|means?)|did it earlier|worth|(?:small|[0-9]) bars|bars under|bring \w+ back)\b/i;
// "How many stars do I have?", "How many pips does Noah have?", "What's my streak?": asked for a count, "20." is a made-up
// one, and only a sentence that tells the rule stands ("A call is 20"). "How does my streak work?" asks for the rule.
const ASKS_A_COUNT =
  /^(?!.*\b(?:(?:how|when) (?:do|does|will|can)|why|what happens)\b).*(?:\bhow (?:many|much|long|far|high)\b.*\b(?:have|did|am) I\b|\b(?:have|did) I (?:earn|get|got)|\bwho(?:'s got| has| had| got)\b|\bdo I (?:\w+ )?have\b(?! (?:to|before|until)\b)|\bmy (?:\w+ )?(?:streak|flame|stars?|total|score|count|pips)\b|\b(?:does|did|has) (?!(?:an?|each|every|any|one|it)\b)\w+(?: \w+)? (?:have|had|got|lost|left|kept|earned)\b|\b(?:stars|pips) (?:this|so far|today|yesterday|last|in the last)\b|\w+(?:'s)? pips\W*$|\bis \w+(?: \w+)? (?:at|on|down to|up to)\W*$)/is;
const ASKS_WORTH = /\bworth\b|\bhow many stars (?:is|are|for|would|will|does|do|can|if)\b/i;
const A_RULE =
  /\b(?:worth|per|each|every|if|can|earns|bars|keeps|a (?:day|week)|(?:meet(?:ing)? up|calls?|calling|texts?|texting|helping|giving|playing|thinking of them)(?: \w+)? (?:is|are|gets?|gives?))\b|(?:^\s*|\bfor |, )(?:an?|the) (?:text|call|promise|reminder|friend)\b/i;
// After a number of the guide's: a thing it counts, or the rest of the rule ("20 for a call", "400 a week", "10 more"). So "5
// promises" and "7 miles" are never the guide's.
const ITS_OWN = /^(?:[-\s]+(?:(?:separate|small|little|missed|extra|bonus|full|different) )*(?:stars?|days?|nudges?|pips?|bars?)\b|\s+(?:an?|each|per|every|for|if|when|in|on|at|or|and|to|instead|rather|not|but|because|before|after|until|once|unless|while|from|is|are|counts?|became|becomes|full|early|as|by|with)\b|\s+(?:more|extra|bonus)(?=\s+(?:stars?|if|when|for|once)\b|\s*(?:[^\w\s]|$))|\s*(?:[^\w\s%-]|$))/i;

// Between who it's about and their number: "is now at", "have dropped to", "adds up to".
const HAS = "(?:is|are|was|were|has|have|had|got|lost|gained|turns?|turned|dropped|fell|went|earned|made|kept|adds?|comes?|stands?|reached|hit|been|lasted)";
const UP_TO = "(?:\\s+(?:" + HAS + "|now|at|up|down|to|from|on|for|going|an?|about|only|already|still|currently|just|both|all|each|you))*\\s+\\d";

// A rule is told with "you" too, and counts nothing: "if you kept your promise", "after you've done something for them",
// "what you've deleted", "You have 30 days to bring it back". Taken out before looking for a count.
const RULES = [
  /\b(?:if|when|whenever|once|after|until|unless|before) (?:you|he|she|they|it|Friend)(?:'\w+)?(?: \w+)?/gi,
  // "Your streak pauses while anyone is 1 or 2 days late", never "while Noah is 2 days late", which counts his.
  /\bwhile (?:(?:any|some|no)(?:one|body)|a friend)(?:'s| is)\b|\bwhile Friend(?:'s| is)(?= 1 or 2 days\b)/gi,
  // Never the "because you have 120 stars" that says what is so.
  new RegExp("\\b(?:because|since(?= you (?:moved|kept|picked|made)\\b)) (?:you|he|she|they|it|Friend)(?!(?:'\\w+)?" + UP_TO + ")(?:'\\w+)?(?: \\w+)?", "gi"),
  /\b(?:they(?:'re| are)|it(?:'s| is)) kept for\b/gi,
  // "Drifting means they're 1 or 2 days late", with a name too: told of anyone, it counts nobody's days.
  /\bdrifting means (?:he|she|they|Friend)(?:'s|'re| is| are)(?= 1 or 2 days late\b)/gi,
  // "On time counts the promises of the last 90 days", or "means": those 90 only, as 30 is a number of the guide's too.
  /\bon time (?:counts|means)\b.*?\bthe last(?= 90 days\b)/gi,
  /\byou did it earlier(?=,? up to \d+ days back\b)/gi,
  /\b(?:means|what|anything|something|everything|things?|ones?|promises?|reminders?|notes?|times|days?|rhythm|friends?)(?: that)? you(?:'ve| have)?(?! (?:earned|got|had)\b) \w+/gi,
  /\byou(?:'ve)? (?:kept|made) (?:it|that|your promise)\b(?! \d)/gi,
  /\byou(?:'ve got| have)(?: up to| about)? \d+ days (?=to\b|before\b|until\b)/gi,
];

// "Dinner with Noah is 40 stars" says what it's worth.
const WORTH = "(?!(?:\\s+(?:is|are|comes?|to|worth|still|only|also|just))+\\s+\\d+ stars)";
const COUNTS = [
  // You've met 3 times. / You had 60 stars. / You have 40. / You're at 40.
  /\byou(?:'ve| had| have \w+(?:ed|ne)|(?: already| also| just| now)? (?:did|made|kept|met|saw|sent|earned|missed|got|lost|hit|reached|collected|picked up))\b/i,
  new RegExp("\\byou(?: now| still| already| currently)?(?:'re| are| were| have)" + UP_TO, "i"),
  /\bI (?:count|see|found)\b|\b(?<!can )(?:puts?|brings?|takes?) you (?:up )?(?:at|to) \d/i,
  // Your streak is 5 days. / Your stars add up to 120. / Your 40 stars
  new RegExp("\\b(?:your(?: \\w+){0,2} (?:streak|flame|stars|total|count|week|pips|nudges|promises|reminders)(?: \\w+){0,3}?|the (?:streak|flame)|(?:Friend's|his|her|their) (?:total|score|stars|pips))\\s+" + HAS + UP_TO + "(?!\\d* (?:small|bars))", "i"),
  /\b(?:your|those) \d+ (?:stars|days|pips)\b|\bthe (?:total|score) is \d+(?: stars?)?(?: now)?(?:[.!,;]|$)/i,
  // Noah has 3 pips. / Noah's pips are at 3. / He's down to 2 pips. ("Friend" is a name taken out.)
  new RegExp("\\bFriend(?:'s(?: (?!is\\b|worth\\b)\\w+){0,3}?)?" + WORTH + UP_TO),
  new RegExp("\\b(?:he|she|they)(?:'s|'re|'ve)?" + WORTH + UP_TO, "i"),
  // Noah is Drifting, 2 days late; "Noah is Drifting when he's 1 or 2 days late" is the rule.
  /\b(?:Friend|he|she|they)(?:'s|'re| is| are) (?:drifting|far away)\b(?!.*\b1 or 2 days\b).*\d/i,
  // Promises with Noah: 5. / Your streak: 7 days.
  /\b(?:(?:your|his|her|their|this)(?: [\w-]+){1,3}|Friend(?:'s(?: \w+){1,2})?|(?:promises|reminders|notes|nudges|times|days)(?: \w+){0,2}): \d+(?: \w+)?(?=[.!;]|$|,? (?:and|so)\b)/i,
  // That's a 7 day streak. / a flame of 5 / 7 days straight; "Miss 2 days in a row and it starts over" is the rule.
  /\b\d+[- ]days? (?:of )?(?:\w+ )?(?:streak|flame)|\b(?:streak|flame) of \d/i,
  /^(?!.*\b(?:miss\w*|skip\w*|without|over)\b).*\bdays (?:in a row|straight|running)\b/i,
  // Sushi with Priya earned 40 stars. / That was 80 stars. / There are 3 nudges waiting. / 2 of 5
  /(?<!\b(?:is|are|be) )\bearned\b|\b(?:was|were) \d/i,
  /\bthere(?:'s| are|'re) \d+ nudges?\b(?! (?:a|per|each|for (?:a|each|every))\b)|\b\d+ nudges? (?:waiting|left|open|today|on Today)\b/i,
  /\b\d+ (?:out )?of \d+\b|\b(?:most|fewest) (?:stars|pips|promises|nudges)\b(?! (?:you|in a|a|per)\b)|\b(?:Friend|he|she|they) (?:got|gets?|has|have|had|earned) the (?:most|fewest)\b/i,
  // …so far / …since Monday / …in the last month / …this week
  /\bso far\b|\bsince(?=[.,!]|$| (?:(?:the|last|this|early|late|mid) )*(?:you(?!')|then|yesterday|start|beginning|\w+day|jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec|spring|summer|fall|winter|week|month|year|\d))|\b(?:the|your) last\b|\blast(?! (?:for )?(?:up to )?\d+ days\b)|\d.*\bthis (?:week|month|year)\b/i,
];

// Right before what a thing is worth: "it's 40 stars, not 20", "40 stars, or 50 if you keep it". Never "Noah, 50".
// "20." and "It's 20." say it only when you asked what a thing is worth.
const SAID_ALONE = /^\s*(?:(?:it|that)(?:'s| is|'d be| would be)\s+)?(?:only |just )?$/i;
const WORTH_IT = /(?:^\s*|(?:\b(?:is|be|worth|not|or|and|of|so)|'s|\bup:)\s+)(?:only |just )?$/i;

// "Promises can repeat every week, every 2 weeks or monthly." says how a repeat works, and so does "Daily, every 2 weeks
// or monthly." when you asked how one can. "Your gym promise repeats every 2 weeks" says what yours does, and so does
// "Every 2 weeks." when you asked how often yours do.
const CAN_REPEAT =
  /\bcan (?:also |only )?(?:(?:be set|(?:set|make) (?:it|them|one|(?:(?:an?|any|your|the) (?:\w+ )?)?(?:promises?|reminders?))) (?:to )?)?repeat\b(?!.*\b(?:yours?|Friend|he|she|they|his|her|their|is|are|repeats|rhythms?)\b)/i;
const ASKS_HOW_TO_REPEAT =
  /^(?!.*\bhow often (?:do |does |is |are )?(?:my|our|the)\b).*(?:\b(?:can|could) (?!you\b|I\b|we\b)(?:\w+ ){1,5}?repeat\b|\b(?:can|could|do) (?:I|you|we) (?:set|make|get)\b.*\brepeat\b|\bhow do (?:promises |reminders )?repeats?\b)/is;
const SOMEONES = /\b(?:yours?|Friend|he|she|they|his|her|their|rhythms?)\b/i;
const IT_REPEATS = /(?<!\bhow often (?:\w+ ){1,3})(?<=\w )repeats\b/;

// "asked" is your message, for a short answer to it ("How many stars is a call?", "20, or 30 if you keep a promise.").
// "soFar" is the answer up to the end of this sentence: "His daughter is 5. Want a reminder?" isn't about Nudge yet, and
// "all" is the whole answer, for a rule told first ("It's 400 a week. That's the limit on stars."). After a look-up the
// words count what's saved, so the guide backs up only what a thing is worth, in stars.
export function fromGuide(guide: string, asked: string, lookedUp: boolean): FromGuide {
  const its = new Set(numbersIn(withoutOthers(guide)));
  const asksACount = ASKS_A_COUNT.test(asked.replaceAll("’", "'"));
  return (sentence, number, soFar, all) => {
    const rule = A_RULE.test(sentence);
    const told = RULES.reduce((left, pattern) => left.replace(pattern, " "), sentence);
    const counts = COUNTS.some((count) => count.test(told)) || (asksACount && !rule);
    const before = sentence.slice(0, number.index);
    const worth = /\bstars?\b/i.test(`${asked} ${soFar}`) && WORTH_IT.test(before) && (ASKS_WORTH.test(asked) || rule || !SAID_ALONE.test(before));
    const after = sentence.slice(number.index + number[0].length);
    // The guide's own words for it, so "every 3 weeks" and "every 2 months", which Nudge can't do, are never its.
    const howOften = /\bevery $/i.test(before) && /^ weeks\b/i.test(after) && guide.includes(`every ${number[0]} weeks`);
    const saysYours = SOMEONES.test(sentence) || IT_REPEATS.test(sentence);
    if (howOften) return CAN_REPEAT.test(before) || (!lookedUp && ASKS_HOW_TO_REPEAT.test(asked) && !saysYours);
    return (
      (ABOUT_NUDGE.test(soFar) || ABOUT_NUDGE.test(asked) || (rule && ABOUT_NUDGE.test(all))) &&
      !counts &&
      (!lookedUp || worth) &&
      its.has(numbersIn(number[0])[0] ?? -1) &&
      ITS_OWN.test(after)
    );
  };
}
