const easternHour = new Intl.DateTimeFormat("en-US", {
  timeZone: "America/New_York",
  hour: "numeric",
  hourCycle: "h23",
});

// Vercel cron expressions use UTC. Both seasonal UTC offsets are scheduled;
// only the matching Eastern hour performs a scrape, keeping 4 AM / 4 PM all year.
export function isScraperRunHour(now = new Date(Date.now())) {
  const hour = Number(easternHour.format(now));
  return hour === 4 || hour === 16;
}
