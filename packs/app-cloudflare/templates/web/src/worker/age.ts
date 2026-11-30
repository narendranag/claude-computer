// An example of a pure function with an injected clock, and of how to test one (test/age.test.ts). Replace it with
// the app's own logic; keep the habit of taking the clock as a parameter.

/** "just now", "5 minutes ago", "3 hours ago", "2 days ago". The clock is a parameter, so a test hands in the time it needs. */
export function ageLabel(createdAt: Date, now: () => Date = () => new Date()): string {
  const minutes = Math.floor((now().getTime() - createdAt.getTime()) / 60_000);
  if (Number.isNaN(minutes)) return "";
  if (minutes < 1) return "just now"; // under a minute, and a clock a little behind the server's
  if (minutes < 60) return `${minutes} ${minutes === 1 ? "minute" : "minutes"} ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours} ${hours === 1 ? "hour" : "hours"} ago`;
  const days = Math.floor(hours / 24);
  return `${days} ${days === 1 ? "day" : "days"} ago`;
}
