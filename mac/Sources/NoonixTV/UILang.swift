import Foundation
import Observation

/// the ui language, like the tv's Desktop.setLanguage: english, or serbian (latin) from the same
/// i18n/noonix-tv_sr_Latn.ts the tv uses. views read it through L(), so a switch redraws them
@Observable
final class UILang: @unchecked Sendable {
    static let shared = UILang()
    /// "en" or "sr"
    private(set) var code = "en"
    @ObservationIgnored private var sr: [String: String] = [:]
    @ObservationIgnored private var srPlural: [String: [String]] = [:]
    /// lines the core sends in english (qml qsTranslate("core", …): genres, row titles, languages)
    @ObservationIgnored private var srCore: [String: String] = [:]

    var locale: Locale { Locale(identifier: code == "sr" ? "sr_Latn_RS" : "en_US") }

    /// what the mac's own languages say (qml Desktop.systemLanguage)
    static var system: String {
        Locale.preferredLanguages.first.map { $0.hasPrefix("sr") || $0.hasPrefix("hr") || $0.hasPrefix("bs") } == true ? "sr" : "en"
    }

    func set(_ c: String) {
        let c = c == "sr" ? "sr" : "en"
        if c == "sr", sr.isEmpty { load() }
        if c != code { code = c }
    }

    /// read ahead on another thread while the app starts (NoonixApp): 200 kb of xml held up the first frames
    private static let ahead: (group: DispatchGroup, got: Got) = {
        let g = DispatchGroup(), got = Got()
        DispatchQueue.global(qos: .userInteractive).async(group: g) { got.r = read() }
        return (g, got)
    }()
    private final class Got: @unchecked Sendable { var r: TsReader? }
    static func preload() { _ = ahead }
    private static func read() -> TsReader? {
        guard let u = Bundle.main.url(forResource: "noonix-tv_sr_Latn", withExtension: "ts"), let p = XMLParser(contentsOf: u) else { return nil }
        let r = TsReader()
        p.delegate = r
        p.parse()
        return r
    }

    private func load() {
        Self.ahead.group.wait()
        guard let r = Self.ahead.got.r else { return }
        // the first context wins ("History" is a nav title before it's a setting value)
        for (s, t) in r.out where sr[s] == nil { sr[s] = t }
        srCore = r.core
        for (s, t) in r.plural where srPlural[s] == nil { srPlural[s] = t }
        for (s, t) in Self.mac { sr[s] = t }
    }

    /// what the lines call this device: "Mac", or "iPhone" / "iPad" (set at launch on ios)
    nonisolated(unsafe) static var deviceWord = "Mac"
    private static let macWord = try! NSRegularExpression(pattern: "\\bMac\\b")

    func tr(_ s: String) -> String {
        Self.named(code == "sr" ? sr[s] ?? s : s)
    }

    /// "this device" by its name, in both languages (qml Theme.dev)
    private static func ours(_ s: String) -> String {
        guard s.contains("his device") || s.contains("his Device") || s.contains("uređaj") else { return s }
        var o = s
        for (a, b) in [("this device", "this Mac"), ("This device", "This Mac"), ("This Device", "This Mac"), ("vom uređaju", "vom Mac-u"),
                       ("vog uređaja", "vog Mac-a"), ("vaj uređaj", "vaj Mac")] { o = o.replacingOccurrences(of: a, with: b) }
        return o
    }

