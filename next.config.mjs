const storageImagePattern = (() => {
  const storageUrl =
    process.env.R2_PUBLIC_BASE_URL ||
    process.env.R2_PUBLIC_URL ||
    process.env.R2_ENDPOINT;
  if (!storageUrl) return null;

  try {
    const parsed = new URL(storageUrl);
    return {
      protocol: parsed.protocol.replace(":", ""),
      hostname: parsed.hostname,
      port: parsed.port,
      pathname: "/**",
    };
  } catch {
    return null;
  }
})();

// Match the same origin used by storage-url.ts, including a LAN address for
// physical-device development. Keep these local endpoints out of production.
const developmentStorageImagePatterns = process.env.NODE_ENV === "development"
  ? [...new Set([
      "http://localhost:3000",
      "http://localhost:3001",
      "http://127.0.0.1:3000",
      "http://127.0.0.1:3001",
      process.env.NEXT_PUBLIC_APP_URL,
    ].filter(Boolean))].flatMap((origin) => {
      try {
        const url = new URL(origin);
        if (!["http:", "https:"].includes(url.protocol)) return [];
        return [{
          protocol: url.protocol.replace(":", ""),
          hostname: url.hostname,
          port: url.port,
          pathname: "/api/storage-image",
        }];
      } catch {
        return [];
      }
    })
  : [];

/** @type {import('next').NextConfig} */
const nextConfig = {
  async headers() {
    return [{
      source: "/.well-known/apple-app-site-association",
      headers: [
        { key: "Content-Type", value: "application/json" },
        { key: "Cache-Control", value: "public, max-age=3600" },
      ],
    }];
  },
  async redirects() {
    return [
      {
        source: "/venues/:path*",
        destination: "/venue/:path*",
        permanent: true,
      },
      {
        source: "/venues-and-organizers",
        destination: "/places",
        permanent: true,
      },
      {
        source: "/friends",
        destination: "/activity",
        permanent: true,
      },
      {
        source: "/friends/list",
        destination: "/activity?view=list",
        permanent: true,
      },
      {
        source: "/friends/requests",
        destination: "/activity?view=requests",
        permanent: true,
      },
      {
        source: "/friends/search",
        destination: "/activity/search",
        permanent: true,
      },
      {
        source: "/friends/activity",
        destination: "/activity",
        permanent: true,
      },
    ];
  },
  images: {
    localPatterns: [
      { pathname: "/**", search: "" },
      // Object keys vary per image; allow their query string on this route only.
      { pathname: "/api/storage-image" },
    ],
    // The development-only storage fallback is served by this same Next app.
    // Keep private-IP fetching disabled in production.
    dangerouslyAllowLocalIP: process.env.NODE_ENV === "development",
    remotePatterns: [
      ...(storageImagePattern ? [storageImagePattern] : []),
      ...developmentStorageImagePatterns,
      {
        protocol: "https",
        hostname: "images.ra.co",
        pathname: "/**",
      },
      {
        protocol: "https",
        hostname: "static.ra.co",
        pathname: "/**",
      },
      // Keep any legacy fully-qualified S3 image values renderable.
      {
        protocol: "https",
        hostname: "whoisgoing.s3.us-east-2.amazonaws.com",
        pathname: "/**",
      },
      {
        protocol: "https",
        hostname: "dice-media.imgix.net",
        pathname: "/**",
      },
      {
        protocol: "https",
        hostname: "s1.ticketm.net",
        pathname: "/**",
      },
      {
        protocol: "https",
        hostname: "www.clubcafe.com",
        pathname: "/**",
      },
    ],
  },
};

export default nextConfig;
