import Foundation

struct MessageHit: Identifiable, Hashable {
    var id: Int
    var sent: String
    var contact: String
    var keyword: String
    var line: String
    var body: String
    var fromMe: Bool
    var service: String
    var attachment: Bool
}

enum MessageDirection: Int {
    case any, sent, received
}

enum MessageService: Int {
    case any, iMessage, sms, rcs
}

struct MessageCriteria {
    var keywords: [String] = []
    var matchAll = true
    var contact = ""
    var chat = ""
    var from = Date()
    var to = Date()
    var direction = MessageDirection.any
    var service = MessageService.any
    var attachmentsOnly = false
    var skipReactions = true
}

enum MessagesQuery {
    static let messagesURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Messages/chat.db")

    static var canRead: Bool {
        FileManager.default.isReadableFile(atPath: messagesURL.path)
    }

    static func fetch(_ criteria: MessageCriteria) throws -> [MessageHit] {
        guard canRead else { throw QueryError.noAccess }
        let output = try run(sql(criteria))
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let rows = try JSONDecoder().decode([Row].self, from: Data(trimmed.utf8))
        let messages = rows.map { row in
            MessageHit(
                id: 0,
                sent: display(row.sent),
                contact: row.contact,
                keyword: "",
                line: "",
                body: row.body,
                fromMe: row.mine != 0,
                service: row.service,
                attachment: row.attachment != 0
            )
        }
        return expand(messages, keywords: criteria.keywords)
    }

    /// One result row for each time a keyword occurs. A message that contains three keywords becomes three lines.
    private static func expand(_ messages: [MessageHit], keywords: [String]) -> [MessageHit] {
        let words = keywords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var hits: [MessageHit] = []
        for message in messages {
            let matches = occurrences(in: message.body, words: words)
            if matches.isEmpty {
                var row = message
                row.line = firstLine(message.body)
                hits.append(row)
                continue
            }
            for match in matches {
                var row = message
                row.keyword = match.keyword
                row.line = match.line
                hits.append(row)
            }
        }
        for index in hits.indices {
            hits[index].id = index
        }
        return hits
    }

