import { describe, expect, it } from "vitest";
import { canonicalTimeZone } from "../src/modules/me/time-zone.js";

// Which time zone names an account can have (spec F1, decision 2; plan "API"). Expected answers come from the
// IANA names and Node's own spelling of them, which is what gets stored.
describe("canonicalTimeZone", () => {
  it.each([
    ["Europe/Paris", "Europe/Paris"],
    ["America/Los_Angeles", "America/Los_Angeles"],
    // Some iPhones still send the old name for India; Node writes both spellings this way.
    ["Asia/Calcutta", "Asia/Calcutta"],
    ["Asia/Kolkata", "Asia/Calcutta"],
    ["UTC", "UTC"],
    ["america/los_angeles", "America/Los_Angeles"],
  ])("keeps %s as %s", (name, stored) => {
    expect(canonicalTimeZone(name)).toBe(stored);
  });

  it.each([["Mars/Olympus_Mons"], ["+05:30"], ["-08:00"], ["Etc/GMT+5"], ["Etc/GMT-14"], [""], ["Europe/"]])("refuses %j", (name) => {
    expect(canonicalTimeZone(name)).toBeNull();
  });
});
