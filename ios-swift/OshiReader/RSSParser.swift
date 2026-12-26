import Foundation

// MARK: - RSS XML Parser Helper
struct RssItem {
    var title: String = ""
    var link: String = ""
    var description: String = ""
    var author: String? = nil
    var pubDate: String? = nil
    var thumbnailUrl: String? = nil
}

class RSSParserDelegate: NSObject, XMLParserDelegate {
    private static let atomNamespace = "http://www.w3.org/2005/atom"
    private static let dublinCoreNamespace = "http://purl.org/dc/elements/1.1/"
    private static let mediaRSSNamespace = "http://search.yahoo.com/mrss/"
    private static let rdfNamespace = "http://www.w3.org/1999/02/22-rdf-syntax-ns#"
    private static let rssOneNamespace = "http://purl.org/rss/1.0/"
    private static let rssContentNamespace = "http://purl.org/rss/1.0/modules/content/"

    private let sourceURL: URL?

    var items = [RssItem]()
    private(set) var recognizedFeedRoot = false
    private var sawDocumentRoot = false
    private var elementStack = [String]()
    private var baseURLStack = [URL?]()
    private var currentItem: RssItem? = nil
    private var currentItemDepth: Int? = nil

    private var currentTitle = ""
    private var currentLink = ""
    private var currentLinkBaseURL: URL?
    private var currentRDFAboutLink = ""
    private var currentRDFAboutBaseURL: URL?
    private var currentPermalinkGuid = ""
    private var currentGuidBaseURL: URL?
    private var currentGuidCanBePermalink = false
    private var currentDescription = ""
    private var currentSummary = ""
    private var currentContent = ""
    private var currentAuthor = ""
    private var currentPublishedDate = ""
    private var currentUpdatedDate = ""
    private var currentThumbnailUrl: String? = nil
    private var currentThumbnailBaseURL: URL?
    private var currentThumbnailPriority = 0
    private var currentAtomLinkPriority = 0

    init(sourceURL: URL? = nil) {
        self.sourceURL = sourceURL
        super.init()
    }

