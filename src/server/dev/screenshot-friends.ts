/** Fictional, response-only screenshot fixtures. Never writes users or RSVPs. */
import { RSVP_DECLINE_REASON_VALUES } from "../../lib/rsvp";

// Flip this one flag to restore all screenshot users, RSVPs, plans, and activity.
const ENABLE_SCREENSHOT_DATA = false;

// October 19, 2026 at 9:41 PM in Boston. Keep real event dates and artwork.
export function screenshotNow() {
  return screenshotFriendsEnabled()
    ? new Date("2026-10-20T01:41:00.000Z")
    : new Date();
}

export function screenshotFriendsEnabled() {
  return (
    process.env.NODE_ENV === "development" &&
    ENABLE_SCREENSHOT_DATA
  );
}

const PEOPLE = [
  ["Ethan", "Chen"],
  ["Sophie", "Rivera"],
  ["James", "Patel"],
  ["Emma", "Brooks"],
  ["Daniel", "Morgan"],
  ["Marcus", "Reed"],
  ["Olivia", "Nguyen"],
  ["Lucas", "Williams"],
  ["Isabella", "Torres"],
  ["Charlotte", "Ellis"],
];

type Payload = Record<string, any>;

function appURL() {
  return process.env.NEXT_PUBLIC_APP_URL || "http://localhost:3001";
}

export function screenshotFriends() {
  return PEOPLE.map(([firstName, lastName], index) => ({
    id: `00000000-0000-4000-8000-${String(index + 1).padStart(12, "0")}`,
    firstName,
    lastName,
    name: `${firstName} ${lastName}`,
    username: `${firstName.toLowerCase()}${lastName.toLowerCase()}`,
    avatarImageUrl: new URL(
      `/dev/screenshot-friends/${firstName.toLowerCase()}-${lastName.toLowerCase()}${firstName === "Olivia" ? "-v2" : ""}.png`,
      appURL()
    ).toString(),
    city: "Boston",
    state: "MA",
    friendStatus: "accepted",
    notificationsMuted: false,
    isCurrentUser: false,
    isFriend: true,
  }));
}

// Keep the October 18 Carly Pearce show out of screenshot RSVP fixtures.
const RSVP_EXCLUDED_EVENT_IDS = new Set(["f02a0271-296f-4315-b2ff-3f95041ba096"]);

function requestedAttendance(event: Payload) {
  if (RSVP_EXCLUDED_EVENT_IDS.has(event.id)) {
    return {
      ...event,
      userRsvpStatus: null,
      userRsvpNotGoingReason: null,
      goingCount: 0,
      friendsGoing: [],
      friendsInterested: [],
      friendsNotGoing: [],
    };
  }
  const people = screenshotFriends();
  // Stable per-event variation keeps feed cards and detail responses in sync.
  const seed = [...String(event.id)].reduce(
    (hash, char) => (Math.imul(hash, 31) + char.charCodeAt(0)) >>> 0,
    0
  );
  const offset = seed % people.length;
  // Most events have no friend activity; a small minority draw a group.
  // Derive this from the ID so Home, detail, and activity stay consistent.
  const socialBucket = seed % 100;
  let goingCount = socialBucket < 65 ? 0
    : socialBucket < 85 ? 3
    : socialBucket < 95 ? 4
    : 5 + Math.floor(seed / 100) % 2;
  let interestedCount = socialBucket < 65 ? 0 : Math.floor(seed / 1000) % 3;
  let notGoingCount = socialBucket < 65 ? 0 : Math.floor(seed / 10000) % 2;

  // Keep the reference artwork, with a mix of social and quiet cards.
  const featuredAttendance: Record<string, [number, number]> = {
    "6ca46ee1-1224-4928-b442-83f1de397969": [4, 1], // EMEI
    "b7589efe-5fe8-45d1-a3fd-9dfd406b1105": [0, 0], // Brand New
    "676a60ec-56c8-4f2e-888c-7dd5d2064727": [3, 0], // Bonobo
    "0e376936-dd17-4f51-9839-ceb9b3194ad2": [0, 2], // Mochakk
    "fc0f9fc4-3625-4853-a913-d3178e812dbe": [0, 0], // Blue Man Group
    "496805c0-d4e1-4c7a-8f07-8968507f6fc3": [2, 1], // Past Brand New
    "e9cf6d92-473c-44a3-83d3-382f5b3af2e8": [2, 0], // Past Improv
    "69648171-f57f-44aa-af76-82b4d966b67a": [0, 2], // Past Grace Enger
    "525a11a0-dfa8-424b-b09c-02edd26dab69": [2, 0], // Past Slut Ball
  };
  const featured = featuredAttendance[String(event.id)];
  if (featured) {
    [goingCount, interestedCount] = featured;
    notGoingCount = 0;
  }
  const ordered = [...people.slice(offset), ...people.slice(0, offset)];
  return {
    ...event,
    friendsGoing: ordered
      .slice(0, goingCount)
      .map((user) => ({ status: "going", user })),
    friendsInterested: ordered
      .slice(goingCount, goingCount + interestedCount)
      .map((user) => ({ status: "interested", user })),
    friendsNotGoing: ordered
      .slice(goingCount + interestedCount, goingCount + interestedCount + notGoingCount)
      .map((user) => ({ status: "not_going", user })),
    goingCount,
  };
}

