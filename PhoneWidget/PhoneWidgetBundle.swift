import SwiftUI
import WidgetKit

/// iPhone のロック画面のウィジェットと、ロック画面・ダイナミックアイランドの「やりかけ」表示
@main
struct MultiTimerPhoneWidgets: WidgetBundle {
    var body: some Widget {
        QuickAddWidget()
        FavoritesWidget()
        CountWidget()
        NextTaskWidget()
        OpenTasksLiveActivity()
    }
}
