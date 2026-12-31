import Foundation
import SQLite3

struct Favorite: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var address: String
    var slack = false
}

struct Preview: Equatable {
    enum State: String { case unread = "Unread", read = "Read", sent = "Sent", unknown = "Unknown" }
    let text: String
    let state: State
    var date: Date? = nil

    static func latest(address: String?, file: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Messages/chat.db")) -> Preview {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard address?.isEmpty != true, sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            return Preview(text:"Messages access unavailable", state:.unknown)
        }
        // Match a single exact direct conversation. Never select group messages.
        let sql = """
            SELECT m.text, m.is_from_me, m.is_read, m.date, m.attributedBody
            FROM chat c JOIN chat_message_join j ON j.chat_id=c.ROWID
            JOIN message m ON m.ROWID=j.message_id
            WHERE (?1 IS NULL OR c.chat_identifier = ?1 COLLATE NOCASE) AND c.style=45
              AND m.associated_message_type=0 AND m.item_type=0
            ORDER BY m.date DESC, m.ROWID DESC LIMIT 1
            """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db,sql,-1,&statement,nil) == SQLITE_OK,
              address.map({ sqlite3_bind_text(statement,1,$0,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self)) == SQLITE_OK }) ?? true
        else { return Preview(text:"Messages format unavailable",state:.unknown) }
        let result = sqlite3_step(statement)
        guard result == SQLITE_ROW else {
            return Preview(text: result == SQLITE_DONE ? "No matching direct conversation" : "Messages unavailable",state:.unknown)
        }
        let sent = sqlite3_column_int(statement,1) == 1
        let state: State = sent ? .sent : sqlite3_column_type(statement,2) == SQLITE_NULL ? .unknown :
            sqlite3_column_int(statement,2) == 1 ? .read : .unread
        var body = sqlite3_column_text(statement,0).map { String(cString:$0) } ?? ""
        if body.isEmpty, let blob = sqlite3_column_blob(statement,4) {
            let length = Int(sqlite3_column_bytes(statement,4))
            if length > 0 && length < 1_000_000 {
                let data = Data(bytes:blob,count:length)
                if let attributed = try? NSKeyedUnarchiver.unarchivedObject(ofClass:NSAttributedString.self,from:data) {
                    body = attributed.string
                }
            }
        }
        let time = sqlite3_column_double(statement,3)
        let date = time > 0 ? Date(timeIntervalSinceReferenceDate:time > 1e12 ? time/1e9 : time) : nil
        body = body.replacingOccurrences(of:"\u{fffc}",with:"").trimmingCharacters(in:.whitespacesAndNewlines)
        return Preview(text:body.isEmpty ? "Preview unavailable" : String(body.prefix(300)),state:state,date:date)
    }
}

struct SlackDM: Decodable {
    struct Message: Decodable { let text: String?; let ts: String; let user: String? }
    struct Channel: Decodable {
        let is_im: Bool?
        let user: String?
        let last_read: String?
        let latest: Message?
    }
    let ok: Bool
    let channel: Channel?

    func preview() -> Preview {
        guard ok, let dm = channel, dm.is_im == true, let message = dm.latest,
              let ts = Double(message.ts) else {
            return Preview(text:"Direct message unavailable",state:.unknown)
        }
        var state = Preview.State.unknown
        if let sender = message.user, let peer = dm.user {
            if sender != peer { state = .sent }
            else if let marker = dm.last_read, let read = Double(marker) {
                state = ts > read ? .unread : .read
            }
        }
        let text = message.text ?? ""
        return Preview(text:text.isEmpty ? "Preview unavailable" : String(text.prefix(300)),
                       state:state,date:Date(timeIntervalSince1970:ts))
    }

    static func fetch(channel:String, token:String) async -> Preview {
        guard token.hasPrefix("xoxp-") else { return Preview(text:"Connect Slack in Favorites",state:.unknown) }
        guard channel.range(of:"^D[A-Z0-9]+$",options:.regularExpression) != nil,
              let url = URL(string:"https://slack.com/api/conversations.info?channel=" + channel)
        else { return Preview(text:"Check the Slack DM ID",state:.unknown) }
        var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:10)
        request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        let session = URLSession(configuration:.ephemeral)
        defer { session.invalidateAndCancel() }
        do {
            let (data,response) = try await session.data(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 429 {
                return Preview(text:"Slack rate limit. Try again later.",state:.unknown)
            }
            return try JSONDecoder().decode(SlackDM.self,from:data).preview()
        } catch { return Preview(text:"Slack unavailable",state:.unknown) }
    }
}
