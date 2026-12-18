import { auth } from "@clerk/nextjs/server";
import { eq } from "drizzle-orm";
import { NextResponse } from "next/server";
import { isReservedUsername } from "@/lib/reserved-usernames";
import { db } from "@/server/db";
import { users } from "@/server/db/schema";
import { withVisibleProfiles } from "@/server/utils/profile-visibility";
import { usersAreBlocked } from "@/server/utils/user-blocks";

export async function GET(
  _request: Request,
  context: { params: Promise<{ username: string }> }
) {
  const { username } = await context.params;
  const normalizedUsername = username.toLowerCase().trim();
  if (
    !normalizedUsername ||
    normalizedUsername.length > 50 ||
    isReservedUsername(normalizedUsername)
  ) {
    return NextResponse.json({ error: "User not found" }, { status: 404 });
  }

  const profile = await db.query.users.findFirst({
    where: await withVisibleProfiles(
      eq(users.username, normalizedUsername),
      users.id
    ),
    columns: { id: true },
  });
  const { userId } = await auth();
  if (
    !profile ||
    (userId &&
      userId !== profile.id &&
      (await usersAreBlocked(userId, profile.id)))
  ) {
    return NextResponse.json({ error: "User not found" }, { status: 404 });
  }

  return NextResponse.json({ userID: profile.id });
}
