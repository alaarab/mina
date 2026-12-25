import SwiftUI
import WidgetKit

/// Apart from the widgets, which the app's Debug build compiles, too, for `-open widgets`:
/// a program has one `@main`.
@main
struct MinaWidgetBundle: WidgetBundle {
    var body: some Widget {
        MinaQuickLogWidget()
        MinaStatusWidget()
        MinaIdeaWidget()
        CareTimerActivity()
        if #available(iOS 18.0, *) {
            LogBottleControl()
            WetDiaperControl()
            NursingControl()
            SleepControl()
        }
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { FeedAlarmActivity() }
        #endif
    }
}
