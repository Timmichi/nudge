import SwiftUI

// MARK: "Ideas for Noah": every hand-written idea by kind (Finch-style sections) under a sticky row of chips that jump
// to a section, and a row at the top that asks Nudge instead (the chat). Tapping an idea uses it.

struct SuggestionPicker: View {
    let who: String
    let friend: String
    @Binding var farAway: Set<String>
    let onPick: (Suggestion) -> Void
    /// "Ask Nudge for ideas": the picker closes and the chat opens.
    let onAsk: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Namespace private var jumpPill

    /// The chip that's on: "all" or a kind's id. Follows the scroll, and a tap jumps there.
    @State private var spot = "all"
    /// While a tapped chip scrolls the list, the scroll doesn't move the chip.
    @State private var jumping = false
    @State private var tops: [String: CGFloat] = [:]
    /// Where the list is scrolled to: setting it jumps there.
    @State private var listAt: String?
    /// Scrolled to the end: the last section's chip is on, even though its top can't reach the top of the list.
    @State private var atBottom = false
    @State private var expanded: Set<CatchUpKind> = []
    @State private var flashFar = false
    @State private var taps = 0

    private var isFar: Bool { farAway.contains(friend) }
    private var shownKinds: [CatchUpKind] { CatchUpKind.shown(farAway: isFar) }
    private var motion: Animation { chromeAnimation(reduceMotion) }

