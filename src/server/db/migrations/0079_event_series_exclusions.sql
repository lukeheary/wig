CREATE TABLE "event_series_exclusions" (
  "series_id" uuid NOT NULL REFERENCES "event_series"("id") ON DELETE CASCADE,
  "start_at" timestamp NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("series_id", "start_at")
);
