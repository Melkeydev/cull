import CullCore
import SwiftUI

/// The tour's first picture: a few of your own apps, each crumbling as far as its age has earned.
struct IntroStage: View {
    let apps: [AppInfo]
    let animates: Bool
    @State private var dust = Dust()
    @State private var hasSettled = false

    var body: some View {
        GeometryReader { proxy in
            let side: CGFloat = 78
            let column = proxy.size.width / CGFloat(max(1, apps.count))
            let placed = apps.enumerated().map { index, app in
                Placed(app: app, rect: CGRect(
                    x: column * (CGFloat(index) + 0.5) - side / 2 - 12, y: proxy.size.height * 0.41 - side / 2,
                    width: side, height: side))
            }
            let _ = dust.hold(placed)
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    stops: Theme.heatStops.map { .init(color: Color(hex: $0.hex), location: $0.position) },
                    startPoint: .leading, endPoint: .trailing)
                    .opacity(0.16)
                DustCanvas(dust: dust, animates: animates, wake: hasSettled) { app in
                    hasSettled || !animates ? Dust.dissolve(days: app.idleDays()) : 0
                }
                ForEach(placed) { item in
                    VStack(spacing: 3) {
                        Text(item.app.name).font(.geist(12, .medium)).lineLimit(1)
                        Text(item.app.usage == .never ? "never opened" : item.app.lastUsedText().lowercased())
                            .font(.geistMono(10))
                            .foregroundStyle(Theme.secondary)
                    }
                    .frame(width: column - 12)
                    .position(x: item.rect.midX + 12, y: item.rect.maxY + 34)
                }
                Text(apps.isEmpty ? "Your apps will appear here." : "Your own apps, as they are today.")
                    .font(.small)
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .position(x: proxy.size.width / 2, y: proxy.size.height - 22)
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(450))
            hasSettled = true
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A few of your apps, the older ones crumbling into dust")
    }
}

/// A rehearsal of removing an app and putting it back. It plays once by itself, then the buttons
/// are yours.
struct UndoStage: View {
    let app: AppInfo
    let animates: Bool
    @State var isGone: Bool
    @State private var hasComeBack = false
    @State private var isTouched = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 112) {
                // Past 1 the last of the dust has faded too.
                CrumbleIcon(app: app, side: 112, amount: isGone ? 1.8 : 0, animates: animates)
                Image(systemName: isGone ? "trash.fill" : "trash")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(isGone ? Theme.emberSolid : Theme.secondary)
                    .frame(width: 64, height: 64)
                    .background(Theme.hover, in: .circle)
                    .overlay { Circle().strokeBorder(Theme.emberSolid.opacity(isGone ? 0.7 : 0), lineWidth: 1.5) }
                    .accessibilityHidden(true)
            }
            Spacer().frame(height: 24)
            Text(isGone ? "\(app.name) is in the Trash" : hasComeBack ? "\(app.name) is back, files and all" : app.name)
                .font(.geist(15, .medium))
                .lineLimit(1)
            Text(isGone ? "with the files it left behind" : "\(app.size.fileSize) · \(app.usage == .never ? "never opened" : "last used " + app.lastUsedText().lowercased())")
                .font(.geistMono(11))
                .foregroundStyle(Theme.secondary)
                .padding(.top, 3)
            Button(isGone ? "Undo" : "Remove") {
                isTouched = true
                if isGone { hasComeBack = true }
                isGone.toggle()
            }
            .buttonStyle(SecondaryButtonStyle())
            .padding(.top, 16)
            Spacer(minLength: 0)
            Text("A rehearsal. Nothing on your Mac is touched.")
                .font(.small)
                .foregroundStyle(Theme.secondary)
                .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity)
        .animation(animates ? .snappy(duration: 0.25) : nil, value: isGone)
        .task {
            guard animates, !isGone else { return }
            try? await Task.sleep(for: .milliseconds(900))
            guard !isTouched else { return }
            isGone = true
            try? await Task.sleep(for: .milliseconds(2600))
            guard !isTouched else { return }
            isGone = false
            hasComeBack = true
        }
    }
}

/// The same example app read two ways: by the date macOS keeps, and by Screen Time.
struct ScreenTimeStage: View {
    let animates: Bool
    /// Whether the real setting is on, so flipping it beside the stage moves the picture too.
    let usesHistory: Bool
    @State var showsHistory: Bool
    @State private var isTouched = false

    private static let recordDays = 270

