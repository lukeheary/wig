import type { Metadata } from "next";
import { eq } from "drizzle-orm";
import { db } from "@/server/db";
import { users } from "@/server/db/schema";
import { withPublicProfiles } from "@/server/utils/profile-visibility";
import { notFound } from "next/navigation";
import { UserProfilePage } from "@/components/profile/user-profile-page";
import { isReservedUsername } from "@/lib/reserved-usernames";

type UsernamePageProps = {
  params: Promise<{
    username: string;
  }>;
};

export async function generateMetadata({ params }: UsernamePageProps): Promise<Metadata> {
  const { username } = await params;
  const normalizedUsername = username.toLowerCase().trim();
  if (isReservedUsername(normalizedUsername)) return { title: "WIG" };

  const profile = await db.query.users.findFirst({
    where: withPublicProfiles(eq(users.username, normalizedUsername), users.id),
    columns: { username: true, firstName: true, lastName: true, avatarImageUrl: true },
  });
  if (!profile) return { title: "WIG" };

  const name = [profile.firstName, profile.lastName].filter(Boolean).join(" ").trim();
  const title = name
    ? `${name} (@${profile.username}) on WIG`
    : `@${profile.username} on WIG`;
  const description = `View @${profile.username} on WIG.`;
  const images = profile.avatarImageUrl
    ? [{ url: profile.avatarImageUrl, alt: name || profile.username }]
    : [{ url: "/apple-icon.png", alt: "WIG" }];

  return {
    title,
    description,
    alternates: { canonical: `/${profile.username}` },
    openGraph: {
      title, description, images,
      url: `/${profile.username}`,
      siteName: "WIG",
      type: "profile",
    },
    twitter: { card: "summary", title, description, images },
  };
}

export default async function UsernamePage({ params }: UsernamePageProps) {
  const { username } = await params;

  if (isReservedUsername(username)) {
    notFound();
  }

  return <UserProfilePage username={username} />;
}
