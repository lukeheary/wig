import { eq } from "drizzle-orm";
import { eventSeries, eventSeriesExclusions, events } from "@/server/db/schema";
import type { db as database } from "@/server/db";

// Call only after authorizing the deletion. Series rebuilds deliberately use
// ordinary deletes so changing a schedule does not create exclusions.
export async function deleteEventInstance(
  db: typeof database,
  eventId: string
) {
  return db.transaction(async (tx) => {
    let event = await tx.query.events.findFirst({
      where: eq(events.id, eventId),
    });
    if (!event) return;

    if (event.seriesId) {
      await tx
        .select({ id: eventSeries.id })
        .from(eventSeries)
        .where(eq(eventSeries.id, event.seriesId))
        .for("update");
      // A series edit may have rebuilt the event while this deletion waited.
      event = await tx.query.events.findFirst({
        where: eq(events.id, eventId),
      });
      if (!event?.seriesId) return;
      await tx
        .insert(eventSeriesExclusions)
        .values({
          seriesId: event.seriesId,
          startAt: event.startAt,
        })
        .onConflictDoNothing();
    }

    await tx.delete(events).where(eq(events.id, eventId));
  });
}
