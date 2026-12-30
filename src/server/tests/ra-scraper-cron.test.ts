import assert from "node:assert/strict";
import test from "node:test";

test("scheduled RA runs use saved promoter URLs and log each result", async (t) => {
  process.env.DATABASE_URL ??= "postgresql://test:test@localhost:5432/test";
  process.env.R2_ENDPOINT ??= "https://storage.example.invalid";
  process.env.R2_BUCKET ??= "test";
  const clock = t.mock.method(Date, "now", () =>
    Date.parse("2027-01-15T09:40:00Z")
  );
  const oldSecret = process.env.CRON_SECRET;
  process.env.CRON_SECRET = "ra-cron-test";
  t.after(() => {
    if (oldSecret === undefined) delete process.env.CRON_SECRET;
    else process.env.CRON_SECRET = oldSecret;
  });

  const { NextRequest } = await import("next/server");
  const { PgDialect } = await import("drizzle-orm/pg-core");
  const { db } = await import("../db");
  const { scraperLogs } = await import("../db/schema");
  const { GET } =
    await import("../../app/api/cron/run-scrapers/[scraper]/route");
  const rows = ["blocked", "empty"].map((id) => ({
    id,
    placeId: `place-${id}`,
    scraper: "ra" as const,
    searchString: `https://ra.co/promoters/${id === "blocked" ? "12345" : "61689"}`,
    classificationName: null,
    place: {
      type: "organizer",
      name: id,
      city: "Boston",
      state: "MA",
      website: null,
    },
  }));
  const logs: Record<string, unknown>[] = [];
  const fetchedPromoters: string[] = [];
  const selectAdmin = t.mock.method(db, "select", (() => ({
    from: () => ({ where: () => ({ limit: async () => [{ id: "admin" }] }) }),
  })) as unknown as typeof db.select);
  t.mock.method(
    db.query.events,
    "findMany",
    (async () => []) as unknown as typeof db.query.events.findMany
  );
  t.mock.method(db.query.scrapers, "findMany", (async (options: any) => {
    const query = new PgDialect().sqlToQuery(options.where);
    assert.deepEqual(query.params, ["ra"]);
    return rows;
  }) as unknown as typeof db.query.scrapers.findMany);
  t.mock.method(db, "insert", ((table: unknown) => {
    assert.equal(table, scraperLogs);
    return {
      values: async (value: Record<string, unknown>) => {
        logs.push(value);
      },
    };
  }) as unknown as typeof db.insert);
  t.mock.method(
    globalThis,
    "fetch",
    async (url: unknown, options: RequestInit) => {
      assert.equal(url, "https://ra.co/graphql");
      const body = JSON.parse(options.body as string);
      const promoter = body.variables.filters.find(
        (filter: { type: string }) => filter.type === "PROMOTER"
      ).value;
      fetchedPromoters.push(promoter);
      if (promoter === "12345") return new Response("Blocked", { status: 403 });
      return Response.json({
        data: {
          promoter: { id: promoter, name: "Infra" },
          listing: { totalResults: 0, data: [] },
        },
      });
    }
  );
  const request = (authorized: boolean) =>
    new NextRequest("https://wig.example/api/cron/run-scrapers/ra", {
      headers: {
        "user-agent": "vercel-cron/1.0",
        ...(authorized ? { authorization: "Bearer ra-cron-test" } : {}),
      },
    });
  const context = { params: Promise.resolve({ scraper: "ra" }) };

  const denied = await GET(request(false), context);
  assert.equal(denied.status, 401);
  assert.equal(selectAdmin.mock.callCount(), 0);

  clock.mock.mockImplementation(() => Date.parse("2027-01-15T08:40:00Z"));
  const skipped = await GET(request(true), context);
  assert.equal((await skipped.json()).skipped, true);
  assert.equal(selectAdmin.mock.callCount(), 0);
  assert.equal(fetchedPromoters.length, 0);
  clock.mock.mockImplementation(() => Date.parse("2027-01-15T09:40:00Z"));

  const response = await GET(request(true), context);
  assert.equal(response.status, 200);
  const result = await response.json();
  assert.equal(result.scraper, "ra");
  assert.equal(result.totalScrapers, 2);
  assert.deepEqual(fetchedPromoters, ["12345", "61689"]);
  assert.equal(result.results[0].status, "error");
  assert.match(result.results[0].error, /HTTP 403/);
  assert.equal(result.results[1].status, "success");
  assert.equal(logs.length, 2);
  assert.equal(logs[0].scraperId, "blocked");
  assert.equal(logs[0].status, "error");
  assert.equal(logs[1].scraperId, "empty");
  assert.equal(logs[1].status, "success");

  clock.mock.mockImplementation(() => Date.parse("2027-01-15T08:40:00Z"));
  const manual = await GET(
    new NextRequest("https://wig.example/api/cron/run-scrapers/ra", {
      headers: { authorization: "Bearer ra-cron-test" },
    }),
    context
  );
  const manualResult = await manual.json();
  assert.equal(manualResult.skipped, undefined);
  assert.equal(manualResult.totalScrapers, 2);
});
