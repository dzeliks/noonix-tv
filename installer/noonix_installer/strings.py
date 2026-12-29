"""every text, english and serbian. {gaps} are filled by the caller"""
import locale, os
from .base import load_json, save_json

T = {
    "title": ("Noonix TV Installer", "Noonix TV instalacija"),
    "hello": ("Let's get Noonix TV on your TV", "Stavimo Noonix TV na televizor"),
    "tagline": ("Works with LG and Samsung TVs. It takes about five minutes the first time.", "Radi sa LG i Samsung televizorima. Prvi put traje oko pet minuta."),
    "searching": ("Looking for TVs on your network", "Tražim televizore na tvojoj mreži"),
    "none_prep": ("A TV that's on and still isn't found may need its one-time setup first. Which brand is it?", "Televizor koji je upaljen, a ne vidi se, možda prvo treba jednom podesiti. Koja je marka?"),
    "none": ("No TV found. Is it on, and on the same Wi-Fi?", "Nema televizora. Da li je upaljen i na istom Wi-Fi-ju?"),
    "pick": ("Which TV?", "Koji televizor?"),
    "again": ("Search again", "Traži ponovo"),
    "by_ip": ("Type the TV's address", "Upiši adresu televizora"),
    "ip": ("TV address (like 192.168.1.20)", "Adresa televizora (npr. 192.168.1.20)"),
    "which": ("Which brand is it?", "Koja je marka?"),
    "install": ("Install or update", "Instaliraj ili ažuriraj"),
    "remove": ("Remove Noonix TV", "Ukloni Noonix TV"),
    "renew": ("Restart the 1000-hour timer", "Ponovo pokreni tajmer od 1000 sati"),
    "back": ("Back", "Nazad"),
    "quit": ("Quit", "Izlaz"),
    "lang": ("Srpski", "English"),
    "finish": ("Done", "Gotovo"),
    "retry": ("Try again", "Pokušaj ponovo"),
    "next": ("Continue", "Nastavi"),
    "choose": ("Number", "Broj"),
    "enter": ("Press Enter when that's done", "Pritisni Enter kad to uradiš"),
    "yes": ("Yes", "Da"),
    "no": ("No", "Ne"),
    "prep": ("Get the TV ready", "Pripremi televizor"),
    "prep_done": ("The TV is ready", "Televizor je spreman"),
    "dev_on": ("Ready to install", "Spreman za instalaciju"),
    "dev_off": ("Needs a one-time setup", "Treba ga jednom podesiti"),
    "s_connect": ("Connecting to the TV", "Povezujem se sa televizorom"),
    "s_download": ("Downloading Noonix TV", "Preuzimam Noonix TV"),
    "s_sign": ("Preparing it for your TV", "Pripremam ga za tvoj televizor"),
    "s_copy": ("Copying to the TV", "Kopiram na televizor"),
    "s_install": ("Installing", "Instaliram"),
    "s_open": ("Opening it on the TV", "Otvaram ga na televizoru"),
    "done": ("Noonix TV {version} is on your TV", "Noonix TV {version} je na tvom televizoru"),
    "done_sub": ("It's opening now. You'll find it with your other apps.", "Upravo se otvara. Naći ćeš ga među ostalim aplikacijama."),
    "done_hours": ("LG keeps it for {hours} more hours. Come back here and restart the timer before then.", "LG ga čuva još {hours} sati. Vrati se ovde i ponovo pokreni tajmer pre toga."),
    "done_lg": ("LG removes it when developer mode ends (about 41 days). Come back here to restart the timer.", "LG ga briše kad istekne developer mode (oko 41 dan). Vrati se ovde da ponovo pokreneš tajmer."),
    "done_sam": ("It stays on the TV. Run this again to update it.", "Ostaje na televizoru. Pokreni ovo ponovo kad želiš da ga ažuriraš."),
    "removed": ("Noonix TV is off the TV", "Noonix TV je uklonjen sa televizora"),
    "renewed": ("Timer restarted", "Tajmer je ponovo pokrenut"),
    "renewed_hours": ("{hours} hours left.", "Preostalo je {hours} sati."),
    "pass_title": ("Passphrase from the TV", "Passphrase sa televizora"),
    "pass": ("Passphrase from the TV (6 characters)", "Passphrase sa televizora (6 znakova)"),
    "pass_help": ("It's on the TV, at the bottom left of the Developer Mode app. Big and small letters matter.", "Piše na televizoru, dole levo u aplikaciji Developer Mode. Velika i mala slova su bitna."),
    "signin": ("Sign in with Samsung", "Prijavi se na Samsung"),
    "signin_why": ("Newer Samsung TVs only take apps signed with a certificate from a free Samsung account. You sign in on Samsung's own page; this installer never sees your password. Once per TV.",
                   "Noviji Samsung televizori primaju samo aplikacije potpisane sertifikatom sa besplatnog Samsung naloga. Prijavljuješ se na Samsungovoj stranici; ova instalacija nikad ne vidi tvoju lozinku. Jednom po televizoru."),
    "signin_wait": ("Waiting for the sign-in in your browser", "Čekam prijavu u pregledaču"),
    "signin_paste": ("Didn't come back by itself? Open the other page, sign in, copy all the text it shows and paste it here.", "Nije se samo vratilo? Otvori drugu stranicu, prijavi se, kopiraj sav tekst koji pokaže i nalepi ga ovde."),
    "signin_other": ("Open the other page", "Otvori drugu stranicu"),
    "signin_open": ("Open this page, sign in, then copy all the text it shows:", "Otvori ovu stranicu, prijavi se, pa kopiraj sav tekst koji pokaže:"),
    "signin_copy": ("Sign in on the page that opened, copy all the text it shows, then come back and paste it here.", "Prijavi se na stranici koja se otvorila, kopiraj sav tekst koji pokaže, pa se vrati i nalepi ga ovde."),
    "paste": ("Paste it here", "Nalepi ovde"),
    "signin_ok": ("Signed in. Go back to the installer.", "Prijavljen si. Vrati se na instalaciju."),
    "replace": ("Remove it and install again", "Ukloni ga i instaliraj ponovo"),
    "your_ip": ("This device's address", "Adresa ovog uređaja"),
    "preview": ("Unofficial preview. Not made or approved by LG or Samsung.", "Nezvanična probna verzija. LG i Samsung je nisu napravili ni odobrili."),
    "page_open": ("The installer is open. If it isn't, open this address on this phone:", "Instalacija je otvorena. Ako nije, otvori ovu adresu na ovom telefonu:"),
    "page_closed": ("Closed. Type noonix-tv to open it again.", "Zatvoreno. Upiši noonix-tv da je ponovo otvoriš."),
    "page_bye": ("Closed", "Zatvoreno"),
    "page_bye_sub": ("Go back to the terminal. Type noonix-tv there to open the installer again.", "Vrati se u terminal. Tamo upiši noonix-tv da ponovo otvoriš instalaciju."),
    "page_lost": ("The installer was closed. Open it again to continue.", "Instalacija je zatvorena. Otvori je ponovo da nastaviš."),
    "ios_net": ("If iOS asks about devices on your local network, tap Allow, then search again.", "Ako iOS pita za uređaje na lokalnoj mreži, dodirni Allow, pa traži ponovo."),
    "details": ("Details", "Detalji"),
}

