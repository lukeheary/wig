import Foundation

/// The public website URLs that have a corresponding native detail screen.
enum AppLink: Hashable, Sendable {
    case event(String)
    case profile(String)
    case place(String)

    // Keep in sync with the website's reserved usernames and association file.
    static let reservedPaths: Set<String> = [
        "admin", "api", "activity", "community-guidelines", "event", "event-series",
        "friends", "help-feedback", "home", "my-places", "onboarding", "organizer",
        "places", "privacy", "profile", "sign-in", "sign-up", "sso-callback",
        "support", "venue", "venues", "venues-and-organizers", "www", ".well-known",
    ]

    init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              ["whoisgoing.com", "www.whoisgoing.com"].contains(components.host?.lowercased() ?? ""),
              components.user == nil, components.password == nil,
              components.port == nil || components.port == 443
        else { return nil }

        // Decode individual segments so encoded slashes cannot change the route shape.
        var segments = components.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.first == "" else { return nil }
        segments.removeFirst()
        if segments.last == "" { segments.removeLast() }
        let path = segments.compactMap { $0.removingPercentEncoding }
        guard path.count == segments.count,
              path.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("/") && !$0.contains("\\") && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) })
        else { return nil }

        if path.count == 2 {
            switch path[0] {
            case "event":
                guard UUID(uuidString: path[1]) != nil ||
                    (path[1].count == 20 && path[1].utf8.allSatisfy({
                        (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                    })) else { return nil }
                self = .event(path[1])
            case "venue", "organizer":
                self = .place(path[1])
            default:
                return nil
            }
        } else if path.count == 1, path[0].count <= 50,
                  !Self.reservedPaths.contains(path[0].lowercased()),
                  path[0].utf8.allSatisfy({
                      (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95
                  }) {
            self = .profile(path[0])
        } else {
            return nil
        }
    }
}
