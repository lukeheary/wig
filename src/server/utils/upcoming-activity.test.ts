import assert from "node:assert/strict";
import test from "node:test";
import { isUpcomingActivityEvent, recentUpcomingActivities, upcomingActivities } from "./upcoming-activity";

const now = new Date("2026-11-21T02:00:00Z"); // Nov 20, 9 PM in Boston.
const event = {
  startAt: "2026-11-21T01:00:00Z",
  endAt: null,
  timeZone: "America/New_York",
  state: "MA",
};
const rsvp = {
  type: "rsvp_going",
  event,
  createdAt: "2026-11-21T01:30:00Z",
  updatedAt: null as string | null,
};

test("an event without an end time stays upcoming after starting until local midnight", () => {
  assert.equal(isUpcomingActivityEvent(event, now), true);
  assert.equal(isUpcomingActivityEvent(event, new Date("2026-11-21T04:59:59Z")), true);
  assert.equal(isUpcomingActivityEvent(event, new Date("2026-11-21T05:00:00Z")), false);
  assert.equal(isUpcomingActivityEvent({ ...event, timeZone: null }, now), true);
});

test("an explicit end time determines eligibility, including overnight events", () => {
  assert.equal(isUpcomingActivityEvent({ ...event, endAt: now.toISOString() }, now), false);
  assert.equal(isUpcomingActivityEvent({ ...event, endAt: "2026-11-21T03:00:00Z" }, now), true);
  assert.equal(isUpcomingActivityEvent({ ...event, endAt: "2026-11-21T07:00:00Z" }, new Date("2026-11-21T06:00:00Z")), true);
});

test("Home keeps its 24-hour window while Upcoming retains older RSVPs", () => {
  const older = { ...rsvp, createdAt: "2026-11-20T01:59:59Z" };
  const boundary = { ...rsvp, createdAt: "2026-11-20T02:00:00Z" };
  const updated = { ...older, updatedAt: "2026-11-21T01:00:00Z" };
  const activities = [rsvp, updated, boundary, older];
  assert.deepEqual(upcomingActivities(activities, now), activities);
  assert.deepEqual(recentUpcomingActivities(activities, now), [rsvp, updated, boundary]);
});

test("the preview filters eligibility before taking the first three activities", () => {
  const ended = { ...rsvp, event: { ...event, endAt: "2026-11-21T01:59:59Z" } };
  const accepted = { ...rsvp, event: null, type: "friend_request_accepted" };
  const request = { ...rsvp, event: null, type: "friend_request_received" };
  const support = { ...rsvp, event: null, type: "support_ticket_created" };
  const activities = [ended, accepted, support, request, rsvp, rsvp, rsvp];
  assert.deepEqual(recentUpcomingActivities(activities, now), [request, rsvp, rsvp]);
  assert.equal(recentUpcomingActivities(activities, now).length, 3);
});
