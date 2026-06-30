import ActivityKit
import WidgetKit
import SwiftUI

/// 街歩きセッションの Live Activity(ロック画面 + ダイナミックアイランド)。
/// タップ/「撮る」で `tochikan://capture` を開き、チェックインフォームを起動する。
struct WalkLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WalkActivityAttributes.self) { context in
            // ロック画面 / バナー
            HStack(spacing: 14) {
                Image(systemName: "figure.walk")
                    .font(.az(22)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.tint, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title).font(.az(17, .semibold))
                    Text("\(context.state.pinCount) 件チェックイン ・ \(elapsed(context.state.startedAt))")
                        .font(.az(12)).foregroundStyle(.secondary)
                }
                Spacer()
                Link(destination: AppDeepLink.capture) {
                    Label("撮る", systemImage: "camera.fill")
                        .font(.az(15, .bold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.tint, in: Capsule())
                        .foregroundStyle(.white)
                }
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.85))
            .activitySystemActionForegroundColor(.white)

        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("街歩き", systemImage: "figure.walk").font(.az(12))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.pinCount)件").font(.az(12)).foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Link(destination: AppDeepLink.capture) {
                        Label("ここを撮る", systemImage: "camera.fill")
                            .font(.az(15, .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(.tint, in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
            } compactLeading: {
                Image(systemName: "figure.walk")
            } compactTrailing: {
                Image(systemName: "camera.fill")
            } minimal: {
                Image(systemName: "figure.walk")
            }
            .widgetURL(AppDeepLink.capture)
        }
    }

    private func elapsed(_ start: Date) -> String {
        let mins = max(0, Int(Date().timeIntervalSince(start) / 60))
        return "\(mins)分"
    }
}
