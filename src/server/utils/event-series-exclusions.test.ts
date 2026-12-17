import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { createRequire } from "node:module";
import test from "node:test";
import { and, eq } from "drizzle-orm";
import * as schema from "@/server/db/schema";
import { deleteEventInstance } from "./delete-event-instance";
import { materializeEventSeries } from "./event-series";

// Run only against a disposable database initialized with the repository schema.
// WIG_TEST_PG_MODULE may point at a test-only installation of the pg driver.
test(
  "intentional recurring deletions survive generation and concurrent cron runs",
  {
    skip: !process.env.WIG_TEST_SERIES_DATABASE_URL,
  },
  async () => {
    const require = createRequire(import.meta.url);
    const {
      drizzle,
    }: typeof import("drizzle-orm/node-postgres") = require("drizzle-orm/node-postgres");
    const { Pool, types } = require(process.env.WIG_TEST_PG_MODULE ?? "pg");
    types.setTypeParser(
      1114,
      (value: string) => new Date(value.replace(" ", "T") + "Z")
    );
    const pool = new Pool({
      connectionString: process.env.WIG_TEST_SERIES_DATABASE_URL,
    });
    const db = drizzle(pool, { schema });
    const userId = `series-test-${randomUUID()}`;
    const start = new Date("2027-03-12T15:00:00Z");
    const end = new Date("2027-03-16T14:00:00Z");
    const window = { now: start, windowStart: start, windowEnd: end };
    try {
      await db
        .insert(schema.users)
        .values({
          id: userId,
          email: `${userId}@example.invalid`,
          username: userId.slice(0, 49),
        });
      const [series] = await db
        .insert(schema.eventSeries)
        .values({
          publicId: randomUUID().slice(0, 20),
          createdByUserId: userId,
          title: "Exclusion regression",
          city: "New York",
          state: "NY",
          startAt: start,
          timeZone: "America/New_York",
          frequency: "daily",
        })
        .returning();
      const options = { ...window, seriesIds: [series.id] };
      const generated = await materializeEventSeries(db, options);
      assert.equal(generated.createdEvents, 5);
      const occurrences = await db.query.events.findMany({
        where: eq(schema.events.seriesId, series.id),
        orderBy: schema.events.startAt,
      });
      const removed = occurrences[2]!; // After the DST change, at 14:00 UTC.
      assert.equal(removed.startAt.toISOString(), "2027-03-14T14:00:00.000Z");
      await deleteEventInstance(db as any, removed.id);
      assert.equal(
        (await materializeEventSeries(db, options)).createdEvents,
        0
      );
      const remaining = await db.query.events.findMany({
        where: eq(schema.events.seriesId, series.id),
      });
      assert.equal(remaining.length, 4);
      assert.ok(
        !remaining.some(
          (event) => event.startAt.getTime() === removed.startAt.getTime()
        )
      );
      assert.equal(
        (
          await db.query.eventSeries.findFirst({
            where: eq(schema.eventSeries.id, series.id),
          })
        )?.isActive,
        true
      );

      // Ordinary rebuild deletes must not suppress otherwise valid occurrences.
      await db
        .delete(schema.events)
        .where(
          and(
            eq(schema.events.seriesId, series.id),
            eq(schema.events.id, occurrences[0]!.id)
          )
        );
      assert.equal(
        (await materializeEventSeries(db, options)).createdEvents,
        1
      );

      // A failed deletion must roll back its newly recorded exclusion.
      const rollbackTarget = occurrences[1]!;
      const failingDb = {
        transaction: (callback: (tx: any) => Promise<unknown>) =>
          db.transaction((tx) =>
            callback(
              new Proxy(tx, {
                get(target, prop) {
                  if (prop === "delete")
                    return () => {
                      throw new Error("simulated deletion failure");
                    };
                  const value = Reflect.get(target, prop);
                  return typeof value === "function"
                    ? value.bind(target)
                    : value;
                },
              })
            )
          ),
      };
      await assert.rejects(
        deleteEventInstance(failingDb as any, rollbackTarget.id),
        /simulated deletion failure/
      );
      assert.ok(
        await db.query.events.findFirst({
          where: eq(schema.events.id, rollbackTarget.id),
        })
      );
      assert.equal(
        (
          await db.query.eventSeriesExclusions.findMany({
            where: eq(schema.eventSeriesExclusions.seriesId, series.id),
          })
        ).length,
        1
      );

      // Either interleaving must end with no event and a durable exclusion.
      await Promise.all([
        materializeEventSeries(db, options),
        deleteEventInstance(db as any, rollbackTarget.id),
      ]);
      await materializeEventSeries(db, options);
      assert.equal(
        (
          await db.query.events.findMany({
            where: eq(schema.events.seriesId, series.id),
          })
        ).length,
        3
      );
      assert.equal(
        (
          await db.query.eventSeriesExclusions.findMany({
            where: eq(schema.eventSeriesExclusions.seriesId, series.id),
          })
        ).length,
        2
      );

      // Exclusions belong to one series, even when schedules are identical.
      const [other] = await db
        .insert(schema.eventSeries)
        .values({
          publicId: randomUUID().slice(0, 20),
          createdByUserId: userId,
          title: "Independent series",
          city: "New York",
          state: "NY",
          startAt: start,
          timeZone: "America/New_York",
          frequency: "daily",
        })
        .returning();
      assert.equal(
        (await materializeEventSeries(db, { ...window, seriesIds: [other.id] }))
          .createdEvents,
        5
      );
      const [standalone] = await db
        .insert(schema.events)
        .values({
          publicId: randomUUID().slice(0, 20),
          createdByUserId: userId,
          title: "One-off event",
          city: "New York",
          state: "NY",
          startAt: start,
        })
        .returning();
      await deleteEventInstance(db as any, standalone.id);
      assert.equal(
        await db.query.events.findFirst({
          where: eq(schema.events.id, standalone.id),
        }),
        undefined
      );

      await db
        .delete(schema.eventSeries)
        .where(eq(schema.eventSeries.id, series.id));
      assert.equal(
        (
          await db.query.eventSeriesExclusions.findMany({
            where: eq(schema.eventSeriesExclusions.seriesId, series.id),
          })
        ).length,
        0
      );
    } finally {
      await db.delete(schema.users).where(eq(schema.users.id, userId));
      await pool.end();
    }
  }
);
