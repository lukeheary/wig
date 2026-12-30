import * as cheerio from "cheerio";
import { z } from "zod";
import { inferCategoriesFromText } from "./inferCategories";

type Node = Record<string, any>;

const RA_GRAPHQL_URL = "https://ra.co/graphql";
const PAGE_SIZE = 20;
const MAX_PAGES = 10;

const eventSchema = z.object({
  id: z.string().regex(/^\d+$/),
  title: z.string().trim().min(1),
  startTime: z.string(),
  endTime: z.string().nullable().optional(),
  description: z.string().nullable().optional(),
  flyerFront: z.string().nullable().optional(),
  images: z
    .array(z.object({ filename: z.string(), type: z.string() }))
    .default([]),
  venue: z.object({
    name: z.string().nullable().optional(),
    address: z.string().nullable().optional(),
    area: z.object({
      id: z.string(),
      ianaTimeZone: z.string().nullable().optional(),
    }),
  }),
});
type RaEvent = z.infer<typeof eventSchema>;

const pageSchema = z.object({
  promoter: z.object({ id: z.string(), name: z.string().min(1) }),
  listing: z.object({
    totalResults: z.number().int().nonnegative(),
    data: z.array(eventSchema),
  }),
});

function mapRaEvents(
  rawEvents: RaEvent[],
  promoterId: string,
  name: string,
  now: number
) {
  const events = rawEvents
    .flatMap((event) => {
      const { venue } = event;
      // Keep the initial importer scoped to Infra's Boston events.
      if (venue.area.id !== "530") {
        throw new Error(
          "This importer currently supports Boston RA events only."
        );
      }
      const timeZone = venue.area.ianaTimeZone || "America/New_York";
      const startAt = raLocalTime(event.startTime, timeZone);
      if (Date.parse(startAt) < now) return [];
      const description = event.description
        ? cheerio.load(event.description).text()
        : null;
      const image =
        event.images.find((image) => image.type === "FLYERFRONT")?.filename ??
        event.flyerFront ??
        null;
      return [
        {
          title: event.title,
          description,
          coverImageUrl:
            image && /^https:\/\/(images|static)\.ra\.co\//.test(image)
              ? image
              : null,
          eventUrl: `https://ra.co/events/${event.id}`,
          externalId: `ra-${event.id}`,
          startAt,
          endAt: event.endTime ? raLocalTime(event.endTime, timeZone) : null,
          timeZone,
          venueName: venue.name || "TBA",
          address: venue.address || "",
          city: "Boston",
          state: "MA",
          categories: inferCategoriesFromText(event.title, description),
          visibility: "public" as const,
          source: "ra" as const,
          eventStatus: "active",
        },
      ];
    })
    .sort((a, b) => Date.parse(a.startAt) - Date.parse(b.startAt));
  return {
    organizer: { name, url: `https://ra.co/promoters/${promoterId}` },
    events,
    totalEvents: events.length,
  };
}

export function raPromoterId(value: string): string | null {
  try {
    const url = new URL(value);
    return url.protocol === "https:" &&
      url.hostname === "ra.co" &&
      !url.port &&
      !url.username &&
      !url.password
      ? (url.pathname.match(/^\/promoters\/(\d+)\/?$/)?.[1] ?? null)
      : null;
  } catch {
    return null;
  }
}

// RA startTime is a venue-local wall time, not UTC.
export function raLocalTime(value: string, timeZone: string): string {
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{3})?$/.test(value)) {
    throw new Error("RA returned an invalid local event time");
  }
  const wall = Date.parse(`${value}Z`);
  if (!Number.isFinite(wall))
    throw new Error("RA returned an invalid event date");
  const formatter = new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hourCycle: "h23",
  });
  let utc = wall;
  for (let i = 0; i < 4; i++) {
    const parts = Object.fromEntries(
      formatter.formatToParts(new Date(utc)).map((p) => [p.type, p.value])
    );
    const rendered = Date.UTC(
      +parts.year,
      +parts.month - 1,
      +parts.day,
      +parts.hour,
      +parts.minute,
      +parts.second
    );
    const next = wall - (rendered - utc);
    if (next === utc) break;
    utc = next;
  }
  return new Date(utc).toISOString();
}