    var body: some View {
        VStack(spacing: 0) {
            header
            chips
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: 0).id("all")
                    if isFar { farNote.id("far-note").transition(.opacity.combined(with: .move(edge: .top))) }
                    askRow.id("ask")
                    ForEach(shownKinds) { k in
                        section(k).measured(k.id)
                            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                    }
                    farRow.id("far")
                }
                .scrollTargetLayout()
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 40)
            }
            .scrollPosition(id: $listAt, anchor: .top)
            .contentMargins(.top, 10, for: .scrollContent)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .coordinateSpace(name: "ideas")
            .onPreferenceChange(TopsKey.self) { tops = $0; follow() }
            .onScrollGeometryChange(for: Bool.self) { g in
                g.contentSize.height > g.containerSize.height
                    && g.contentOffset.y + g.containerSize.height >= g.contentSize.height + g.contentInsets.bottom - 2
            } action: { _, bottom in
                atBottom = bottom
                follow()
            }
        }
        .sensoryFeedback(.selection, trigger: taps)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: Top

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ideas for \(who)")
                    .font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(Palette.ink)
                Text("Tap one to use it instead.").font(.system(size: 14)).foregroundStyle(Palette.inkSoft)
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.inkSoft)
                    .frame(width: 36, height: 36).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .chromeGlass(Circle(), onWhite: true)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .padding(.bottom, 10)
    }

    /// The sticky row: All, From Nudge, then each kind. The dark pill slides like the tab capsule's.
    private var chips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("all", "All", nil)
                    ForEach(shownKinds) { k in chip(k.id, k.title, k.icon) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .onChange(of: spot) { _, s in withAnimation(motion) { proxy.scrollTo("chip-\(s)", anchor: .center) } }
        }
        .padding(.bottom, 4)
    }

    private func chip(_ id: String, _ title: String, _ icon: String?) -> some View {
        GlassChip(title: title, icon: icon, on: spot == id, pill: jumpPill) {
            taps += 1
            jump(to: id)
        }
        .id("chip-\(id)")
    }

    private func jump(to id: String) {
        jumping = true
        withAnimation(motion) {
            spot = id
            listAt = id
        }
        Task {
            try? await Task.sleep(for: .seconds(0.7))
            jumping = false
        }
    }

    /// The chip follows the scroll: the last section whose top has reached the top of the list.
    private func follow() {
        guard !jumping else { return }
        let order = shownKinds.map(\.id)
        var now = "all"
        for id in order where (tops[id] ?? .infinity) < 90 { now = id }
        if atBottom, let last = order.last { now = last }
        if now != spot { withAnimation(motion) { spot = now } }
    }

    private var farNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "location").font(.system(size: 13, weight: .semibold))
            Text("Hiding meet-ups and help: \(who) lives far away").font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Change") {
                withAnimation(motion) { listAt = "far" }
                Task {
                    try? await Task.sleep(for: .seconds(0.45))
                    withAnimation(.easeOut(duration: 0.2)) { flashFar = true }
                    try? await Task.sleep(for: .seconds(0.9))
                    withAnimation(.easeOut(duration: 0.5)) { flashFar = false }
                }
            }
            .font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.ink)
        }
        .foregroundStyle(Palette.inkSoft)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.ink.opacity(0.05)))
    }

    /// Nudge's ideas live in the chat: one slim row in the "Tell Nudge…" pill's look.
    private var askRow: some View {
        Button {
            taps += 1
            onAsk()
        } label: {
            HStack(spacing: 8) {
                NudgeMark(size: 17)
                Text("Ask Nudge for ideas about \(who)").font(.system(size: 16)).foregroundStyle(Palette.ink).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .heavy)).foregroundStyle(Palette.inkSoft)
            }
            .padding(.horizontal, 16)
            .frame(height: BottomChrome.rowHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .chromeGlass(Capsule(), onWhite: true)
    }

    // MARK: The list, one section per kind

    private func section(_ k: CatchUpKind) -> some View {
        let all = Suggestions.list(k)
        let open = expanded.contains(k)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: k.icon).font(.system(size: 12, weight: .semibold))
                Text(k.title.uppercased()).font(.system(size: 12, weight: .bold)).kerning(1.2)
                Spacer()
                Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Palette.gold)
                Text("\(k.stars)").font(.system(size: 12, weight: .bold))
            }
            .foregroundStyle(Palette.inkSoft)
            .padding(.horizontal, 6)
            VStack(spacing: 0) {
                ForEach(Array((open ? all : Array(all.prefix(4))).enumerated()), id: \.element.id) { i, s in
                    if i > 0 { divider.padding(.leading, 16) }
                    Button { pick(s) } label: {
                        Text(s.text).font(.system(size: 16)).foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.vertical, 13)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if all.count > 4 {
                    divider.padding(.leading, 16)
                    Button {
                        taps += 1
                        withAnimation(motion) { if open { expanded.remove(k) } else { expanded.insert(k) } }
                    } label: {
                        HStack(spacing: 4) {
                            Text(open ? "Show fewer" : "See all \(all.count)").font(.system(size: 14, weight: .semibold))
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .heavy))
                                .rotationEffect(.degrees(open ? 180 : 0))
                        }
                        .foregroundStyle(Palette.inkSoft)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).frame(height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .pageCard()
        }
    }

    /// Set once per friend (there's no friend page in the prototype, so it lives here).
    private var farRow: some View {
        Toggle(isOn: Binding(get: { isFar }, set: { on in
            taps += 1
            withAnimation(motion) {
                if on { farAway.insert(friend) } else { farAway.remove(friend) }
                if !shownKinds.map(\.id).contains(spot) { spot = "all" }
            }
        })) {
            HStack(spacing: 12) {
                Image(systemName: "location").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(who) lives far away").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("Hides meet-ups and help, here and in Nudge's chat.")
                        .font(.system(size: 13)).foregroundStyle(Palette.inkSoft)
                }
            }
        }
        .tint(Palette.nudgeBlue)
        .padding(14)
        .pageCard()
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.nudgeBlue, lineWidth: 2).opacity(flashFar ? 1 : 0))
        .padding(.top, 6)
    }

    private func pick(_ s: Suggestion) {
        onPick(s)
        dismiss()
    }

    private var divider: some View { Rectangle().fill(Palette.ink.opacity(0.07)).frame(height: 1) }
}


// MARK: Where each section's top is, so the chips can follow the scroll

private struct TopsKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

private extension View {
    func measured(_ id: String) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: TopsKey.self, value: [id: g.frame(in: .named("ideas")).minY])
        })
    }
}
