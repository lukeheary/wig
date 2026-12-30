import { NextRequest, NextResponse } from "next/server";
import { auth } from "@clerk/nextjs/server";
import { db } from "@/server/db";
import { users } from "@/server/db/schema";
import { eq } from "drizzle-orm";
import { z } from "zod";
import { scrapeRa } from "@/server/utils/resident-advisor";

const input = z.object({
  url: z.string().max(500),
  html: z.string().max(3_000_000).optional(),
});
export async function POST(request: NextRequest) {
  const { userId } = await auth();
  const user = userId
    ? await db.query.users.findFirst({ where: eq(users.id, userId) })
    : null;
  if (user?.role !== "admin")
    return NextResponse.json(
      { error: "Admin access required" },
      { status: 403 }
    );
  const body = input.safeParse(await request.json().catch(() => null));
  if (!body.success)
    return NextResponse.json(
      { error: "Provide a promoter URL and an HTML file under 3 MB." },
      { status: 400 }
    );
  try {
    return NextResponse.json(await scrapeRa(body.data.url, body.data.html));
  } catch (error) {
    return NextResponse.json(
      { error: error instanceof Error ? error.message : "RA scrape failed" },
      { status: 502 }
    );
  }
}
