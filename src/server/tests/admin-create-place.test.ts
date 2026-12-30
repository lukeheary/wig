import assert from "node:assert/strict";
import test from "node:test";
import type { Context } from "../trpc/context";

// These tests stub all persistence and use Ticketmaster's missing-state check
// to exercise the real save/import wiring without database or provider calls.
test("new admin places persist their scrapers and attempt the first import", async () => {
  process.env.DATABASE_URL ??= "postgresql://test:test@localhost:5432/test";
  process.env.R2_ENDPOINT ??= "https://storage.example.invalid";
  process.env.R2_BUCKET ??= "test";
  const { db } = await import("../db");
  const { places, scrapers, scraperLogs } = await import("../db/schema");
  const { adminRouter } = await import("../trpc/routers/admin");
  const originalFindUser = db.query.users.findFirst;
  db.query.users.findFirst = (async () => ({
    id: "creating-admin",
    role: "admin",
  })) as typeof originalFindUser;

  try {
    for (const type of ["venue", "organizer"] as const) {
      const operations: string[] = [];
      const place = {
        id: "new-place",
        type,
        name: "New Place",
        slug: "newplace",
        city: "Boston",
        state: null,
        website: null,
        categoryLinks: [],
      };
      const savedScraper = {
        id: "new-scraper",
        placeId: place.id,
        scraper: "ticketmaster",
        searchString: "New Place",
        classificationName: null,
      };
      let lookedUpSlug = false;
      const fakeDb = {
        query: {
          places: {
            findFirst: async () => {
              if (!lookedUpSlug) {
                lookedUpSlug = true;
                return undefined;
              }
              return place;
            },
          },
        },
        transaction: async (callback: (tx: unknown) => Promise<unknown>) => {
          operations.push("begin");
          const result = await callback({
            insert: (table: unknown) => ({
              values: (values: unknown) => ({
                returning: async () => {
                  if (table === places) {
                    operations.push("place");
                    return [place];
                  }
                  assert.equal(table, scrapers);
                  assert.deepEqual(values, [
                    {
                      placeId: place.id,
                      scraper: "ticketmaster",
                      searchString: "New Place",
                      classificationName: null,
                    },
                  ]);
                  operations.push("scraper");
                  return [savedScraper];
                },
              }),
            }),
          });
          operations.push("commit");
          return result;
        },
        insert: (table: unknown) => ({
          values: async (value: Record<string, unknown>) => {
            assert.equal(table, scraperLogs);
            assert.equal(value.placeId, place.id);
            assert.equal(value.scraperId, savedScraper.id);
            assert.equal(value.status, "error");
            assert.match(value.error as string, /state code/);
            operations.push("import-result");
          },
        }),
      };
      const caller = adminRouter.createCaller({
        auth: { userId: "creating-admin" },
        db: fakeDb,
      } as unknown as Context);
      const result = await caller.createPlace({
        type,
        name: place.name,
        slug: place.slug,
        scrapers: [{ scraper: "ticketmaster", searchString: "  New Place  " }],
      });
      assert.equal(result.id, place.id);
      assert.equal(result.scraperImport.length, 1);
      assert.match(result.scraperImport[0].error!, /state code/);
      assert.deepEqual(operations, [
        "begin",
        "place",
        "scraper",
        "commit",
        "import-result",
      ]);
    }
  } finally {
    db.query.users.findFirst = originalFindUser;
  }
});
