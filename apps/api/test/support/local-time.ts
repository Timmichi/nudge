// For the rules' time zone properties (src/rules/*.test.ts).

// The moment the local clock reads 3 AM on a date in a time zone. The offset is read twice, the second time at the first
// answer, so a daylight-saving change between midnight UTC and 3 AM local doesn't throw it off by an hour.
export function localThreeAM(zone: string, date: string): number {
  const target = Date.parse(`${date}T03:00:00Z`);
  const offsetAt = (moment: number): number => {
    const parts = new Intl.DateTimeFormat("en-CA", {
      timeZone: zone,
      hourCycle: "h23",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
    }).formatToParts(new Date(moment));
    const part = (type: string): string => parts.find((p) => p.type === type)?.value ?? "00";
    return Date.parse(`${part("year")}-${part("month")}-${part("day")}T${part("hour")}:${part("minute")}:00Z`) - moment;
  };
  const first = target - offsetAt(target);
  return target - offsetAt(first);
}
