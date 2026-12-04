// The time zone name to store, as Node writes it: "asia/kolkata" becomes "Asia/Calcutta", "utc" becomes "UTC".
// null for a name that doesn't exist, and for a fixed offset like "+05:30": an offset can't follow daylight saving,
// so a day would end at the wrong hour for half the year (spec F1, decision 2).
export function canonicalTimeZone(name: string): string | null {
  let resolved: string;
  try {
    resolved = new Intl.DateTimeFormat("en-US", { timeZone: name }).resolvedOptions().timeZone;
  } catch {
    return null;
  }
  return /^[+-]/.test(resolved) ? null : resolved;
}
