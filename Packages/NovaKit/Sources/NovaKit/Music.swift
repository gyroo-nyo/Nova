import Foundation

/// "Play a song for this situation": a song you name, one of your playlists, or a vibe the
/// model turns into a song. Songs come from the free iTunes Search API and play in Music.app
/// (MusicKit's catalog needs a paid developer ID).
public enum Music {
    public enum Request: Equatable, Sendable {
        case song(String), playlist(String), vibe(String)
    }

    public struct Song: Equatable, Sendable {
        public var title: String, artist: String, url: URL
        /// Its track number on the album.
        public var track: Int = 1
        /// The album it's on, and how many songs that album has.
        public var album: String = "", albumTracks: Int = 0
    }

    /// The artist's best albums, best first, from their Apple Music page.
    public static func bestAlbums(of artistID: Int) async -> [Song] {
        guard let page = URL(string: "https://music.apple.com/\(store)/artist/\(artistID)"),
              let (data, _) = try? await URLSession.shared.data(from: page) else { return [] }
        return bestAlbums(inPage: String(decoding: data, as: UTF8.self)).compactMap { id, title in
            URL(string: "https://music.apple.com/\(store)/album/\(id)").map { Song(title: "", artist: "", url: $0, album: title) }
        }
    }

    /// (album id, title), best first: Apple's editors' "Essential Albums" (Back In Black,
    /// Highway to Hell…), else the studio albums (no live ones or compilations) in the order
    /// they first show up in the artist's Top Songs.
    public static func bestAlbums(inPage html: String) -> [(id: String, title: String)] {
        guard let tag = html.range(of: #"id="serialized-server-data""#),
              let open = html[tag.upperBound...].range(of: ">"),
              let close = html[open.upperBound...].range(of: "</script>"),
              let json = try? JSONSerialization.jsonObject(with: Data(html[open.upperBound..<close.lowerBound].utf8)) else { return [] }
        var essential: [(id: String, title: String)] = [], studio: [(id: String, title: String)] = [], fromTopSongs: [String] = []
        func walk(_ node: Any) {
            if let list = node as? [Any] { list.forEach(walk); return }
            guard let dict = node as? [String: Any] else { return }
            if let section = dict["id"] as? String, let items = dict["items"] as? [[String: Any]] {
                if section.hasSuffix(".Essentials-AdaptiveHorizontalSquareLockupSection") {
                    essential = items.compactMap { item in
                        let lockup = item["horizontalLockup"] as? [String: Any]
                        guard let id = lockup?["id"] as? String, let title = lockup?["title"] as? String else { return nil }
                        return (id, title)
                    }
                } else if section.hasSuffix(".Albums-SquareLockupSection") {
                    studio = items.compactMap { item in
                        guard let id = item["id"] as? String,
                              let title = (item["titleLinks"] as? [[String: Any]])?.first?["title"] as? String else { return nil }
                        return (id, title)
                    }
                } else if section.hasSuffix(".TopSongs-TrackLockupSection") {
                    fromTopSongs = items.compactMap { item in
                        let url = (item["contentDescriptor"] as? [String: Any])?["url"] as? String ?? ""
                        return url.firstMatch(of: /\/album\/[^\/]+\/(\d+)/).map { String($0.1) }
                    }
                }
            }
            dict.values.forEach(walk)
        }
        walk(json)
        func rank(_ id: String) -> Int { fromTopSongs.firstIndex(of: id) ?? .max }
        let ranked = studio.enumerated().sorted { (rank($0.element.id), $0.offset) < (rank($1.element.id), $1.offset) }.map(\.element)
        // Essentials first, then the rest. "DAMN. COLLECTORS EDITION." and "DAMN." are one album: keep the plain one.
        let all = essential + ranked
        let keys = all.map { albumKey($0.title) }
        var seen = Set<String>()
        return all.filter { album in
            let key = albumKey(album.title)
            return !keys.contains { $0 != key && key.hasPrefix($0) } && seen.insert(key).inserted
        }
    }

    /// The artist's top albums, from their most popular songs (most popular first): one song
    /// per album, singles and EPs left out, deluxe editions counted once, and only songs the
    /// artist leads (not Sia's album because Kendrick features on one song).
    public static func topAlbums(_ songs: [Song], by artist: String) -> [Song] {
        var seen = Set<String>()
        return songs.filter {
            $0.albumTracks >= 6 && $0.artist.lowercased().hasPrefix(artist.lowercased()) && seen.insert(albumKey($0.album)).inserted
        }
    }

    /// "good kid, m.A.A.d city (Deluxe)" and "good kid, m.A.A.d city" are one album.
    public static func albumKey(_ album: String) -> String {
        Fuzzy.words(album.components(separatedBy: CharacterSet(charactersIn: "([")).first ?? album).joined()
    }

    /// The Music.app link for a store link: `music://…?i=<song>&app=music`.
    public static func appLink(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let song = (parts.queryItems ?? []).filter { $0.name == "i" }
        parts.scheme = "music"
        parts.queryItems = song + [URLQueryItem(name: "app", value: "music")]
        return parts.url
    }

    /// "Play some drake", "songs by X": clearly an artist, even if a song has that name too.
    public static func namesArtist(_ text: String) -> Bool {
        text.lowercased().contains(/^(?:nova,? )?play (?:some |songs by |music by |something by |a song by )/)
    }

    /// "play blinding lights" → a song; "play my workout playlist" → a playlist;
    /// "late-night debugging ke liye kuch chala do" or "play something" → a vibe.
    public static func request(_ text: String) -> Request {
        var t = text.lowercased().replacingOccurrences(of: #"[,.!?;:"“”]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        // Speech repeats the ask ("play, naksha, play naksha"): the last "play …" is the request.
        if let last = t.range(of: "play ", options: .backwards), last.lowerBound != t.startIndex,
           t[t.startIndex..<last.lowerBound].contains("play") {
            t = String(t[last.lowerBound...])
        }
        let filler = #"^(?:(?:please|nova|play|my|the|meri|mera)\s+)+|\s+(?:playlist|chala do|chalao|lagao|laga do|bajao|on apple music|in music|on music|song|gaana)$"#
        func strip(_ s: String) -> String {
            var s = s, last = ""
            while s != last { last = s; s = s.replacingOccurrences(of: filler, with: "", options: .regularExpression) }
            return s.replacingOccurrences(of: "playlist", with: "").trimmingCharacters(in: .whitespaces)
        }
        if t.contains("playlist") { return .playlist(strip(t)) }
        let vibey = ["something", "some ", "anything", "kuch", "koi", "ke liye", "for ", "vibe", "mood", "music", "songs"]
        // "play some kanye" / "play songs by michael jackson": the artist, not a vibe.
        if let artist = t.firstMatch(of: /^play (?:some |songs by |music by |something by |a song by )(.+)$/)?.1,
           !vibey.contains(where: String(artist).contains) {
            return .song(strip(String(artist)))
        }
        if t.hasPrefix("play "), !vibey.contains(where: t.contains) { return .song(strip(t)) }
        return .vibe(text)
    }

    /// "hola amigo by krishna" → ("hola amigo", "krishna").
    public static func titleAndArtist(_ name: String) -> (title: String, artist: String)? {
        guard let by = name.range(of: " by ", options: .backwards) else { return nil }
        let title = name[..<by.lowerBound].trimmingCharacters(in: .whitespaces)
        let artist = name[by.upperBound...].trimmingCharacters(in: .whitespaces)
        return title.isEmpty || artist.isEmpty ? nil : (title, artist)
    }

    /// Artists whose names have symbols, as speech writes them ("Krishna" is KR$NA).
    static let spoken: [String: String] = [
        "krishna": "kr$na", "krsna": "kr$na", "kr sna": "kr$na", "karan krishna": "kr$na",
        "asap rocky": "a$ap rocky", "a sap rocky": "a$ap rocky", "asap ferg": "a$ap ferg",
        "kesha": "ke$ha", "ty dollar sign": "ty dolla $ign", "suicide boys": "$uicideboy$",
    ]

    public static func catalogName(_ said: String) -> String {
        spoken[Fuzzy.words(said).joined(separator: " ")] ?? said
    }

    /// "Hola Amigo by KR$NA": that artist's song, even when Apple's plain search ranks another
    /// artist's "Holá Amigö" first. Searches title + artist, then the artist's whole catalog.
    public static func song(_ title: String, by said: String) async -> Song? {
        let by = catalogName(said)
        func theirs(_ song: Song) -> Bool {
            song.artist.split(separator: #/, | & /#).contains { startsName(by, of: String($0)) }
        }
        let found = ((try? await find("\(title) \(by)")) ?? []).filter(theirs)
        if let hit = Fuzzy.best(title, found, name: \.title) { return hit }
        guard let artist = await artist(named: by, loose: true) else { return nil }
        return Fuzzy.best(title, await topSongs(of: artist.id, limit: 200), name: \.title)
    }

    static var store: String { Locale.current.region?.identifier.lowercased() ?? "us" }

    /// The artist you named ("play gorillaz"; "kanye" is Kanye West): the first result whose
    /// name starts with your words, in Apple's order of relevance. `loose` takes Apple's top
    /// pick as is: its search fixes misheard names ("kandik lamar" is Kendrick Lamar).
    public static func artist(named term: String, loose: Bool = false) async -> (id: Int, name: String)? {
        var url = URLComponents(string: "https://itunes.apple.com/search")!
        url.queryItems = [.init(name: "term", value: term), .init(name: "entity", value: "musicArtist"), .init(name: "limit", value: "5"), .init(name: "country", value: store)]
        guard let (data, _) = try? await URLSession.shared.data(from: url.url!) else { return nil }
        let results = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["results"] as? [[String: Any]] ?? []
        return results.lazy.compactMap { r -> (Int, String)? in
            guard let id = r["artistId"] as? Int, let name = r["artistName"] as? String, loose || startsName(term, of: name) else { return nil }
            return (id, name)
        }.first
    }

    /// The artist most of these songs are by, features counted ("Kendrick Lamar, SZA").
    public static func mostCommonArtist(_ songs: [Song]) -> String? {
        let names = songs.flatMap { $0.artist.split(separator: #/, | & /#).map(String.init) }
        return Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +).max { $0.value < $1.value }?.key
    }

    /// "kanye" starts "Kanye West"; "tame impala" is Tame Impala.
    public static func startsName(_ said: String, of name: String) -> Bool {
        let heard = Fuzzy.words(said), full = Fuzzy.words(name)
        return isWholeName(said, of: name) || (!heard.isEmpty && heard.count <= full.count && zip(heard, full).allSatisfy(Fuzzy.similar))
    }

    /// "tame impala" is Tame Impala; "blinding lights" isn't The Weeknd.
    public static func isWholeName(_ said: String, of name: String) -> Bool {
        let heard = Fuzzy.words(said), full = Fuzzy.words(name)
        return !heard.isEmpty && (heard.joined() == full.joined() || (heard.count == full.count && zip(heard, full).allSatisfy(Fuzzy.similar)))
    }

    /// "Play X" means the artist X unless a song is called X ("blinding lights")…
    /// …but not when the results are mostly by an artist called X: "black pink" is BLACKPINK,
    /// even though someone has a song called "Black Pink".
    public static func meansArtist(_ said: String, songs: [Song]) -> Bool {
        !songs.contains { isWholeName(said, of: $0.title) }
            || mostCommonArtist(songs).map { isWholeName(said, of: $0) } == true
    }

    /// An artist's most popular songs, most popular first.
    public static func topSongs(of artistID: Int, limit: Int = 40) async -> [Song] {
        var url = URLComponents(string: "https://itunes.apple.com/lookup")!
        url.queryItems = [.init(name: "id", value: "\(artistID)"), .init(name: "entity", value: "song"), .init(name: "limit", value: "\(limit)"), .init(name: "country", value: store)]
        guard let (data, _) = try? await URLSession.shared.data(from: url.url!) else { return [] }
        var seen = Set<String>() // the same song on an album and a single
        return parse(data).filter { seen.insert(Fuzzy.words($0.title).joined()).inserted }
    }

    /// Keeps the order but drops songs played recently, unless that would leave nothing.
    public static func fresh(_ songs: [Song], recent: [String]) -> [Song] {
        let left = songs.filter { !recent.contains(key($0)) }
        return left.isEmpty ? songs : left
    }

    static func key(_ song: Song) -> String { Fuzzy.words(song.title).joined() }

    /// The same song, give or take a "(Single Version)" or "feat." tail.
    public static func sameSong(_ playing: String, _ title: String) -> Bool {
        func core(_ s: String) -> String {
            Fuzzy.words(s.components(separatedBy: CharacterSet(charactersIn: "([")).first ?? s).joined()
        }
        return !core(title).isEmpty && core(playing) == core(title)
    }

    /// What a music command asks for, if it's one: "pause", "resume", "next", "previous",
    /// "again" (this song from its start), "albumAgain", "more" (the artist's next best album),
    /// "louder", "quieter" or "nowPlaying".
    public static func control(_ text: String) -> String? {
        let t = " " + text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) + " "
        func has(_ words: String...) -> Bool { words.contains { t.contains($0) } }
        let bare = t.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"^(?:nova,? |hey nova,? )|(?: please| nova)$"#, with: "", options: .regularExpression)
        if t.contains("album"), has("again", "restart", "start over", "from the start", "from the top", "from the beginning", "phir se", "fir se", "dobara", "shuru se", "replay") {
            return "albumAgain"
        }
        if has("play again", "play it again", "play that again", "play this again", "play the song again", "play this song again",
               "replay", "restart the song", "restart this song", "restart song", "restart the track", "restart it",
               "song from the start", "song from the beginning", "start the song over", "start over", "from the beginning",
               "one more time", "once more", "repeat the song", "repeat this song", "repeat that",
               "phir se chala", "phir se baja", "fir se chala", "fir se baja", "dobara chala", "dobara baja", "phir se sunao", "gaana phir se", "gana phir se") {
            return "again"
        }
        if has("next album", "another album", "different album", "dusra album", "agla album") || wantsMore(text) { return "more" }
        if has("previous song", "previous track", "last song", "go back a song", "song before", "back one song", "pichla gaana", "pichla gana", "pichhla gaana", "peeche wala")
            || ["previous", "go back", "back"].contains(bare) {
            return "previous"
        }
        if has("next song", "next track", "skip this", "skip song", "skip the song", "skip it", "agla gaana", "agla gana", "dusra gaana", "dusra gana", "next one")
            || ["next", "skip", "agla"].contains(bare) {
            return "next"
        }
        if has(" music ", " gaana ", " song ", " gana ") && has("stop", "pause", "band") || ["pause", "stop", "pause it", "ruko", "band karo"].contains(bare) {
            return "pause"
        }
        if has("resume", "unpause", "keep playing", "continue playing", "continue the music", "continue the song", "music chalu", "gaana chalu", "wapas chalao")
            || ["play", "continue", "chalu karo"].contains(bare) {
            return "resume"
        }
        if has("louder", "volume up", "turn it up", "turn up the", "raise the volume", "increase the volume", "awaaz badha", "awaz badha", "volume badha", "tez karo") { return "louder" }
        if has("quieter", "softer", "volume down", "turn it down", "turn down the", "lower the volume", "decrease the volume", "awaaz kam", "awaz kam", "volume kam", "dheere karo") { return "quieter" }
        if has("what's playing", "whats playing", "what is playing", "what song is this", "which song is this", "what's this song", "whats this song",
               "what is this song", "who sings this", "who is singing", "kaunsa gaana", "kaun sa gaana", "konsa gaana", "ye kaunsa", "song ka naam") {
            return "nowPlaying"
        }
        return nil
    }

    /// The main artist of a song: "Kendrick Lamar, SZA" → Kendrick Lamar.
    public static func leadArtist(_ artist: String) -> String {
        String(artist.split(separator: #/, | & | feat\.? | ft\.? | x /#).first ?? Substring(artist)).trimmingCharacters(in: .whitespaces)
    }

    /// "Play more", "another one", "aur bajao": another song by the artist you asked for.
    public static func wantsMore(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["play more", "more of", "another one", "another song", "play another", "one more", "aur bajao", "aur chalao", "aur sunao", "aur gaana", "ek aur"].contains { t.contains($0) }
    }

    /// The songs that fit a search, best first, in your country's store.
    public static func find(_ term: String) async throws -> [Song] {
        var url = URLComponents(string: "https://itunes.apple.com/search")!
        url.queryItems = [.init(name: "term", value: term), .init(name: "entity", value: "song"), .init(name: "limit", value: "10"),
                          .init(name: "country", value: Locale.current.region?.identifier.lowercased() ?? "us")]
        let (data, _) = try await URLSession.shared.data(from: url.url!)
        // limit=1 sometimes comes back empty, so take ten and rank them by the words.
        let songs = parse(data)
        let fits = rank(term, songs)
        return fits.isEmpty ? Array(songs.prefix(1)) : fits
    }

    /// The songs that fit what you said, best first. Equally good fits go to the artist with
    /// the most versions of it: the original, not a cover ("blinding lights" is The Weeknd's,
    /// not Loi's). Naming the artist still wins.
    public static func rank(_ term: String, _ songs: [Song]) -> [Song] {
        let fits = Fuzzy.ranked(term, songs, name: { "\($0.title) \($0.artist)" })
        let usual = mostCommonArtist(fits)
        func score(_ song: Song) -> Double {
            Fuzzy.score(term, title: "\(song.title) \(song.artist)") + (leadArtist(song.artist) == usual ? 0.25 : 0)
        }
        return fits.enumerated().sorted { (score($0.element), -$0.offset) > (score($1.element), -$1.offset) }.map(\.element)
    }

    public static func parse(_ data: Data) -> [Song] {
        let results = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["results"] as? [[String: Any]] ?? []
        return results.compactMap { r in
            guard let title = r["trackName"] as? String, let artist = r["artistName"] as? String,
                  let link = (r["trackViewUrl"] as? String).flatMap(URL.init(string:)) else { return nil }
            return Song(title: title, artist: artist, url: link, track: (r["trackNumber"] as? Int) ?? 1,
                        album: (r["collectionName"] as? String) ?? "", albumTracks: (r["trackCount"] as? Int) ?? 0)
        }
    }

    /// "Play something trending", "top songs", "what's hot": a real chart song, not a model guess.
    public static func wantsChart(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["trending", "top song", "top hits", "chart", "popular", "viral", "what's hot", "whats hot", "hit song", "latest hits"].contains { t.contains($0) }
    }

    /// Apple Music's most-played songs (US: the India chart is almost all Hindi and Punjabi,
    /// which isn't what you listen to). Title and artist, best first.
    public static func chart() async -> [(title: String, artist: String)] {
        let url = URL(string: "https://rss.marketingtools.apple.com/api/v2/us/music/most-played/25/songs.json")!
        for _ in 0..<2 { // the feed sometimes answers with nothing; once more is enough
            if let (data, _) = try? await URLSession.shared.data(from: url) {
                let songs = parseChart(data)
                if !songs.isEmpty { return songs }
            }
        }
        return []
    }

    public static func parseChart(_ data: Data) -> [(title: String, artist: String)] {
        let feed = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["feed"] as? [String: Any]
        return (feed?["results"] as? [[String: Any]] ?? []).compactMap { r in
            guard let title = r["name"] as? String, let artist = r["artistName"] as? String else { return nil }
            return (title, artist)
        }
    }

    /// Your most-played artists, from (artist, play count) pairs of your library's tracks.
    public static func favouriteArtists(_ plays: [(artist: String, count: Int)], top: Int = 8) -> [String] {
        Dictionary(plays.map { ($0.artist, $0.count) }, uniquingKeysWith: +)
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(top).map(\.key)
    }

    /// The time of day, for the model to pick a song when you didn't say much.
    public static func moment(_ date: Date = .now) -> String {
        date.formatted(.dateTime.weekday(.wide).hour().minute())
    }
}
