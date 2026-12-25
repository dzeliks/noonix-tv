// is this file (or subtitle) the title we want? read from its name alone: the title's names, the
// year, a country tag, and for a show the episode's own name. a name tmdb lists for this title can
// be another title's real one ("the wonderfully weird world of gumball" sits under the 2011 show as
// "season 7" and is the 2025 show), and two titles can share one name (the office, ghosts)
use crate::stremio::Stream;
use once_cell::sync::Lazy;
use regex::Regex;

/// what the name says about the title
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, PartialOrd, Ord)]
pub enum Fit {
    #[default]
    Fine,
    /// may be the other title of that name, or holds more than this episode
    Unsure,
    /// a name we don't know: a foreign release name, or another title
    Unknown,
    /// another title or another episode, by its own words
    Other,
}

/// another title with this very name
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Namesake {
    pub year: Option<i64>,
    /// known well enough that a name without a year may mean it
    pub known: bool,
}

#[derive(Debug, Clone, Default)]
pub struct Ident {
    /// title, original title, alternatives (no other title's own name among them)
    pub titles: Vec<String>,
    /// names that belong to another title
    pub not: Vec<String>,
    pub year: Option<i64>,
    /// iso countries, as tmdb gives them ("US", "GB")
    pub countries: Vec<String>,
    pub namesakes: Vec<Namesake>,
    /// the wanted episode's name, and its season's others
    pub episode: Option<String>,
    pub others: Vec<String>,
}

pub fn words(t: &str) -> Vec<String> {
    t.to_lowercase()
        .replace('&', " and ")
        .replace(['\'', '’'], "")
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .map(str::to_owned)
        .collect()
}

/// a name's words without its articles
fn core_words(v: &[String]) -> Vec<String> {
    v.iter().filter(|x| !matches!(x.as_str(), "the" | "a" | "an")).cloned().collect()
}

pub fn same_title(a: &str, b: &str) -> bool {
    let (a, b) = (core_words(&words(a)), core_words(&words(b)));
    !a.is_empty() && a == b
}

static EPISODE: Lazy<Regex> = Lazy::new(|| Regex::new(r"(?i)\b(s\d{1,2}[ .]?e\d{1,4}|s\d{1,2}\b|\d{1,2}x\d{2,3}|season\s?\d|complete)").unwrap());
/// one episode's tag, and the end of a range behind it (s01e03-e04, s01e03e04, 1x03-04)
static ONE: Lazy<Regex> = Lazy::new(|| Regex::new(r"(?i)\b(?:s\d{1,2}[ .]?e|\d{1,2}x)(\d{1,4})(?:(?:-e?|\s-\s?e|\s?e)(\d{2,4})\b)?").unwrap());
static YEAR: Lazy<Regex> = Lazy::new(|| Regex::new(r"\b(19[2-9]\d|20[0-4]\d)\b").unwrap());
static QUALITY: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"(?i)\b(2160p|1080[pi]|720p|576p|480p|4k|uhd|web-?dl|web-?rip|web|blu-?ray|bdrip|remux|hdtv|dvdrip|amzn|dsnp|nf|hmax|x26[45]|h ?26[45]|hevc)\b").unwrap());
static SITE: Lazy<Regex> = Lazy::new(|| Regex::new(r"(?i)^\s*(\[[^\]]*\]|www\.\S+\s*-?)\s*").unwrap());

fn plain(name: &str) -> String {
    let n = name.rsplit('/').next().unwrap_or(name).replace(['.', '_'], " ");
    SITE.replace(&n, "").into_owned()
}

#[derive(Debug, Default, PartialEq)]
pub struct Named {
    pub words: Vec<String>,
    pub year: Option<i64>,
    /// "us", "uk"... right behind the name
    pub country: Option<String>,
}

/// the release's own name and year, from the front of the file name: "Friends S01E01 ..." ->
/// friends, "Dune.Part.Two.2024.2160p" -> dune part two, 2024
pub fn named(raw: &str) -> Option<Named> {
    let name = plain(raw);
    let cut = [EPISODE.find(&name), QUALITY.find(&name)].into_iter().flatten().map(|m| m.start()).min()?;
    let mut head = name[..cut].to_owned();
    // a year right before the cut belongs to the release, not the title ("Dune Part Two 2024")
    let mut year = None;
    if let Some(m) = YEAR.find_iter(&head).last() {
        if m.start() > 0 && head[m.end()..].trim().trim_matches(|c: char| !c.is_alphanumeric()).is_empty() {
            year = m.as_str().parse().ok();
            head.truncate(m.start());
        }
    }
    let mut w = words(&head);
    let mut country = None;
    while w.len() > 1 && matches!(w.last().map(String::as_str), Some("us" | "uk" | "au" | "nz" | "ca")) {
        country = w.pop();
    }
    (!w.is_empty()).then_some(Named { words: w, year, country })
}

