import Foundation

struct ClubDatabase: Codable {
    let updatedAt: String
    let clubs: [BundledClub]
}

struct BundledClub: Codable, Identifiable {
    let id: String
    let name: String
    let officialName: String?
    let aliases: [String]
    let players: [ClubSquadPlayer]
}

final class ClubDataStore {

    static let shared = ClubDataStore()

    private let database: ClubDatabase
    private let allPlayers: [IndexedPlayer]
    private let clubsByID: [String: BundledClub]
    private let playersByID: [String: IndexedPlayer]
    private let leagueByClubID: [String: String]
    private let knownNationalities: [String]
    private let guessPlayerPools: [GameDifficulty: [GuessPlayerRound]]
    private let wordlePlayerPool: [WordlePlayer]
    private let nationalTeamSquads: [String: [NationalTeamSquadPlayer]]
    private let higherOrLowerPool: [HLPlayer]
    private let guessLeaguePool: [GuessLeagueRound]

    var clubCount: Int { database.clubs.count }
    var playerCount: Int { allPlayers.count }

    /// Read-only access to the bundled clubs (with squads). Used by the Alias
    /// entity-card factory to derive player/club cards.
    var allClubs: [BundledClub] { database.clubs }

    /// Map of club id → league name (from `ClubLeagueIndex.json`).
    var leagueIndex: [String: String] { leagueByClubID }

    private struct IndexedPlayer {
        let player: ClubSquadPlayer
        let clubName: String
        let clubID: String
    }

    private init() {
        // Offline-first: prefer the OTA cache, then the bundled seed. Skip a
        // corrupt/empty cache so a bad download never blanks the whole app.
        database = Self.loadDatabase()

        allPlayers = database.clubs.flatMap { club in
            club.players.map { player in
                IndexedPlayer(player: player, clubName: club.name, clubID: club.id)
            }
        }
        clubsByID = Dictionary(uniqueKeysWithValues: database.clubs.map { ($0.id, $0) })

        var playerLookup: [String: IndexedPlayer] = [:]
        for indexed in allPlayers {
            playerLookup[indexed.player.id] = indexed
        }
        playersByID = playerLookup

        leagueByClubID = Self.loadLeagueIndex()
        var nationalitySet: Set<String> = []
        for indexed in allPlayers {
            for country in indexed.player.nationality {
                nationalitySet.insert(country)
            }
        }
        knownNationalities = nationalitySet.sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }

        // Harder tiers draw from wider, more obscure club sets with lower value
        // floors, so Medium/Hard surface less famous players.
        guessPlayerPools = [
            .easy: Self.buildGuessPlayerPool(
                clubs: database.clubs,
                eliteClubNames: GameDifficulty.easy.associatedClubs,
                minimumMarketValue: 25_000_000
            ),
            .medium: Self.buildGuessPlayerPool(
                clubs: database.clubs,
                eliteClubNames: GameDifficulty.medium.associatedClubs,
                minimumMarketValue: 8_000_000
            ),
            .hard: Self.buildGuessPlayerPool(
                clubs: database.clubs,
                eliteClubNames: GameDifficulty.hard.associatedClubs,
                minimumMarketValue: 2_000_000
            ),
        ]

        wordlePlayerPool = Self.buildWordlePlayerPool(
            clubs: database.clubs,
            eliteClubNames: GameDifficulty.easy.associatedClubs,
            leagueByClubID: leagueByClubID
        )

        nationalTeamSquads = Self.buildNationalTeamSquads(from: allPlayers)

        higherOrLowerPool = Self.buildHigherOrLowerPool(from: allPlayers)

