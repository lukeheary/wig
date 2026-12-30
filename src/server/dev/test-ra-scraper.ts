import { scrapeRa } from "../utils/resident-advisor";

// Read-only live check: fetches RA without connecting to or importing into WIG's DB.
async function main() {
  const url = process.argv[2] || "https://ra.co/promoters/61689";
  const result = await scrapeRa(url);
  console.log(JSON.stringify(result, null, 2));
}

main().catch((error) => {
  console.error(error instanceof Error ? error.message : "RA fetch failed");
  process.exitCode = 1;
});
