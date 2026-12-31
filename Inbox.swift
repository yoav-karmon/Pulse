import SwiftUI

enum Source: String, CaseIterable, Identifiable {
    case whatsapp = "WhatsApp", messages = "Messages", slack = "Slack"
    case phone = "Phone", facetime = "FaceTime", mail = "Mail", calendar = "Calendar", reminders = "Reminders"
    static let initial: [Source] = [.whatsapp,.messages,.slack,.phone]
    var id: String { rawValue }
    var path: String { (self == .whatsapp || self == .slack ? "" : "/System") + "/Applications/" + rawValue + ".app" }
    var icon: NSImage { NSWorkspace.shared.icon(forFile:path) }
}

struct Change: Identifiable {
    let id = UUID()
    let source: Source
    let badge: Badge
    let time: Date
}
@MainActor final class Inbox: ObservableObject {
    private let store: UserDefaults
    @Published private(set) var sources: [Source]
    init(store: UserDefaults = .standard) {
        self.store = store
        let saved = store.stringArray(forKey:"notificationApps") ?? Source.initial.map(\.rawValue)
        sources = Source.allCases.filter { saved.contains($0.rawValue) }
    }
    func setSource(_ source:Source, enabled:Bool) {
        sources = Source.allCases.filter { $0 == source ? enabled : sources.contains($0) }
        store.set(sources.map(\.rawValue),forKey:"notificationApps")
    }
    @Published var badges = [Source:Badge]()
    @Published var changes = [Change]()
    @Published var favorites = (try? JSONDecoder().decode([Favorite].self,from:UserDefaults.standard.data(forKey:"favorites") ?? Data())) ?? []
    @Published var previews = [UUID:Preview]()
    @Published var token = ""
    @Published var adding = false
    @Published var access = AXIsProcessTrusted()
    @Published var notice = ""
    var requestAccess: () -> Void = {}
    var openTile: (PulseItem,Bool) -> Void = { _,_ in }
    var openCenter: () -> Void = {}
    var openSettings: () -> Void = {}
    var dismiss: () -> Void = {}
    var total:Badge { Badge.aggregate(sources.map{badges[$0] ?? .unavailable}) }
    func poll() {
        let shared = SharedBadges.current()
        access = shared?.trusted == true || AXIsProcessTrusted()
        let tracked = Set(sources + Source.initial)
        record(dockBadges(tracked,shared:shared))
    }
    func record(_ next:[Source:Badge]) {
        for source in Source.allCases {
            guard let new = next[source],let old = badges[source],new != old,
                  new != .unavailable,old != .unavailable else { continue }
            guard sources.contains(source) else { continue }
            changes.insert(Change(source:source,badge:new,time:Date()),at:0)
        }
        changes = Array(changes.prefix(30))
        if badges != next { badges = next }
    }
    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(favorites),forKey:"favorites")
    }
    func fetch(_ person: Favorite) async {
        let preview: Preview
        if person.slack { preview = await SlackDM.fetch(channel:person.address, token:token) }
        else { preview = await Task.detached { Preview.latest(address:person.address) }.value }
        if !Task.isCancelled && favorites.contains(person) { previews[person.id] = preview }
    }
    func launch(_ source: Source) {
        dismiss()
        NSWorkspace.shared.openApplication(at:URL(fileURLWithPath:source.path),configuration:.init())
    }
}

struct CountCircle: View {
    let badge: Badge
    var compact = false

