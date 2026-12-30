import assert from "node:assert/strict";
import test from "node:test";
import { runScraperBatch } from "../utils/run-scraper-batch";

type Row = Parameters<typeof runScraperBatch>[0][number];
type Dependencies = Parameters<typeof runScraperBatch>[2];

function row(id: string, type: "venue" | "organizer" = "venue"): Row {
  return {
    id,
    placeId: "new-place",
    scraper: "dice",
    searchString: "https://dice.fm/venue/example",
    classificationName: null,
    place: {
      type,
      name: "New Place",
      city: "Boston",
      state: "MA",
      website: null,
    },
  };
}

const success = {
  status: "success" as const,
  eventsFound: 2,
  eventsAdded: 1,
  error: null,
  data: {
    eventsFound: [{ title: "Event", externalId: "external-event" }],
    eventsAdded: [
      { id: "new-event", title: "Event", externalId: "external-event" },
    ],
  },
};

test("imports and logs each saved source sequentially with place and actor", async () => {
  const calls: string[] = [];
  const rows = [row("venue"), row("organizer", "organizer")];
  const results = await runScraperBatch(rows, "creating-admin", {
    run: async (config, userId) => {
      assert.equal(config, rows[calls.length / 2]);
      assert.equal(userId, "creating-admin");
      calls.push(`run:${config.id}`);
      return success;
    },
    log: async (config, result, durationMs) => {
      assert.equal(result, success);
      assert.ok(durationMs >= 0);
      calls.push(`log:${config.id}`);
    },
  });
  assert.deepEqual(calls, [
    "run:venue",
    "log:venue",
    "run:organizer",
    "log:organizer",
  ]);
  assert.deepEqual(
    results.map((result) => result.eventsAdded),
    [1, 1]
  );
});

test("one failed import is reported and logged without skipping later sources", async () => {
  const logged: string[] = [];
  const results = await runScraperBatch([row("failed"), row("next")], "admin", {
    run: async (config) => {
      if (config.id === "failed") throw new Error("Provider unavailable");
      return success;
    },
    log: async (config, result) => {
      if (config.id === "failed") assert.equal(result.status, "error");
      logged.push(config.id);
    },
  });
  assert.deepEqual(logged, ["failed", "next"]);
  assert.equal(results[0].error, "Provider unavailable");
  assert.equal(results[1].eventsAdded, 1);
});

test("partial provider results retain imported counts and warnings", async () => {
  const results = await runScraperBatch([row("partial")], "admin", {
    run: async () => ({
      ...success,
      status: "partial",
      error: "One URL failed",
    }),
    log: async () => {},
  });
  assert.equal(results[0].status, "partial");
  assert.equal(results[0].eventsAdded, 1);
  assert.equal(results[0].error, "One URL failed");
});

test("a logging failure preserves successful imports and continues the batch", async () => {
  const originalError = console.error;
  console.error = () => {};
  try {
    const results = await runScraperBatch(
      [row("first"), row("next")],
      "admin",
      {
        run: async () => success,
        log: async (config) => {
          if (config.id === "first") throw new Error("Logging unavailable");
        },
      }
    );
    assert.equal(results[0].eventsAdded, 1);
    assert.match(results[0].error!, /run log could not be saved/);
    assert.equal(results[1].error, null);
  } finally {
    console.error = originalError;
  }
});

test("creating a place without scrapers does not start an import", async () => {
  const unexpectedCall: Dependencies["run"] = async () => {
    assert.fail("No scraper should run");
  };
  assert.deepEqual(
    await runScraperBatch([], "admin", {
      run: unexpectedCall,
      log: async () => assert.fail("No log should be written"),
    }),
    []
  );
});
