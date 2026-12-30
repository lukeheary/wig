import type { Metadata } from "next";
import { and, eq } from "drizzle-orm";
import { db } from "@/server/db";
import { places } from "@/server/db/schema";

export async function placeProfileMetadata(
  slug: string,
  type: "venue" | "organizer"
): Promise<Metadata> {
  const place = await db.query.places.findFirst({
    where: and(eq(places.slug, slug), eq(places.type, type), eq(places.isEnabled, true)),
    columns: { name: true, slug: true, logoImageUrl: true, city: true, state: true },
  });
  if (!place) return { title: "WIG" };

  const title = `${place.name} (@${place.slug}) on WIG`;
  const location = [place.city, place.state].filter(Boolean).join(", ");
  const description = `View ${place.name}${location ? ` in ${location}` : ""} and discover upcoming events on WIG.`;
  const url = `/${type}/${place.slug}`;
  const images = place.logoImageUrl
    ? [{ url: place.logoImageUrl, alt: place.name }]
    : [{ url: "/apple-icon.png", alt: "WIG" }];

  return {
    title,
    description,
    alternates: { canonical: url },
    openGraph: { title, description, url, images, siteName: "WIG", type: "website" },
    twitter: { card: "summary", title, description, images },
  };
}