        guessLeaguePool = Self.buildGuessLeaguePool(clubs: database.clubs, leagueByClubID: leagueByClubID)
    }

    /// Prefer OTA cache; if missing/corrupt/empty, fall back to the bundled seed.
    private static func loadDatabase() -> ClubDatabase {
        var urls: [URL] = []
        if let cached = DataCache.shared.cachedDatabaseURL() {
            urls.append(cached)
        }
        if let bundled = Bundle.main.url(forResource: "ClubDatabase", withExtension: "json") {
            urls.append(bundled)
        }
        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder().decode(ClubDatabase.self, from: data),
                  !decoded.clubs.isEmpty else {
                continue
            }
            return decoded
        }
        return ClubDatabase(updatedAt: "", clubs: [])
    }

    /// Rounds for "Guess the League": a club + its correct league + 3 distractor
    /// leagues. Uses only clubs with a known league and a bundled crest.
    private static func buildGuessLeaguePool(
        clubs: [BundledClub],
        leagueByClubID: [String: String]
    ) -> [GuessLeagueRound] {
        let allLeagues = Set(leagueByClubID.values)
        guard allLeagues.count >= 4 else { return [] }

        var pool: [GuessLeagueRound] = []
        for club in clubs {
            guard let league = leagueByClubID[club.id],
                  !club.players.isEmpty else { continue }
            let distractors = Array(allLeagues.subtracting([league]).shuffled().prefix(3))
            guard distractors.count == 3 else { continue }
            pool.append(
                GuessLeagueRound(
                    id: club.id,
                    clubID: club.id,
                    clubName: club.name,
                    correctLeague: league,
                    options: ([league] + distractors).shuffled()
                )
            )
        }
        return pool
    }

    var guessLeaguePoolCount: Int { guessLeaguePool.count }

    func randomGuessLeagueRound(excluding excludedIDs: Set<String> = []) -> GuessLeagueRound? {
        let available = guessLeaguePool.filter { !excludedIDs.contains($0.id) }
        return available.randomElement() ?? guessLeaguePool.randomElement()
    }

    /// Builds a deterministic set of multiple-choice questions for the Daily
    /// Challenge (same `seed` → same questions), mixing league / club /
    /// nationality questions drawn from the existing pools.
    func makeDailyQuestions(count: Int = DailyChallenge.questionCount, seed: UInt64) -> [DailyQuestion] {
        var rng = DailySeededRNG(seed: seed)
        let players = (guessPlayerPools[.easy] ?? []) + (guessPlayerPools[.medium] ?? [])
        // Sorted so the day's set (including wrong options) is identical on every
        // device and every launch — Set order and the league pool's own shuffles are not.
        let clubNames = Set(database.clubs.map(\.name)).sorted()
        let leagues = Set(guessLeaguePool.map(\.correctLeague)).sorted()
        let nations = knownNationalities

        var questions: [DailyQuestion] = []
        var i = 0
        var guard_ = 0
        while questions.count < count && guard_ < count * 6 {
            defer { guard_ += 1 }
            let type = i % 3
            i += 1
            switch type {
            case 0:
                guard let r = guessLeaguePool.randomElement(using: &rng) else { continue }
                var opts = [r.correctLeague] + leagues.filter { $0 != r.correctLeague }.shuffled(using: &rng).prefix(3)
                opts.shuffle(using: &rng)
                questions.append(DailyQuestion(id: questions.count, prompt: "Which league does \(r.clubName) play in?",
                                               clubID: r.clubID, portraitID: nil, options: opts,
                                               correctIndex: opts.firstIndex(of: r.correctLeague) ?? 0))
            case 1:
                guard let p = players.randomElement(using: &rng), clubNames.count >= 4 else { continue }
                var opts = [p.clubName] + clubNames.filter { $0 != p.clubName }.shuffled(using: &rng).prefix(3)
                opts.shuffle(using: &rng)
                questions.append(DailyQuestion(id: questions.count, prompt: "Which club does \(p.playerName) play for?",
                                               clubID: nil, portraitID: p.id, options: opts,
                                               correctIndex: opts.firstIndex(of: p.clubName) ?? 0))
            default:
                guard let p = players.randomElement(using: &rng), let nation = p.nationalities.first, nations.count >= 4 else { continue }
                var opts = [nation] + nations.filter { $0 != nation }.shuffled(using: &rng).prefix(3)
                opts.shuffle(using: &rng)
                questions.append(DailyQuestion(id: questions.count, prompt: "What is \(p.playerName)'s nationality?",
                                               clubID: nil, portraitID: p.id, options: opts,
                                               correctIndex: opts.firstIndex(of: nation) ?? 0))
            }
        }
        return questions
    }

    private static func buildNationalTeamSquads(
        from players: [IndexedPlayer]
    ) -> [String: [NationalTeamSquadPlayer]] {
        var squads: [String: [NationalTeamSquadPlayer]] = [:]

        for indexed in players {
            // A dual-national is eligible for every nation they hold, so register
            // them under each — not only their first-listed nationality.
            guard !indexed.player.nationality.isEmpty else { continue }
            let entry = NationalTeamSquadPlayer(
                id: indexed.player.id,
                name: indexed.player.name,
                position: indexed.player.position,
                marketValue: indexed.player.marketValue ?? 0,
                clubName: indexed.clubName,
                nationalities: indexed.player.nationality
            )
            for nation in indexed.player.nationality {
                squads[nation, default: []].append(entry)
            }
        }

        return squads
    }

    /// Higher-or-Lower duels compare market values, so the pool must exclude
    /// unpriced / low-value players, Free Agents, and anyone without a portrait.
    /// A €1M floor keeps academy fluff and junk valuations out of fair duels.
    private static let higherOrLowerMinimumValue = 1_000_000

    private static func buildHigherOrLowerPool(from players: [IndexedPlayer]) -> [HLPlayer] {
        players.compactMap { indexed in
            guard indexed.clubID != "free-agent" else { return nil }
            let value = indexed.player.marketValue ?? 0
            guard value >= higherOrLowerMinimumValue,
                  PortraitAsset.exists(forID: indexed.player.id) else { return nil }
            return HLPlayer(
                id: indexed.player.id,
                name: indexed.player.name,
                clubName: indexed.clubName,
                marketValue: value
            )
        }
    }

    func randomNationalTeamRound(for difficulty: NationalTeamDifficulty) -> NationalTeamRound? {
        let allowed = difficulty.associatedNations
        let eligible = allowed.compactMap { nation -> (String, [[FormationSlot]])? in
            guard let squad = nationalTeamSquads[nation] else { return nil }
            let formation = FormationBuilder.buildNationalTeam(from: squad)
            guard formation.flatMap({ $0 }).count >= 8 else { return nil }
            return (nation, formation)
        }

        guard let pick = eligible.randomElement() else { return nil }

        return NationalTeamRound(
            nationName: pick.0,
            flag: CountryFlags.flag(for: pick.0),
            aliases: nationalTeamAliases(for: pick.0),
            formation: pick.1
        )
    }

    private func nationalTeamAliases(for nation: String) -> [String] {
        let key = FuzzyMatcher.normalize(nation)
        if let abbrevs = NationalTeamAbbreviations.map[key] {
            return abbrevs
        }
        return []
    }

    private static func buildGuessPlayerPool(
        clubs: [BundledClub],
        eliteClubNames: Set<String>,
        minimumMarketValue: Int
    ) -> [GuessPlayerRound] {
        let portraitAvailable: (String) -> Bool = { PortraitAsset.exists(forID: $0) }

        var pool: [GuessPlayerRound] = []

        for club in clubs where eliteClubNames.contains(club.name) {
            let ranked = club.players.sorted { ($0.marketValue ?? 0) > ($1.marketValue ?? 0) }
            for (index, player) in ranked.enumerated() {
                let marketValue = player.marketValue ?? 0
                let squadRank = index + 1
                let isStar = marketValue >= minimumMarketValue
                    || (squadRank <= 2 && marketValue >= 15_000_000)

                guard isStar, portraitAvailable(player.id) else { continue }

                pool.append(
                    GuessPlayerRound(
                        id: player.id,
                        playerName: player.name,
                        position: player.position,
                        clubName: club.name,
                        nationalities: player.nationality,
                        marketValue: marketValue
                    )
                )
            }
        }

        return pool.sorted {
            if $0.marketValue == $1.marketValue {
                return $0.playerName.localizedCaseInsensitiveCompare($1.playerName) == .orderedAscending
            }
            return $0.marketValue > $1.marketValue
        }
    }

    func guessPlayerPoolCount(for difficulty: GameDifficulty = .easy) -> Int {
        guessPlayerPools[difficulty]?.count ?? 0
    }

    var wordlePoolCount: Int { wordlePlayerPool.count }
    var higherOrLowerPoolCount: Int { higherOrLowerPool.count }

    func randomGuessPlayerRound(for difficulty: GameDifficulty = .easy, excluding excludedIDs: Set<String> = []) -> GuessPlayerRound? {
        let pool = guessPlayerPools[difficulty] ?? []
        let available = pool.filter { !excludedIDs.contains($0.id) }
        return available.randomElement() ?? pool.randomElement()
    }

    func randomWordlePlayer(excluding excludedIDs: Set<String> = []) -> WordlePlayer? {
        let available = wordlePlayerPool.filter { !excludedIDs.contains($0.id) }
        return available.randomElement() ?? wordlePlayerPool.randomElement()
    }

    func searchWordlePlayers(_ query: String) -> [WordlePlayer] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        let needle = trimmed.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        return wordlePlayerPool.filter { player in
            player.name
                .folding(options: .diacriticInsensitive, locale: .current)
                .lowercased()
                .contains(needle)
        }
    }

    private static func buildWordlePlayerPool(
        clubs: [BundledClub],
        eliteClubNames: Set<String>,
        leagueByClubID: [String: String]
    ) -> [WordlePlayer] {
        let minimumMarketValue = 25_000_000
        let portraitAvailable: (String) -> Bool = { PortraitAsset.exists(forID: $0) }

        var pool: [WordlePlayer] = []

        for club in clubs where eliteClubNames.contains(club.name) {
            let ranked = club.players.sorted { ($0.marketValue ?? 0) > ($1.marketValue ?? 0) }
            for (index, player) in ranked.enumerated() {
                let marketValue = player.marketValue ?? 0
                let squadRank = index + 1
                let isStar = marketValue >= minimumMarketValue
                    || (squadRank <= 2 && marketValue >= 15_000_000)

                guard isStar, portraitAvailable(player.id) else { continue }
                guard let nation = player.nationality.first else { continue }

                pool.append(
                    WordlePlayer(
                        id: player.id,
                        name: player.name,
                        clubName: club.name,
                        league: leagueByClubID[club.id] ?? "Unknown",
                        nation: nation,
                        position: player.position,
                        marketValue: marketValue
                    )
                )
            }
        }

        return pool.sorted {
            if $0.marketValue == $1.marketValue {
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            return $0.marketValue > $1.marketValue
        }
    }

    private static func loadLeagueIndex() -> [String: String] {
        guard
            let url = Bundle.main.url(forResource: "ClubLeagueIndex", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode([String: String].self, from: data)
        else {
            return [:]
        }
        return decoded
    }

    func allLeagues() -> [String] {
        Array(Set(leagueByClubID.values)).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    func allNationalities() -> [String] {
        knownNationalities
    }

    func league(forClubID clubID: String) -> String? {
        leagueByClubID[clubID]
    }

    func allClubSummaries() -> [ClubSummary] {
        database.clubs
            .map { club in
                ClubSummary(
                    id: club.id,
                    name: club.name,
                    officialName: club.officialName,
                    playerCount: club.players.count,
                    squadValue: club.players.reduce(0) { $0 + ($1.marketValue ?? 0) }
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func searchClubs(_ query: String) -> [ClubSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return allClubSummaries() }

        let needle = trimmed.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        return allClubSummaries().filter { club in
            club.name.folding(options: .diacriticInsensitive, locale: .current).lowercased().contains(needle)
                || (club.officialName?.folding(options: .diacriticInsensitive, locale: .current).lowercased().contains(needle) ?? false)
        }
    }

    func club(id: String) -> BundledClub? {
        clubsByID[id]
    }

    func groupedPlayers(for clubID: String) -> [(PositionGroup, [ClubSquadPlayer])] {
        guard let club = clubsByID[clubID] else { return [] }

        let sortedPlayers = club.players.sorted { ($0.marketValue ?? 0) > ($1.marketValue ?? 0) }
        var grouped: [PositionGroup: [ClubSquadPlayer]] = [:]

        for player in sortedPlayers {
            let group = PositionGroup.from(position: player.position)
            grouped[group, default: []].append(player)
        }

        return PositionGroup.allCases.compactMap { group in
            guard let players = grouped[group], !players.isEmpty else { return nil }
            return (group, players)
        }
    }

    func playerDetail(id: String) -> PlayerDetail? {
        guard let indexed = playersByID[id], let club = clubsByID[indexed.clubID] else { return nil }

        let rankedSquad = club.players.sorted { ($0.marketValue ?? 0) > ($1.marketValue ?? 0) }
        let squadRank = (rankedSquad.firstIndex { $0.id == id } ?? 0) + 1
        let hasPortrait = PortraitAsset.exists(forID: id)

        return PlayerDetail(
            id: indexed.player.id,
            name: indexed.player.name,
            clubID: indexed.clubID,
            clubName: indexed.clubName,
            league: leagueByClubID[indexed.clubID],
            position: indexed.player.position,
            positionGroup: PositionGroup.from(position: indexed.player.position),
            marketValue: indexed.player.marketValue ?? 0,
            highestMarketValue: indexed.player.highestMarketValue,
            nationalities: indexed.player.nationality,
            countryOfBirth: indexed.player.countryOfBirth,
            dateOfBirth: indexed.player.dateOfBirth,
            foot: indexed.player.foot,
            heightCm: indexed.player.heightCm,
            squadRank: squadRank,
            squadSize: club.players.count,
            hasPortrait: hasPortrait
        )
    }

    func randomGameRound(for difficulty: GameDifficulty) -> GameRound? {
        let allowedClubs = difficulty.associatedClubs
        let eligibleClubs = database.clubs.filter { club in
            guard allowedClubs.contains(club.name) else { return false }
            let formation = FormationBuilder.build(from: club.players)
            return formation.flatMap { $0 }.count >= 8
        }

        guard let club = eligibleClubs.randomElement() else { return nil }

        let formation = FormationBuilder.build(from: club.players)
        guard formation.flatMap({ $0 }).count >= 8 else { return nil }

        return GameRound(
            clubID: club.id,
            clubName: club.name,
            officialName: club.officialName,
            aliases: club.aliases,
            formation: formation
        )
    }

    func searchPlayers(_ query: String, filters: PlayerSearchFilters = PlayerSearchFilters()) -> [Player] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasQuery = trimmed.count >= 2
        guard hasQuery || filters.isActive else { return [] }

        let needle = trimmed.folding(options: .diacriticInsensitive, locale: .current).lowercased()

        return allPlayers
            .filter { indexed in
                if hasQuery {
                    let name = indexed.player.name
                        .folding(options: .diacriticInsensitive, locale: .current)
                        .lowercased()
                    guard name.contains(needle) else { return false }
                }

                if let clubID = filters.clubID, indexed.clubID != clubID {
                    return false
                }

                if let league = filters.league {
                    guard leagueByClubID[indexed.clubID] == league else { return false }
                }

                if let group = filters.positionGroup {
                    guard PositionGroup.from(position: indexed.player.position) == group else { return false }
                }

                if let nationality = filters.nationality {
                    let matches = indexed.player.nationality.contains {
                        $0.compare(nationality, options: .caseInsensitive) == .orderedSame
                    }
                    guard matches else { return false }
                }

                return true
            }
            .prefix(filters.isActive && !hasQuery ? 100 : 50)
            .map { indexed in
                Player(
                    id: indexed.player.id,
                    name: indexed.player.name,
                    clubID: indexed.clubID,
                    club: indexed.clubName,
                    position: indexed.player.position,
                    marketValue: MarketValueFormatter.format(indexed.player.marketValue ?? 0),
                    marketValueRaw: indexed.player.marketValue ?? 0,
                    nationalities: indexed.player.nationality
                )
            }
    }

    func fetchHigherOrLowerPool() -> [HLPlayer] {
        higherOrLowerPool
    }
}
