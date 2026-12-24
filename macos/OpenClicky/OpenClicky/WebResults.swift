//
//  WebResults.swift
//  OpenClicky
//
//  "Find six videos about iPhone cases and put them side by side", "show me six restaurants",
//  "open the Avengers trailer": real results, each opened in its own browser window and tiled.
//  Videos come from YouTube's results page, places from Apple Maps (near this Mac, without asking
//  for its location), web pages from DuckDuckGo's plain results page.
//

import AppKit
import Foundation
import MapKit

nonisolated enum SideBySideKind: String, CaseIterable, Sendable {
    case videos
    case places
    case web

    var spokenNoun: String {
        switch self {
        case .videos: return "videos"
        case .places: return "places"
        case .web: return "pages"
        }
    }
}

nonisolated enum WebResults {
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private static let allowedInQuery: CharacterSet = {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return allowed
    }()

    // MARK: Pure part (unit-tested)

    /// YouTube's results, videos only (no Shorts shelves, channels or playlists).
    static func youTubeSearchURL(for query: String) -> URL {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowedInQuery) ?? ""
        return URL(string: "https://www.youtube.com/results?search_query=\(encoded)&sp=EgIQAQ%253D%253D")!
    }

    static func youTubeVideoIDs(inPage html: String) -> [String] {
        guard let pattern = try? NSRegularExpression(pattern: #""videoRenderer":\{"videoId":"([A-Za-z0-9_-]{11})""#) else { return [] }
        var seen = Set<String>()
        return pattern.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
            guard let range = Range(match.range(at: 1), in: html) else { return nil }
            let id = String(html[range])
            return seen.insert(id).inserted ? id : nil
        }
    }

    static func duckDuckGoLinks(inPage html: String) -> [URL] {
        guard let pattern = try? NSRegularExpression(pattern: #"class="result__a"[^>]*href="([^"]+)""#) else { return [] }
        var seen = Set<String>()
        return pattern.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
            guard let range = Range(match.range(at: 1), in: html) else { return nil }
            var raw = String(html[range]).replacingOccurrences(of: "&amp;", with: "&")
            if raw.hasPrefix("//") { raw = "https:" + raw }
            guard var components = URLComponents(string: raw) else { return nil }
            if components.host?.hasSuffix("duckduckgo.com") == true {
                // Ads go through y.js; organic results through l/?uddg=<the real address>.
                guard components.path == "/l/", let target = components.queryItems?.first(where: { $0.name == "uddg" })?.value,
                      let unwrapped = URLComponents(string: target) else { return nil }
                components = unwrapped
            }
            guard let url = components.url, url.scheme == "https" || url.scheme == "http", seen.insert(url.absoluteString).inserted else { return nil }
            return url
        }
    }

    /// Apple's place search is already near this Mac: "near me" in the words matched a business
    /// called "Restaurant Near Me" a thousand miles away (2026-12-20).
    static func placeQuery(_ query: String) -> String {
        var trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        for ending in [" near me", " nearby", " around here", " close to me", " in my area", " around me"]
        where trimmed.lowercased().hasSuffix(ending) {
            trimmed = String(trimmed.dropLast(ending.count)).trimmingCharacters(in: .whitespaces)
        }
        return trimmed.isEmpty ? query : trimmed
    }

    static func mapsURL(name: String, address: String?) -> URL {
        let text = [name, address].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        let encoded = text.addingPercentEncoding(withAllowedCharacters: allowedInQuery) ?? ""
        return URL(string: "https://www.google.com/maps/search/?api=1&query=\(encoded)")!
    }

    // MARK: Network

    /// Up to `count` results for the query, best first; empty when nothing answered.
    static func find(_ query: String, kind: SideBySideKind, count: Int) async -> [URL] {
        switch kind {
        case .videos:
            guard let html = await page(youTubeSearchURL(for: query)) else { return [] }
            return youTubeVideoIDs(inPage: html).prefix(count).compactMap { URL(string: "https://www.youtube.com/watch?v=\($0)") }
        case .web:
            let encoded = query.addingPercentEncoding(withAllowedCharacters: allowedInQuery) ?? ""
            guard let url = URL(string: "https://html.duckduckgo.com/html/?q=\(encoded)"), let html = await page(url) else { return [] }
            return Array(duckDuckGoLinks(inPage: html).prefix(count))
        case .places:
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = placeQuery(query)
            request.resultTypes = .pointOfInterest
            guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
            return response.mapItems.prefix(count).map { item in
                mapsURL(name: item.name ?? query, address: item.placemark.thoroughfare.map { street in
                    [street, item.placemark.locality].compactMap { $0 }.joined(separator: ", ")
                } ?? item.placemark.locality)
            }
        }
    }

    private static func page(_ url: URL) async -> String? {
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Opens pages each in a new window of the default browser and tiles those windows.
@MainActor
enum BrowserWindows {
    static func openSideBySide(_ urls: [URL]) async -> ArrangeResult {
        guard let probe = URL(string: "https://example.com"),
              let browserURL = NSWorkspace.shared.urlForApplication(toOpen: probe),
              let bundle = Bundle(url: browserURL), let bundleID = bundle.bundleIdentifier else { return .noWindows }
        for url in urls {
            if BrowserControl.isSafari(bundleID) {
                let escaped = url.absoluteString.replacingOccurrences(of: "\"", with: "%22")
                NSAppleScript(source: "tell application id \"\(bundleID)\" to make new document with properties {URL:\"\(escaped)\"}")?.executeAndReturnError(nil)
            } else {
                // Chrome, Brave, Edge, Arc, Firefox: a second instance hands the address to the running
                // one as a new window.
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                process.arguments = ["-na", browserURL.path, "--args", bundleID.contains("firefox") ? "-new-window" : "--new-window", url.absoluteString]
                try? process.run()
                process.waitUntilExit()
            }
            try? await Task.sleep(for: .milliseconds(350))
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return .noWindows }
        // The windows appear over a second or so; wait until all are there.
        for _ in 0..<15 {
            if WindowArranger.standardWindows(of: app.processIdentifier).count >= urls.count { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        app.activate()
        // A window still opening takes a position but not a size; let them settle first.
        try? await Task.sleep(for: .milliseconds(800))
        return await WindowArranger.arrangeNewestWindows(ofProcess: app.processIdentifier, count: urls.count)
    }
}

/// Folders by name anywhere in the home folder, through Spotlight.
nonisolated enum FolderFinder {
    /// Exact name first, then names that start with it, then the rest; Library and hidden
    /// folders last; shorter paths first within each.
    static func rank(_ paths: [String], name: String) -> [String] {
        let wanted = name.lowercased()
        func score(_ path: String) -> (Int, Int, Int) {
            let last = (path as NSString).lastPathComponent.lowercased()
            let nameScore = last == wanted ? 0 : (last.hasPrefix(wanted) ? 1 : 2)
            let buried = path.contains("/Library/") || path.contains("/.") ? 1 : 0
            return (buried, nameScore, path.count)
        }
        return paths.sorted { score($0) < score($1) }
    }

    static func find(named name: String) async -> [URL] {
        let escaped = name.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
        guard !escaped.isEmpty else { return [] }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let query = "kMDItemContentType == \"public.folder\" && kMDItemFSName == \"*\(escaped)*\"cd"
        let output: String = await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
            process.arguments = ["-onlyin", home, query]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return "" }
            let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: timeout)
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            timeout.cancel()
            return String(decoding: data.prefix(200_000), as: UTF8.self)
        }.value
        return rank(output.split(separator: "\n").prefix(400).map(String.init), name: name).map { URL(fileURLWithPath: $0) }
    }

    /// The folder the front Finder window shows. Finder does not report it through
    /// Accessibility, so this asks Finder itself (macOS asks once to allow it).
    @MainActor
    static func frontFinderFolder() -> URL? {
        let source = "tell application \"Finder\" to if (count of Finder windows) > 0 then return POSIX path of (target of front Finder window as alias)"
        var error: NSDictionary?
        guard let path = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue, !path.isEmpty else {
            if let error { AppLog.append("finder folder: AppleScript failed \(error[NSAppleScript.errorMessage] ?? "unknown")") }
            return nil
        }
        return URL(fileURLWithPath: path)
    }
}
