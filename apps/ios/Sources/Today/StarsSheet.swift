import NudgeUI
import SwiftUI

/// What the stars sheet shows, from GET /v1/stars (specs/008-stars-streak, "The API"): your total, this week against
/// its limit, and what each kind is worth.
struct StarsRead: Sendable {
    let total: Int
    let week: Int
    let weekLimit: Int
    /// Each kind and its stars, in the main spec's order (text 10 first, meet up 80 last).
    let values: [(kind: CountsAs, stars: Int)]
    /// A promise to yourself, whatever its kind.
    let yourself: Int

    /// nil when the read failed.
    static func load(from api: Client) async -> StarsRead? {
        guard let output = try? await api.getStars(), case .ok(let ok) = output, case .json(let body) = ok.body
        else { return nil }
        let v = body.values
        return StarsRead(
            total: body.total, week: body.week, weekLimit: body.weekLimit,
            values: [
                (.text, v.text), (.thinkOfThem, v.think_of_them), (.call, v.call), (.play, v.play), (.give, v.give),
                (.help, v.help), (.meetUp, v.meet_up),
            ],
            yourself: body.yourself)
    }
}

/// The stars sheet (frame `Sheet/stars`; tap the stars chip): your total, a quiet bar for this week against the 800,
/// and what each kind is worth. No worked examples and nothing about the once-a-day rule: the app never teaches the
/// limits' math (Tim, 2026-12-15).
struct StarsSheet: View {
    let api: Client
    @State private var read: StarsRead?
    @State private var failed = false

    var body: some View {
        NudgeSheet {
            if let read {
                SheetCount("\(read.total)", label: "\(read.total) stars") {
                    RainbowStar(size: 30, relativeTo: .largeTitle)
                }
                StarsWeek(week: read.week, limit: read.weekLimit)
                StarValues(
                    "Stars for each",
                    rows: read.values.map {
                        .init(systemImage: $0.kind.systemImage, title: $0.kind.title, stars: $0.stars)
                    }
                        + [.init(systemImage: "person", title: "A promise to yourself", stars: read.yourself)])
            } else if failed {
                Text("Couldn't reach Nudge.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                    .frame(maxWidth: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } footer: {
            EmptyView()
        }
        .task {
            read = await StarsRead.load(from: api)
            failed = read == nil
        }
    }
}