    static func named(_ s: String) -> String {
        let s = ours(s)
        guard deviceWord != "Mac", s.contains("Mac") else { return s }
        return macWord.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: deviceWord)
    }

    func core(_ s: String) -> String {
        // only the device's own labels get its name (a title could say mac)
        guard let d = Self.device[s] else { return code == "sr" ? srCore[s] ?? sr[s] ?? s : s }
        return Self.named(code == "sr" ? srCore[d] ?? sr[d] ?? d : d)
    }

    /// the core names this computer a pc: here it's a mac
    static let device = ["On This PC": "On This Mac", "On This Device": "On This Mac", "This PC": "This Mac"]

    /// an addon on this computer (the core adds "(this PC)" to its name)
    static func addonName(_ s: String) -> String {
        s.hasSuffix(" (this PC)") ? String(s.dropLast(10)) + " (" + L("this Mac") + ")" : s
    }

    func plural(_ s: String, _ n: Int) -> String {
        if code == "sr", let f = srPlural[s], f.count == 3 {
            // serbian: 1, 21 · 2-4, 22-24 · the rest
            let i = n % 10 == 1 && n % 100 != 11 ? 0 : (2...4).contains(n % 10) && !(12...14).contains(n % 100) ? 1 : 2
            return f[i].replacingOccurrences(of: "%n", with: String(n))
        }
        // english source: "%n season(s)"
        return s.replacingOccurrences(of: "(s)", with: n == 1 ? "" : "s").replacingOccurrences(of: "%n", with: String(n))
    }

    /// the mac's own wording (the tv says tv / pc where these say mac)
    static let mac: [String: String] = [
        "Save to Files": "Sačuvaj u Fajlove",
        "Saved in Files › Noonix TV as %1": "Sačuvano u Fajlovi › Noonix TV kao %1",
        "◀ ▶  0.1 s     ▼  playback     OK  keep     Back  undo": "◀ ▶  0,1 s     ▼  reprodukcija     OK  sačuvaj     Nazad  poništi",
        "Noonix TV will play only the videos you copy into Files › Noonix TV. You can add an addon or extension any time in Settings › Sources.":
            "Noonix TV će puštati samo snimke koje kopiraš u Fajlovi › Noonix TV. Addon ili ekstenziju možeš dodati bilo kad u Podešavanja › Izvori.",
        "Noonix TV will play only the videos on your network shares. You can add an addon or extension any time in Settings › Sources.":
            "Noonix TV će puštati samo snimke iz tvojih mrežnih foldera. Addon ili ekstenziju možeš dodati bilo kad u Podešavanja › Izvori.",
        "Your own movies and shows, and the sources you add, on this Mac. A few steps and you're watching.":
            "Tvoji filmovi i serije, i izvori koje dodaš, na ovom Mac-u. Par koraka i gledaš.",
        "Noonix TV plays the videos on this Mac and the sources you add yourself. Pick the folders your movies and shows are in; an addon or extension is optional.":
            "Noonix TV pušta snimke sa ovog Mac-a i izvore koje sam dodaš. Izaberi foldere u kojima su ti filmovi i serije; addon ili ekstenzija nisu obavezni.",
        "Noonix TV plays the videos on this Mac and the sources you add yourself. Copy your movies and shows into Files › Noonix TV; an addon or extension is optional.":
            "Noonix TV pušta snimke sa ovog Mac-a i izvore koje sam dodaš. Kopiraj filmove i serije u Fajlovi › Noonix TV; addon ili ekstenzija nisu obavezni.",
        "Noonix TV is only a player. It comes with no videos and no sources: it plays the files on your Mac and whatever addons or extensions you add yourself.":
            "Noonix TV je samo plejer. Ne dolazi ni sa jednim snimkom ni izvorom: pušta fajlove sa tvog Mac-a i addone ili ekstenzije koje sam dodaš.",
        "On this Mac": "Na ovom Mac-u",
        "No videos from this Mac yet": "Još nema snimaka sa ovog Mac-a",
        "A .noonix file on this Mac": ".noonix fajl na ovom Mac-u",
        "A Noonix TV extension saved on this Mac": "Noonix TV ekstenzija sačuvana na ovom Mac-u",
        "Pick it in the window that opened": "Izaberi u prozoru koji se otvorio",
        "How fast this internet connection and this Mac are. The next step picks a picture quality from it.":
            "Koliko su brzi internet i ovaj Mac. Prema tome sledeći korak bira kvalitet slike.",
        "This Mac": "Ovaj Mac",
        "This Mac is the weaker of the two": "Slabija karika je ovaj Mac",
        "this Mac": "ovaj Mac",
        "On This Mac": "Na ovom Mac-u",
        "On Mac": "Na Mac-u",
        "Open Settings": "Otvori podešavanja",
        "Add a network share or a source in Settings › Sources.": "Dodaj mrežni folder ili izvor u Podešavanja › Izvori.",
        "Couldn't load this. Try again.": "Nije uspelo učitavanje. Probaj ponovo.",
        // the upright phone's title page
        "Cast": "Glumci",
        "May be too much for this Mac": "Možda je previše za ovaj Mac",
        "Starts Noonix TV when you sign in to this Mac": "Pokreće Noonix TV kad se prijaviš na Mac",
        "Starts Noonix TV when you sign in, handy on a Mac made for the TV": "Pokreće Noonix TV kad se prijaviš, zgodno za Mac namenjen televizoru",
        "Couldn't change it: move Noonix TV to Applications first": "Nije promenjeno: prvo premesti Noonix TV u Aplikacije",
        "A real keyboard works too, and ⌘V pastes. Back closes this.": "Radi i prava tastatura, a ⌘V lepi. Nazad zatvara.",
        "A real keyboard works too. Back closes this.": "Radi i prava tastatura. Nazad zatvara.",
        "⌘V pastes, Return is done, Esc closes this.": "⌘V lepi, Return završava, Esc zatvara.",
        "Add a folder, or copy videos into Files › Noonix TV": "Dodaj folder, ili kopiraj snimke u Fajlovi › Noonix TV",
        "Settings": "Podešavanja",
        "Search": "Pretraga",
        "Hold OK while watching to say if the source and subtitles fit.": "Dok gledaš, zadrži OK da kažeš da li izvor i titlovi odgovaraju.",
        "On your network": "Na tvojoj mreži",
        "Add a share from a NAS or computer: SMB, WebDAV or FTP": "Dodaj mrežni folder sa NAS-a ili računara: SMB, WebDAV ili FTP",
        "Add a network folder": "Dodaj folder sa mreže",
        "No videos from your network yet": "Još nema snimaka sa tvoje mreže",
        "Add a network share from a NAS or computer: Settings › Sources": "Dodaj mrežni folder sa NAS-a ili računara: Podešavanja › Izvori",
        "Nothing to play yet: add a network share or a source (Your videos step)": "Još nema šta da se pusti: dodaj mrežni folder ili izvor (korak Tvoji snimci)",
        "Noonix TV plays the videos on your network and the sources you add yourself. Add a share from a NAS or computer (SMB, WebDAV or FTP); an addon or extension is optional.":
            "Noonix TV pušta snimke sa tvoje mreže i izvore koje sam dodaš. Dodaj mrežni folder sa NAS-a ili računara (SMB, WebDAV ili FTP); addon ili ekstenzija nisu obavezni.",
        "Nothing here yet: add a network share or a source in Settings › Sources": "Ovde još nema ničega: dodaj mrežni folder ili izvor u Podešavanja › Izvori",
        "The player could not start.": "Plejer nije mogao da se pokrene.",
        "Open in Another Player": "Otvori u drugom plejeru",
        "Video playback through MPVKit (LGPL)": "Puštanje videa preko MPVKit-a (LGPL)",
        "Every bundled library with its license and source: THIRD-PARTY.txt in the app's Resources":
            "Svaka uključena biblioteka sa licencom i izvorom: THIRD-PARTY.txt u Resources aplikacije",
        "Logins are checked whenever the app runs": "Prijave se proveravaju dok aplikacija radi",
        "Open": "Otvori",
        "Match Hz": "Uskladi Hz",
        "Match the screen's refresh rate": "Uskladi osvežavanje ekrana",
        "Switches the screen to 24 / 25 / 50 / 60 Hz for each video (never the resolution or HDR)":
            "Prebacuje ekran na 24 / 25 / 50 / 60 Hz za svaki video (rezoluciju i HDR nikad ne dira)",
        // ios
        "Touch": "Dodir",
        "Tap to select, swipe to scroll, swipe in from the left edge to go back":
            "Dodir bira, prevlačenje pomera, prevlačenje od leve ivice vraća nazad",
        "No player app found: the link is copied": "Nema aplikacije za puštanje: link je kopiran",
        "Copy them into the Files app › Noonix TV": "Kopiraj ih u aplikaciju Fajlovi › Noonix TV",
        // apple tv
        "OK opens the keyboard, here or on your iPhone. Back closes this.":
            "OK otvara tastaturu, ovde ili na tvom iPhone-u. Nazad zatvara ovo.",
        // the player's more menu, airplay
        "More": "Još",
        "Fit to screen": "Uklopi u ekran",
        "Fill the screen": "Popuni ekran",
        "The whole picture, with black bars": "Cela slika, sa crnim trakama",
        "No black bars, the edges cut off": "Bez crnih traka, ivice se odseku",
        "Playing on %1": "Pušta se na %1",
        "the TV": "televizoru",
        "For the picture too, turn on Screen Mirroring": "Za sliku uključi i Preslikavanje ekrana",
        "Couldn't reach GitHub": "Ne mogu da dođem do GitHub-a",
        "Only the sound goes to %1. For the picture, turn on Screen Mirroring to it in Control Center":
            "Na %1 ide samo zvuk. Za sliku uključi Preslikavanje ekrana na njega u Kontrolnom centru",
    ]
}

