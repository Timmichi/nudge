import NudgeUI
import Testing

/// A list tab's header collapses over its first 50 pt of scroll (spec 009, from the motion prototype): the small line
/// is gone halfway, and the bar's one-line title arrives over the last 45%. Break: changing the distance or the fades
/// (say, the title arriving from the start, on top of the small line) fails these.
struct HeaderCollapseTests {
    @Test func collapsesOverTheFirst50Points() {
        #expect(HeaderCollapse.progress(scrolled: -30) == 0)
        #expect(HeaderCollapse.progress(scrolled: 25) == 0.5)
        #expect(HeaderCollapse.progress(scrolled: 50) == 1)
        #expect(HeaderCollapse.progress(scrolled: 400) == 1)
    }

    @Test func theSmallLineLeavesBeforeTheTitleArrives() {
        #expect(HeaderCollapse.smallLine(0) == 1)
        #expect(HeaderCollapse.smallLine(0.5) == 0)
        #expect(HeaderCollapse.barTitle(0.5) == 0)
        #expect(HeaderCollapse.barTitle(0.55) == 0)
        #expect(abs(HeaderCollapse.barTitle(0.775) - 0.5) < 0.0001)
        #expect(abs(HeaderCollapse.barTitle(1) - 1) < 0.0001)
    }
}