/// what stands between the episode's tag and the technical part: mostly the episode's name
fn episode_words(raw: &str) -> Vec<String> {
    let name = plain(raw);
    let Some(m) = ONE.find(&name) else { return Vec::new() };
    let rest = &name[m.end()..];
    let end = QUALITY.find(rest).map_or(rest.len(), |q| q.start());
    words(&rest[..end])
}

/// more than one episode in the file, by its tag
pub fn range(raw: &str) -> bool {
    let name = plain(raw);
    ONE.captures(&name).is_some_and(|c| match (c[1].parse::<u32>(), c.get(2).and_then(|x| x.as_str().parse::<u32>().ok())) {
        (Ok(a), Some(b)) => b > a && b - a < 30,
        _ => false,
    })
}

/// `w` taken apart completely into episode names: which ones, None when a word is left over
fn split_names(w: &[String], names: &[Vec<String>]) -> Option<Vec<usize>> {
    if w.is_empty() {
        return Some(Vec::new());
    }
    // "the third and the debt"
    if w[0] == "and" && w.len() > 1 {
        if let Some(v) = split_names(&w[1..], names) {
            return Some(v);
        }
    }
    names.iter().enumerate().filter(|(_, n)| !n.is_empty() && w.starts_with(n)).find_map(|(i, n)| {
        let mut rest = split_names(&w[n.len()..], names)?;
        rest.insert(0, i);
        Some(rest)
    })
}

fn contains(w: &[String], part: &[String]) -> bool {
    !part.is_empty() && w.windows(part.len()).any(|x| x == part)
}

impl Ident {
    /// the episode's name in the file's: Some(Fine) = it says this one
    fn episode_fit(&self, raw: &str) -> Option<Fit> {
        if self.episode.is_none() && self.others.is_empty() {
            return None;
        }
        let own = self.episode.as_deref().map(words).unwrap_or_default();
        let w = episode_words(raw);
        if !w.is_empty() {
            let mut names = vec![own.clone()];
            names.extend(self.others.iter().map(|o| words(o)).filter(|o| *o != own));
            if let Some(found) = split_names(&w, &names) {
                return Some(match (found.contains(&0), found.len()) {
                    (true, 1) => Fit::Fine,
                    (true, _) => Fit::Unsure,
                    (false, _) => Fit::Other,
                });
            }
            if contains(&w, &own) && !range(raw) {
                return Some(Fit::Fine);
            }
        }
        range(raw).then_some(Fit::Unsure)
    }

    /// a name against this title. everything the name says counts: another year, another country of
    /// two titles sharing the name, another episode
    pub fn fit(&self, raw: &str) -> Fit {
        let ep = self.episode_fit(raw);
        if ep == Some(Fit::Other) {
            return Fit::Other;
        }
        let Some(n) = named(raw) else { return ep.unwrap_or_default() };
        if self.titles.is_empty() {
            return ep.unwrap_or_default();
        }
        let own = core_words(&n.words);
        if self.not.iter().any(|t| core_words(&words(t)) == own) {
            return Fit::Other;
        }
        if let (Some(a), Some(b)) = (n.year, self.year) {
            // a year off happens (a festival, another country); not when the other title is from then
            if (a - b).abs() > 1 || (a != b && self.namesakes.iter().any(|s| s.year == Some(a))) {
                return Fit::Other;
            }
        }
        if !self.titles.iter().any(|t| core_words(&words(t)) == own) {
            return Fit::Unknown;
        }
        if !self.namesakes.is_empty() {
            let iso = |c: &str| if c == "uk" { "GB".to_owned() } else { c.to_uppercase() };
            let country = n.country.as_deref().map(iso);
            if let (Some(c), false) = (&country, self.countries.is_empty()) {
                if !self.countries.contains(c) {
                    return Fit::Other;
                }
            }
            let sure = n.year.is_some() || country.is_some() || ep == Some(Fit::Fine);
            if !sure && self.namesakes.iter().any(|s| s.known) {
                return Fit::Unsure;
            }
        }
        ep.unwrap_or_default()
    }

