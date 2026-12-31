import AppKit
import SwiftUI
import SQLite3
@main struct Tests {
    @MainActor static func main() {
        let bounds = NSRect(x:0,y:0,width:1200,height:800)
        let size = NSSize(width:388,height:514)
        for edge in ["Top","Bottom","Right","Left"] {
            let icon = NSRect(x:edge == "Right" ? 1130:20,y:edge == "Top" ? 730:20,width:50,height:50)
            let dock = DockAnchor(pid:0,edge:edge,frames:[NSStringFromRect(icon)])
            let panel = NSRect(origin:dock.origin(in:bounds,size:size)!,size:size)
            precondition(bounds.contains(panel) && !panel.intersects(icon))
        }
        let wave = (0..<100).map { OpeningWave.delay(for:$0) }
        precondition(wave[3] < wave[0] && wave[0] < wave[7] && wave[7] < wave[11])
        precondition(wave.allSatisfy { (0...0.20).contains($0) })
        precondition(Badge.aggregate([.count(4,false),.count(1,false),.none,.unavailable]) == .count(5,false))
        precondition(Badge.aggregate([.count(4,false),.activity]) == .count(4,true))
        precondition(Badge.aggregate([.unavailable]) == .unavailable)
        precondition(Badge.aggregate([.none,.unavailable]) == .none)
        let sample = SharedBadges(values:["_access":"yes","com.apple.MobileSMS":"4","com.tinyspeck.slackmacgap":"1","com.apple.mobilephone":"0"])
        let actual = dockBadges([.messages,.slack,.phone,.mail],shared:sample)
        precondition(actual[.messages] == .count(4,false) && actual[.slack] == .count(1,false))
        precondition(actual[.phone] == Badge.none && actual[.mail] == .unavailable)
        precondition(Badge(nil) == .none)
        precondition(Badge("0") == .none)
        precondition(Badge("•") == .activity)
        precondition(Badge("99+").label == "99+")
        precondition(Badge("42").increased(from:Badge("41")))
        precondition(Badge("1").increased(from:.none))
        precondition(!Badge("2").increased(from:.unavailable))
        precondition(!Badge("2").increased(from:Badge("3")))
        precondition(!Badge("2").increased(from:Badge("2")))
        precondition(Badge("other").label == "•")
        precondition(NSImage(systemSymbolName:"phone.bubble.fill",accessibilityDescription:nil) != nil)
        let dbURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dbURL) }
        var db: OpaquePointer?
        precondition(sqlite3_open(dbURL.path,&db) == SQLITE_OK)
        precondition(sqlite3_exec(db,"""
        CREATE TABLE chat(chat_identifier TEXT,style INTEGER);
        CREATE TABLE message(text TEXT,is_from_me INTEGER,is_read INTEGER,date INTEGER,attributedBody BLOB,associated_message_type INTEGER,item_type INTEGER);
        CREATE TABLE chat_message_join(chat_id INTEGER,message_id INTEGER);
        INSERT INTO chat VALUES('test1',45),('test2',45),('test1',43);
        INSERT INTO message VALUES ('Older',0,1,10,NULL,0,0),('On my way',0,0,20,NULL,0,0),('Other conversation',1,0,30,NULL,0,0),('Group',0,0,40,NULL,0,0),('Reaction',0,0,50,NULL,2000,0);
        INSERT INTO chat_message_join VALUES (1,1),(1,2),(2,3),(3,4),(1,5);
        """,nil,nil,nil) == SQLITE_OK)
        let first = Preview.latest(address:"test1",file:dbURL)
        precondition(first.text == "On my way" && first.state == .unread)
        precondition(Preview.latest(address:"test2",file:dbURL).state == .sent)
        precondition(Preview.latest(address:"absent",file:dbURL).state == .unknown)
        precondition(sqlite3_exec(db,"UPDATE message SET is_read=1 WHERE rowid=2",nil,nil,nil) == SQLITE_OK)
        sqlite3_close(db)
        precondition(Preview.latest(address:"test1",file:dbURL).state == .read)
        let dm = SlackDM.Message(text:"Looks good",ts:"100.123",user:"U1")
        func testSlack(_ marker:String?) -> Preview {
            SlackDM(ok:true,channel:.init(is_im:true,user:"U1",last_read:marker,latest:dm)).preview()
        }
        precondition(testSlack("100.100").state == .unread)
        precondition(testSlack("100.123").state == .read)
        precondition(testSlack(nil).state == .unknown)
        let suite = "test.pulse." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let board = Board(store:defaults)
        let installed = Set(board.catalog.map(\.id))
        precondition(board.chosen.map(\.id) == PulseItem.initial.filter(installed.contains))
        precondition(board.chosen.contains { $0.id == "wifi" })
        precondition(Set(board.catalog.map(\.id)).count == board.catalog.count)
        for tile in board.catalog {
            if let symbol = tile.symbol {
                precondition(NSImage(systemSymbolName:symbol, accessibilityDescription:nil) != nil, symbol)
            }
        }
        board.set("wifi",false)
        precondition(!Board(store:defaults).keys.contains("wifi"))
        board.set("wifi",true)
        board.set("wifi",true)
        board.shift("wifi",-1)
        precondition(Board(store:defaults).keys.dropLast().last == "wifi")
        board.keys = PulseItem.initial
        let model = Inbox(store:defaults)
        precondition(model.sources == Source.initial && model.sources.last == .phone)
        model.setSource(.mail,enabled:true)
        model.setSource(.phone,enabled:false)
        precondition(Inbox(store:defaults).sources == [.whatsapp,.messages,.slack,.mail])
        model.setSource(.mail,enabled:false)
        model.setSource(.phone,enabled:true)
        model.record([.slack: .unavailable])
        model.record([.slack: .count(2,false)])
        precondition(model.changes.isEmpty)
        for n in 3...38 { model.record([.slack:.count(n,false)]) }
        precondition(model.changes.count == 30 && model.changes.first?.badge.label == "38")
        print("Passed Messages, Slack, and history tests")
        if let path = ProcessInfo.processInfo.environment["RENDER_SAMPLE"] {
            _ = NSApplication.shared
            model.access = true
            board.keys = Array(PulseItem.initial.prefix(8))
            model.badges = [.whatsapp:Badge("99+"),.slack:Badge("1"),.messages:Badge("59"),.phone:Badge("2")]
            model.favorites = [Favorite(name:"Alex",address:"test1"),Favorite(name:"Sam",address:"test2",slack:true)]
            model.previews[model.favorites[0].id] = Preview(text:"On my way. See you in ten minutes!",state:.unread,date:Date().addingTimeInterval(-300))
            model.previews[model.favorites[1].id] = Preview(text:"I’ll bring the notes for our meeting.",state:.read,date:Date().addingTimeInterval(-900))
            let host = NSHostingView(rootView:BoardView(instant:true,model:model,board:board).padding(16).background(LinearGradient(colors:[.indigo,.teal],startPoint:.topLeading,endPoint:.bottomTrailing)).environment(\.colorScheme,.dark))
            host.frame = NSRect(origin:.zero,size:host.fittingSize)
            host.layoutSubtreeIfNeeded()
            if let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds) {
                host.cacheDisplay(in:host.bounds,to:bitmap)
                try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:path))
            }
        }
        print("Passed badge and control tests")
    }
}
