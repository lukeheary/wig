import type { runScraper } from "./run-scraper";

type ScraperRow = Parameters<typeof runScraper>[0];
type ScraperResult = Awaited<ReturnType<typeof runScraper>>;

// Run saved configurations in order so overlapping sources use the existing
// reconciliation logic and one failed source does not prevent the next import.
export async function runScraperBatch(
  rows: ScraperRow[],
  userId: string,
  dependencies: {
    run: typeof runScraper;
    log: (
      row: ScraperRow,
      result: ScraperResult,
      durationMs: number
    ) => Promise<unknown>;
  }
) {
  const results = [];
  for (const row of rows) {
    const startedAt = Date.now();
    let result: ScraperResult;
    try {
      result = await dependencies.run(row, userId);
    } catch (error) {
      result = {
        status: "error",
        eventsFound: 0,
        eventsAdded: 0,
        error: error instanceof Error ? error.message : "Event import failed",
        data: { eventsFound: [], eventsAdded: [] },
      };
    }

    let logError: string | null = null;
    try {
      await dependencies.log(row, result, Date.now() - startedAt);
    } catch (error) {
      console.error("Failed to log scraper import", row.id, error);
      logError = "Import finished, but its run log could not be saved";
    }

    results.push({
      scraperId: row.id,
      scraper: row.scraper,
      status: result.status,
      eventsFound: result.eventsFound,
      eventsAdded: result.eventsAdded,
      error: [result.error, logError].filter(Boolean).join("; ") || null,
    });
  }
  return results;
}
