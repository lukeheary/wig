# Universal links

The iOS app accepts HTTPS links on `whoisgoing.com` and `www.whoisgoing.com`:

- `/event/{publicID}` (including legacy UUID event links)
- `/{username}`
- `/venue/{slug}`
- `/organizer/{slug}`

The website association file is `public/.well-known/apple-app-site-association`.
Its app identifier, verified against the existing production provisioning profile,
is `V347D294CZ.com.whoisgoing.app`. The app declares both hosts in
`WIG.entitlements`. `AppLink.swift` validates incoming hosts and paths before the
app queues navigation. Unknown routes, editor pages, and static files remain web
routes. Keep the reserved paths in the association file and `AppLink` aligned
when adding top-level website pages.

`WIGApp` receives universal links at the root, including cold starts. The existing
navigation queue waits for Clerk and the app shell to become ready. Shared public
details can open as a guest; notification taps retain their existing sign-in
requirement. Profile links resolve usernames through
`/api/mobile/profile-links/{username}`, which applies hidden-profile and blocking
rules before returning a user ID. The existing detail APIs still enforce access.

## Hosting and release

Both hosts must serve the association file directly with HTTP 200 and
`Content-Type: application/json`, without authentication or redirects. In Vercel,
connect both domains to the Production environment. Do not configure the apex
domain as a domain-wide redirect: `src/proxy.ts` redirects ordinary apex web
pages to www while allowing the association endpoint through.

Deploy the website before uploading the iOS release. API traffic uses
`api.whoisgoing.com`, which must point at the same updated deployment for the
username lookup. Users need the new iOS binary; changing App Store metadata
cannot add the entitlement or route handler to an installed older version.

Apple caches association files. After the website deployment, installing the new
build is the reliable starting point for device verification; CDN propagation
can delay recognition. The development bundle ID is intentionally not included
in the production association. Test with the production bundle ID (Prod Local,
Release, or TestFlight).

## Verification

From the repository root:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc \
  -module-cache-path "$PWD/.next/cache/swift-link-tests" \
  apps/mobile/WIG/Shared/AppLink.swift apps/mobile/Tests/AppLinkTests.swift \
  -o /tmp/wig-app-link-tests
/tmp/wig-app-link-tests
pnpm build
curl -i https://whoisgoing.com/.well-known/apple-app-site-association
curl -i https://www.whoisgoing.com/.well-known/apple-app-site-association
```

On a physical iPhone with the updated app installed, tap links from Messages or
Notes for each route and host. Check a cold launch, an already running app, a
detail screen already open, and signed-out browsing. Check missing or hidden
content and retry/cancel. A link with no installed app should open the website.
Test notification taps as well because they share the navigation queue.

Typing a URL into Safari's address bar doesn't test universal-link dispatch.
Safari can also keep same-site browsing in Safari, and users can choose to keep
opening a domain in the browser. See Apple's
[debugging guidance](https://developer.apple.com/documentation/technotes/tn3155-debugging-universal-links).
