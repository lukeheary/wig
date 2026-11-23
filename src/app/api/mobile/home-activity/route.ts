import { GET as getActivity } from "../activity/route";

// Home is a shorter, location-filtered preview of the same Upcoming feed.
export async function GET(request: Request) {
  const url = new URL(request.url);
  url.searchParams.set("view", "home");
  return getActivity(new Request(url, request));
}
