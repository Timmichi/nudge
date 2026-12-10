import { addDays } from "./today.js";

// Recently deleted (specs/005-promises, "Deleting"; specs/003-friends, question H) keeps a promise or a friend this
// many days; the hourly job wipes it the day after (wipedOn).
export const KEPT_DAYS = 30;

// The day something deleted on `deletedOn` (your local date) is wiped: kept 30 days, gone on the 31st.
export const wipedOn = (deletedOn: string): string => addDays(deletedOn, KEPT_DAYS + 1);
