"use client";

import Link from "next/link";
import { EventCard } from "@/components/calendar/event-card";
import { trpc } from "@/lib/trpc";
import styles from "@/app/landing.module.css";

export function LandingEventsLoading() {
  return (
    <section
      className={styles.events}
      aria-label="Upcoming events"
      aria-busy="true"
    >
      <h2>Upcoming in Boston</h2>
      <div className={styles.eventGrid}>
        {Array.from({ length: 4 }, (_, index) => (
          <div
            key={index}
            className={styles.eventSkeleton}
            aria-hidden="true"
          />
        ))}
      </div>
      <span className="sr-only" role="status">
        Loading events
      </span>
    </section>
  );
}

export function LandingEventsPreview() {
  const {
    data: events,
    isPending,
    isError,
    refetch,
  } = trpc.event.listPublicEventsPreview.useQuery({ limit: 4 });

  if (isPending) return <LandingEventsLoading />;

  return (
    <section className={styles.events} aria-labelledby="upcoming-title">
      <div className={styles.eventsHeading}>
        <h2 id="upcoming-title">Upcoming in Boston</h2>
        <Link href="/sign-up">Explore events</Link>
      </div>
      {isError ? (
        <p className={styles.eventMessage} role="status">
          Events couldn’t load.{" "}
          <button type="button" onClick={() => void refetch()}>
            Try again
          </button>
        </p>
      ) : events.length ? (
        <div className={styles.eventGrid}>
          {events.map((event) => (
            <EventCard key={event.id} event={event} href="/sign-in" />
          ))}
        </div>
      ) : (
        <p className={styles.eventMessage}>
          More events are on the way. Join WIG to find your next plan.
        </p>
      )}
    </section>
  );
}