# where the tv says its own address
FIND_IP = {
    "samsung": ("Samsung: Settings › All Settings › General › Network › Network Status › IP Settings. Some have Network without General.",
                "Samsung: Settings › All Settings › General › Network › Network Status › IP Settings. Na nekima je Network bez General."),
    "lg": ("LG: Settings › All Settings › General › Network › Wi-Fi Connection (or Wired) › the advanced settings.",
           "LG: Settings › All Settings › General › Network › Wi-Fi Connection (ili Wired) › napredna podešavanja."),
}

# {ip} is this device's address
GUIDE = {
    "samsung": (
        ("Open Apps", "On the TV, go to Home and open Apps.", "Otvori Apps", "Na televizoru idi na Home i otvori Apps."),
        ("Type 12345", "In Apps, scroll all the way down and open App Settings. Then press 1 2 3 4 5 on the remote. No number keys? Press the 123 button (on newer remotes it has a gear too) until a number pad shows on the TV.",
         "Ukucaj 12345", "U Apps idi skroz dole i otvori App Settings. Zatim na daljinskom pritisni 1 2 3 4 5. Nema brojeva? Pritiskaj dugme 123 (na novijim daljinskim ima i zupčanik) dok se brojevi ne pojave na televizoru."),
        ("Turn developer mode on", "Choose On and type {ip} as Host PC IP. Then press OK.", "Uključi developer mode", "Izaberi On i upiši {ip} kao Host PC IP. Zatim pritisni OK."),
        ("Restart the TV", "Hold the power button until the TV turns off and starts again: a short press only puts it to sleep. When Apps says Develop Mode at the top, it worked.",
         "Ponovo pokreni televizor", "Drži dugme za paljenje dok se televizor ne ugasi i ponovo ne upali: kratak pritisak ga samo uspava. Kad u Apps na vrhu piše Develop Mode, uspelo je."),
    ),
    "lg": (
        ("Get the Developer Mode app", "On the TV, open the LG app store (Apps), search for Developer Mode and install it.", "Preuzmi aplikaciju Developer Mode", "Na televizoru otvori LG prodavnicu (Apps), nađi Developer Mode i instaliraj je."),
        ("Sign in", "Open it and sign in with a free LG developer account. You can make one at webostv.developer.lge.com, on this device.", "Prijavi se", "Otvori je i prijavi se besplatnim LG developer nalogom. Pravi se na webostv.developer.lge.com, na ovom uređaju."),
        ("Turn Dev Mode Status on", "The TV restarts by itself.", "Uključi Dev Mode Status", "Televizor se sam ponovo pokreće."),
        ("Turn Key Server on", "Open the Developer Mode app again, turn Key Server on and leave the app open. The 6 characters at the bottom left are the passphrase you'll need next.",
         "Uključi Key Server", "Ponovo otvori Developer Mode, uključi Key Server i ostavi aplikaciju otvorenu. Šest znakova dole levo je passphrase koji ti uskoro treba."),
    ),
}

