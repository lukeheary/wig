/** Keep WIG's development storage proxy on the web page's own origin. */
export function webImageUrl(src: string | null | undefined): string | null {
  if (!src?.trim()) return null;
  const value = src.trim();
  try {
    const url = new URL(value, "https://wig.invalid");
    if (url.pathname !== "/api/storage-image") return value;

    const isRelative = value.startsWith("/") && !value.startsWith("//");
    const appOrigin = process.env.NEXT_PUBLIC_APP_URL
      ? new URL(process.env.NEXT_PUBLIC_APP_URL).origin
      : null;
    const isDevelopmentProxy =
      process.env.NODE_ENV === "development" &&
      (url.origin === appOrigin ||
        ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname));
    if (!isRelative && !isDevelopmentProxy) return value;
    if (!url.searchParams.get("key")?.trim()) return null;
    return `${url.pathname}${url.search}`;
  } catch {
    return value;
  }
}
