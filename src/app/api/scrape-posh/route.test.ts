import assert from "node:assert/strict";
import test from "node:test";
import { NextRequest } from "next/server";
import { POST, scrapePosh } from "./route";

const groupUrl = "https://posh.vip/g/empty-group";

test("browser-fetched groups with no upcoming events succeed", async () => {
  const response = await POST(
    new NextRequest("http://localhost/api/scrape-posh", {
      method: "POST",
      body: JSON.stringify({
        urls: [groupUrl],
        prefetchedGroups: [{ groupUrl, data: { events: [] } }],
      }),
    })
  );

  assert.equal(response.status, 200);
  const result = await response.json();
  assert.deepEqual(result.events, []);
  assert.equal(result.totalEvents, 0);
  assert.equal(result.errors, undefined);
});

test("an empty group API response succeeds without an HTML fallback", async (t) => {
  const requests: string[] = [];
  t.mock.method(globalThis, "fetch", async (url: string) => {
    requests.push(url);
    return Response.json({ events: [] });
  });

  const result = await scrapePosh([groupUrl]);

  assert.deepEqual(result.events, []);
  assert.equal(result.errors, undefined);
  assert.deepEqual(requests, [
    "https://posh.vip/api/web/v2/util/group_url/empty-group",
  ]);
});

test("failed Posh requests still return an error", async (t) => {
  t.mock.method(globalThis, "fetch", async () =>
    new Response("Service unavailable", { status: 503 })
  );
  t.mock.method(console, "error", () => {});

  const response = await POST(
    new NextRequest("http://localhost/api/scrape-posh", {
      method: "POST",
      body: JSON.stringify({ urls: [groupUrl] }),
    })
  );

  assert.equal(response.status, 502);
  const result = await response.json();
  assert.equal(result.error, "Failed to scrape any events");
  assert.match(result.details[0].error, /HTTP 503/);
});
