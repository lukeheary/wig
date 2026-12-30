import assert from "node:assert/strict";
import { test } from "node:test";
import {
  parseRaPromoter,
  raLocalTime,
  raPromoterId,
  scrapeRa,
} from "./resident-advisor";

// Shape captured from Infra's public promoter page on 2026-12-29.
function fixture(totalResults = 1, promoterId = "61689") {
  const listing = `listing(${JSON.stringify({
    filters: [
      { type: "PROMOTER", value: promoterId },
      {
        type: "DATERANGE",
        value: JSON.stringify({ gte: "2026-12-29T00:00:00Z" }),
      },
    ],
    page: 1,
    pageSize: 20,
  })})`;
  return `<script id="__NEXT_DATA__" type="application/json">${JSON.stringify({
    props: {
      apolloState: {
        [`Promoter:${promoterId}`]: { name: "Infra" },
        ROOT_QUERY: {
          [listing]: { data: [{ __ref: "Event:2580471" }], totalResults },
        },
        "Event:2580471": {
          id: "2580471",
          title: "Infra presents: VOLTS NYE with LOLAXVA, Profiler & more",
          startTime: "2026-12-31T22:00:00.000",
          venue: { __ref: "Venue:197775" },
          images: [{ __ref: "EventImage:2803221" }],
        },
        "Event:unrelated": {
          id: "unrelated",
          title: "Must not import",
          startTime: "2027-01-01T22:00:00.000",
        },
        "Venue:197775": { name: "TBA", area: { __ref: "Area:530" } },
        "Area:530": { id: "530", name: "Boston" },
        "EventImage:2803221": {
          type: "FLYERFRONT",
          filename:
            "https://images.ra.co/e3c9ab2044d453ba25e74945b04e59d4f25e515d.png",
        },
      },
    },
  })}</script>`;
}

test("imports only promoter listing events, preserves TBA and converts Boston time", () => {
  const result = parseRaPromoter(
    fixture(),
    "61689",
    Date.parse("2026-12-29T00:00:00Z")
  );
  assert.equal(result.events.length, 1);
  assert.equal(result.events[0].externalId, "ra-2580471");
  assert.equal(result.events[0].startAt, "2027-01-01T03:00:00.000Z");
  assert.equal(result.events[0].venueName, "TBA");
  assert.equal(result.events[0].city, "Boston");
  assert.match(result.events[0].coverImageUrl!, /^https:\/\/images.ra.co/);
});
test("handles daylight saving time and skips past events", () => {
  assert.equal(
    raLocalTime("2027-07-01T22:00:00.000", "America/New_York"),
    "2027-07-02T02:00:00.000Z"
  );
  assert.equal(
    parseRaPromoter(fixture(), "61689", Date.parse("2027-02-01")).events.length,
    0
  );
});
test("rejects partial, mismatched and blocked pages instead of reporting empty success", () => {
  assert.throws(() => parseRaPromoter(fixture(2), "61689"), /only part/);
  assert.throws(() => parseRaPromoter(fixture(), "123"), /does not match/);
  assert.throws(
    () => parseRaPromoter("<html>Blocked</html>", "61689"),
    /did not return/
  );
});
test("accepts only canonical HTTPS RA promoter URLs", () => {
  assert.equal(raPromoterId("https://ra.co/promoters/61689"), "61689");
  for (const url of [
    "https://ra.co.evil.test/promoters/61689",
    "http://ra.co/promoters/61689",
    "https://user@ra.co/promoters/61689",
    "https://ra.co/events/61689",
  ])
    assert.equal(raPromoterId(url), null);
});
test("blocked network responses explain the saved-page fallback", async (t) => {
  t.mock.method(
    globalThis,
    "fetch",
    async () => new Response("Blocked", { status: 403 })
  );
  await assert.rejects(
    scrapeRa("https://ra.co/promoters/61689"),
    /HTTP 403.*save it as HTML/
  );
});