/// a ui line in the current language; %1, %2… filled from args (qsTr("…").arg(…))
func L(_ s: String, _ args: CustomStringConvertible...) -> String {
    var out = UILang.shared.tr(s)
    for (i, a) in args.enumerated() { out = out.replacingOccurrences(of: "%\(i + 1)", with: a.description) }
    return out
}

/// a line the core sent in english
func Lc(_ s: String) -> String { UILang.shared.core(s) }

/// a counted line: qsTr("%n season(s)", "", n)
func Ln(_ s: String, _ n: Int) -> String { UILang.shared.plural(s, n) }

/// .ts messages: source → translation (numerus ones as their forms)
private final class TsReader: NSObject, XMLParserDelegate {
    var out: [String: String] = [:]
    var core: [String: String] = [:]
    var plural: [String: [String]] = [:]
    private var context = ""
    private var text = "", source = "", numerus = false, forms: [String] = [], translation = ""

    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        text = ""
        if e == "message" { numerus = a["numerus"] == "yes"; forms = []; source = ""; translation = "" }
    }

    func parser(_ p: XMLParser, foundCharacters s: String) { text += s }

    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        switch e {
        case "source": source = text
        case "numerusform": forms.append(text)
        case "translation": translation = text
        case "name": context = text
        case "message":
            if numerus { if !forms.isEmpty { plural[source] = forms } } else if !translation.isEmpty {
                if out[source] == nil { out[source] = translation }
                if context == "core" { core[source] = translation }
            }
        default: break
        }
        text = ""
    }
}
