# Resident Advisor scraper

The RA scraper supports Boston promoter listings, including Infra:
https://ra.co/promoters/61689

## Setup

1. Apply migration `0080_resident_advisor_scraper.sql` with the normal database migration process (`pnpm db:migrate`).
2. Edit the Infra organizer in Admin Venues, add a **Resident Advisor** scraper, and set its search string to `https://ra.co/promoters/61689`.
3. After deployment, saved RA scrapers run twice daily through `/api/cron/run-scrapers/ra` at **4:40 AM and 4:40 PM America/New_York**, following the other scraper jobs. DICE starts each batch at 4:00, Posh at 4:10 (when enabled), Ticketmaster at 4:20, and Eventbrite at 4:30. Because Vercel cron expressions use UTC, both seasonal UTC offsets are configured; scheduler requests outside the 4 AM / 4 PM Eastern hour return a skipped result before any scraper or database work. This preserves the local schedule across daylight saving changes. Authenticated manual runs still execute immediately. The shared runner imports upcoming events, reconciles duplicates and venue links, rehosts flyers, and records results in scraper logs. It uses the same cron authorization and event attribution as the other sources.
4. Creating a new venue or organizer with an RA scraper in desktop Admin also runs its initial import on save.
5. For a manual preview, select the row on Admin → Scrapers and click **Run Scraper**. This fetches upcoming events from `https://ra.co/graphql` without writing events until you choose to import them.
6. If RA blocks the server request, open the promoter page in a normal browser, wait for its events to appear, and save the page as HTML (not PDF or a Safari web archive). Choose that file using **Load saved RA page**.
7. Review the events and click the existing import button. Existing source/external-ID deduplication and override behavior apply.

## Scope and limitations

The live scraper uses the read-only GraphQL listing endpoint used by RA's promoter page. A read-only live check on 2026-12-30 returned all five upcoming Infra events with HTTP 200, including local start/end times, the available flyer, and TBA venues. The regular HTML page returned HTTP 403, so it is no longer used for live fetching. No proxy, API key, or browser session is needed for the tested endpoint. This endpoint is undocumented and may change; errors are shown without importing partial results.

The scraper filters by the configured promoter and upcoming date range, follows pagination, and converts Boston local times to UTC with America/New_York, including daylight saving time. TBA venues are retained without inventing an address. End times and available flyers are included; descriptions are not exposed by the tested listing query. The saved-page fallback reads the page's embedded Apollo data. Neither path imports city recommendations or fetches detail pages.

This version supports Boston events only. Live pagination is capped at 10 pages of 20 events; reaching the cap or receiving incomplete data produces an error instead of partial success. The saved-page fallback also rejects incomplete listings. Scheduled and create-time imports use the server-side GraphQL scraper; they require no saved HTML or browser session. Provider failures and incomplete listings are logged as errors rather than treated as successful empty runs. The saved-page fallback remains available for manual web imports; native mobile execution is not supported.

## Local checks

Run `pnpm scrape:ra:test` to fetch Infra's live events and print their normalized JSON. It does not connect to WIG's database or import events. You can optionally provide another Boston promoter URL: `pnpm scrape:ra:test https://ra.co/promoters/61689`.

Regression tests: `node --import tsx --test src/server/utils/resident-advisor.test.ts src/server/tests/ra-scraper-cron.test.ts`.

Type check: `pnpm exec tsc --noEmit`.
