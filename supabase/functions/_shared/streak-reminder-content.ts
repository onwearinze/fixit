export type StreakReminderCandidate = {
  main_claim_pending: boolean;
  power_action_pending: boolean;
  main_streak_enabled: boolean;
  power_streak_enabled: boolean;
  main_current_streak: number;
  main_last_activity_date: string | null;
  power_current_streak: number;
  power_last_activity_date: string | null;
};

export type StreakReminderContent = {
  title: string;
  body: string;
  mainPending: boolean;
  powerPending: boolean;
  mainMode: "continue" | "start" | "not_applicable";
  powerMode: "continue" | "start" | "not_applicable";
};

function previousDate(date: string): string {
  const value = new Date(`${date}T00:00:00.000Z`);
  value.setUTCDate(value.getUTCDate() - 1);
  return value.toISOString().slice(0, 10);
}

function streakMode(
  enabled: boolean,
  current: number,
  lastActivity: string | null,
  today: string,
): "continue" | "start" | "not_applicable" {
  if (!enabled) return "not_applicable";
  return current > 0 && lastActivity === previousDate(today) ? "continue" : "start";
}

/** Build one truthful 8 pm WAT reminder from server-derived outstanding requirements. */
export function buildStreakReminderContent(
  candidate: StreakReminderCandidate,
  today: string,
): StreakReminderContent | null {
  const mainPending = candidate.main_claim_pending;
  const powerPending = candidate.power_action_pending && candidate.power_streak_enabled;
  if (!mainPending && !powerPending) return null;

  const mainMode = mainPending
    ? streakMode(candidate.main_streak_enabled, candidate.main_current_streak, candidate.main_last_activity_date, today)
    : "not_applicable";
  const powerMode = powerPending
    ? streakMode(candidate.power_streak_enabled, candidate.power_current_streak, candidate.power_last_activity_date, today)
    : "not_applicable";

  const parts: string[] = [];
  if (mainPending) {
    if (mainMode === "continue") {
      parts.push(`Claim your five daily points before midnight WAT to continue your ${candidate.main_current_streak}-day Main Streak.`);
    } else if (mainMode === "start") {
      parts.push("Claim your five daily points before midnight WAT to start a new Main Streak.");
    } else {
      parts.push("Claim your five daily FixIt points before midnight WAT.");
    }
  }
  if (powerPending) {
    if (powerMode === "continue") {
      parts.push(`Complete at least one qualifying civic action before midnight WAT to continue your ${candidate.power_current_streak}-day Power Streak.`);
    } else {
      parts.push("Complete at least one qualifying civic action before midnight WAT to start a new Power Streak.");
    }
  }

  const title = mainPending && powerPending
    ? (mainMode === "not_applicable" ? "Your Daily Points and Power Streak Need Attention" : "Both FixIt Streaks Need Your Attention")
    : mainPending
      ? (mainMode === "not_applicable" ? "Your 5 Daily FixIt Points Are Waiting" : "Your Main Streak Needs Attention")
      : "Your Power Streak Needs Attention";

  return {
    title,
    body: parts.join(" "),
    mainPending,
    powerPending,
    mainMode,
    powerMode,
  };
}
