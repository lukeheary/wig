import { not, sql } from "drizzle-orm";
import { events } from "../db/schema";

export function eventSearchTimeCondition(value: string | null, now: Date, fallbackTimeZone: string) {
  if (value === "all") return undefined;
  const timeZone = sql`coalesce(nullif(${events.timeZone}, ''), ${fallbackTimeZone})`;
  // Stored timestamps are UTC without a timezone. Events without an end time
  // stay upcoming through their local calendar day, matching the iOS event model.
  const upcoming = sql`(
    (${events.endAt} is not null and ${events.endAt} > ${now.toISOString()}::timestamp)
    or (${events.endAt} is null and
      ((${events.startAt} at time zone 'UTC') at time zone ${timeZone})::date >=
      (${now.toISOString()}::timestamptz at time zone ${timeZone})::date)
  )`;
  return value === "past" ? not(upcoming) : upcoming;
}
