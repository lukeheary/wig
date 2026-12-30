"use client";

import { useEffect, useRef, useState } from "react";
import Image from "next/image";
import { ArrowLeft, ArrowRight, Pause, Play } from "lucide-react";
import { Button } from "@/components/ui/button";
import styles from "@/app/landing.module.css";

type AppScreen = {
  image: string;
  heading: string;
  alt: string;
  width: number;
  height: number;
};

export function LandingScreenshots({ screens }: { screens: AppScreen[] }) {
  const trackRef = useRef<HTMLDivElement>(null);
  const galleryRef = useRef<HTMLElement>(null);
  const [activeScreen, setActiveScreen] = useState(0);
  const [isMobile, setIsMobile] = useState(false);
  const [reducedMotion, setReducedMotion] = useState(true);
  const [isVisible, setIsVisible] = useState(false);
  const [isPaused, setIsPaused] = useState(false);
  const [canGoBack, setCanGoBack] = useState(false);
  const [canGoForward, setCanGoForward] = useState(true);

  useEffect(() => {
    const mobile = window.matchMedia("(max-width: 600px)");
    const motion = window.matchMedia("(prefers-reduced-motion: reduce)");
    const updatePreferences = () => {
      setIsMobile(mobile.matches);
      setReducedMotion(motion.matches);
    };
    updatePreferences();
    mobile.addEventListener("change", updatePreferences);
    motion.addEventListener("change", updatePreferences);
    return () => {
      mobile.removeEventListener("change", updatePreferences);
      motion.removeEventListener("change", updatePreferences);
    };
  }, []);

  useEffect(() => {
    const track = trackRef.current;
    if (!track) return;
    const updateControls = () => {
      setCanGoBack(track.scrollLeft > 2);
      setCanGoForward(
        track.scrollLeft + track.clientWidth < track.scrollWidth - 2
      );
    };
    updateControls();
    track.addEventListener("scroll", updateControls, { passive: true });
    const resizeObserver = new ResizeObserver(updateControls);
    resizeObserver.observe(track);
    const visibilityObserver = new IntersectionObserver(
      ([entry]) => setIsVisible(entry.isIntersecting),
      { threshold: 0.25 }
    );
    if (galleryRef.current) visibilityObserver.observe(galleryRef.current);
    return () => {
      track.removeEventListener("scroll", updateControls);
      resizeObserver.disconnect();
      visibilityObserver.disconnect();
    };
  }, []);

  useEffect(() => {
    if (reducedMotion || isPaused || !isVisible || screens.length < 2) return;
    const timer = window.setInterval(() => {
      if (document.hidden) return;
      if (!isMobile) {
        setActiveScreen((index) => (index + 1) % screens.length);
        return;
      }
      const track = trackRef.current;
      if (!track) return;
      const first = track.children[0] as HTMLElement;
      const second = track.children[1] as HTMLElement;
      const step = second.offsetLeft - first.offsetLeft;
      const next = (Math.round(track.scrollLeft / step) + 1) % screens.length;
      track.scrollTo({ left: next * step, behavior: "smooth" });
    }, 3000);
    return () => window.clearInterval(timer);
  }, [isMobile, reducedMotion, isPaused, isVisible, screens.length]);

  const move = (direction: -1 | 1) => {
    setIsPaused(true);
    const track = trackRef.current;
    if (!track || track.children.length < 2) return;
    const first = track.children[0] as HTMLElement;
    const second = track.children[1] as HTMLElement;
    track.scrollBy({
      left: direction * (second.offsetLeft - first.offsetLeft),
      behavior: reducedMotion ? "instant" : "smooth",
    });
  };

  return (
    <section
      ref={galleryRef}
      className={styles.appGallery}
      aria-label="Explore WIG for iOS"
      aria-roledescription={isMobile ? "carousel" : undefined}
      onFocusCapture={(event) => {
        if (!(event.target as HTMLElement).closest("[data-slideshow-control]"))
          setIsPaused(true);
      }}
    >
      <div className={styles.desktopShowcase}>
        <div className={styles.phoneStack}>
          {screens.map((screen, index) => {
            const previous =
              (activeScreen - 1 + screens.length) % screens.length;
            const next = (activeScreen + 1) % screens.length;
            const position =
              index === activeScreen
                ? "front"
                : index === previous
                  ? "left"
                  : index === next
                    ? "right"
                    : "hidden";
            return (
              <div
                key={screen.image}
                className={styles.stackPhone}
                data-position={position}
                aria-hidden={position === "hidden" ? true : undefined}
              >
                <Image
                  src={`/landing/${screen.image}.png`}
                  alt={index === activeScreen ? screen.alt : ""}
                  width={screen.width}
                  height={screen.height}
                  sizes="260px"
                  loading="eager"
                />
                {(position === "left" || position === "right") && (
                  <button
                    type="button"
                    className={styles.stackSelect}
                    onClick={() => {
                      setIsPaused(true);
                      setActiveScreen(index);
                    }}
                    aria-label={`Show ${screen.heading.replace("\n", " ")}`}
                  />
                )}
              </div>
            );
          })}
        </div>
        <div className={styles.stackControls}>
          {!reducedMotion && (
            <Button
              variant="ghost"
              size="icon"
              data-slideshow-control
              aria-label={isPaused ? "Play slideshow" : "Pause slideshow"}
              onClick={() => setIsPaused((paused) => !paused)}
            >
              {isPaused ? (
                <Play aria-hidden="true" />
              ) : (
                <Pause aria-hidden="true" />
              )}
            </Button>
          )}
          <Button
            variant="ghost"
            size="icon"
            aria-label="Previous app screen"
            onClick={() => {
              setIsPaused(true);
              setActiveScreen(
                (index) => (index - 1 + screens.length) % screens.length
              );
            }}
          >
            <ArrowLeft aria-hidden="true" />
          </Button>
          <span>
            {activeScreen + 1} / {screens.length}
          </span>
          <Button
            variant="ghost"
            size="icon"
            aria-label="Next app screen"
            onClick={() => {
              setIsPaused(true);
              setActiveScreen((index) => (index + 1) % screens.length);
            }}
          >
            <ArrowRight aria-hidden="true" />
          </Button>
        </div>
      </div>
      <div
        ref={trackRef}
        id="app-screenshots"
        className={styles.screenshotTrack}
        tabIndex={isMobile ? 0 : undefined}
        role="group"
        aria-label={
          isMobile
            ? "App screenshots. Use the arrow keys to browse."
            : "App screenshots"
        }
        onPointerDown={() => setIsPaused(true)}
        onKeyDown={(event) => {
          if (
            isMobile &&
            (event.key === "ArrowLeft" || event.key === "ArrowRight")
          ) {
            event.preventDefault();
            move(event.key === "ArrowLeft" ? -1 : 1);
          }
        }}
      >
        {screens.map((screen) => (
          <figure className={styles.appScreen} key={screen.image}>
            <Image
              src={`/landing/${screen.image}.png`}
              alt={screen.alt}
              width={screen.width}
              height={screen.height}
              sizes="(max-width: 600px) 280px, 300px"
            />
          </figure>
        ))}
      </div>
      <div className={styles.galleryControls}>
        {!reducedMotion && (
          <Button
            variant="secondary"
            size="icon"
            data-slideshow-control
            aria-label={isPaused ? "Play slideshow" : "Pause slideshow"}
            aria-controls="app-screenshots"
            onClick={() => setIsPaused((paused) => !paused)}
          >
            {isPaused ? (
              <Play aria-hidden="true" />
            ) : (
              <Pause aria-hidden="true" />
            )}
          </Button>
        )}
        <Button
          variant="secondary"
          size="icon"
          aria-label="Previous screenshot"
          aria-controls="app-screenshots"
          disabled={!canGoBack}
          onClick={() => move(-1)}
        >
          <ArrowLeft aria-hidden="true" />
        </Button>
        <Button
          variant="secondary"
          size="icon"
          aria-label="Next screenshot"
          aria-controls="app-screenshots"
          disabled={!canGoForward}
          onClick={() => move(1)}
        >
          <ArrowRight aria-hidden="true" />
        </Button>
      </div>
    </section>
  );
}
