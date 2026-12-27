import SwiftUI
import YomaniCore

/// Clean modal for connecting one or more Google Calendars via their private iCal (.ics) feed URL.
public struct GoogleCalendarSheet: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette
    @Environment(\.dismiss) private var dismiss

    @State private var nameInput: String = "Google Calendar"
    @State private var urlInput: String = ""
    @State private var selectedColor: String = "#4285F4"
    @State private var isValidating: Bool = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    private let colorChoices = ["#4285F4", "#0F9D58", "#DB4437", "#F4B400", "#8E5B88", "#3D6B99"]

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Connect Google Calendar")
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                    Text("Your secret iCal link is stored locally with user-only permissions — Yomani reads events directly from Google.")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                Button("Done") {
                    appState.isGoogleCalendarSheetPresented = false
                    dismiss()
                }
            }
            .padding(18)

            Divider().overlay(palette.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Step-by-step instructions
                    VStack(alignment: .leading, spacing: 6) {
                        Text("HOW TO GET YOUR SECRET GOOGLE CALENDAR LINK (15 SECONDS)")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(palette.mutedText)
                        Text("1. Open calendar.google.com on your browser → click the 3 dots next to your calendar → **Settings and sharing**.")
                            .font(.system(size: 12))
                        Text("2. Scroll down to **Integrate calendar** → copy **Secret address in iCal format** (ends in `.ics`).")
                            .font(.system(size: 12))
                        Text("3. Paste it below — Yomani automatically syncs single, all-day, and recurring events.")
                            .font(.system(size: 12))
                    }
                    .foregroundStyle(palette.secondaryText)
                    .padding(12)
                    .background(palette.surfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    // Add Feed Form
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            TextField("Calendar label (e.g., Personal, Work)", text: $nameInput)
                                .textFieldStyle(.roundedBorder)
                            HStack(spacing: 6) {
                                ForEach(colorChoices, id: \.self) { hex in
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 16, height: 16)
                                        .overlay(Circle().stroke(.white, lineWidth: selectedColor == hex ? 2 : 0))
                                        .onTapGesture { selectedColor = hex }
                                }
                            }
                        }

                        SecureField("https://calendar.google.com/calendar/ical/.../basic.ics", text: $urlInput)
                            .textFieldStyle(.roundedBorder)

                        HStack {
                            Button {
                                Task { await addAndVerifyFeed() }
                            } label: {
                                Label(isValidating ? "Verifying Feed…" : "Add & Verify Google Calendar", systemImage: "calendar.badge.plus")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.accent)
                            .disabled(isValidating || urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            if let statusMessage {
                                Text(statusMessage)
                                    .font(.caption)
                                    .foregroundStyle(palette.successGreen)
                            }
                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                    .padding(14)
                    .background(palette.surfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    // Connected Google Calendars List
                    if !appState.settings.googleCalendarFeeds.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("CONNECTED GOOGLE CALENDARS")
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(palette.mutedText)

                            ForEach(appState.settings.googleCalendarFeeds) { feed in
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(Color(hex: feed.colorHex))
                                        .frame(width: 10, height: 10)
                                    Text(feed.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(palette.primaryText)
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { feed.isEnabled },
                                        set: { newVal in
                                            appState.setGoogleCalendarFeedEnabled(feed.id, enabled: newVal)
                                        }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.small)

                                    Button(role: .destructive) {
                                        appState.removeGoogleCalendarFeed(feed.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(palette.mutedText)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(10)
                                .background(palette.surfaceBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
                .padding(18)
            }
        }
        .frame(width: 580, height: 500)
        .background(palette.canvasBackground)
    }

    private func addAndVerifyFeed() async {
        isValidating = true
        errorMessage = nil
        statusMessage = nil

        let trimmedURL = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = nameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Google Calendar"
            : nameInput.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            let count = try await appState.contextService.googleCalendarService.validateFeedURL(trimmedURL)
            try appState.addGoogleCalendarFeed(name: label, urlString: trimmedURL, colorHex: selectedColor)
            urlInput = ""
            statusMessage = "Connected! Found \(count) calendar items."
        } catch {
            errorMessage = error.localizedDescription
        }
        isValidating = false
    }
}
