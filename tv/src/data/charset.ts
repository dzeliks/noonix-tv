// the text of a subtitle file, whatever it was saved in (core subtitles.rs decode): most are utf-8, many balkan and
// central european ones still windows-1250, which read as utf-8 shows � for every č ć š ž đ
const cp1250 = "€\ufffd‚\ufffd„…†‡\ufffd‰Š‹ŚŤŽŹ\ufffd‘’“”•–—\ufffd™š›śťžź\u00a0ˇ˘Ł¤Ą¦§¨©Ş«¬\u00ad®Ż°±˛ł´µ¶·¸ąş»Ľ˝ľżŔÁÂĂÄĹĆÇČÉĘËĚÍÎĎĐŃŇÓÔŐÖ×ŘŮÚŰÜÝŢßŕáâăäĺćçčéęëěíîďđńňóôőö÷řůúűüýţ˙"
const cp1251 = "ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—\ufffd™љ›њќћџ\u00a0ЎўЈ¤Ґ¦§Ё©Є«¬\u00ad®Ї°±Ііґµ¶·ё№є»јЅѕїАБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмнопрстуфхцчшщъыьэюя"

/** what a language's files were saved in before utf-8 (639-1). the rest: 1250, or 1251 when the letters are cyrillic */
const pages: { [code: string]: string } = {
    en: "windows-1252", de: "windows-1252", fr: "windows-1252", es: "windows-1252", it: "windows-1252", pt: "windows-1252",
    nl: "windows-1252", sv: "windows-1252", da: "windows-1252", no: "windows-1252", fi: "windows-1252",
    el: "windows-1253", tr: "windows-1254", he: "windows-1255", ar: "windows-1256", lt: "windows-1257", vi: "windows-1258",
    th: "windows-874", ja: "shift_jis", ko: "euc-kr", zh: "gb18030",
}

function by(table: string, b: Uint8Array): string {
    const out: string[] = []
    let part = ""
    for (let i = 0; i < b.length; i++) {
        part += b[i] < 0x80 ? String.fromCharCode(b[i]) : table.charAt(b[i] - 0x80)
        if (part.length > 8000) { out.push(part); part = "" }
    }
    return out.join("") + part
}

function read(name: string, b: Uint8Array): string | null {
    try { return new TextDecoder(name).decode(b) } catch (e) { return null }
}

/** utf-8, null when it isn't. one broken character in a good file (cut off at the end) doesn't make it another kind */
function utf8(b: Uint8Array): string | null {
    const t = read("utf-8", b)
    if (t === null) return null
    let bad = 0, good = 0
    for (let i = 0; i < t.length; i++) {
        const c = t.charCodeAt(i)
        if (c === 0xfffd) bad++; else if (c > 0x7f) good++
    }
    // a file with � saved in it is utf-8 too: its bytes say so
    if (!bad || good > bad * 4) return t
    let saved = 0
    for (let i = 0; i + 2 < b.length; i++) if (b[i] === 0xef && b[i + 1] === 0xbf && b[i + 2] === 0xbd) saved++
    return saved === bad ? t : null
}

/** code: the language it should be in (639-1, "" when nobody says) */
export function decode(b: Uint8Array, code: string): string {
    if (b[0] === 0xff && b[1] === 0xfe) return read("utf-16le", b) || ""
    if (b[0] === 0xfe && b[1] === 0xff) return read("utf-16be", b) || ""
    const t = utf8(b)
    if (t !== null) return t
    const page = pages[code] ? read(pages[code], b) : null
    if (page !== null) return page
    let high = 0, plain = 0
    for (let i = 0; i < b.length; i++) {
        const c = b[i] | 0x20
        if (b[i] >= 0xc0) high++; else if (c >= 0x61 && c <= 0x7a) plain++
    }
    return by(high > plain ? cp1251 : cp1250, b)
}