// Allocate from the complete event catalog, rather than the current page, so
// week feeds, What's New, profiles, and detail requests agree on attendance.
export function assignScreenshotAttendance(catalog: Payload[]) {
  const assigned = new Map<string, Payload>();
  const usedByNight = new Map<string, Set<string>>();
  const featured = new Set([
    "6ca46ee1-1224-4928-b442-83f1de397969",
    "676a60ec-56c8-4f2e-888c-7dd5d2064727",
    "496805c0-d4e1-4c7a-8f07-8968507f6fc3",
    "e9cf6d92-473c-44a3-83d3-382f5b3af2e8",
    "525a11a0-dfa8-424b-b09c-02edd26dab69",
  ]);
  const nightFormatter = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/New_York", year: "numeric", month: "2-digit", day: "2-digit",
  });
  const unique = [...new Map(catalog.map(event => [String(event.id), event])).values()];
  unique.sort((a, b) => Number(featured.has(String(b.id))) - Number(featured.has(String(a.id))) ||
    new Date(a.startAt).getTime() - new Date(b.startAt).getTime() || String(a.id).localeCompare(String(b.id)));
  for (const event of unique) {
    const requested = requestedAttendance(event);
    // The 6 AM boundary treats after-midnight shows as the same night.
    const night = nightFormatter.format(new Date(new Date(event.startAt).getTime() - 6 * 3600000));
    const used = usedByNight.get(night) ?? new Set<string>();
    const candidates = [...requested.friendsGoing.map((rsvp: Payload) => rsvp.user), ...screenshotFriends()];
    const available = [...new Map(candidates.map(person => [person.id, person])).values()]
      .filter(person => !used.has(person.id));
    const going = available.slice(0, requested.goingCount);
    const goingIDs = new Set(going.map(person => person.id));
    going.forEach(person => used.add(person.id));
    usedByNight.set(night, used);
    assigned.set(String(event.id), {
      friendsGoing: going.map(user => ({ status: "going", user })),
      goingCount: going.length,
      friendsInterested: requested.friendsInterested.filter((rsvp: Payload) => !goingIDs.has(rsvp.user.id)),
      friendsNotGoing: requested.friendsNotGoing.filter((rsvp: Payload) => !goingIDs.has(rsvp.user.id)),
    });
  }
  return assigned;
}

async function screenshotEventDecorator() {
  const [{ db }, { events }, { and, eq }] = await Promise.all([
    import("../db"), import("../db/schema"), import("drizzle-orm"),
  ]);
  const catalog = await db.select({ id: events.id, title: events.title, startAt: events.startAt })
    .from(events).where(and(eq(events.visibility, "public"), eq(events.status, "active")));
  const assigned = assignScreenshotAttendance(catalog);
  return (event: Payload) => ({
    ...event,
    ...(assigned.get(String(event.id)) ?? {
      friendsGoing: [], friendsInterested: [], friendsNotGoing: [], goingCount: 0,
    }),
  });
}

