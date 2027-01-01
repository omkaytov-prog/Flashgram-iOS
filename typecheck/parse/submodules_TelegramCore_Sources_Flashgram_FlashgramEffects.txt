import Foundation
import Postbox

/// Flashgram: without Telegram Premium the server refuses a message with a Premium effect. Such an effect stays on this
/// device: it is played here, and the message goes out without it. Other effects are sent as usual.
func flashgramOutgoingAttributes(_ attributes: [MessageAttribute], hasPremium: Bool, isPremiumEffect: (Int64) -> Bool) -> [MessageAttribute] {
    return attributes.map { attribute -> MessageAttribute in
        guard let effect = attribute as? EffectMessageAttribute else {
            return attribute
        }
        return EffectMessageAttribute(id: effect.id, isLocal: !hasPremium && isPremiumEffect(effect.id))
    }
}

/// The server's version of a sent message knows nothing about an effect of this device.
func flashgramKeepingLocalEffect(_ attributes: [MessageAttribute], of message: Message) -> [MessageAttribute] {
    guard let effect = message.attributes.first(where: { ($0 as? EffectMessageAttribute)?.isLocal == true }), !attributes.contains(where: { $0 is EffectMessageAttribute }) else {
        return attributes
    }
    return attributes + [effect]
}
