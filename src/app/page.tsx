import { auth } from "@clerk/nextjs/server";
import { redirect } from "next/navigation";
import type { Metadata, Viewport } from "next";
import Link from "next/link";
import Image from "next/image";
import { LandingScreenshots } from "@/components/landing/landing-screenshots";
import { WigLogo } from "@/components/ui/wig-logo";
import { Button } from "@/components/ui/button";
import { LandingPageRedirect } from "@/components/landing-page-redirect";
import styles from "./landing.module.css";

export const metadata: Metadata = {
  title: "WIG — Discover events & see who is going",
  description:
    "Find local events, see where your friends are going, and keep up with your favorite venues and organizers.",
};

export const viewport: Viewport = {
  colorScheme: "dark",
  themeColor: "#000000",
};

const appScreens = [
  {
    image: "discover-7569fc8d",
    heading: "Discover events\nin your city",
    alt: "WIG home screen showing local events and what’s new",
    width: 1091,
    height: 2247,
  },
  {
    image: "rsvp-bc9d7b18",
    heading: "Let your friends\nknow your plan",
    alt: "WIG RSVP screen with Going, Interested, and Can’t Go options and Notify Friends",
    width: 1090,
    height: 2245,
  },
  {
    image: "places-f2632792",
    heading: "Find your\nfavorite places",
    alt: "WIG Places screen listing venues and organizers to follow",
    width: 1090,
    height: 2245,
  },
  {
    image: "activity",
    heading: "See where your\nfriends are going",
    alt: "WIG activity feed showing friends’ event RSVPs",
    width: 1090,
    height: 2245,
  },
  {
    image: "upcoming-ed3486a6",
    heading: "Keep track\nof your plans",
    alt: "WIG profile with upcoming events organized by week",
    width: 1090,
    height: 2245,
  },
  {
    image: "past",
    heading: "Look back at\nwhere you went",
    alt: "WIG profile showing previously attended events",
    width: 1090,
    height: 2245,
  },
];

export default async function LandingPage() {
  const { userId } = await auth();
  if (userId) redirect("/home");

  return (
    <div className={styles.landing}>
      <LandingPageRedirect />
      <a href="#main" className={styles.skipLink}>
        Skip to content
      </a>
      <header className={styles.header}>
        <nav
          className={`${styles.container} ${styles.nav}`}
          aria-label="Main navigation"
        >
          <WigLogo href="/" className="size-12 md:size-14" />
          <div className={styles.authLinks}>
            <Link href="/sign-in">Sign in</Link>
            <Button asChild>
              <Link href="/sign-up">Sign up</Link>
            </Button>
          </div>
        </nav>
      </header>
      <main id="main">
        <section className={`${styles.container} ${styles.hero}`}>
          <div className={styles.heroCopy}>
            <h1>
              Discover events
              <br />
              &amp; see who is going
            </h1>
            <p>
              Find something to do, see where your friends are headed, and make
              plans together.
            </p>
            <div className={styles.heroActions}>
              <Button asChild size="lg">
                <Link href="/sign-up">Sign up</Link>
              </Button>
              <a
                href="https://apps.apple.com/app/id6776916168"
                className={styles.appStoreLink}
                aria-label="Download WIG on the App Store"
              >
                <Image
                  src="/svg/app-store-badge.svg"
                  alt="Download on the App Store"
                  width={132}
                  height={44}
                />
              </a>
            </div>
          </div>
          <LandingScreenshots screens={appScreens} />
        </section>
      </main>
      <footer className={`${styles.container} ${styles.footer}`}>
        <span>© {new Date().getFullYear()} WIG</span>
        <nav aria-label="Footer navigation">
          <Link href="/privacy">Privacy</Link>
          <Link href="/community-guidelines">Community guidelines</Link>
          <Link href="/support">Support</Link>
        </nav>
      </footer>
    </div>
  );
}
