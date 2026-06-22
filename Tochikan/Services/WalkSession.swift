import ActivityKit
import Observation
import Foundation

/// 街歩きセッション(Live Activity)の管理。
/// 開始するとダイナミックアイランド/ロック画面に表示され、タップ/「撮る」でカメラを開ける。
@MainActor
@Observable
final class WalkSession {
    private(set) var activity: Activity<WalkActivityAttributes>?
    var isActive: Bool { activity != nil }

    /// 起動時に、前回終了し損ねて残っている Live Activity を引き取る。
    /// (これをしないと「ずっと記録中」のまま終了ボタンで消せなくなる)
    func adoptRunningActivityIfNeeded() {
        guard activity == nil else { return }
        activity = Activity<WalkActivityAttributes>.activities.first
    }

    func start() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, activity == nil else { return }
        let attributes = WalkActivityAttributes(title: "街歩き中")
        let state = WalkActivityAttributes.ContentState(startedAt: Date(), pinCount: 0)
        do {
            activity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: nil)
            )
        } catch {
            activity = nil
        }
    }

    func setCount(_ count: Int) {
        guard let activity else { return }
        var state = activity.content.state
        state.pinCount = max(0, count)
        let content = ActivityContent(state: state, staleDate: nil)
        let id = activity.id
        Task {
            for act in Activity<WalkActivityAttributes>.activities where act.id == id {
                await act.update(content)
            }
        }
    }

    func end() {
        guard let activity else { return }
        let id = activity.id
        Task {
            for act in Activity<WalkActivityAttributes>.activities where act.id == id {
                await act.end(nil, dismissalPolicy: .immediate)
            }
        }
        self.activity = nil
    }
}