export function parseRaPromoter(
  html: string,
  promoterId: string,
  now = Date.now()
) {
  const raw = cheerio.load(html)("script#__NEXT_DATA__").text();
  if (!raw)
    throw new Error(
      "RA did not return event data. Open the promoter page in your browser, save it as HTML, then use Load saved RA page."
    );
  const cache = JSON.parse(raw)?.props?.apolloState as
    Record<string, Node> | undefined;
  const promoter = cache?.[`Promoter:${promoterId}`];
  if (!cache || !promoter)
    throw new Error("The saved page does not match this RA promoter.");
  const resolve = (ref: Node | undefined): Node =>
    ref?.__ref ? (cache[ref.__ref] ?? {}) : (ref ?? {});
  const listings = Object.entries(cache.ROOT_QUERY ?? {})
    .filter(([key, value]) => {
      if (!key.startsWith("listing(") || !Array.isArray(value?.data))
        return false;
      const args = JSON.parse(key.slice(8, -1));
      return (
        args.filters?.some(
          (f: Node) => f.type === "PROMOTER" && f.value === promoterId
        ) &&
        args.filters?.some(
          (f: Node) => f.type === "DATERANGE" && JSON.parse(f.value).gte
        )
      );
    })
    .map(([, value]) => value as Node);
  if (!listings.length)
    throw new Error("No upcoming promoter listing found in this page.");
  const refs = new Map<string, Node>();
  for (const listing of listings)
    for (const ref of listing.data) refs.set(ref.__ref, resolve(ref));
  if (Math.max(...listings.map((l) => l.totalResults ?? 0)) > refs.size) {
    throw new Error(
      "This RA page contains only part of the upcoming listing. Import stopped to avoid silently missing events."
    );
  }
  const rawEvents = [...refs.values()].map((event) => {
    if (!event.id || !event.title || !event.startTime)
      throw new Error("RA event is missing its title or start time.");
    const venue = resolve(event.venue);
    return eventSchema.parse({
      ...event,
      venue: { ...venue, area: resolve(venue.area) },
      images: (event.images ?? []).map(resolve),
    });
  });
  return mapRaEvents(rawEvents, promoterId, promoter.name, now);
}

export async function scrapeRa(url: string, html?: string) {
  const id = raPromoterId(url);
  if (!id) throw new Error("Invalid URL. Use https://ra.co/promoters/61689");
  if (html !== undefined) return parseRaPromoter(html, id);

  // This is the same read-only listing used by RA's promoter page. It is
  // undocumented; treat GraphQL errors (even HTTP 200) as failures.
  const query = `query WIGPromoterEvents($filters: [FilterInput], $page: Int) {
    promoter(id: ${JSON.stringify(id)}) { id name }
    listing(indices: [EVENT], filters: $filters, page: $page, pageSize: ${PAGE_SIZE}, sortField: DATE, sortOrder: ASCENDING) {
      totalResults
      data { ... on Event {
        id title startTime endTime flyerFront
        images { filename type }
        venue { name address area { id ianaTimeZone } }
      } }
    }
  }`;
  const now = Date.now();
  const filters = [
    { type: "PROMOTER", value: id },
    {
      type: "DATERANGE",
      value: JSON.stringify({
        gte: new Date(now).toISOString().slice(0, 10) + "T00:00:00.000Z",
      }),
    },
  ];
  const events = new Map<string, RaEvent>();
  for (let page = 1; page <= MAX_PAGES; page++) {
    const response = await fetch(RA_GRAPHQL_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: JSON.stringify({
        operationName: "WIGPromoterEvents",
        query,
        variables: { filters, page },
      }),
      cache: "no-store",
      redirect: "error",
      signal: AbortSignal.timeout(15000),
    });
    if (!response.ok)
      throw new Error(
        `Resident Advisor event endpoint returned HTTP ${response.status}. Open the promoter page, save it as HTML, then use Load saved RA page.`
      );
    const payload = (await response.json().catch(() => null)) as {
      data?: unknown;
      errors?: { message?: string }[];
    } | null;
    if (payload?.errors?.length) {
      throw new Error(
        `Resident Advisor event endpoint: ${payload.errors.map((error) => error.message || "GraphQL error").join("; ")}`
      );
    }
    const parsed = pageSchema.safeParse(payload?.data);
    if (!parsed.success)
      throw new Error(
        "Resident Advisor returned invalid event data. No events were imported."
      );
    const { promoter, listing } = parsed.data;
    if (promoter.id !== id)
      throw new Error("Resident Advisor returned a different promoter.");
    const previousSize = events.size;
    for (const event of listing.data) events.set(event.id, event);
    if (events.size === listing.totalResults)
      return mapRaEvents([...events.values()], id, promoter.name, now);
    if (events.size > listing.totalResults || events.size === previousSize)
      break;
  }
  throw new Error(
    "Resident Advisor returned an incomplete event listing. Import stopped to avoid silently missing events."
  );
}
