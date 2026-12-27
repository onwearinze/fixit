import { buildStreakReminderContent } from "../_shared/streak-reminder-content.ts";

const base = {
  main_claim_pending: false,
  power_action_pending: false,
  main_streak_enabled: true,
  power_streak_enabled: true,
  main_current_streak: 0,
  main_last_activity_date: null,
  power_current_streak: 0,
  power_last_activity_date: null,
};

Deno.test("no reminder is generated when both requirements are complete", () => {
  const result = buildStreakReminderContent(base, "2026-12-27");
  if (result !== null) throw new Error("Expected no reminder");
});

Deno.test("Main-only reminder accurately says to preserve a consecutive streak", () => {
  const result = buildStreakReminderContent({
    ...base, main_claim_pending: true, main_current_streak: 12, main_last_activity_date: "2026-12-26",
  }, "2026-12-27");
  if (!result || result.mainMode !== "continue" || !result.body.includes("12-day Main Streak")) {
    throw new Error("Expected a continuation reminder for the 12-day Main Streak");
  }
});

Deno.test("Main-only reminder describes a new streak after a missed day", () => {
  const result = buildStreakReminderContent({
    ...base, main_claim_pending: true, main_current_streak: 0, main_last_activity_date: "2026-12-25",
  }, "2026-12-27");
  if (!result || result.mainMode !== "start" || !result.body.includes("start a new Main Streak")) {
    throw new Error("Expected a restart message after a missed WAT day");
  }
});

Deno.test("Power-only reminder requests one qualifying civic action", () => {
  const result = buildStreakReminderContent({
    ...base, power_action_pending: true, power_current_streak: 8, power_last_activity_date: "2026-12-26",
  }, "2026-12-27");
  if (!result || result.powerMode !== "continue" || !result.body.includes("qualifying civic action")) {
    throw new Error("Expected a Power Streak action reminder");
  }
});

Deno.test("combined reminder identifies both outstanding requirements", () => {
  const result = buildStreakReminderContent({
    ...base, main_claim_pending: true, power_action_pending: true,
    main_current_streak: 5, main_last_activity_date: "2026-12-26",
    power_current_streak: 3, power_last_activity_date: "2026-12-26",
  }, "2026-12-27");
  if (!result || result.mainMode !== "continue" || result.powerMode !== "continue"
      || !result.body.includes("five daily points") || !result.body.includes("qualifying civic action")) {
    throw new Error("Expected both outstanding requirements in one reminder");
  }
});

Deno.test("Power Streak is not mentioned when its feature is disabled", () => {
  const result = buildStreakReminderContent({
    ...base, main_claim_pending: true, power_action_pending: true, power_streak_enabled: false,
  }, "2026-12-27");
  if (!result || result.powerPending || result.body.includes("Power Streak")) {
    throw new Error("Disabled Power Streak must not appear in reminder content");
  }
});

Deno.test("daily points reminder does not claim a Main Streak exists when disabled", () => {
  const result = buildStreakReminderContent({
    ...base, main_claim_pending: true, main_streak_enabled: false,
  }, "2026-12-27");
  if (!result || result.mainMode !== "not_applicable" || !result.body.includes("daily FixIt points")
      || result.body.includes("Main Streak")) {
    throw new Error("Disabled Main Streak must retain the daily-points reminder without claiming a streak");
  }
});