    var body: some View {
        let diameter: CGFloat = (compact ? 18 : 22) + CGFloat(min(2, max(0, badge.label.count - 2))) * 5
        if badge != .none {
            Text(badge.label)
                .font(.system(size:compact ? 10 : 12, weight:.bold, design:.rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.62)
                .foregroundStyle(.white)
                .padding(.horizontal,2)
                .frame(width:diameter,height:diameter)
                .background(badge == .unavailable ? Color.gray : Color.red, in:Circle())
                .accessibilityLabel(badge == .unavailable ? "Badge unavailable" : badge == .activity ? "New activity" : badge.label)
        }
    }
}

struct InboxPanel: View {
    @ObservedObject var model: Inbox
    @State private var name = ""
    @State private var address = ""
    @State private var slack = false
    @State private var showHistory = false
    @State private var refresh = 0
    @State private var connect = false
    @State private var draft = ""
    private var cleanName: String { name.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var cleanID: String { address.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var invalid: Bool {
        cleanName.isEmpty || cleanID.isEmpty || model.favorites.contains{ $0.slack == slack && $0.address == cleanID } ||
        (slack && cleanID.range(of:"^D[A-Z0-9]+$",options:.regularExpression) == nil)
    }

    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:9) {
                Text("Notifications").font(.system(size:15,weight:.semibold))
                if model.total != .unavailable {CountCircle(badge:model.total,compact:true)}
                Spacer()
                Button { model.poll(); refresh += 1 } label: { Image(systemName:"arrow.clockwise") }.help("Refresh")
                Menu {
                    Section("Show in Notifications") {
                        ForEach(Source.allCases) { source in
                            Toggle(source.rawValue, isOn:Binding(get:{ model.sources.contains(source) }, set:{
                                model.setSource(source,enabled:$0)
                                model.poll()
                            }))
                        }
                    }
                    Divider()
                    Button("macOS Notification Settings…") { model.openSettings() }
                } label: { Image(systemName:"gearshape") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Notification options").help("Choose notification apps")
                Button { model.openCenter() } label: { Label("Show All",systemImage:"bell") }
                    .buttonStyle(.glass).help("Open Apple Notification Center")
            }.buttonStyle(.borderless).controlSize(.small)
            if model.sources.isEmpty {
                Text("Choose notification apps with the gear above.").font(.caption)
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:max(1,min(4,model.sources.count))),spacing:6) {
                ForEach(model.sources) { source in
                    let badge = model.badges[source] ?? .unavailable
                    Button { model.launch(source) } label: {
                        VStack(alignment:.leading,spacing:2) {
                            Image(nsImage:source.icon).resizable().frame(width:26,height:26)
                            Text(source.rawValue).font(.system(size:11,weight:.medium)).lineLimit(1).minimumScaleFactor(0.82)
                        }.padding(8).frame(maxWidth:.infinity,alignment:.leading)
                            .background(Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:11))
                            .overlay(alignment:.topTrailing) {
                                CountCircle(badge:badge).padding(5)
                            }
                    }.buttonStyle(.plain).help("Open " + source.rawValue)
                }
            }
            if !model.access {
                Button("Allow Accessibility to read Dock badges…") {
                    model.requestAccess()
                }
            } else if model.sources.contains(where: { model.badges[$0] == .unavailable }) {
                Text("A gray ? means no Dock badge is available.").font(.caption).foregroundStyle(.secondary)
            }
            if !model.notice.isEmpty { Text(model.notice).font(.caption).lineLimit(2) }
            if !model.adding {
                HStack {
                    Button { showHistory = false; model.adding = true } label: {
                        Label("Add favorite",systemImage:"plus")
                    }
                    Spacer()
                    Button { showHistory.toggle() } label: {
                        Label(showHistory ? "Hide history" : "History",systemImage:"clock.arrow.circlepath")
                    }
                }.buttonStyle(.borderless).controlSize(.small)
            }
            if showHistory || model.adding || !model.favorites.isEmpty {
                ScrollView { details }.frame(height:detailHeight)
            }
        }.padding(.horizontal,14).padding(.top,12).frame(width:388)
    }

    private var detailHeight: CGFloat {
        if model.adding || connect { return 170 }
        if showHistory { return model.changes.isEmpty ? 105 : 145 }
        let connection = model.favorites.contains(where: { $0.slack }) ? 30 : 0
        return CGFloat(min(144,model.favorites.count * 83 + connection))
    }

    @ViewBuilder private var details: some View {
        if showHistory { history } else { favorites }
    }

    private var favorites: some View {
        VStack(alignment:.leading,spacing:7) {
            if model.adding {
                Picker("App",selection:$slack) {
                    Text("Messages").tag(false)
                    Text("Slack").tag(true)
                }.onChange(of:slack) { _,_ in address = "" }
                TextField("Display name",text:$name)
                TextField(slack ? "Slack direct message ID (D…)" : "Phone with country code or iMessage email",text:$address)
                Text(slack ? "Use a direct message ID from your workspace." : "Messages requires Full Disk Access. Only the selected direct chat is queried.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel") { model.adding = false; name = ""; address = "" }
                    Button("Add") {
                        model.favorites.append(Favorite(name:cleanName,address:cleanID,slack:slack))
                        model.save(); model.adding = false; name = ""; address = ""
                    }.disabled(invalid).buttonStyle(.borderedProminent)
                }
            } else {
                if model.favorites.contains(where: { $0.slack }) {
                    DisclosureGroup("Slack connection",isExpanded:$connect) {
                        HStack {
                            SecureField("Session token",text:$draft)
                            Button("Connect") {
                                model.token = draft; draft = ""; refresh += 1; connect = false
                            }.disabled(!draft.hasPrefix("xoxp-"))
                            if !model.token.isEmpty {
                                Button("Disconnect") {
                                    model.token = ""; refresh += 1
                                    for p in model.favorites where p.slack { model.previews[p.id] = nil }
                                }
                            }
                        }
                        Text("Use a Slack user token with im:read. It stays in memory until quit.").font(.caption).foregroundStyle(.secondary)
                    }.font(.subheadline)
                }
                ForEach(model.favorites) { person in
                    favoriteRow(person).task(id:refresh) {
                        while !Task.isCancelled {
                            await model.fetch(person)
                            try? await Task.sleep(for:.seconds(person.slack ? 90 : 15))
                        }
                    }
                }
            }
        }
    }
    private func favoriteRow(_ person:Favorite) -> some View {
        let preview = model.previews[person.id]
        return VStack(alignment:.leading,spacing:2) {
            HStack {
                Image(nsImage:(person.slack ? Source.slack : Source.messages).icon).resizable().frame(width:18,height:18)
                Text(verbatim:person.name).font(.headline).lineLimit(1)
                Spacer()
                if let date = preview?.date { Text(date,style:.time).font(.caption).foregroundStyle(.secondary) }
                Text(preview?.state.rawValue ?? "…").font(.caption.bold()).foregroundStyle(preview?.state == .unread ? Color.primary : Color.secondary)
                Button { model.favorites.removeAll{$0.id == person.id}; model.previews[person.id] = nil; model.save() }
                    label: { Image(systemName:"minus.circle") }.buttonStyle(.borderless).controlSize(.small).help("Remove favorite")
            }
            Text(verbatim:preview?.text ?? "Checking…").lineLimit(2).frame(maxWidth:.infinity,alignment:.leading)
        }.padding(8).background(preview?.state == .unread ? Color.accentColor.opacity(0.09) : Color.primary.opacity(0.04),in:RoundedRectangle(cornerRadius:12))
    }
    private var history: some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Changes observed while Pulse is running. Clearing this list leaves your messages untouched.").font(.caption).foregroundStyle(.secondary)
            if model.changes.isEmpty {
                Text("No badge changes yet").frame(maxWidth:.infinity).padding(.vertical,36)
            } else {
                VStack {
                    ForEach(model.changes) { event in
                        HStack {
                            Text(event.source.rawValue).bold()
                            Text(event.badge == .none ? "Badge cleared" : "Badge " + event.badge.label)
                            Spacer()
                            Text(event.time,style:.time).foregroundStyle(.secondary)
                        }.padding(.vertical,4)
                    }
                }
                Button("Clear history") { model.changes.removeAll() }
            }
        }
    }
}
