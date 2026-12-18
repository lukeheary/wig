import Foundation

// Run from the repository root; no Simulator, account, or database is required.
// swiftc apps/mobile/WIG/Shared/AppLink.swift apps/mobile/Tests/AppLinkTests.swift -o /tmp/wig-app-link-tests
// /tmp/wig-app-link-tests
@main
struct AppLinkTests {
    static func main() throws {
        let eventID = "Abcdefghij0123456789"
        let positives: [(String, AppLink)] = [
            ("https://www.whoisgoing.com/event/\(eventID)", .event(eventID)),
            ("https://whoisgoing.com/event/\(eventID)/?source=share#details", .event(eventID)),
            ("https://whoisgoing.com/event/3E6A1A67-5240-4433-9411-274CA669AB55", .event("3E6A1A67-5240-4433-9411-274CA669AB55")),
            ("https://whoisgoing.com/luke_heary", .profile("luke_heary")),
            ("https://www.whoisgoing.com/Luke_Heary/", .profile("Luke_Heary")),
            ("https://whoisgoing.com/venue/club-cafe", .place("club-cafe")),
            ("https://www.whoisgoing.com/organizer/some-organizer/?utm_source=share", .place("some-organizer")),
        ]
        for (url, expected) in positives {
            precondition(AppLink(url: URL(string: url)!) == expected, "Failed to parse \(url)")
        }

        var negatives = [
            "https://evil.example/event/\(eventID)",
            "https://whoisgoing.com.evil.example/luke",
            "http://whoisgoing.com/luke", "whoisgoing://luke",
            "https://user@whoisgoing.com/luke", "https://whoisgoing.com:8443/luke",
            "https://whoisgoing.com/", "https://whoisgoing.com/event/new",
            "https://whoisgoing.com/event/invalid", "https://whoisgoing.com/event/\(eventID)/edit",
            "https://whoisgoing.com/venue/club-cafe/edit", "https://whoisgoing.com/luke/friends",
            "https://whoisgoing.com/venue/club%2Fcafe", "https://whoisgoing.com/%2E%2E",
            "https://whoisgoing.com/venue/club%5Ccafe", "https://whoisgoing.com/venue/%00",
            "https://whoisgoing.com//luke", "https://whoisgoing.com/.well-known",
            "https://whoisgoing.com/robots.txt", "https://whoisgoing.com/wig-logo.svg",
        ]
        negatives += AppLink.reservedPaths.flatMap { ["https://whoisgoing.com/\($0)", "https://whoisgoing.com/\($0)/"] }
        for url in negatives {
            precondition(AppLink(url: URL(string: url)!) == nil, "Unexpected native route for \(url)")
        }

        let data = try Data(contentsOf: URL(fileURLWithPath: "public/.well-known/apple-app-site-association"))
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let details = (json["applinks"] as! [String: Any])["details"] as! [[String: Any]]
        precondition(details[0]["appIDs"] as! [String] == ["V347D294CZ.com.whoisgoing.app"])
        let components = details[0]["components"] as! [[String: Any]]
        func websiteClaims(_ path: String) -> Bool {
            for component in components {
                let glob = component["/"] as! String
                let regex = "^" + NSRegularExpression.escapedPattern(for: glob)
                    .replacingOccurrences(of: "\\*", with: ".*")
                    .replacingOccurrences(of: "\\?", with: ".") + "$"
                if path.range(of: regex, options: .regularExpression) != nil {
                    return component["exclude"] as? Bool != true
                }
            }
            return false
        }
        for (url, _) in positives {
            precondition(websiteClaims(URLComponents(string: url)!.path), "Website doesn't claim \(url)")
        }
        let webPaths = AppLink.reservedPaths.flatMap { ["/\($0)", "/\($0)/"] } + [
            "/", "/event/new", "/event/\(eventID)/edit", "/luke/friends",
            "/venue/club-cafe/edit", "/organizer/some-organizer/edit", "/api/mobile/events",
            "/robots.txt", "/wig-logo.svg",
        ]
        for path in webPaths {
            precondition(!websiteClaims(path), "Website unexpectedly claims \(path)")
        }
        print("Passed \(positives.count + negatives.count) URL parsing checks and \(positives.count + webPaths.count + 1) website association checks.")
    }
}