function apiEvent(id = "2580471") {
  return {
    id,
    title: "Infra presents: VOLTS NYE with LOLAXVA, Profiler & more",
    startTime: "2026-12-31T22:00:00.000",
    endTime: "2027-01-01T02:00:00.000",
    flyerFront: null,
    images: [
      { filename: "https://images.ra.co/flyer.png", type: "FLYERFRONT" },
    ],
    venue: {
      name: "TBA",
      address: null,
      area: { id: "530", ianaTimeZone: "America/New_York" },
    },
  };
}

function apiResponse(
  events: ReturnType<typeof apiEvent>[],
  totalResults = events.length
) {
  return Response.json({
    data: {
      promoter: { id: "61689", name: "Infra" },
      listing: { data: events, totalResults },
    },
  });
}

test("live fetch uses GraphQL with the promoter filter and maps real response fields", async (t) => {
  t.mock.method(Date, "now", () => Date.parse("2026-12-29T12:00:00Z"));
  t.mock.method(
    globalThis,
    "fetch",
    async (url: unknown, options: RequestInit) => {
      assert.equal(url, "https://ra.co/graphql");
      assert.equal(options.method, "POST");
      const body = JSON.parse(options.body as string);
      assert.deepEqual(body.variables.filters, [
        { type: "PROMOTER", value: "61689" },
        {
          type: "DATERANGE",
          value: JSON.stringify({ gte: "2026-12-29T00:00:00.000Z" }),
        },
      ]);
      assert.equal(body.variables.page, 1);
      return apiResponse([apiEvent()]);
    }
  );
  const result = await scrapeRa("https://ra.co/promoters/61689");
  assert.equal(result.organizer.name, "Infra");
  assert.equal(result.totalEvents, 1);
  assert.equal(result.events[0].externalId, "ra-2580471");
  assert.equal(result.events[0].startAt, "2027-01-01T03:00:00.000Z");
  assert.equal(result.events[0].endAt, "2027-01-01T07:00:00.000Z");
  assert.equal(
    result.events[0].coverImageUrl,
    "https://images.ra.co/flyer.png"
  );
  assert.equal(result.events[0].address, "");
});

test("fetches all pages before returning results", async (t) => {
  t.mock.method(Date, "now", () => Date.parse("2026-12-29T12:00:00Z"));
  const pages: number[] = [];
  t.mock.method(
    globalThis,
    "fetch",
    async (_url: unknown, options: RequestInit) => {
      const page = JSON.parse(options.body as string).variables.page;
      pages.push(page);
      return apiResponse(
        page === 1
          ? Array.from({ length: 20 }, (_, i) => apiEvent(String(1000 + i)))
          : [apiEvent("1020")],
        21
      );
    }
  );
  assert.equal(
    (await scrapeRa("https://ra.co/promoters/61689")).totalEvents,
    21
  );
  assert.deepEqual(pages, [1, 2]);
});

test("GraphQL errors with HTTP 200 are failures, including partial data", async (t) => {
  t.mock.method(globalThis, "fetch", async () =>
    Response.json({
      errors: [{ message: "Cannot query field" }],
      data: { listing: { data: [] } },
    })
  );
  await assert.rejects(
    scrapeRa("https://ra.co/promoters/61689"),
    /Cannot query field/
  );
});

test("rejects malformed or incomplete API listings", async (t) => {
  const mock = t.mock.method(globalThis, "fetch", async () =>
    Response.json({ data: { listing: { data: [] } } })
  );
  await assert.rejects(
    scrapeRa("https://ra.co/promoters/61689"),
    /invalid event data/
  );
  mock.mock.mockImplementation(async () => apiResponse([apiEvent()], 2));
  await assert.rejects(
    scrapeRa("https://ra.co/promoters/61689"),
    /incomplete event listing/
  );
});

test("a valid empty listing succeeds and saved HTML does not make network requests", async (t) => {
  const mock = t.mock.method(globalThis, "fetch", async () => apiResponse([]));
  assert.equal(
    (await scrapeRa("https://ra.co/promoters/61689")).totalEvents,
    0
  );
  await scrapeRa("https://ra.co/promoters/61689", fixture());
  assert.equal(mock.mock.callCount(), 1);
});