    private let _dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.twoDigitStartDate = Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 1950, month: 1, day: 1)
        )
        return df
    }()
    private static let _dateFormats = [
        "E, d MMM yy HH:mm:ss z",
        "E, d MMM yy HH:mm z",
        "d MMM yy HH:mm:ss z",
        "d MMM yy HH:mm z",
        "E, d MMM yyyy HH:mm:ss Z",
        "E, d MMM yyyy HH:mm Z",
        "d MMM yyyy HH:mm:ss Z",
        "d MMM yyyy HH:mm Z",
        "yyyy-MM-dd'T'HH:mm:ssZ",
        "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
        "yyyy-MM-dd'T'HH:mm:ss'Z'",
        "yyyy-MM-dd"
    ]
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let rawElementName = (qName ?? elementName).lowercased()
        let localElementName = Self.feedElementName(
            elementName,
            namespaceURI: namespaceURI,
            qualifiedName: qName
        )
        elementStack.append(localElementName)
        let inheritedBaseURL = baseURLStack.last.flatMap { $0 } ?? sourceURL
        let xmlBase = attributeDict.first { $0.key.lowercased() == "xml:base" }?.value
        let elementBaseURL = xmlBase.flatMap {
            URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: inheritedBaseURL)?.absoluteURL
        } ?? inheritedBaseURL
        baseURLStack.append(elementBaseURL)
        if !sawDocumentRoot {
            sawDocumentRoot = true
            recognizedFeedRoot = ["rss", "feed"].contains(localElementName) ||
                (localElementName == "rdf" && namespaceURI?.lowercased() == Self.rdfNamespace) ||
                rawElementName == "rdf:rdf"
        }
        if currentItem == nil && (localElementName == "item" || localElementName == "entry") {
            currentItem = RssItem()
            currentItemDepth = elementStack.count
            currentTitle = ""
            currentLink = ""
            currentLinkBaseURL = nil
            currentRDFAboutLink = ""
            currentRDFAboutBaseURL = nil
            currentPermalinkGuid = ""
            currentGuidBaseURL = nil
            currentGuidCanBePermalink = false
            currentDescription = ""
            currentSummary = ""
            currentContent = ""
            currentAuthor = ""
            currentPublishedDate = ""
            currentUpdatedDate = ""
            currentThumbnailUrl = nil
            currentThumbnailBaseURL = nil
            currentThumbnailPriority = 0
            currentAtomLinkPriority = 0
            if localElementName == "item",
               namespaceURI?.lowercased() == Self.rssOneNamespace {
                currentRDFAboutLink = attributeDict.first { $0.key.lowercased() == "rdf:about" }?.value ?? ""
                currentRDFAboutBaseURL = elementBaseURL
            }
        }
        if currentItem != nil {
            let isDirectItemChild = elementStack.dropLast().last.map { $0 == "item" || $0 == "entry" } == true
            if isDirectItemChild,
                elementStack.dropLast().last == "item",
               localElementName == "guid" {
                let isPermaLink = attributeDict.first { $0.key.lowercased() == "ispermalink" }?.value
                currentGuidCanBePermalink = isPermaLink?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased() != "false"
                currentGuidBaseURL = elementBaseURL
            }
            if isDirectItemChild,
               localElementName == "link",
               attributeDict["href"] == nil {
                currentLinkBaseURL = elementBaseURL
            }
            if isDirectItemChild,
               localElementName == "link",
               let href = attributeDict["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !href.isEmpty,
               resolveWebURLString(href, baseURL: elementBaseURL) != nil {
                let rel = attributeDict["rel"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let priority: Int
                switch rel {
                case nil, "", "alternate": priority = 2
                case "self": priority = 1
                default: priority = 0
                }
                if priority > currentAtomLinkPriority {
                    currentLink = href
                    currentLinkBaseURL = elementBaseURL
                    currentAtomLinkPriority = priority
                }
            }
            if localElementName == "media:thumbnail",
               let url = attributeDict["url"],
               resolveWebURLString(url, baseURL: elementBaseURL) != nil,
               currentThumbnailPriority < 2 {
                currentThumbnailUrl = url
                currentThumbnailBaseURL = elementBaseURL
                currentThumbnailPriority = 2
            }
            if localElementName == "media:content",
               let url = attributeDict["url"],
               resolveWebURLString(url, baseURL: elementBaseURL) != nil,
               currentThumbnailPriority < 1,
               Self.mediaContentCanBeThumbnail(attributeDict) {
                currentThumbnailUrl = url
                currentThumbnailBaseURL = elementBaseURL
                currentThumbnailPriority = 1
            }
            if localElementName == "enclosure",
               let url = attributeDict["url"],
               resolveWebURLString(url, baseURL: elementBaseURL) != nil,
               attributeDict["type"]?
                   .trimmingCharacters(in: .whitespacesAndNewlines)
                   .lowercased()
                   .hasPrefix("image/") == true,
               currentThumbnailPriority < 1 {
                currentThumbnailUrl = url
                currentThumbnailBaseURL = elementBaseURL
                currentThumbnailPriority = 1
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        appendText(string)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard let string = String(data: CDATABlock, encoding: .utf8) else { return }
        appendText(string)
    }

    private func appendText(_ string: String) {
        let cleaned = string.trimmingCharacters(in: .newlines)
        guard currentItem != nil, !cleaned.isEmpty else { return }

        let itemIndex = currentItemDepth.map { $0 - 1 }
        let contentElement = itemIndex.flatMap { index in
            elementStack.index(after: index) < elementStack.endIndex
                ? elementStack[elementStack.index(after: index)]
                : nil
        }
        switch contentElement {
        case "title":       currentTitle += string
        case "link":        currentLink += cleaned
        case "guid" where currentGuidCanBePermalink: currentPermalinkGuid += cleaned
        case "description": currentDescription += string
        case "summary": currentSummary += string
        case "content": currentContent += string
        case "artist", "creator", "author":
            // Atom's structured person construct (<author><name>...</name>
            // <email>...</email></author>) nests text several levels below
            // `contentElement`, which stays pinned to "author" for every
            // descendant. Only capture the flat text form or the <name>
            // child so sibling <email>/<uri> text isn't concatenated in.
            let leaf = elementStack.last
            if leaf == contentElement || leaf == "name" {
                currentAuthor += string
            }
        case "pubdate", "published", "date": currentPublishedDate += cleaned
        case "updated": currentUpdatedDate += cleaned
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        defer {
            if !elementStack.isEmpty {
                elementStack.removeLast()
            }
            if !baseURLStack.isEmpty {
                baseURLStack.removeLast()
            }
        }
        let localElementName = Self.feedElementName(
            elementName,
            namespaceURI: namespaceURI,
            qualifiedName: qName
        )
        guard (localElementName == "item" || localElementName == "entry"),
              currentItemDepth == elementStack.count,
              var item = currentItem else { return }
        item.title = normalizedText(currentTitle)
        let explicitLink = currentLink.trimmingCharacters(in: .whitespacesAndNewlines)
        item.link = [
            (explicitLink, currentLinkBaseURL),
            (currentPermalinkGuid, currentGuidBaseURL),
            (currentRDFAboutLink, currentRDFAboutBaseURL)
        ]
            .compactMap { resolveWebURLString($0.0, baseURL: $0.1) }
            .first ?? ""
        item.description = [currentDescription, currentSummary, currentContent]
            .map(normalizedText)
            .first { !$0.isEmpty } ?? ""
        item.author = cleanDisplayText(currentAuthor)
        item.thumbnailUrl = currentThumbnailUrl.flatMap {
            resolveWebURLString($0, baseURL: currentThumbnailBaseURL)
        }

        let dateStrings = [currentPublishedDate, currentUpdatedDate]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let parsedDate = dateStrings.compactMap(parseDate).max()
        item.pubDate = parsedDate.map { iso8601String(from: $0) }

        items.append(item)
        currentItem = nil
        currentItemDepth = nil
    }

    private static func feedElementName(
        _ elementName: String,
        namespaceURI: String?,
        qualifiedName: String?
    ) -> String {
        let localName = elementName.lowercased()
        let namespace = namespaceURI?.lowercased()
        if namespace == atomNamespace { return localName }
        if namespace == dublinCoreNamespace,
           localName == "date" || localName == "creator" {
            return localName
        }
        if namespace == mediaRSSNamespace { return "media:\(localName)" }
        if namespace == rssContentNamespace, localName == "encoded" { return "content" }

        let normalized = (qualifiedName ?? elementName).lowercased()
        let parts = normalized.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return normalized }
        switch (parts[0], parts[1]) {
        case ("atom", let localName), ("rss", let localName):
            return localName
        case ("dc", "date"):
            return "date"
        case ("dc", "creator"):
            return "creator"
        default:
            return normalized
        }
    }

    private static func mediaContentCanBeThumbnail(_ attributes: [String: String]) -> Bool {
        let medium = attributes["medium"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let type = attributes["type"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let hasExplicitNonImageMedium = medium.map { $0 != "image" } ?? false
        let hasExplicitNonImageType = type.map { !$0.hasPrefix("image/") } ?? false
        return !hasExplicitNonImageMedium && !hasExplicitNonImageType
    }

    private func resolveWebURLString(_ rawValue: String, baseURL: URL? = nil) -> String? {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              let url = URL(string: value, relativeTo: baseURL ?? sourceURL)?.absoluteURL,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.host?.isEmpty == false else {
            return nil
        }
        return url.absoluteString
    }

    private func parseDate(_ value: String) -> Date? {
        for format in Self._dateFormats {
            _dateFormatter.dateFormat = format
            if let date = _dateFormatter.date(from: value) {
                return date
            }
        }
        return nil
    }

    private func normalizedText(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
