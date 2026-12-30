import assert from "node:assert/strict";
import { test } from "node:test";
import { webImageUrl } from "./web-image-url";

test("LAN development storage images use the web origin and keep the object key", () => {
  const previous = {
    NODE_ENV: process.env.NODE_ENV,
    NEXT_PUBLIC_APP_URL: process.env.NEXT_PUBLIC_APP_URL,
  };
  Object.assign(process.env, {
    NODE_ENV: "development",
    NEXT_PUBLIC_APP_URL: "http://192.168.1.53:3001",
  });
  try {
    assert.equal(
      webImageUrl(
        "http://192.168.1.53:3001/api/storage-image?key=events%2Fflyer.jpg"
      ),
      "/api/storage-image?key=events%2Fflyer.jpg"
    );
    assert.equal(
      webImageUrl("http://192.168.1.53:3001/api/storage-image?key="),
      null
    );
    assert.equal(webImageUrl("/api/storage-image?key="), null);
    assert.equal(
      webImageUrl("https://images.ra.co/flyer.jpg"),
      "https://images.ra.co/flyer.jpg"
    );
    assert.equal(
      webImageUrl("https://other.example/api/storage-image?key=flyer.jpg"),
      "https://other.example/api/storage-image?key=flyer.jpg"
    );
  } finally {
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) delete process.env[key];
      else process.env[key] = value;
    }
  }
});
