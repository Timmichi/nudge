import SwiftUI

/// The empty page after sign-in. For now it shows the Supabase user id; task 15 shows the id
/// our API returns from GET /v1/me instead.
struct HomeView: View {
    let userID: UUID

    var body: some View {
        VStack(spacing: 8) {
            Text("Signed in")
                .font(.title2.bold())
            Text(userID.uuidString.lowercased())
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding()
    }
}
