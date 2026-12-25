import Foundation

/// What the Guide says to keep from her (`Guidance.notYet`), where a food is typed
/// and where Ask is asked about one: honey can kill a baby, and Mina took it down
/// without a word.
///
/// Only what the AAP's pages name, by their own words for it. There is no list of
/// Mina's own behind this: a food it says nothing about may still be wrong for her.
/// It is about the food and never about who gave it, and it stops nobody from
/// saving: she may have had it already.
enum FoodAdvice {
    struct Notice: Equatable {
        let text: String
        /// Whom to call, for when she has had some.
        var ifSheHad: String?
    }

    /// For the food sheet. `names` are the children in this log: a baby can be called
    /// Honey, and "Honey loved the banana" has none in it.
    static func notices(for food: String, names: [String] = [], birthDate: Date?, on date: Date) -> [Notice] {
        let eaten = withoutNames(names, in: plain(food)), age = months(birthDate, on: date)
        var found: [Notice] = []
        if age < 12, AskPatterns.matches(honey, in: eaten) { found.append(Notice(text: Guidance.honey, ifSheHad: Guidance.afterHoney)) }
        // Milk in her oatmeal is food. What the pages keep from her is a cup or a bottle of it, so these have to be all there is between two commas.
        let items = items(in: eaten)
        if age < 12, items.contains(where: { AskPatterns.matches("^" + helping + otherMilk + serving, in: $0) }) { found.append(Notice(text: Guidance.cowsMilk)) }
        if age < 12, AskPatterns.matches(juice, in: eaten) { found.append(Notice(text: Guidance.juice)) }
        if age < 6, items.contains(where: { AskPatterns.matches("^" + helping + #"((plain|tap|boiled|bottled|filtered|cold|warm|cool) )*water"# + serving, in: $0) }) { found.append(Notice(text: Guidance.water)) }
        if age < 48 {
            for item in items {
                for risk in chokingRisks where AskPatterns.matches(risk.pattern, in: item) && !(age >= risk.unlessFrom && AskPatterns.matches(risk.unless, in: item)) {
                    found.append(Notice(text: "She could choke on \(risk.name): not before she is 4 or older\(risk.canBeChopped && age >= risk.unlessFrom ? ", unless they're chopped into tiny pieces" : "")."))
                }
            }
        }
        return found.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Honey is given for a cough too, and typed as a medicine.
    static func honey(inMedicine name: String, names: [String] = [], birthDate: Date?, on date: Date) -> Notice? {
        months(birthDate, on: date) < 12 && AskPatterns.matches(honey, in: withoutNames(names, in: plain(name))) ? Notice(text: Guidance.honey, ifSheHad: Guidance.afterHoney) : nil
    }

    /// The Guide's lines for a question, in its order. Too many is fine: the cost is
    /// a true sentence nobody needed.
    static func lines(for question: String, names: [String] = [], birthDate: Date?, on date: Date = .now) -> [String] {
        let asked = withoutNames(names, in: AskWords.aboutHer(plain(question))), age = months(birthDate, on: date)
        let everything = AskPatterns.matches(whatNot, in: asked)
        var lines: [String] = []
        if age < 12 {
            if everything || AskPatterns.matches(honey, in: asked) { lines += [Guidance.honey, Guidance.afterHoney] }
            if everything || AskPatterns.matches(otherMilk, in: asked) { lines.append(Guidance.cowsMilk) }
            if everything || AskPatterns.matches(juice, in: asked) { lines.append(Guidance.juice) }
            if everything || AskPatterns.matches(drinksWater, in: asked) { lines.append(Guidance.water) }
        }
        if age < 48, everything || chokingRisks.contains(where: { AskPatterns.matches($0.pattern, in: asked) }) { lines.append(Guidance.chokingFoods) }
        return lines
    }

    /// Every pattern below, to have them ready before the first question.
    static var patterns: [String] { [honey, otherMilk, juice, drinksWater, whatNot] + chokingRisks.map(\.pattern) }

    // MARK: Words

    /// Not when it says there is none.
    private static let some = #"(?<!\b(no|not|without|never) )(?<!\b(instead of) )\b"#

    /// Not honeydew, a Honeycrisp apple or a honeynut squash, however they are spelled. Honey Nut
    /// Cheerios are made with it, so they stay: "honey (or another honey product)".
    private static let honey = some + #"honey\b(?![ -]?(dews?|crisps?|mangos?|mangoes|melons?|tangerines?|pomelos?|nut (butternut )?(squash|pumpkin))\b)(?![ -]free\b)"#

    /// "cow's milk (or other non-human milk or milk substitute)"; "Whole cow's milk, 2%, 1% and skim milk". Just "milk" can be her own.
    private static let otherMilk = #"(?<![\w%])((whole|regular|skim|skimmed|low[- ]?fat|reduced[- ]?fat|fat[- ]?free|non-?fat|raw|organic|[12] ?%|[12] percent) )*(whole|skim|skimmed|low[- ]?fat|reduced[- ]?fat|fat[- ]?free|non-?fat|[12] ?%|[12] percent|cow'?s?|cows'|goat'?s?|almond|oat|soy|rice|coconut|cashew|hemp|pea) milk\b(?! (yogurt|yoghurt|cheese|ricotta|mozzarella|formula|powder|allergy|protein))"#

    /// Nor what comes with a lemon or a tin.
    private static let juice = some + #"(?<!\b(lemon|lime|own|its|their|in|with) )juice\b"#

    private static let drinksWater = #"^(?!.*\b(formula|powder|scoops?|baths?|bathing|pool|swim\w*|broke)\b).*(\b(give|giving|gave|given|have|has|having|had|drink\w*|drank|offer\w*|need\w*|start\w*|introduc\w*|sips?( of)?|allowed) ([\w']+ ){0,4}water\b(?! (birth|table|play|wings|park|slide|beads?|wipes?))|\bwater ((can|could|should|may|does|do|is) )?([\w']+ ){0,3}(have|drink|need|give|ok|okay|safe|allowed|bad|dangerous)\b)"#

    /// "What can't she eat", "foods to avoid", "choking hazards".
    private static let whatNot = #"^(?!.*\b(medicines?|meds|tylenol|motrin|advil|ibuprofen|vitamins?|drops|shots?|vaccin\w*|baths?|if|did|today|yesterday|tonight)\b).*(\b(what|which|any)\b.{0,20}\b(can't|cannot|shouldn't|should not|can not|not|never|avoid|unsafe|dangerous|off[- ]limits)\b.{0,20}\b(eat|have|give|foods?|drink)\b|\bfoods? (to|she should|i should|we should) avoid\b|\b(what|which)\b.{0,20}\bfoods?\b.{0,20}\b(avoid|not|dangerous|unsafe|chok\w*)\b|\bchok\w* (hazards?|risks?)\b)"#

    /// "a bit of", "4 oz", "her first": what can stand in front of a drink that is all she had.
    private static let helping = #"((an?|the|some|her|first|little|small|tiny|few|half|full|\d+([.,/]\d+)?|oz|ounces?|ml|mls|sips?|cups?|sippy|bottles?|glass|bit|taste|drinks?|spoons?|spoonfuls?|teaspoons?|tsps?|tbsps?|tablespoons?|drops?|of) )*"#
    private static let serving = #"( (in|from|with|by) (an?|the|her|his) ([\w']+ )?(cup|bottle|glass|straw|spoon|syringe))?( (at|for|with|after|before) \w+)?$"#

    private struct Risk {
        let name: String
        let pattern: String
        /// Made into something she can't choke on that way.
        let unless: String
        /// "round, firm foods, such as hot dogs or grapes, can be served if completely chopped into tiny pieces"
        var canBeChopped = false
        /// In months. "Foods to avoid under 1 year of age include hot dogs (including meat sticks…)", with nothing on chopping those.
        var unlessFrom = 0.0
    }

    private static let small = #"\b(chopped|diced|minced|quartered|shredded|ground|mashed|smashed|crushed|blended|pur[ée]e\w*|cut (up|small|in|into)|tiny)\b"#
    private static let soft = #"\b(cooked|steamed|stewed|baked|boiled|roasted|mashed|pur[ée]e\w*|blended|grated|soft\w*)\b"#
    private static let milled = #"\b(ground|milled|crushed|powder\w*|flour|butter|milk|oil|paste)\b"#

    /// "Foods to avoid under 1 year of age" and "Foods to avoid or modify for young children", by the names they have there.
    private static let chokingRisks = [
        Risk(name: "grapes", pattern: some + #"(grapes|(a|one|whole) grape)\b(?! (jelly|jam|juice|tomato\w*|leaf|leaves))"#, unless: small, canBeChopped: true),
        Risk(name: "hot dogs", pattern: some + #"hot ?dogs?\b(?! buns?\b)"#, unless: small, canBeChopped: true, unlessFrom: 12),
        Risk(name: "sausages", pattern: some + #"sausages?\b"#, unless: small, unlessFrom: 12),
        Risk(name: "meat sticks", pattern: some + #"meat sticks?\b"#, unless: small, unlessFrom: 12),
        Risk(name: "nuts", pattern: some + #"((pea|wal|hazel)?nuts|(pine|brazil|macadamia) ?nuts)\b"#, unless: milled),
        // The ones the size of a grain are stirred into porridge, and the page's example is sunflower seeds.
        Risk(name: "seeds", pattern: some + #"(?<!\b(chia|flax|hemp|sesame|poppy|fennel|cumin|caraway|mustard|basil) )seeds\b"#, unless: milled),
        Risk(name: "popcorn", pattern: some + #"popcorn\b(?! (shrimp|chicken))"#, unless: milled),
        Risk(name: "marshmallows", pattern: some + #"marshmallows?\b(?! (fluff|cream|creme|root))"#, unless: small),
        Risk(name: "hard, gooey or sticky candy", pattern: some + #"(?<!\bcotton )cand(y|ies)\b"#, unless: milled),
        Risk(name: "chewing gum", pattern: some + #"((chewing|bubble) ?)?gum\b"#, unless: milled),
        Risk(name: "raw vegetables", pattern: some + #"raw (vegetables?|veggies|carrots?)\b|\bcarrot sticks?\b"#, unless: soft),
        Risk(name: "chunks of raw fruit", pattern: some + #"raw (fruit|apples?)\b|\b(apple|fruit) (chunks?|pieces)\b|\bchunks? of (raw )?(apple|fruit)\b"#, unless: soft),
        Risk(name: "chunks of meat", pattern: #"\bmeat chunks?\b|\bchunks? of meat\b"#, unless: small),
        Risk(name: "chunks of cheese", pattern: some + #"string cheese\b|\bcheese (chunks?|sticks?)\b|\bchunks? of cheese\b"#, unless: small),
        Risk(name: "chunks of peanut butter", pattern: #"\bchunks? of ([\w']+ )?butter\b"#, unless: small),
    ]

    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2019}", with: "'")
    }

    /// Between commas and "and". What was only done to a food belongs to it: "grapes, quartered".
    private static func items(in text: String) -> [String] {
        AskPatterns.replacing(#"\s*([,;&+/\n]|\band\b)\s*"#, with: "\n", in: text).components(separatedBy: "\n").reduce(into: []) { items, next in
            let item = next.trimmingCharacters(in: .whitespaces)
            guard !item.isEmpty else { return }
            if let last = items.last, AskPatterns.matches(#"^((very|well|finely|all|then|lengthwise|small|tiny|soft|pieces|bits|cut up|cut|in|into|"# + prepared + #") ?)+$"#, in: item) { items[items.count - 1] = "\(last) \(item)" } else { items.append(item) }
        }
    }
    private static let prepared = #"chopped|diced|minced|quartered|shredded|ground|mashed|smashed|crushed|blended|pur[ée]ed?|cooked|steamed|stewed|baked|boiled|roasted|grated|softened"#

    /// Without a child's name where it is the child: "Honey's oatmeal", "banana for Honey", "Honey ate".
    private static func withoutNames(_ names: [String], in text: String) -> String {
        names.flatMap { [$0] + $0.split(whereSeparator: \.isWhitespace).map(String.init) }.filter { !$0.isEmpty }.reduce(text) { text, name in
            let name = #"\b"# + NSRegularExpression.escapedPattern(for: plain(name)) + #"\b"#
            return AskPatterns.replacing(name + #"'s\b|\b(for|gave|fed|feeding|giving|give) "# + name + "|" + name
                + #"(?= ((really|just|only|also|then|has|had) )?(ate|eat|eats|eating|had|has|have|tried|tries|try|loved|loves|liked|likes|hated|hates|refused|refuses|finished|took|got|wanted|wants|spat|licked|didn't|wouldn't|won't|doesn't)\b)"#, with: " ", in: text)
        }
    }

    /// In whole months. Without a birthday she may be a newborn.
    private static func months(_ birthDate: Date?, on date: Date) -> Double {
        birthDate.map { ChildAge.months(birthDate: $0, on: date) ?? 0 } ?? 0
    }
}