# key: title, what to do
ERR = {
    "no_storage": ("Nowhere to save files", "Run it from a folder you can write to.", "Nema gde da se sačuva", "Pokreni iz foldera u koji možeš da upisuješ."),
    "no_internet": ("No internet", "Check the connection on this device and try again.", "Nema interneta", "Proveri vezu na ovom uređaju i pokušaj ponovo."),
    "no_release": ("Couldn't find the download", "GitHub didn't have it just now. Try again in a few minutes.", "Preuzimanje nije nađeno", "GitHub ga trenutno nema. Pokušaj za par minuta."),
    "bad_download": ("The download was damaged", "Nothing was installed. Try again.", "Preuzimanje je oštećeno", "Ništa nije instalirano. Pokušaj ponovo."),
    "bad_file": ("That isn't a Noonix TV package", "Choose the .ipk for LG or the .wgt for Samsung.", "To nije Noonix TV paket", "Izaberi .ipk za LG ili .wgt za Samsung."),
    "no_sdk": ("Samsung's certificate files are missing", "Samsung's download server didn't have them. Try again later.", "Nedostaju Samsungovi sertifikati", "Samsungov server ih trenutno nema. Pokušaj kasnije."),
    "bad_ip": ("That isn't an address", "It looks like 192.168.1.20.", "To nije adresa", "Izgleda kao 192.168.1.20."),
    "own_ip": ("That's this device's address", "Type the TV's address instead.", "To je adresa ovog uređaja", "Upiši adresu televizora."),
    "tv_silent": ("The TV doesn't answer", "Check that it's on, and on the same network as this device. A VPN or a guest Wi-Fi gets in the way.", "Televizor ne odgovara", "Proveri da li je upaljen i na istoj mreži. VPN ili gost Wi-Fi smetaju."),
    "tv_dropped": ("The TV hung up", "Try again. If it keeps happening, restart the TV.", "Televizor je prekinuo vezu", "Pokušaj ponovo. Ako se ponavlja, ponovo pokreni televizor."),
    "tv_slow": ("The TV took too long", "Restart the TV and try again.", "Televizor predugo čeka", "Ponovo pokreni televizor i pokušaj opet."),
    "tv_refused": ("The TV said no", "Restart the TV and try again.", "Televizor je odbio", "Ponovo pokreni televizor i pokušaj opet."),
    "tv_install": ("The TV couldn't install it", "Restart the TV and try again. The details below say what the TV answered.", "Televizor nije uspeo da instalira", "Ponovo pokreni televizor i pokušaj opet. Ispod piše šta je televizor odgovorio."),
    "copy_failed": ("Copying to the TV failed", "Free some space on the TV and try again.", "Kopiranje nije uspelo", "Oslobodi prostor na televizoru i pokušaj ponovo."),
    "no_space": ("The TV is full", "Remove an app you don't use and try again.", "Televizor je pun", "Obriši aplikaciju koju ne koristiš i pokušaj ponovo."),
    "not_installed": ("Noonix TV isn't on this TV", "There's nothing to remove.", "Noonix TV nije na ovom televizoru", "Nema šta da se ukloni."),
    "lg_not_samsung": ("That's an LG TV", "Go back and choose LG.", "To je LG televizor", "Vrati se i izaberi LG."),
    "samsung_not_lg": ("That's a Samsung TV", "Go back and choose Samsung.", "To je Samsung televizor", "Vrati se i izaberi Samsung."),
    "sam_dev_off": ("Developer mode is off", "Follow the steps to turn it on. The Host PC IP is {ip}.", "Developer mode je isključen", "Prati korake da ga uključiš. Host PC IP je {ip}."),
    "sam_dev_ip": ("The TV waits for another device", "Its Host PC IP is {other}, but this device is {ip}. Open developer mode again (12345), type {ip} and restart the TV.",
                   "Televizor čeka drugi uređaj", "Njegov Host PC IP je {other}, a ovaj uređaj je {ip}. Ponovo otvori developer mode (12345), upiši {ip} i ponovo pokreni televizor."),
    "sam_restart": ("The TV needs a restart", "Developer mode is on, but it starts only after a restart. Hold the power button until the TV turns off and starts again.",
                    "Televizor treba ponovo pokrenuti", "Developer mode je uključen, ali radi tek posle restarta. Drži dugme za paljenje dok se televizor ne ugasi i ponovo ne upali."),
    "sam_closed": ("The TV doesn't accept apps yet", "Turn developer mode on, with {ip} as Host PC IP, and restart the TV.", "Televizor još ne prima aplikacije", "Uključi developer mode, upiši {ip} kao Host PC IP i ponovo pokreni televizor."),
    "sam_busy": ("The TV is talking to another computer", "A Samsung TV takes one at a time. Close other installers and Tizen Studio, or restart the TV.", "Televizor je zauzet drugim računarom", "Samsung prima samo jedan. Zatvori druge instalacije i Tizen Studio, ili ponovo pokreni televizor."),
    "sam_no_duid": ("The TV didn't give its ID", "Restart the TV and try again.", "Televizor nije dao svoj ID", "Ponovo pokreni televizor i pokušaj opet."),
    "sam_bad_cert": ("The TV refused the certificate", "Check the date and time on the TV, then try again.", "Televizor je odbio sertifikat", "Proveri datum i vreme na televizoru, pa pokušaj ponovo."),
    "sam_other_author": ("Another Noonix TV is already there", "It came from another device or app, so this one can't update it. Removing it also removes its settings.",
                         "Na televizoru je već drugi Noonix TV", "Stigao je sa drugog uređaja, pa ovaj ne može da ga ažurira. Uklanjanje briše i njegova podešavanja."),
    "sam_blocked": ("Samsung blocks this app", "This TV's software refuses it. There's no way around it for now.", "Samsung blokira ovu aplikaciju", "Softver ovog televizora je odbija. Za sada nema rešenja."),
    "sam_too_old": ("This TV is too old", "Noonix TV needs Tizen 4 or newer (2018 and later).", "Televizor je prestar", "Noonix TV traži Tizen 4 ili noviji (od 2018)."),
    "sam_cert": ("Samsung didn't make a certificate", "Sign in again and try once more.", "Samsung nije napravio sertifikat", "Prijavi se ponovo i pokušaj još jednom."),
    "sam_expired": ("The sign-in ran out", "Sign in with Samsung again.", "Prijava je istekla", "Ponovo se prijavi na Samsung."),
    "bad_token": ("That isn't the text from Samsung's page", "Copy everything it shows, from { to }.", "To nije tekst sa Samsungove stranice", "Kopiraj sve što pokaže, od { do }."),
    "need_signin": ("Samsung sign-in needed", "This TV wants a certificate from a free Samsung account.", "Potrebna je Samsung prijava", "Ovaj televizor traži sertifikat sa besplatnog Samsung naloga."),
    "need_passphrase": ("Passphrase needed", "Type the one the Developer Mode app shows on the TV.", "Potreban je passphrase", "Upiši onaj koji pokazuje aplikacija Developer Mode na televizoru."),
    "lg_dev_off": ("Developer mode is off", "Follow the steps to turn it on.", "Developer mode je isključen", "Prati korake da ga uključiš."),
    "lg_closed": ("The TV doesn't accept apps yet", "Turn Dev Mode Status on in the Developer Mode app.", "Televizor još ne prima aplikacije", "Uključi Dev Mode Status u aplikaciji Developer Mode."),
    "lg_keyserver": ("Key Server is off", "Open the Developer Mode app on the TV, turn Key Server on and leave the app open.", "Key Server je isključen", "Otvori Developer Mode na televizoru, uključi Key Server i ostavi aplikaciju otvorenu."),
    "lg_passphrase": ("Wrong passphrase", "Type it exactly as the TV shows it. It changes when developer mode is turned on again.", "Pogrešan passphrase", "Upiši ga tačno kao na televizoru. Menja se kad ponovo uključiš developer mode."),
    "lg_login": ("The TV didn't accept the key", "Turn Key Server off and on in the Developer Mode app, then try again.", "Televizor nije prihvatio ključ", "Isključi i uključi Key Server u aplikaciji Developer Mode, pa pokušaj ponovo."),
    "lg_link": ("Couldn't talk to the TV", "Restart the TV and try again.", "Veza sa televizorom nije uspela", "Ponovo pokreni televizor i pokušaj opet."),
    "lg_session": ("LG didn't restart the timer", "Open the Developer Mode app on the TV and press Extend there. If the time already ran out, turn Dev Mode Status on again and install once more.",
                   "LG nije pokrenuo tajmer", "Otvori Developer Mode na televizoru i pritisni Extend. Ako je vreme već isteklo, ponovo uključi Dev Mode Status i instaliraj još jednom."),
    "crash": ("Something broke", "Try again. If it keeps happening, send the details below to github.com/dzeliks/noonix-tv/issues.", "Nešto se pokvarilo", "Pokušaj ponovo. Ako se ponavlja, pošalji detalje na github.com/dzeliks/noonix-tv/issues."),
}