    pub fn fit_stream(&self, s: &Stream) -> Fit {
        self.fit(s.filename.as_deref().unwrap_or_else(|| s.title.lines().next().unwrap_or("")))
    }

    /// the listed names a file goes by that aren't the title's first two: worth a look whose they are
    pub fn doubtful<'a>(&'a self, main: usize, names: impl Iterator<Item = &'a str>) -> Vec<String> {
        let firsts: Vec<Vec<String>> = self.titles.iter().take(main).map(|t| core_words(&words(t))).collect();
        let mut out: Vec<String> = Vec::new();
        for raw in names {
            let Some(n) = named(raw) else { continue };
            let own = core_words(&n.words);
            if firsts.contains(&own) {
                continue;
            }
            if let Some(t) = self.titles.iter().skip(main).find(|t| core_words(&words(t)) == own) {
                if !out.contains(t) {
                    out.push(t.clone());
                }
            }
        }
        out
    }
}

/// a release's make without its episode: "show.s01e03.the.third.1080p.amzn.web-dl.mkv" and e04's
/// are one ("show|1080p amzn web dl"). for the files that carry no group
pub fn shape(raw: &str) -> Option<String> {
    let name = plain(raw);
    let name = [" mkv", " mp4", " avi", " m4v", " ts"].iter().fold(name, |n, e| n.strip_suffix(e).map(str::to_owned).unwrap_or(n));
    let n = named(raw)?;
    let q = QUALITY.find(&name)?;
    let tail = words(&name[q.start()..]);
    (tail.len() >= 2).then(|| format!("{}|{}", n.words.join(" "), tail.join(" ")))
}

