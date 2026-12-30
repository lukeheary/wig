import { NextResponse } from "next/server";
import { screenshotFriendsEnabled, screenshotNow } from "@/server/dev/screenshot-friends";

export const dynamic = "force-dynamic";

export function GET() {
  return NextResponse.json(
    { screenshotDate: screenshotFriendsEnabled() ? screenshotNow().toISOString() : null },
    { headers: { "Cache-Control": "no-store" } }
  );
}
