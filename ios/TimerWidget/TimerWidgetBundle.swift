import SwiftUI
import WidgetKit

@main
struct TimerWidgetBundle: WidgetBundle {
  var body: some Widget {
    VerseWidget()
    if #available(iOS 16.2, *) {
      TimerLiveActivityWidget()
    }
  }
}
