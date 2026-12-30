import SwiftUI

/// "what's this?" next to torrents / a debrid service (qml SourcesHelp): the difference in a few
/// lines. asking: the torrent one also takes the user's yes or no (a source of theirs answers with
/// torrents)
@MainActor @Observable
final class SourcesHelpModel {
    /// torrent | debrid
    let topic: String
    let asking: Bool
    let place = CardPlace()
    @ObservationIgnored var answered: (Bool) -> Void = { _ in }

    init(topic: String, asking: Bool = false) {
        self.topic = topic
        self.asking = asking
    }

    var title: String { topic == "debrid" ? L("Debrid services") : asking ? L("Allow torrents?") : L("Torrents") }

    var facts: [CardFact] {
        topic == "debrid" ? [
            .init("bolt", L("A debrid service (TorBox, Real-Debrid, AllDebrid and others) is a paid service that fetches videos to its own fast servers, and you watch from there. It starts quickly and plays smoothly.")),
            .init("key", L("An addon or extension you added asks for your key from the service. Noonix TV sends it only to the addresses that extension listed.")),
            .init("info.circle", L("Only watch what you have the right to. You're responsible for the sources you add.")),
        ] : [
            .init("person", L("A source of yours can answer with torrents: the video comes straight from other people who have it. Noonix TV only downloads, it never shares pieces back, and deletes the file when you stop.")),
            .init("eye", L("It can be slower to start, and videos few people have may not play. Others in the swarm can see your IP address.")),
            .init("exclamationmark.triangle", L("Downloading videos you have no right to is illegal in many countries. Use it at your own risk, and only for what you're allowed to watch.")),
        ]
    }

    var buttons: [(text: String, act: String, primary: Bool)] {
        asking ? [(L("Allow Torrents"), "yes", true), (L("Not Now"), "no", false)] : [(L("Got It"), "close", true)]
    }

    func act(_ a: String, app: AppModel) {
        if a == "close" { app.help = nil } else { answer(a == "yes", app: app) }
    }

    func answer(_ yes: Bool, app: AppModel) {
        app.help = nil
        answered(yes)
    }

    func close(app: AppModel) {
        if asking { answer(false, app: app) } else { app.help = nil }
    }

    func key(_ k: Key, app: AppModel) {
        switch k {
        case .ok: if let b = buttons[safe: place.at] { act(b.act, app: app) }
        case .back: close(app: app)
        default: _ = place.move(k, buttons.count)
        }
    }
}

struct SourcesHelpView: View {
    @Environment(AppModel.self) private var app
    let model: SourcesHelpModel

    var body: some View {
        let u = app.u
        // outside the card while asking means no, like back
        CardSheet(symbol: model.topic == "debrid" ? "bolt" : "arrow.triangle.2.circlepath", title: model.title, outside: { model.close(app: app) }) { w in
            CardFacts(facts: model.facts, u: u)
            if model.topic == "torrent" { CardNote(text: L("You can change it any time in Settings › Sources."), u: u) }
            CardButtons(buttons: model.buttons, place: model.place, width: w, u: u) { model.act($0, app: app) }
        }
    }
}