    private static func occurrences(in body: String, words: [String]) -> [(keyword: String, line: String)] {
        guard !words.isEmpty else { return [] }
        var found: [(keyword: String, line: String)] = []
        for word in words {
            var search = body.startIndex
            while search < body.endIndex,
                  let range = body.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: search..<body.endIndex) {
                found.append((word, line(of: body, around: range)))
                search = range.upperBound
            }
        }
        return found
    }

    private static func line(of body: String, around range: Range<String.Index>) -> String {
        let lineStart = body[..<range.lowerBound].lastIndex(where: \.isNewline).map { body.index(after: $0) } ?? body.startIndex
        let lineEnd = body[range.upperBound...].firstIndex(where: \.isNewline) ?? body.endIndex
        let raw = body[lineStart..<lineEnd]
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > 180 else { return trimmed }
        let windowStart = body.index(range.lowerBound, offsetBy: -70, limitedBy: lineStart) ?? lineStart
        let windowEnd = body.index(range.upperBound, offsetBy: 70, limitedBy: lineEnd) ?? lineEnd
        var snippet = String(body[windowStart..<windowEnd]).trimmingCharacters(in: .whitespaces)
        if windowStart > lineStart { snippet = "…" + snippet }
        if windowEnd < lineEnd { snippet += "…" }
        return snippet
    }

    private static func firstLine(_ body: String) -> String {
        let line = body.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline).first.map(String.init) ?? body
        return line.trimmingCharacters(in: .whitespaces)
    }

    private struct Row: Decodable {
        var sent: String
        var contact: String
        var body: String
        var mine: Int
        var service: String
        var attachment: Int
    }

    private static func run(_ sql: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = ["-readonly", "-ifexists", "-json", "-batch", "-noinit", messagesURL.path, sql]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()
        let out = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            let lowered = err.lowercased()
            if lowered.contains("authorization") || lowered.contains("permission") || lowered.contains("unable to open") || lowered.contains("operation not permitted") {
                throw QueryError.noAccess
            }
            throw QueryError.failed(err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "The search did not finish." : err.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return out
    }

    private static func sql(_ criteria: MessageCriteria) -> String {
        var clauses = [dateClause(criteria.from, criteria.to)]
        let words = criteria.keywords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let contact = criteria.contact.trimmingCharacters(in: .whitespacesAndNewlines)
        let chat = criteria.chat.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty {
            let parts = words.map { "IFNULL(message.text, '') LIKE \(like($0))" }
            if criteria.matchAll {
                clauses.append(contentsOf: parts)
            } else {
                clauses.append("(" + parts.joined(separator: " OR ") + ")")
            }
        }
        if !contact.isEmpty {
            clauses.append("IFNULL(handle.id, '') LIKE \(like(contact))")
        }
        if !chat.isEmpty {
            let pattern = like(chat)
            clauses.append("""
            EXISTS (
                SELECT 1 FROM chat_message_join
                JOIN chat ON chat.ROWID = chat_message_join.chat_id
                WHERE chat_message_join.message_id = message.ROWID
                  AND (IFNULL(chat.chat_identifier, '') LIKE \(pattern) OR IFNULL(chat.display_name, '') LIKE \(pattern))
            )
            """)
        }
        switch criteria.direction {
        case .any: break
        case .sent: clauses.append("message.is_from_me = 1")
        case .received: clauses.append("message.is_from_me = 0")
        }
        switch criteria.service {
        case .any: break
        case .iMessage: clauses.append("message.service = 'iMessage'")
        case .sms: clauses.append("message.service = 'SMS'")
        case .rcs: clauses.append("message.service = 'RCS'")
        }
        if criteria.attachmentsOnly {
            clauses.append("IFNULL(message.cache_has_attachments, 0) = 1")
        }
        if criteria.skipReactions {
            clauses.append("(message.associated_message_type IS NULL OR message.associated_message_type = 0)")
        }
        return """
        SELECT
            datetime(
                CASE
                    WHEN message.date > 10000000000 THEN message.date / 1000000000 + 978307200
                    ELSE message.date + 978307200
                END,
                'unixepoch', 'localtime'
            ) AS sent,
            COALESCE(handle.id, '') AS contact,
            COALESCE(message.text, '') AS body,
            COALESCE(message.is_from_me, 0) AS mine,
            COALESCE(message.service, '') AS service,
            COALESCE(message.cache_has_attachments, 0) AS attachment
        FROM message
        LEFT JOIN handle ON message.handle_id = handle.ROWID
        WHERE \(clauses.joined(separator: " AND "))
        ORDER BY message.date DESC
        LIMIT 500
        """
    }

    private static func dateClause(_ from: Date, _ to: Date) -> String {
        let startApple = apple(from)
        let endApple = apple(to)
        return """
        (
            (message.date > 10000000000 AND message.date BETWEEN \(startApple.nanos) AND \(endApple.nanos))
            OR (message.date > 0 AND message.date <= 10000000000 AND message.date BETWEEN \(startApple.seconds) AND \(endApple.seconds))
        )
        """
    }

    private static func apple(_ date: Date) -> (seconds: Int64, nanos: Int64) {
        let seconds = Int64(date.timeIntervalSince1970 - 978307200)
        return (seconds, seconds * 1_000_000_000)
    }

    private static func like(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
            .replacingOccurrences(of: "'", with: "''")
        return "'%\(escaped)%' ESCAPE '\\'"
    }

    private static func display(_ raw: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let date = parser.date(from: raw) else { return raw }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

enum QueryError: LocalizedError {
    case noAccess
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noAccess:
            return "iSearch needs Full Disk Access to read Messages."
        case .failed(let message):
            return message
        }
    }
}
