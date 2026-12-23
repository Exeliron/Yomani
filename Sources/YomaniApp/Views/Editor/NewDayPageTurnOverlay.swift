import SwiftUI
import YomaniCore

/// An editorial "Fresh Sheet + Desk Calendar Flip" transition shown inside the editor paper pane
/// when a new logical journal day arrives while Yomani was left open.
public struct NewDayPageTurnOverlay: View {
    let transition: NewDayTransitionState
    let palette: YomaniPalette
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showNewDay: Bool = false
    @State private var flipAngle: Double = 0
    @State private var showCaption: Bool = false
    @State private var isTurningAway: Bool = false
    @State private var didFinish: Bool = false

    public init(
        transition: NewDayTransitionState,
        palette: YomaniPalette,
        onFinish: @escaping () -> Void
    ) {
        self.transition = transition
        self.palette = palette
        self.onFinish = onFinish
    }

    private var activeDay: LocalDay {
        showNewDay ? transition.toDay : transition.fromDay
    }

    private var activeDate: Date {
        activeDay.toDate()
    }

    private var toDate: Date {
        transition.toDay.toDate()
    }

    private var monthYearLabel: String {
        activeDate.formatted(.dateTime.month(.abbreviated).year()).uppercased()
    }

    private var weekdayLabel: String {
        activeDate.formatted(.dateTime.weekday(.abbreviated)).uppercased()
    }

    private var fullNewDateLabel: String {
        toDate.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
    }

    public var body: some View {
        ZStack {
            palette.canvasBackground
                .ignoresSafeArea()

            VStack(spacing: 22) {
                calendarTile
                    .rotation3DEffect(
                        .degrees(reduceMotion ? 0 : flipAngle),
                        axis: (x: 1, y: 0, z: 0),
                        anchor: .center,
                        perspective: 0.45
                    )

                VStack(spacing: 6) {
                    Text(fullNewDateLabel)
                        .font(.system(size: 18, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)

                    Text("A fresh page.")
                        .font(.system(size: 13.5, weight: .regular, design: .serif))
                        .foregroundStyle(palette.mutedText)
                }
                .opacity(showCaption ? 1 : 0)
                .offset(y: (showCaption || reduceMotion) ? 0 : 8)
            }
            .offset(x: (isTurningAway && !reduceMotion) ? -28 : 0)
            .opacity(isTurningAway ? 0 : 1)
        }
        .opacity(isTurningAway ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture {
            dismissEarly()
        }
        .task(id: transition.id) {
            await runChoreography()
        }
    }

    private var calendarTile: some View {
        VStack(spacing: 0) {
            // Top terracotta desk-calendar header strip
            HStack {
                Spacer()
                Text(monthYearLabel)
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.95))
                Spacer()
            }
            .frame(height: 28)
            .background(palette.accent)

            // Paper face with day number, weekday, and subtle mechanical crease
            ZStack {
                palette.surfaceBackground

                Rectangle()
                    .fill(palette.border.opacity(0.55))
                    .frame(height: 1)

                VStack(spacing: 2) {
                    Text("\(activeDay.day)")
                        .font(.system(size: 46, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                        .contentTransition(.numericText())

                    Text(weekdayLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(1.6)
                        .foregroundStyle(showNewDay ? palette.accent : palette.mutedText)
                }
                .padding(.top, 2)
            }
        }
        .frame(width: 118, height: 130)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
    }

    @MainActor
    private func runChoreography() async {
        if reduceMotion {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, !didFinish else { return }
            withAnimation(.easeInOut(duration: 0.30)) {
                showNewDay = true
                showCaption = true
            }
            try? await Task.sleep(for: .milliseconds(720))
            guard !Task.isCancelled, !didFinish else { return }
            withAnimation(.easeInOut(duration: 0.24)) {
                isTurningAway = true
            }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            finishOnce()
            return
        }

        // Beat 1: Brief pause so the eye registers yesterday's date.
        try? await Task.sleep(for: .milliseconds(190))
        guard !Task.isCancelled, !didFinish else { return }

        // Beat 2: Flip yesterday's leaf back.
        withAnimation(.easeIn(duration: 0.18)) {
            flipAngle = -90
        }
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled, !didFinish else { return }

        // Beat 3: Swap face to today and spring-land the fresh leaf + editorial caption.
        showNewDay = true
        flipAngle = 90
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            flipAngle = 0
            showCaption = true
        }
        try? await Task.sleep(for: .milliseconds(740))
        guard !Task.isCancelled, !didFinish else { return }

        // Beat 4: Turn the overlay sheet gently left to reveal today's blank page underneath.
        withAnimation(.easeInOut(duration: 0.26)) {
            isTurningAway = true
        }
        try? await Task.sleep(for: .milliseconds(270))
        guard !Task.isCancelled else { return }
        finishOnce()
    }

    @MainActor
    private func dismissEarly() {
        guard !didFinish else { return }
        withAnimation(.easeOut(duration: 0.16)) {
            isTurningAway = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            finishOnce()
        }
    }

    @MainActor
    private func finishOnce() {
        guard !didFinish else { return }
        didFinish = true
        onFinish()
    }
}
