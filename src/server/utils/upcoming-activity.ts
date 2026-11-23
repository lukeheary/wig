import { eventTimeZone } from "../../lib/utils";

type ActivityEvent = {
  startAt: Date | string;
  endAt?: Date | string | null;
  timeZone?: string | null;
  state: string;
};

type Activity = {
  type: string;
  event?: ActivityEvent | null;
};

/** Match EventFeedItem.hasEnded: explicit end time, otherwise local midnight. */
export function isUpcomingActivityEvent(event: ActivityEvent, now = new Date()) {
  if (event.endAt) return new Date(event.endAt).getTime() > now.getTime();
  const formatter = new Intl.DateTimeFormat("en-CA", {
    timeZone: eventTimeZone(event.timeZone, event.state) ?? "America/New_York",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });
  function dateKey(value: Date) {
    const parts = formatter.formatToParts(value);
    const part = (type: string) => parts.find((part) => part.type === type)!.value;
    return `${part("year")}-${part("month")}-${part("day")}`;
  }
  return dateKey(new Date(event.startAt)) >= dateKey(now);
}

/** Both Home's preview and Activity's Upcoming list select from this feed. */
export function upcomingActivities<T extends Activity>(activities: T[], now = new Date()): T[] {
  return activities.filter((activity) => {
    if (activity.type === "friend_request_accepted" || activity.type === "partner_request_accepted") {
      return false;
    }
    return !activity.event || isUpcomingActivityEvent(activity.event, now);
  });
}

/** Home keeps its 24-hour window and three-item cap on top of Upcoming rules. */
export function recentUpcomingActivities<T extends Activity & {
  createdAt: Date | string;
  updatedAt?: Date | string | null;
}>(activities: T[], now = new Date()): T[] {
  const cutoff = now.getTime() - 24 * 60 * 60 * 1000;
  return upcomingActivities(activities, now)
    // Support-ticket activity remains exclusive to the full Activity screen.
    .filter((activity) => activity.type !== "support_ticket_created")
    .filter((activity) => new Date(activity.updatedAt ?? activity.createdAt).getTime() >= cutoff)
    .slice(0, 3);
}
