# Resident Advisor manual import

The web scraper page supports Infra's Boston promoter listing:
https://ra.co/promoters/61689

## Setup

1. Apply migration `0080_resident_advisor_scraper.sql` with the normal database migration process (`pnpm db:migrate`).
2. Edit the Infra organizer in Admin Venues, add a **Resident Advisor** scraper, and set its search string to `https://ra.co/promoters/61689`.
3. On Admin → Scrapers, select that row and click **Run Scraper**. This fetches upcoming events from `https://ra.co/graphql` and displays a preview without writing any events to the database.
4. If RA blocks the server request, open the promoter page in a normal browser, wait for its events to appear, and save the page as HTML (not PDF or a Safari web archive). Choose that file using **Load saved RA page**.
5. Review the events and click the existing import button. Existing source/external-ID deduplication and override behavior apply.

## Scope and limitations

The live scraper uses the read-only GraphQL listing endpoint used by RA's promoter page. A live check on 2026-12-29 returned all five upcoming Infra events with HTTP 200, including local start/end times, the available flyer, and TBA venues. The regular HTML page returned HTTP 403, so it is no longer used for live fetching. No proxy, API key, or browser session is needed for the tested endpoint. This endpoint is undocumented and may change; errors are shown without importing partial results.

The scraper filters by the configured promoter and upcoming date range, follows pagination, and converts Boston local times to UTC with America/New_York, including daylight saving time. TBA venues are retained without inventing an address. End times and available flyers are included; descriptions are not exposed by the tested listing query. The saved-page fallback reads the page's embedded Apollo data. Neither path imports city recommendations or fetches detail pages.

This version supports Boston events only. Live pagination is capped at 10 pages of 20 events; reaching the cap or receiving incomplete data produces an error instead of partial success. The saved-page fallback also rejects incomplete listings. This scraper is triggered manually and is not enabled for cron or native mobile execution.

## Local checks

Run `pnpm scrape:ra:test` to fetch Infra's live events and print their normalized JSON. It does not connect to WIG's database or import events. You can optionally provide another Boston promoter URL: `pnpm scrape:ra:test https://ra.co/promoters/61689`.

Regression tests: `node --import tsx --test src/server/utils/resident-advisor.test.ts`.

Type check: `pnpm exec tsc --noEmit`.
