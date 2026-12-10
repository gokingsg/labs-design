import SwiftUI

struct GoogleCalendarSection: View {
    @ObservedObject var sync: GoogleCalendarSync = .shared

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            Divider().overlay(Labs.hairline)
            GoogleCalendarControls(sync: sync, inSettings: true)
        }.task { sync.checkConnection() }
    }
}
