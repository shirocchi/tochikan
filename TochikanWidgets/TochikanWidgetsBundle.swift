import WidgetKit
import SwiftUI

@main
struct TochikanWidgetsBundle: WidgetBundle {
    init() {
        AppFont.register()
        AppFont.configureUIKitAppearance()
    }

    var body: some Widget {
        WalkLiveActivity()
        CaptureControl()
    }
}