_lang = None


def lang():
    global _lang
    if _lang is None:
        try:
            _lang = load_json("settings.json").get("lang")
        except Exception:
            pass
        if _lang not in ("en", "sr"):
            env = " ".join(os.environ.get(k, "") for k in ("LC_ALL", "LC_MESSAGES", "LANG"))
            try:
                env += " " + str(locale.getlocale()[0])
            except ValueError:
                pass
            _lang = "sr" if any(x.lower().startswith(("sr", "bs", "hr", "serbian", "bosnian", "croatian")) for x in env.split()) else "en"
    return _lang


def set_lang(value):
    global _lang
    _lang = "sr" if value == "sr" else "en"
    save_json("settings.json", dict(load_json("settings.json"), lang=_lang))


def fill(text, kw):
    for k, v in kw.items():
        text = text.replace("{%s}" % k, str(v if v is not None else ""))
    return text


def t(key, **kw): return fill(T[key][lang() == "sr"], kw)


def guide(brand, ip):
    i = 2 * (lang() == "sr")
    return [(x[i], fill(x[i + 1], {"ip": ip or "?"})) for x in GUIDE[brand]]


def find_ip():
    return {b: x[lang() == "sr"] for b, x in FIND_IP.items()}


def error(e):
    """(title, what to do, technical detail)"""
    i = 2 * (lang() == "sr")
    x = ERR.get(e.key) or ERR["crash"]
    return x[i], fill(x[i + 1], e.kw), str(e.kw.get("why") or "")
