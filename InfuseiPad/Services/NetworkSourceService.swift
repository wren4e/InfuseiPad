import Foundation

struct RemoteMediaEntry {
    let name: String
    let urlString: String
    let isDirectory: Bool
    let sizeBytes: Int64
    let overview: String?
    let year: Int?
    let duration: Double
    let posterURLString: String?
    let backdropURLString: String?
    let headers: [String: String]?
}

enum NetworkSourceError: LocalizedError {
    case invalidURL
    case httpError(Int)
    case authFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid server URL."
        case .httpError(let code): return "Server returned HTTP \(code)."
        case .authFailed: return "Authentication failed. Check username or password."
        }
    }
}

enum NetworkSourceService {
    // MARK: - WebDAV (PROPFIND Depth 1)
    static func listWebDAV(urlString: String, username: String?, password: String?) async throws -> [RemoteMediaEntry] {
        guard let url = URL(string: urlString) else { throw NetworkSourceError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "PROPFIND"
        req.setValue("1", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = """
        <?xml version="1.0" encoding="utf-8" ?>
        <D:propfind xmlns:D="DAV:">
          <D:prop>
            <D:displayname/>
            <D:getcontentlength/>
            <D:resourcetype/>
          </D:prop>
        </D:propfind>
        """.data(using: .utf8)

        var headers: [String: String] = [:]
        if let u = username, !u.isEmpty {
            let token = Data("\(u):\(password ?? "")".utf8).base64EncodedString()
            let auth = "Basic \(token)"
            req.setValue(auth, forHTTPHeaderField: "Authorization")
            headers["Authorization"] = auth
        }

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse {
            if http.statusCode == 401 || http.statusCode == 403 { throw NetworkSourceError.authFailed }
            if http.statusCode >= 400 { throw NetworkSourceError.httpError(http.statusCode) }
        }

        let parser = WebDAVXMLParser(baseURL: url, headers: headers.isEmpty ? nil : headers)
        return parser.parse(data: data)
    }

    // MARK: - Jellyfin REST API
    static func authenticateJellyfin(serverURL: String, username: String, password: String) async throws -> (userId: String, token: String) {
        let cleanBase = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(cleanBase)/Users/AuthenticateByName") else { throw NetworkSourceError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(#"MediaBrowser Client="InfuseiPad", Device="iPad", DeviceId="infuseipad-client", Version="0.2.0""#, forHTTPHeaderField: "X-Emby-Authorization")
        let payload = ["Username": username, "Pw": password]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw http.statusCode == 401 ? NetworkSourceError.authFailed : NetworkSourceError.httpError(http.statusCode)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["AccessToken"] as? String,
              let user = json["User"] as? [String: Any],
              let userId = user["Id"] as? String else {
            throw NetworkSourceError.authFailed
        }
        return (userId, token)
    }

    static func fetchJellyfinLibrary(serverURL: String, userId: String, token: String) async throws -> [RemoteMediaEntry] {
        let cleanBase = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(cleanBase)/Users/\(userId)/Items?Recursive=true&IncludeItemTypes=Movie,Episode&Fields=Overview,ProductionYear,RunTimeTicks&Limit=200") else {
            throw NetworkSourceError.invalidURL
        }
        var req = URLRequest(url: url)
        req.setValue(token, forHTTPHeaderField: "X-Emby-Token")

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw NetworkSourceError.httpError(http.statusCode)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["Items"] as? [[String: Any]] else {
            return []
        }

        return items.compactMap { item in
            guard let id = item["Id"] as? String,
                  let name = item["Name"] as? String else { return nil }
            let ticks = (item["RunTimeTicks"] as? Double) ?? 0
            let duration = ticks / 10_000_000.0
            let streamURL = "\(cleanBase)/Videos/\(id)/stream?static=true&api_key=\(token)"
            let posterURL = "\(cleanBase)/Items/\(id)/Images/Primary?maxWidth=600"
            let backdropURL = "\(cleanBase)/Items/\(id)/Images/Backdrop?maxWidth=1280"
            return RemoteMediaEntry(
                name: name,
                urlString: streamURL,
                isDirectory: false,
                sizeBytes: 0,
                overview: item["Overview"] as? String,
                year: item["ProductionYear"] as? Int,
                duration: duration,
                posterURLString: posterURL,
                backdropURLString: backdropURL,
                headers: nil
            )
        }
    }
}

private final class WebDAVXMLParser: NSObject, XMLParserDelegate {
    private let baseURL: URL
    private let headers: [String: String]?
    private var entries: [RemoteMediaEntry] = []

    private var currentElement = ""
    private var currentHref = ""
    private var currentDisplayName = ""
    private var currentSize: Int64 = 0
    private var currentIsDir = false
    private var insideResponse = false

    init(baseURL: URL, headers: [String: String]?) {
        self.baseURL = baseURL
        self.headers = headers
    }

    func parse(data: Data) -> [RemoteMediaEntry] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return entries
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let local = elementName.components(separatedBy: ":").last?.lowercased() ?? elementName.lowercased()
        currentElement = local
        if local == "response" {
            insideResponse = true
            currentHref = ""
            currentDisplayName = ""
            currentSize = 0
            currentIsDir = false
        } else if insideResponse && local == "collection" {
            currentIsDir = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideResponse else { return }
        switch currentElement {
        case "href": currentHref += string
        case "displayname": currentDisplayName += string
        case "getcontentlength":
            if let val = Int64(string.trimmingCharacters(in: .whitespacesAndNewlines)) {
                currentSize = val
            }
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.components(separatedBy: ":").last?.lowercased() ?? elementName.lowercased()
        if local == "response" {
            insideResponse = false
            let href = currentHref.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !href.isEmpty,
                  let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL else { return }
            // Skip self directory entry
            if resolved.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ==
               baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) {
                return
            }
            let cleanName = currentDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = cleanName.isEmpty ? resolved.lastPathComponent : cleanName
            if currentIsDir || FilenameParser.isVideoFile(resolved) {
                var finalURL = resolved.absoluteString
                if let authHeader = headers?["Authorization"],
                   authHeader.hasPrefix("Basic "),
                   let decoded = Data(base64Encoded: String(authHeader.dropFirst(6))),
                   let creds = String(data: decoded, encoding: .utf8),
                   var comps = URLComponents(url: resolved, resolvingAgainstBaseURL: false) {
                    let parts = creds.split(separator: ":", maxSplits: 1).map(String.init)
                    comps.user = parts.first
                    if parts.count > 1 { comps.password = parts[1] }
                    finalURL = comps.url?.absoluteString ?? finalURL
                }
                entries.append(RemoteMediaEntry(
                    name: name,
                    urlString: finalURL,
                    isDirectory: currentIsDir,
                    sizeBytes: currentSize,
                    overview: nil,
                    year: nil,
                    duration: 0,
                    posterURLString: nil,
                    backdropURLString: nil,
                    headers: headers
                ))
            }
        }
    }
}