/// who made a release: its group, or its make when the name carries none ("~show|1080p amzn web dl")
pub fn family(s: &Stream) -> Option<String> {
    match s.group.as_deref().filter(|g| crate::stremio::real_group(g)) {
        Some(g) => Some(g.to_lowercase()),
        None => shape(s.filename.as_deref().unwrap_or(&s.title)).map(|x| format!("~{x}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn gumball(ep: usize) -> Ident {
        let eps = ["The DVD", "The Responsible", "The Third", "The Debt", "The End", "The Dress", "The Quest", "The Spoon"];
        Ident {
            titles: vec!["The Amazing World of Gumball".into(), "Гъмбол".into()],
            not: vec!["The Wonderfully Weird World of Gumball".into()],
            year: Some(2011),
            countries: vec!["US".into(), "GB".into()],
            episode: Some(eps[ep - 1].into()),
            others: eps.iter().enumerate().filter(|(i, _)| i + 1 != ep).map(|(_, e)| e.to_string()).collect(),
            ..Default::default()
        }
    }

    #[test]
    fn the_old_gumball_and_its_episodes() {
        let (e1, e2, e3) = (gumball(1), gumball(2), gumball(3));
        assert_eq!(e1.fit("The Wonderfully Weird World of Gumball S01E01 The Burger 1080p DSNP WEB-DL DDP5 1 H 264-NTb.mkv"), Fit::Other);
        assert_eq!(e1.fit("The.Amazing.World.of.Gumball.S01E01.DUAL.VFI.1080p.WEB.H264-LACTEL.mkv"), Fit::Fine);
        // another numbering: this s01e02 is episodes 3 and 4
        assert_eq!(e2.fit("The Amazing World of Gumball S01E02 The Third-The Debt 1080p WEB-DL AAC2 0 H 264-SA89.mkv"), Fit::Other);
        assert_eq!(e3.fit("The Amazing World of Gumball S01E02 The Third-The Debt 1080p WEB-DL AAC2 0 H 264-SA89.mkv"), Fit::Unsure);
        assert_eq!(e3.fit("1x03-04 The Amazing World of Gumball [The Third] + [The Debt] 1080p.mkv"), Fit::Unsure);
        assert_eq!(e3.fit("The.Amazing.World.of.Gumball.S01E03.The.Third.1080p.AMZN.WEB-DL.mkv"), Fit::Fine);
        // the episode's name counts, not a number from another order
        assert_eq!(e1.fit("The.Amazing.World.of.Gumball.S01E02.The.DVD.Webrip.EN.US"), Fit::Fine);
        assert_eq!(e1.fit("The.Amazing.World.of.Gumball.2025.S01E01.1080p.WEB.mkv"), Fit::Other);
        assert_eq!(e1.fit("The Amazing World of Gumball (2011) S01E01 - The DVD.1080p.H265.EAC3.6CH-MNKYDDL"), Fit::Fine);
    }

    // the tv web app's port passes the same cases (tv/test/ident.test.mjs)
    #[test]
    fn shared_cases() {
        let v: serde_json::Value = serde_json::from_str(include_str!("../fixtures/title-fits.json")).unwrap();
        let list = |x: &serde_json::Value| x.as_array().unwrap().iter().map(|t| t.as_str().unwrap().to_owned()).collect::<Vec<_>>();
        for c in v["fits"].as_array().unwrap() {
            let t = &v["titles"][c["title"].as_str().unwrap()];
            let i = Ident {
                titles: list(&t["titles"]),
                not: list(&t["not"]),
                year: t["year"].as_i64(),
                countries: list(&t["countries"]),
                namesakes: t["namesakes"].as_array().unwrap().iter().map(|n| Namesake { year: n["year"].as_i64(), known: n["known"] == true }).collect(),
                episode: t["episode"].as_str().map(str::to_owned),
                others: list(&t["others"]),
            };
            let name = c["name"].as_str().unwrap();
            assert_eq!(format!("{:?}", i.fit(name)).to_lowercase(), c["fit"].as_str().unwrap(), "{name}");
        }
        for c in v["groups"].as_array().unwrap() {
            let name = c["name"].as_str().unwrap();
            let s = Stream { filename: Some(name.into()), ..crate::stremio::parse_release(name) };
            assert_eq!(family(&s).as_deref(), c["family"].as_str(), "{name}");
        }
    }

    #[test]
    fn two_titles_with_one_name() {
        let us = Ident {
            titles: vec!["The Office".into()], year: Some(2005), countries: vec!["US".into()],
            namesakes: vec![Namesake { year: Some(2001), known: true }], episode: Some("Diversity Day".into()), others: vec!["Pilot".into()], ..Default::default()
        };
        assert_eq!(us.fit("The.Office.US.S01E02.1080p.BluRay.x265.mkv"), Fit::Fine);
        assert_eq!(us.fit("The.Office.UK.S01E02.1080p.BluRay.x265.mkv"), Fit::Other);
        assert_eq!(us.fit("The.Office.2001.S01E02.1080p.WEB.mkv"), Fit::Other);
        assert_eq!(us.fit("The.Office.S01E02.1080p.BluRay.x265.mkv"), Fit::Unsure);
        assert_eq!(us.fit("The.Office.S01E02.Diversity.Day.1080p.BluRay.x265.mkv"), Fit::Fine);
        // one year apart is the same film, unless another film of that name is from then
        let mut film = Ident { titles: vec!["Pinocchio".into()], year: Some(2021), ..Default::default() };
        assert_eq!(film.fit("Pinocchio.2022.1080p.WEB.mkv"), Fit::Fine);
        film.namesakes = vec![Namesake { year: Some(2022), known: false }];
        assert_eq!(film.fit("Pinocchio.2022.1080p.WEB.mkv"), Fit::Other);
        assert_eq!(film.fit("Pinocchio.1080p.WEB.mkv"), Fit::Fine);
    }

    #[test]
    fn makes_without_a_group() {
        let a = shape("The.Amazing.World.of.Gumball.S01E03.The.Third.1080p.AMZN.WEB-DL.mkv").unwrap();
        assert_eq!(a, "the amazing world of gumball|1080p amzn web dl");
        assert_eq!(shape("the.amazing.world.of.gumball.s01e04.the.debt.1080p.amzn.web-dl.mkv").unwrap(), a);
        assert_eq!(shape("video.mkv"), None);
    }

    #[test]
    fn only_borrowed_names_are_looked_up() {
        let i = Ident { titles: vec!["Attack on Titan".into(), "進撃の巨人".into(), "Shingeki no Kyojin".into(), "AoT".into()], ..Default::default() };
        let names = ["Attack.on.Titan.S01E01.1080p.mkv", "Shingeki no Kyojin S01E01 1080p.mkv", "Other.S01E01.1080p.mkv"];
        assert_eq!(i.doubtful(2, names.into_iter()), ["Shingeki no Kyojin"]);
    }
}
