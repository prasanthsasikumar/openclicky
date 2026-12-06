//
//  PhoneDeckHTTP.swift
//  OpenClicky
//
//  The little of HTTP the phone deck needs, as pure functions: reading one request out of the
//  bytes a phone's browser sent, and writing a response. The server (`PhoneDeckServer`) owns the
//  sockets; nothing here touches the network, so all of it is tested with plain data.
//
//  Only what a browser on the same Wi-Fi sends to this page is understood: GET and POST, a body
//  sized by Content-Length, and a byte range for the keep-awake video (an iPhone will not play a
//  video it cannot fetch in ranges). Anything else is answered as malformed.
//

import Foundation

struct PhoneDeckHTTPRequest: Equatable {
    let method: String
    /// The path without its query, percent-decoded ("/api/pair").
    let path: String
    let queryItems: [String: String]
    /// Header names in lower case.
    let headers: [String: String]
    let body: Data
}

enum PhoneDeckHTTPParseResult: Equatable {
    /// More bytes are needed before this is a whole request.
    case incomplete
    case request(PhoneDeckHTTPRequest)
    /// Not HTTP this server answers, or larger than it accepts.
    case malformed
}

enum PhoneDeckHTTPRequestParser {
    /// A phone only ever sends a six-digit code or nothing; this is generous and still small.
    static let largestRequestBytes = 64 * 1024
    private static let endOfHeaders = Data("\r\n\r\n".utf8)

    static func parse(_ receivedBytes: Data) -> PhoneDeckHTTPParseResult {
        guard let endOfHeadersRange = receivedBytes.range(of: endOfHeaders) else {
            return receivedBytes.count > largestRequestBytes ? .malformed : .incomplete
        }
        guard let headerText = String(data: receivedBytes[receivedBytes.startIndex..<endOfHeadersRange.lowerBound], encoding: .utf8) else { return .malformed }
        var headerLines = headerText.components(separatedBy: "\r\n")
        let requestLineParts = headerLines.removeFirst().split(separator: " ", omittingEmptySubsequences: true)
        guard requestLineParts.count == 3, requestLineParts[2].hasPrefix("HTTP/1.") else { return .malformed }
        let method = String(requestLineParts[0])
        guard method == "GET" || method == "POST" || method == "HEAD" else { return .malformed }

        var headers: [String: String] = [:]
        for headerLine in headerLines {
            guard let colonIndex = headerLine.firstIndex(of: ":") else { return .malformed }
            let headerName = headerLine[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            headers[headerName] = headerLine[headerLine.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
        }

        var bodyLength = 0
        if let contentLengthText = headers["content-length"] {
            guard let contentLength = Int(contentLengthText), contentLength >= 0, contentLength <= largestRequestBytes else { return .malformed }
            bodyLength = contentLength
        }
        let bodyStartIndex = endOfHeadersRange.upperBound
        guard receivedBytes.endIndex - bodyStartIndex >= bodyLength else { return .incomplete }
        let body = Data(receivedBytes[bodyStartIndex..<(bodyStartIndex + bodyLength)])

        let target = String(requestLineParts[1])
        guard target.hasPrefix("/"), let targetComponents = URLComponents(string: "http://phone-deck" + target) else { return .malformed }
        var queryItems: [String: String] = [:]
        for queryItem in targetComponents.queryItems ?? [] {
            queryItems[queryItem.name] = queryItem.value ?? ""
        }
        return .request(PhoneDeckHTTPRequest(method: method, path: targetComponents.path, queryItems: queryItems, headers: headers, body: body))
    }
}

struct PhoneDeckHTTPResponse: Equatable {
    var statusCode: Int
    var contentType: String
    var body: Data
    var extraHeaders: [String: String] = [:]
    /// True for the event stream: the headers go out and the connection then stays open.
    var keepsConnectionOpen = false

    static func json(_ statusCode: Int, _ object: [String: Any]) -> PhoneDeckHTTPResponse {
        let body = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        return PhoneDeckHTTPResponse(statusCode: statusCode, contentType: "application/json", body: body)
    }

    static func problem(_ statusCode: Int, _ message: String) -> PhoneDeckHTTPResponse {
        json(statusCode, ["error": message])
    }

    /// A file's bytes, whole or the range a `Range: bytes=…` header asks for.
    static func file(_ fileBytes: Data, contentType: String, rangeHeader: String?) -> PhoneDeckHTTPResponse {
        guard let rangeHeader, let requestedRange = byteRange(fromHeader: rangeHeader, fileLength: fileBytes.count) else {
            return PhoneDeckHTTPResponse(statusCode: 200, contentType: contentType, body: fileBytes, extraHeaders: ["Accept-Ranges": "bytes"])
        }
        return PhoneDeckHTTPResponse(
            statusCode: 206, contentType: contentType, body: fileBytes.subdata(in: requestedRange),
            extraHeaders: ["Accept-Ranges": "bytes", "Content-Range": "bytes \(requestedRange.lowerBound)-\(requestedRange.upperBound - 1)/\(fileBytes.count)"])
    }

    /// "bytes=0-99", "bytes=100-" and "bytes=-50" (the last fifty); nil for anything else or a
    /// range outside the file, which is then sent whole.
    static func byteRange(fromHeader rangeHeader: String, fileLength: Int) -> Range<Int>? {
        guard rangeHeader.hasPrefix("bytes="), fileLength > 0 else { return nil }
        let rangeParts = rangeHeader.dropFirst("bytes=".count).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard rangeParts.count == 2 else { return nil }
        let firstByteText = String(rangeParts[0]), lastByteText = String(rangeParts[1])
        if firstByteText.isEmpty {
            guard let suffixLength = Int(lastByteText), suffixLength > 0 else { return nil }
            return max(0, fileLength - suffixLength)..<fileLength
        }
        guard let firstByte = Int(firstByteText), firstByte >= 0, firstByte < fileLength else { return nil }
        if lastByteText.isEmpty { return firstByte..<fileLength }
        guard let lastByte = Int(lastByteText), lastByte >= firstByte else { return nil }
        return firstByte..<min(lastByte + 1, fileLength)
    }

    private static let reasonPhraseByStatusCode: [Int: String] = [
        200: "OK", 204: "No Content", 206: "Partial Content", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
        404: "Not Found", 409: "Conflict", 423: "Locked", 429: "Too Many Requests", 503: "Service Unavailable",
    ]

    /// The bytes that go on the wire. `includesBody` is false for a HEAD request.
    func serialized(includesBody: Bool = true) -> Data {
        var headerText = "HTTP/1.1 \(statusCode) \(Self.reasonPhraseByStatusCode[statusCode] ?? "OK")\r\n"
        headerText += "Content-Type: \(contentType)\r\n"
        if extraHeaders["Cache-Control"] == nil { headerText += "Cache-Control: no-store\r\n" }
        for (headerName, headerValue) in extraHeaders.sorted(by: { $0.key < $1.key }) {
            headerText += "\(headerName): \(headerValue)\r\n"
        }
        if keepsConnectionOpen {
            headerText += "Connection: keep-alive\r\n\r\n"
            return Data(headerText.utf8) + body
        }
        headerText += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        return includesBody ? Data(headerText.utf8) + body : Data(headerText.utf8)
    }
}
