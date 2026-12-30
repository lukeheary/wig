import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { isScraperRunHour } from "../utils/scraper-schedule";

test("each configured scraper runs twice at its Eastern stagger in winter, summer, and on DST changes", async () => {
  const config = JSON.parse(
    await readFile(new URL("../../../vercel.json", import.meta.url), "utf8")
  );
  const jobs: Array<{ path: string; schedule: string }> = config.crons.filter(
    (job: { path: string }) => job.path.startsWith("/api/cron/run-scrapers/")
  );
  const offsets = {
    dice: 0,
    posh: 10,
    ticketmaster: 20,
    eventbrite: 30,
    ra: 40,
  };
  assert.deepEqual(
    jobs.map((job) => job.path.split("/").at(-1)),
    Object.keys(offsets)
  );
  const localTime = new Intl.DateTimeFormat("en-US", {
    timeZone: "America/New_York",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  });

  for (const job of jobs) {
    const source = job.path.split("/").at(-1) as keyof typeof offsets;
    const [minute, hours, day, month, weekday] = job.schedule.split(" ");
    assert.equal(Number(minute), offsets[source]);
    assert.deepEqual([day, month, weekday], ["*", "*", "*"]);
    for (const date of [
      "2027-01-15",
      "2027-07-15",
      "2027-03-14",
      "2027-11-07",
    ]) {
      const scheduled = hours
        .split(",")
        .map(
          (hour) =>
            new Date(
              `${date}T${hour.padStart(2, "0")}:${minute.padStart(2, "0")}:00Z`
            )
        );
      const runs = scheduled
        .filter(isScraperRunHour)
        .map((now) => localTime.format(now));
      assert.deepEqual(
        runs,
        [`04:${minute.padStart(2, "0")}`, `16:${minute.padStart(2, "0")}`],
        `${source} on ${date}`
      );
    }
  }
});

test("the alternate seasonal UTC slot is skipped instead of scraping three or five o'clock", () => {
  for (const date of [
    "2027-01-15T08:00:00Z",
    "2027-01-15T20:00:00Z",
    "2027-07-15T09:00:00Z",
    "2027-07-15T21:00:00Z",
  ])
    assert.equal(isScraperRunHour(new Date(date)), false, date);
});