// Match the profile's display window: tonight stays upcoming until 6 AM,
// even when a source supplies no end time. Use each event's local date.
export function screenshotProfileEventIsPast(event: Payload, now = screenshotNow()) {
  const timeZone = event.timeZone || "America/New_York";
  const formatter = new Intl.DateTimeFormat("en-US", {
    timeZone, year: "numeric", month: "numeric", day: "numeric",
    hour: "numeric", hourCycle: "h23",
  });
  function localParts(value: Date) {
    const parts = formatter.formatToParts(value);
    const part = (type: string) => Number(parts.find((p) => p.type === type)!.value);
    return { day: Date.UTC(part("year"), part("month") - 1, part("day")), hour: part("hour") };
  }
  const current = localParts(now);
  const cutoff = current.day - (current.hour < 6 ? 86400000 : 0);
  return localParts(new Date(event.startAt)).day < cutoff;
}

async function sampleEvents(forProfile = false, forActivity = false) {
  const decorateEvent = await screenshotEventDecorator();
  const url = new URL("/api/mobile/events", appURL());
  url.searchParams.set("limit", forProfile || forActivity ? "500" : "40");
  if (forProfile || forActivity) {
    url.searchParams.set(
      "endDate",
      new Date(screenshotNow().getTime() + 90 * 24 * 60 * 60 * 1000).toISOString()
    );
  }
  const response = await fetch(url, {
    cache: "no-store",
    signal: AbortSignal.timeout(15000),
  });
  if (!response.ok)
    throw new Error(`Screenshot events unavailable: HTTP ${response.status}`);
  const feed = await response.json();
  const events: Payload[] = (feed.events ?? []).filter(
    (event: Payload) => !RSVP_EXCLUDED_EVENT_IDS.has(event.id)
  );
  const upcoming = events.filter((event) =>
    forProfile
      ? !screenshotProfileEventIsPast(event)
      : new Date(event.endAt ?? event.startAt).getTime() > screenshotNow().getTime()
  );
  if (forProfile) {
    // Spread plans over the next three months instead of filling the profile
    // with many events on the same night. Keep real event dates and artwork.
    const count = Math.min(18, upcoming.length);
    return Array.from({ length: count }, (_, index) =>
      decorateEvent(upcoming[Math.floor((index * upcoming.length) / count)])
    );
  }
  return (upcoming.length ? upcoming : events).slice(0, forActivity ? 500 : 8).map(decorateEvent);
}

async function samplePastEvents() {
  // Reuse the reference screenshot's real historical events and artwork.
  const ids = [
    "496805c0-d4e1-4c7a-8f07-8968507f6fc3", // Brand New, October 18
    "e9cf6d92-473c-44a3-83d3-382f5b3af2e8", // Improv, October 18
    "69648171-f57f-44aa-af76-82b4d966b67a", // Grace Enger, October 11
    "525a11a0-dfa8-424b-b09c-02edd26dab69", // Slut Ball, October 11
  ];
  return Promise.all(ids.map(async id => {
    const response = await fetch(new URL(`/api/mobile/events/${id}`, appURL()), {
      cache: "no-store", signal: AbortSignal.timeout(15000),
    });
    if (!response.ok) throw new Error(`Screenshot past event unavailable: HTTP ${response.status}`);
    const event = await response.json();
    return { ...event, userRsvpStatus: "going", userRsvpNotGoingReason: null };
  }));
}