    var body: some View {
        GeometryReader { proxy in
            let plot = CGRect(x: 30, y: 70, width: proxy.size.width - 96, height: proxy.size.height - 136)
            let cut = plot.minX + TimeScale.position(days: IdleFilter.halfYear.days) * plot.width
            let x = plot.minX + TimeScale.position(days: showsHistory ? 2 : Self.recordDays) * plot.width + 36
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    stops: Theme.heatStops.map { .init(color: Color(hex: $0.hex), location: pow($0.position, 1.25)) },
                    startPoint: .leading, endPoint: .trailing)
                    .opacity(0.3)
                    .mask(alignment: .topLeading) {
                        Rectangle().padding(.leading, cut).frame(height: plot.height + 14).offset(y: plot.minY)
                    }
                Rectangle()
                    .fill(.white.opacity(0.7))
                    .frame(width: 1.5, height: plot.height + 14)
                    .position(x: cut, y: plot.midY + 7)
                Text("Counts as unused")
                    .font(.geist(11, .medium))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize()
                    .position(x: cut + 58, y: plot.minY + 8)

                readings.position(x: proxy.size.width / 2, y: 32)

                Group {
                    CrumbleIcon(
                        app: .example, side: 72, amount: showsHistory ? 0 : Dust.dissolve(days: Self.recordDays),
                        animates: animates)
                        .position(x: x, y: plot.midY + 6)
                    Text(showsHistory ? "3 h 40 min in the last few weeks" : "Last opened 9 months ago")
                        .font(.geistMono(11))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Color(hex: 0x241A30), in: .rect(cornerRadius: 8))
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border) }
                        .position(x: min(max(x, 128), proxy.size.width - 108), y: plot.midY - 50)
                    Text(showsHistory ? "In use" : "Looks abandoned")
                        .font(.geist(12, .semibold))
                        .foregroundStyle(showsHistory ? Theme.text : Theme.emberSolid)
                        .fixedSize()
                        .position(x: x, y: plot.midY + 58)
                }
                .animation(animates ? .smooth(duration: 0.8) : nil, value: showsHistory)

                ForEach([0, 30, 180, 730], id: \.self) { days in
                    VStack(spacing: 5) {
                        Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 6)
                        Text(IdleFilter.stops.first { $0.days == days && days > 0 }?.label ?? "Today")
                            .font(.geist(11))
                            .foregroundStyle(Theme.secondary)
                    }
                    .fixedSize()
                    .position(x: plot.minX + TimeScale.position(days: days) * plot.width, y: plot.maxY + 26)
                }
                Text("An example: an app that starts when you log in.")
                    .font(.small)
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .position(x: proxy.size.width / 2, y: proxy.size.height - 16)
            }
        }
        .onChange(of: usesHistory) {
            isTouched = true
            showsHistory = usesHistory
        }
        .task {
            guard animates, !showsHistory else { return }
            try? await Task.sleep(for: .milliseconds(1500))
            if !isTouched { showsHistory = true }
        }
    }

    /// The two readings, as a switch for the picture only.
    private var readings: some View {
        HStack(spacing: 2) {
            reading("What macOS notes", false)
            reading("With Screen Time", true)
        }
        .padding(3)
        .background(Theme.hover, in: .capsule)
    }

    private func reading(_ title: String, _ history: Bool) -> some View {
        Button {
            isTouched = true
            showsHistory = history
        } label: {
            Text(title)
                .font(.geist(12, showsHistory == history ? .semibold : .regular))
                .foregroundStyle(showsHistory == history ? Theme.text : Theme.secondary)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(showsHistory == history ? Color.white.opacity(0.13) : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(showsHistory == history ? .isSelected : [])
    }
}

/// The notification the reminder sends, and how seldom it runs.
struct ReminderStage: View {
    let message: (title: String, body: String, isReal: Bool)
    let animates: Bool
    @State private var hasArrived = false

    var body: some View {
        let calendar = Calendar.current
        let next = calendar.nextDate(after: .now, matching: DateComponents(day: 1, hour: 10), matchingPolicy: .nextTime) ?? .now
        let months = (0..<12).compactMap { calendar.date(byAdding: .month, value: $0, to: next) }
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Text(message.isReal ? "WHAT IT WOULD SAY TODAY" : "WHAT IT LOOKS LIKE")
                .font(.geist(10, .semibold))
                .tracking(1.2)
                .foregroundStyle(Theme.secondary)
            HStack(alignment: .top, spacing: 11) {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color(hex: 0x1B1327))
                    .strokeBorder(Theme.border)
                    .frame(width: 36, height: 36)
                    .overlay { BrandMark(size: 13).padding(.leading, 6) }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Cull").font(.geist(12, .semibold))
                        Spacer()
                        Text("now").font(.geist(11)).foregroundStyle(Theme.secondary)
                    }
                    Text(message.title).font(.geist(13, .semibold))
                    Text(message.body)
                        .font(.geist(13))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(13)
            .frame(width: 380)
            .background(Color(hex: 0x2A2036), in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.border) }
            .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
            .offset(y: hasArrived || !animates ? 0 : -16)
            .opacity(hasArrived || !animates ? 1 : 0)
            .padding(.top, 14)
            .padding(.bottom, 40)
            .accessibilityElement(children: .combine)

            Text("Next look: \(next.formatted(.dateTime.day().month(.wide)))")
                .font(.geist(13, .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                ForEach(months, id: \.self) { month in
                    VStack(alignment: .leading, spacing: 7) {
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.border).frame(height: 2)
                            Circle().fill(Theme.ember).frame(width: 7, height: 7)
                        }
                        Text(month.formatted(.dateTime.month(.abbreviated)))
                            .font(.geist(10))
                            .foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 12)
            .accessibilityHidden(true)
            Text("One look on the 1st of each month. Nothing runs in between.")
                .font(.small)
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 14)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            withAnimation(.snappy(duration: 0.45)) { hasArrived = true }
        }
    }
}
