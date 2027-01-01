import Foundation
import TelegramCore

// Flashgram: hides the stories row above the chat list when "Скрыть истории над чатами" is on.
func flashgramFilterStorySubscriptions(_ subscriptions: EngineStorySubscriptions) -> EngineStorySubscriptions {
    if !UserDefaults.standard.bool(forKey: FlashgramSettings.hideStoriesKey) {
        return subscriptions
    }
    return EngineStorySubscriptions(accountItem: nil, items: [], hasMoreToken: nil)
}