export async function withScreenshotFriends(
  payload: Payload,
  kind: "feed" | "detail" | "friends" | "activity" | "home-activity" | "search"
): Promise<Payload> {
  if (!screenshotFriendsEnabled()) return payload;
  if (
    kind === "home-activity" &&
    process.env.WIG_SCREENSHOT_HIDE_HOME_ACTIVITY === "true"
  ) {
    return { ...payload, activities: [] };
  }

  const decorateEvent = await screenshotEventDecorator();
  if (kind === "detail") return decorateEvent(payload);
  if (kind === "search") {
    return {
      ...payload,
      events: payload.events.map(decorateEvent),
      upcomingEvents: payload.upcomingEvents.map(decorateEvent),
    };
  }
  if (kind === "feed") {
    // Restore the reference screenshot's artwork and order without changing
    // stored events. Only response activity timestamps are staged for preview.
    function screenshotUpdates(value: Payload[]) {
      const featuredIds = [
        "676a60ec-56c8-4f2e-888c-7dd5d2064727", // Bonobo
        "0e376936-dd17-4f51-9839-ceb9b3194ad2", // Mochakk
        "fc0f9fc4-3625-4853-a913-d3178e812dbe", // Blue Man Group
      ];
      return featuredIds.flatMap((id, index) => {
        const event = value.find((event) => event.id === id);
        if (!event) return [];
        const timestamp = new Date(screenshotNow().getTime() - (index + 1) * 60000).toISOString();
        return [{ ...decorateEvent(event), createdAt: timestamp, updatedAt: timestamp }];
      });
    }
    return Object.fromEntries(
      Object.entries(payload).map(([key, value]) => [
        key,
        ["events", "latestFromPlaces", "latestFromFollows"].includes(key) &&
        Array.isArray(value)
          ? key === "events" ? value.map(decorateEvent) : screenshotUpdates(value)
          : value,
      ])
    );
  }

  const people = screenshotFriends();
  const events = await sampleEvents(kind === "friends", kind === "activity" || kind === "home-activity");
  if (kind === "friends") {
    const pastEvents = await samplePastEvents();
    return {
      ...payload,
      profile: payload.profile ? {
        ...payload.profile,
        firstName: "John",
        lastName: "Appleseed",
        name: "John Appleseed",
        username: "johnappleseed",
        avatarImageUrl: new URL("/dev/screenshot-friends/john-appleseed.png", appURL()).toString(),
      } : payload.profile,
      friendCount: people.length,
      requestCount: 0,
      friends: people,
      receivedRequests: [],
      sentRequests: [],
      pastEvents,
      upcomingEvents: events.map((event, index) => ({
        ...event,
        userRsvpStatus: index % 3 === 1 ? "interested" : "going",
        userRsvpNotGoingReason: null,
      })),
    };
  }

  const anchor = Math.floor(screenshotNow().getTime() / 60000) * 60000;
  const usedActors = new Set<string>();
  const activities = events
    .filter((event) => event.friendsGoing.length || event.friendsInterested.length)
    .slice(0, 24).map((event, index) => {
    const notGoing = index % 3 === 2 && event.friendsNotGoing.length > 0;
    const interested = !notGoing && event.friendsInterested.length > 0 &&
      (index % 3 === 1 || event.friendsGoing.length === 0);
    const candidates = notGoing
      ? event.friendsNotGoing
      : interested
      ? event.friendsInterested
      : event.friendsGoing;
    const actor = (
      candidates.find((rsvp: Payload) => !usedActors.has(rsvp.user.id)) ??
      candidates[0]
    ).user;
    usedActors.add(actor.id);
    const timestamp = new Date(
      anchor - (index < 8 ? [5, 18, 42, 75, 120, 180, 240, 300][index] : 360 + (index - 8) * 90) * 60000
    ).toISOString();
    return {
      id: `00000000-0000-4000-9000-${String(index + 1).padStart(12, "0")}`,
      type: notGoing ? "rsvp_not_going" : interested ? "rsvp_interested" : "rsvp_going",
      actorUserId: actor.id,
      actorName: actor.name,
      actorFirstName: actor.firstName,
      actorGender: null,
      actorAvatarImageUrl: actor.avatarImageUrl,
      partnerFirstName: null,
      partnerUserId: null,
      notGoingReason: notGoing
        ? RSVP_DECLINE_REASON_VALUES[Math.floor(index / 3) % RSVP_DECLINE_REASON_VALUES.length]
        : null,
      createdAt: timestamp,
      updatedAt: timestamp,
      event,
    };
  });
  return {
    ...payload,
    friendCount: people.length,
    requestCount: 0,
    // Apply Home's preview limit after the shared activity and location filters.
    activities,
  };
}

export async function screenshotFriendProfile(id: string) {
  if (!screenshotFriendsEnabled()) return null;
  const people = screenshotFriends();
  const person = people.find((person) => person.id === id);
  if (!person) return null;
  const events = await sampleEvents();
  return {
    profile: person,
    friendCount: people.length - 1,
    followingCount: 0,
    followedPlaces: [],
    memberPlaceCount: 0,
    memberPlaces: [],
    friends: people.filter((friend) => friend.id !== id),
    promotingEvents: [],
    upcomingEvents: events.filter((event) =>
      event.friendsGoing.some((rsvp: Payload) => rsvp.user.id === id)
    ),
    pastEvents: [],
  };
}
