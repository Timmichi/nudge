import SwiftUI

extension Binding where Value == MentionedText {
    /// The words alone, for the box: typing keeps the marks right, and the cursor goes where a whole name was taken out.
    @MainActor func typed(cursor: Binding<NSRange>) -> Binding<String> {
        Binding<String> {
            wrappedValue.text
        } set: { new in
            if let place = wrappedValue.type(new, over: cursor.wrappedValue) {
                cursor.wrappedValue = NSRange(location: place, length: 0)
            }
        }
    }
}
