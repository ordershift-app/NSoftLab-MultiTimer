import SwiftUI
import WidgetKit

@main
struct MultiTimerWatchWidgets: WidgetBundle {
    var body: some Widget {
        QuickAddWidget()
        FavoritesWidget()
        CountWidget()
        NextTaskWidget()
    }
}
