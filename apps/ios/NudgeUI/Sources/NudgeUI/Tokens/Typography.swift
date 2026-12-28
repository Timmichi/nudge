import CoreText
import SwiftUI

/// The two typefaces from the designs: Bricolage Grotesque for titles, DM Sans for everything else.
/// Sizes and weights are the ones the final screens use; each scales with Dynamic Type from its text style.
public enum NudgeFont {
    /// A pushed page's big title.
    public static let pageTitle = display(32, relativeTo: .largeTitle)
    /// A tab's name in its bar, beside the menu (spec 009).
    public static let pageName = display(28, relativeTo: .title)
    /// The chat's title in its bar.
    public static let barTitle = body(17, .bold, relativeTo: .headline)
    /// A heading in the middle of a page, like the empty Today's question.
    public static let heading = display(24, relativeTo: .title2)
    /// A bubble's title at the standard size; bubbles scale it with `bubbleTitle(_:)`.
    public static let bubbleTitleStandard = display(18, relativeTo: .headline)
    /// Words on buttons.
    public static let button = body(14, .heavy, relativeTo: .body)
    /// Words on a set-aside button ("Not today", "Skip"): quiet, at medium weight (2026-12-07).
    public static let buttonQuiet = body(14, .medium, relativeTo: .body)
    /// Regular text in sheets and rows.
    public static let text = body(15, .regular, relativeTo: .body)
    /// Nudge's replies and your messages in the chat, across the sheet (spec 010, "The chat feels like an agent").
    public static let reply = body(17, .regular, relativeTo: .body)
    /// Strong text in sheets and rows ("by Sat 28").
    public static let textStrong = body(15, .heavy, relativeTo: .body)
    /// A row's title ("2 reminders today", "1 more").
    public static let label = body(13.5, .heavy, relativeTo: .subheadline)
    /// A text link or control outside a nudge ("Change", "Add a birthday"): in `NudgeColor.inkSoft`, never blue.
    public static let link = body(13.5, .medium, relativeTo: .subheadline)
    /// The line under a title.
    public static let caption = body(11.5, .semibold, relativeTo: .caption)
    /// Chip numbers (streak, stars).
    public static let chip = body(16, .bold, relativeTo: .callout)
    /// The first name in a bubble's person chip.
    public static let personChip = body(12.5, .bold, relativeTo: .caption)
    /// The names in the person chip on a promise card ("Sam & Priya").
    public static let personChipCard = body(15, .bold, relativeTo: .body)
    /// A pill's title ("Met up with Sam ★ +80") and its Undo.
    public static let pill = body(13, .heavy, relativeTo: .footnote)
    /// A pill's quieter second line ("Already got stars for Noah today").
    public static let pillDetail = body(12, .semibold, relativeTo: .caption)
    /// A settings row's title.
    public static let settingsTitle = body(17, .medium, relativeTo: .body)
    /// The line under a settings row's title ("Everything goes. Asks you first.").
    public static let settingsSubtitle = body(13, .regular, relativeTo: .footnote)
    /// A settings row's value ("Jump", "8 PM · 6 PM").
    public static let settingsValue = body(16, .regular, relativeTo: .body)
    /// A friend's name in the Friends list.
    public static let rowTitle = body(17, .bold, relativeTo: .body)
    /// The status line under it ("Rhythm due Fri").
    public static let rowStatus = body(13.5, .regular, relativeTo: .subheadline)
    /// Tab names.
    public static let tab = body(10.5, .semibold, relativeTo: .caption2)

    /// A bubble's title: 18 pt on a standard bubble, scaled with the bubble.
    public static func bubbleTitle(_ size: CGFloat) -> Font { display(size, relativeTo: .headline) }

    /// Bricolage Grotesque, bold.
    public static func display(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        NudgeFonts.register()
        return .custom("Bricolage Grotesque", size: size, relativeTo: style).weight(.bold)
    }

    /// Bricolage Grotesque, bold, at one size whatever the text size: a friend's name in their sky, which is drawn to
    /// fit the picture.
    static func displayFixed(_ size: CGFloat) -> Font {
        NudgeFonts.register()
        return .custom("Bricolage Grotesque", fixedSize: size).weight(.bold)
    }

    /// DM Sans at a weight.
    public static func body(_ size: CGFloat, _ weight: Font.Weight, relativeTo style: Font.TextStyle) -> Font {
        NudgeFonts.register()
        return .custom("DM Sans", size: size, relativeTo: style).weight(weight)
    }
}

/// Small capitals lines with letter spacing ("TUE, NOV 24", "PROMISE · NOAH"). Use with `.eyebrow(_:)`.
public enum EyebrowStyle {
    /// The date above "Today" and section labels: 11 pt, spaced 1.3.
    case page
    /// The line on top of a bubble: 10.5 pt bold, spaced 0.8 (2026-12-26; it was 8.5).
    case bubble
    /// The line over a group of rows ("NEEDS YOU · 3"): 12 pt bold, spaced 1.2.
    case section

    var font: Font {
        switch self {
        case .page: NudgeFont.body(11, .heavy, relativeTo: .caption2)
        case .bubble: NudgeFont.body(10.5, .bold, relativeTo: .caption2)
        case .section: NudgeFont.body(12, .bold, relativeTo: .caption)
        }
    }
    var tracking: CGFloat {
        switch self {
        case .page: 1.3
        case .bubble: 0.8
        case .section: 1.2
        }
    }
}

extension Text {
    /// An eyebrow line: capitals, heavy, letter-spaced.
    public func eyebrow(_ style: EyebrowStyle) -> some View {
        self.textCase(.uppercase).font(style.font).tracking(style.tracking)
    }
}

/// Registers the bundled fonts once, before the first text uses them.
enum NudgeFonts {
    private static let registered: Void = {
        for name in ["DMSans", "BricolageGrotesque"] {
            guard let url = Bundle.module.url(forResource: name, withExtension: "ttf") else {
                assertionFailure("NudgeUI: \(name).ttf is missing from the package")
                continue
            }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    static func register() { _ = registered }
}
