import SwiftUI

struct TileGlyph: View {
    let item: PulseItem
    var size: CGFloat
    var body: some View {
        if item.id == "bluetooth" {
            Path { p in
                p.move(to:CGPoint(x:2,y:6))
                p.addLine(to:CGPoint(x:14,y:18))
                p.addLine(to:CGPoint(x:8,y:24))
                p.addLine(to:CGPoint(x:8,y:0))
                p.addLine(to:CGPoint(x:14,y:6))
                p.addLine(to:CGPoint(x:2,y:18))
            }.stroke(style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round))
                .frame(width:16,height:24).scaleEffect(size/40).frame(width:size,height:size)
        } else if let symbol = item.symbol {
            Image(systemName:symbol).font(.system(size:size * 0.60,weight:.medium))
                .frame(width:size,height:size)
        } else {
            Image(nsImage:NSWorkspace.shared.icon(forFile:item.destination.path))
                .resizable().scaledToFit().frame(width:size,height:size)
        }
    }
}

struct OpeningWave: ViewModifier {
    let started: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func delay(for index: Int) -> Double {
        // Travel from the menu bar corner across each four-column row.
        min(0.20, 0.025 + Double(index / 4) * 0.052 + Double(3 - index % 4) * 0.016)
    }

    func body(content: Content) -> some View {
        let visible = started || reduceMotion
        return content
            .scaleEffect(visible ? 1 : 0.84)
            .offset(y: visible ? 0 : -9)
            .opacity(visible ? 1 : 0)
            .animation(reduceMotion ? nil : .spring(duration:0.28,bounce:0.12).delay(delay), value:visible)
    }
}

struct BoardView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started = false
    var instant = false
    @ObservedObject var model: Inbox
    @ObservedObject var board: Board
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("panelBackgroundOpacity") private var backgroundOpacity = 0.62
    @State private var editing = false
    @State private var query = ""
    @State private var hovered: String?
    var body: some View {
        VStack(spacing:7) {
            if editing {
                HStack {
                    Text("Edit Controls").font(.system(size:15,weight:.semibold))
                    Spacer()
                    Button("Done") { editing = false; query = "" }.buttonStyle(.glassProminent)
                }.padding(.horizontal,14).padding(.top,12)
                editor
            } else {
                InboxPanel(model:model)
                Divider().padding(.horizontal,14)
                HStack {
                    Text("Quick Access").font(.system(size:15,weight:.semibold))
                    Spacer()
                    Button("Edit") { board.catalog = PulseItem.catalog(); editing = true }
                        .buttonStyle(.glass).controlSize(.small).help("Edit Controls")
                }.padding(.horizontal,14)
                tiles.padding(.bottom,12)
            }
        }
        .frame(width:388,height:514,alignment:.top)
        .background {
            let shape = RoundedRectangle(cornerRadius:24,style:.continuous)
            if reduceTransparency {
                shape.fill(Color(nsColor:.windowBackgroundColor))
            } else {
                shape.fill(Color(nsColor:.windowBackgroundColor).opacity(min(1,max(0,backgroundOpacity))))
                    .glassEffect(.clear,in:shape)
            }
        }
        .scaleEffect(started || instant || reduceMotion ? 1 : 0.95, anchor:.topTrailing)
        .opacity(started || instant || reduceMotion ? 1 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration:0.19), value:started)
        .task {
            if !reduceMotion && !instant {
                do { try await Task.sleep(for:.milliseconds(16)) } catch { return }
            }
            started = true
        }
        .onExitCommand { model.dismiss() }
    }
    private var tiles: some View {
        ScrollView {
            if board.chosen.isEmpty {
                ContentUnavailableView("Choose your controls",systemImage:"square.grid.2x2",description:Text("Use Edit Controls to add apps and settings.")).padding(.top,60)
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:4),spacing:5) {
                ForEach(Array(board.chosen.enumerated()),id:\.element.id) { index,item in
                    tile(item)
                    .modifier(OpeningWave(started:started || instant,delay:OpeningWave.delay(for:index)))
                }
            }.padding(.horizontal,10).padding(.top,4)
        }.frame(maxHeight:.infinity)
    }
    private func tile(_ item: PulseItem) -> some View {
        let badge = item.badgeSource.flatMap { model.badges[$0] }
        return Button { model.openTile(item,false) } label: {
            VStack(spacing:3) {
                TileGlyph(item:item,size:29)
                    .frame(width:43,height:43)
                    .background(Color.primary.opacity(hovered == item.id ? 0.17 : 0.075),in:Circle())
                    .overlay(Circle().stroke(Color.primary.opacity(0.10),lineWidth:0.6))
                    .overlay(alignment:.topTrailing) {
                        if let badge,badge != .none && badge != .unavailable {
                            CountCircle(badge:badge,compact:true).offset(x:5,y:-2)
                        }
                    }
                Text(verbatim:item.title).font(.system(size:11,weight:.medium))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.82)
                    .frame(maxWidth:.infinity,minHeight:26,alignment:.top)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 ? item.id : nil }
        .help(item.system ? "Open "+item.title+" settings" : "Open "+item.title+" menu or app")
        .contextMenu {
            if !item.system { Button("Open App") { model.openTile(item,true) } }
            Button("Move Earlier") { board.shift(item.id,-1) }.disabled(board.keys.first == item.id)
            Button("Move Later") { board.shift(item.id,1) }.disabled(board.keys.last == item.id)
            Button("Remove from Pulse") { board.set(item.id,false) }
        }
    }
    private var editor: some View {
        VStack(alignment:.leading,spacing:10) {
            TextField("Search apps and controls",text:$query).textFieldStyle(.roundedBorder)
            Text("Switches show or hide shortcuts in Pulse only.").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach([true,false],id:\.self) { system in
                        let items = board.catalog.filter { $0.system == system && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)) }
                        if !items.isEmpty {
                            Text(system ? "System Settings" : "Applications").font(.headline)
                                .frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,9)
                            ForEach(items) { item in
                                HStack(spacing:10) {
                                    TileGlyph(item:item,size:24)
                                    Toggle(item.title,isOn:Binding(get:{board.keys.contains(item.id)},set:{board.set(item.id,$0)}))
                                        .toggleStyle(.switch).controlSize(.small)
                                }.frame(height:33)
                                Divider()
                            }
                        }
                    }
                    if !query.isEmpty && !board.catalog.contains(where:{$0.title.localizedCaseInsensitiveContains(query)}) {
                        Text("No matching controls").padding()
                    }
                }
            }
        }.padding(.horizontal,14).padding(.bottom,16)
    }
}
