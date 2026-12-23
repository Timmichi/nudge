import NudgeUI
import Testing

/// A list tab's bar frosts over in its list's first 50 pt of scroll (spec 009). Break: changing the distance, or a list
/// pulled down past its top frosting the bar.
struct HeaderCollapseTests {
    @Test func frostsOverTheFirst50Points() {
        #expect(HeaderCollapse.progress(scrolled: -30) == 0)
        #expect(HeaderCollapse.progress(scrolled: 25) == 0.5)
        #expect(HeaderCollapse.progress(scrolled: 50) == 1)
        #expect(HeaderCollapse.progress(scrolled: 400) == 1)
    }
}
