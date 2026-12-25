import Foundation

/// The Guide's lines on how long milk keeps (`MilkStorage`) that a question is about, word for word and
/// instead of Ask's own answer: "is this bottle still good" is not for a small model to settle.
///
/// Whoever asks about one time gets the shorter ones with it: which milk it is, and whether she has
/// drunk from it, is often not in the question. Pure, so it's tested.
enum AskMilk {
    /// In the Guide's order. From her first birthday a bottle can hold cow's milk, which those pages
    /// say nothing of, so then only for breast milk or formula by name. Without a birthday she may be a newborn.
    static func lines(for question: String, birthDate: Date?, isEmergency: Bool = false, hasSigns: Bool = false, on date: Date = .now) -> [String] {
        // `aboutHer` leaves out "room temperature", which is half of these.
        let asked = AskWords.read(question), months = MilkStorage.months(birthDate: birthDate, on: date)
        guard matches(milk, asked), !isEmergency || matches(asks, asked) else { return [] }
        // She has drunk it, and how long it would have kept is no answer. That it is mostly harmless isn't one either, if she isn't well.
        if matches(drankOld, asked) {
            return MilkStorage.ifSheDrankIt(months: months).filter { $0 != MilkStorage.drankOldOften || !hasSigns } + (matches(startedOne, asked) && matches(theRest, asked) ? [MilkStorage.started] : [])
        }
        guard !matches(otherThing, asked) else { return [] }
        // "How much is in the freezer" is for the log.
        guard !matches(counts, asked) || matches(keeps, asked) else { return [] }

        let isColdest = matches(frozen, asked)
        let isFormula = matches(formula, asked), isBreast = matches(breast, asked) || !isFormula && isColdest
        guard isFormula || isBreast || months < 12 else { return [] }

        var found: [String] = []
        if matches(startedOne, asked), matches(theRest, asked) {
            found = [MilkStorage.started]
        } else if [keeps, still, aged, ahead, leftOut, store, cold, spoils].contains(where: { matches($0, asked) }) || matches(throwOut, asked) && !matches(cleaning, asked) {
            found = times(asked, breast: isBreast || !isFormula, formula: isFormula || !isBreast, isColdest: isColdest)
        }
        if matches(warm, asked), !matches(cleaning, asked) { found.append(MilkStorage.warming) }
        if matches(again, asked), !matches(cleaning, asked) {
            found += [MilkStorage.started, isFormula ? MilkStorage.formulaRoom : MilkStorage.breastWarmed] + (isFormula || isBreast ? [] : [MilkStorage.formulaRoom])
        }
        if matches(mix, asked) { found.append(MilkStorage.mixing) }
        if matches(first, asked) { found.append(MilkStorage.oldestFirst) }
        if matches(powder, asked), matches(small, asked) { found.append(MilkStorage.powderNotSterile) }
        return MilkStorage.all.filter(found.contains)
    }

    /// Every pattern below, to have them ready before the first question.
    static var patterns: [String] {
        [milk, otherThing, asks, drankOld, theRest, counts, keeps, still, aged, ahead, leftOut, store, cold, spoils, throwOut, startedOne, warm, again, cleaning, mix, first, powder, small, frozen, formula, breast, inABottle, container, travel]
    }

    /// Everything that may be meant, from the bottle in her hand on.
    private static func times(_ asked: String, breast: Bool, formula: Bool, isColdest: Bool) -> [String] {
        let isInABottle = matches(inABottle, asked), isContainer = matches(container, asked)
        var lines = [MilkStorage.started, MilkStorage.bornEarly]
        if breast {
            lines += [MilkStorage.breastRoom, MilkStorage.breastFridge, MilkStorage.breastWarmed, MilkStorage.breastThawed]
            if isColdest || !isInABottle { lines.append(MilkStorage.breastFreezer) }
            if isColdest { lines += [MilkStorage.freezeSoon, MilkStorage.oldestFirst] }
        }
        if breast, matches(travel, asked) { lines.append(MilkStorage.onTheWay) }
        if formula {
            lines += [MilkStorage.formulaRoom, MilkStorage.formulaFridge]
            if isContainer || matches(self.formula, asked) && !isInABottle { lines += [MilkStorage.formulaOpened, MilkStorage.formulaPowder, MilkStorage.formulaNever] }
            if isColdest { lines.append(MilkStorage.formulaNever) }
        }
        return lines
    }

    private static func matches(_ pattern: String, _ asked: String) -> Bool { AskPatterns.matches(pattern, in: asked) }

    // MARK: Which milk

    private static let aMilk = #"(breast ?milk|milk|formula|bottles?|ebm)"#
    /// Milk is also what was pumped and left on the nightstand.
    private static let milk = #"\b(breast ?milk|milk|formula|bottles?|ebm)\b|\bpumped\b(?=.*\b(fridge|refrigerat\w*|freezer|counter|nightstand|left it|(sat|left) out)\b)"#
    private static let breast = #"\b(breast ?milk|breast|ebm|pump(ed|ing)?|express(ed|ing)?|stash)\b"#
    private static let formula = #"\b(formula|powder(ed)?|ready[- ]to[- ](feed|use)|concentrate|similac|enfamil)\b"#
    private static let otherThing = #"\b(cow'?s?|whole|skim|2%|almond|oat|soy|rice|goat'?s?|coconut|chocolate|raw) milk\b|\b(water|juice|soda|wine|beer|baby|spray) bottles?\b|\bbottles? of (?!(the |her |his |my |our |this |that )?(\w+ )?(breast ?milk|milk|formula|ebm)\b)|\b(tylenol|acetaminophen|ibuprofen|motrin|advil|medicine|meds|antibiotics?|amoxicillin|vitamins?|drops|gripe water|pedialyte|sunscreen|lotion)\b"#
    private static let inABottle = #"\b(bottles?|mixed|made|prepared|premade|pre-made)\b"#
    private static let container = #"\b(open(ed|ing)?|unopened|cans? of|cans|(a|the|this|that|new|whole|our|my|per) can|tubs?|containers?|powder(ed)?|ready[- ]to[- ](feed|use)|concentrate|expir\w*|use by|best by|months?)\b"#
    private static let frozen = #"\b(re)?(freez\w*|froz\w*|thaw\w*|defrost\w*)\b"#

    private static let travel = #"\b(cooler|cool bag|ice packs?|insulated|travel\w*|day ?care|to work|at work|from work|road trip|trip|flight|fly|flying|plane|airport|in the car|drive|commute)\b"#

    // MARK: What is asked

    /// The words that may stand between "store" and the milk: "her" alone would make "keep her on formula" one of these.
    private static let its = #"((the|a|an|her|his|my|our|this|that|these|some|any|old|older|extra|pumped|expressed|fresh|freshly|frozen|thawed|warmed|mixed|made|premade|prepared|opened|leftover|unfinished|full|half|breast|of|powdered|liquid|can|tub|container|bag|bags|rest|remaining|today's|yesterday's) )*"#
    private static let place = #"(out|on the (counter|table|nightstand)|in (the|a|my) (fridge|refrigerator|freezer|cooler|car|diaper bag|stroller)|at room temp\w*|unrefrigerated|refrigerated|overnight)"#
    private static let asks = #"^\W*((so|and|but|also|hi|hey|ok|okay) )?(will|would|can|could|should|may|is|are|do|does|what|how|when|where|why|which)\b"#

    private static let keeps = #"\bhow (long|many (hours|days|weeks|months)(?! (of|worth)\b))\b(?! (before|between|since|until|till|without|did|was|were)\b)(?! after (she|he|her|his|a|the|each|every)\b).{0,40}\b"# + aMilk + #"\b.{0,40}\b((last|keep|stay|sit)s?(?! (her|him|me|us|awake|asleep|up|full|down|with|(on|in) (her|his))\b)|good|ok|okay|safe|fine|stored?|"# + place
        + #"|expires?|(after|once) (opening|open|opened|warming|warmed|heating|heated|thawing|thawed|mixing|mixed|making|made|pumping|pumped))\b"#
        + #"|\bhow long (can|do|should|may|could) (i|we|you) ((have to|safely) )?(keep|store|leave|save|freeze|refrigerate) "# + its + aMilk + #"\b"#
        + #"|\bhow old can ((the|my|her|pumped|frozen|thawed) )*"# + aMilk + #"\b|\b"# + aMilk + #"\b.{0,30}\bhow long\W*$"#
        + #"|\bhow long (is|does|can|will) (it|this|that|they)( (stay|be|keep|last))? (still )?(good|ok|okay|safe|fine|last|keep|stay|sit|for)\b"#
    private static let still = #"\bstill (\w+ )?(good|ok|okay|fine|safe|usable|drinkable|fresh|edible)\b(?! (to (give|offer|breast|feed|nurse|switch|let|take|have)|for (her|him)|that|if)\b)|\b(can|could|may|should) (i|we|she|he|you) still (use|drink|give|feed|have|save|keep|freeze|refrigerate|offer) ((her|him) )?(it|this|that|these|the (milk|formula|rest|breast ?milk)|thawed|leftover|yesterday's|last night's|old|milk (from|that))\b"#
        + #"|\b(this|that|these|yesterday's|last night's|this morning's|leftover|thawed|warmed|pumped|opened|frozen|refrigerated|mixed|old) (\w+ ){0,2}"# + aMilk + #" (still )?(good|ok|okay|fine|safe|usable)\b(?! for (her|his) age\b)"#
    private static let earlier = #"(\d+|two|three|four|five|six|a few|several|some) (hours?|hrs?|days?|weeks?|months?) ago|earlier|this (morning|afternoon|evening)|last (night|week|month)|yesterday|the other day|(mon|tues|wednes|thurs|fri|satur|sun)day|(january|february|march|april|may|june|july|august|september|october|november|december)\b(?! i\b)"#
    private static let aged = #"^(?=.*\b(can|could|may|should|is|are|ok|okay|safe|good|use)\b).*\b("# + aMilk + #" (that )?(from|(i|we) (made|mixed|pumped|prepared|opened|thawed|warmed)|(made|mixed|pumped|prepared|opened|thawed|warmed)) (\w+ ){0,2}("# + earlier + #")|\d+[- ](hour|day|week|month)s?[- ]old "# + its + aMilk + #")\b|\b"# + aMilk + #"\b.{0,20}\b(fridge|refrigerator|freezer|counter|cooler)\b.{0,12}\b\d+ ?(h|hrs?|hours?|d|days?|weeks?|months?)\b"#
        + #"|\b(i|we) (pumped|mixed|made)\b.{0,40}\b(forgot|left it)\b.{0,30}\b(fridge|refrigerat\w*|out|counter|nightstand|table|car)\b"#
    private static let ahead = #"\b(pre-?mak\w*|pre-?mix\w*)\b|\b(make|making|mix|mixing|prep|prepare|preparing)\b.{0,30}\b(ahead|in advance|the night before|for (the|over|to)? ?(night|day|tomorrow)|overnight|for daycare)\b|\bhow far ahead\b"#
    private static let leftOut = #"\b"# + aMilk + #"\b(?!.{0,30}\band (was|is|been)\b).{0,30}\b(sat|sits?|sitting|left|been|was|is|are|stayed|stay) (\w+ )?"# + place + #"\b|\b(leave|leaving|left|sat|had|have) "# + its + aMilk + " (sitting )?" + place + #"\b|\b(sat|sitting|left|been) out\b.{0,20}\b"# + aMilk + #"\b(?!.*\bshe('s| has| is)? (been|was) out\b)|\b\d+ ?(h|hrs?|hours?|days?) (sitting )?"# + place + #"\b"#
    private static let store = #"\b(can|could|may|should|must|do|how|where|ok|okay|safe|best way)\b.{0,20}\b(store|storing|freeze|freezing|refreeze|refreezing|refrigerate|refrigerating|save|saving|keep|thaw|thawing|defrost|defrosting|put|leave|leaving|pump ahead) (back )?("# + its + aMilk + #"\b(?! (away|on hand|from|with|down|supply|nipples?|parts)\b)|it (back )?(in|out|for|again|overnight|later)\b)|\b(storage|storing)\b(?! bags?\b)"#
    private static let cold = #"\b(how|where|can|could|may|should|when|is it|are|does|do|safe|ok|okay|rules?|guidelines?|times?)\b(?!.*\b(did|log|logged|add|added|total|average)\b).*\b(refrigerat\w*|fridge|(re)?freez\w*|(re)?froz\w*|thaw\w*|defrost\w*|room temp\w*|cooler|cool(er)? bag|ice packs?|insulated|travel\w*)\b"#
    private static let spoils = #"\b"# + aMilk + #"\b.{0,30}\b(spoil(s|ed|t)?|expires?|expired|expiration|go(es)? bad|gone bad|went bad|turn(s|ed)? (bad|sour)|gone sour|go(es)? sour)\b|\b(use|best)[- ]by date\b|\b(use|give|drink|feed|have)\b.{0,15}\b(expired|old|outdated) (?!bottles\b)"# + aMilk + #"\b"#
    private static let throwOut = #"\b(when|should|do|does|must|can|have to|need to|time to)\b.{0,25}\b(thrown?|throwing) (out|away)\b|\b(when|should|do|does|must|can|have to|need to|time to)\b.{0,25}\b(toss|dump|discard|pour out|get rid of)\b|\b(throw|toss|dump|discard|pour) "# + its + aMilk + #" (out|away)\b"#
    /// "How much", "is there" and "did I" are about what was logged.
    private static let counts = #"\bhow (much|many)\b|\b(is|are) there (any |some |enough )?|\bdo (we|i) have\b(?! to\b)|\b(when|what|which|how) (\w+ )?did\b|\bdid (i|we|she|he|you)\b"#

    // MARK: A bottle she has started

    private static let startedOne = #"\b((didn't|doesn't|won't|did not|not|never|hasn't|without) (\w+ )?finish(ed|ing)?|unfinished|half[- ]?(finished|full|empty|drunk)|the rest|rest of|reuse|re-use|reusing|re-using|use (it )?again|what's left (in|of)|what is left (in|of)|drank (from|out of|some|half|part|a little|a bit|only)|had (some|half|part|a little|a bit)|started (a|the|her|his|this|that|on)|from (her|the) last (feed|feeding)|finish (it|her bottle|his bottle|the bottle|this bottle) later)\b"#
    /// And what is to become of it: "she didn't finish her bottle, is that ok" is about her.
    private static let theRest = #"\b(save|saving|reuse|re-use|reusing|re-using|later|again|still|the rest|rest of|what's left|what is left|throw|toss|dump|discard|fridge|refrigerat\w*|how long (is|can|does|do|will)|keep (it|the milk|the formula|this|that|her bottle|the bottle)|next (feed|feeding))\b"#

    // MARK: She drank it

    private static let oldMilk = #"((old|spoil(ed|t)|sour|expired|curdled|rotten|outdated) ([\w']+ )?"# + aMilk + "|bad (breast ?milk|milk|formula)|" + aMilk + #" ((that|which|it|that's) )?((was|is|had been|has been|had gone|went) )?(\w+ )?(old|spoil(ed|t)|sour|expired|curdled|rotten|bad)|"# + aMilk
        + #" ((?!and\b)[\w']+ ){0,3}(sat|left|been|sitting|was) (\w+ )?"# + place + "|" + aMilk + " from (" + earlier + #")|"# + aMilk + #" (that was |i |we )?(thawed|made|pumped|mixed|opened) (\w+ )?("# + earlier + "))"
    private static let drankOld = #"\b(she|he|baby)( \w+)? (had|ate|took|got|finished)\b[^.!?;]{0,30}\b"# + oldMilk + #"\b|\b(?<!\bi )(drank|drunk|swallowed)\b[^.!?;]{0,30}\b"# + oldMilk + #"\b|\b(gave|fed|given|giving|feeding) (her|him|the baby|my baby)\b[^.!?;]{0,30}\b"# + oldMilk
        + #"\b|\b(what if|what happens|could happen|what should i do)\b.{0,30}\b"# + oldMilk + #"\b|\b"# + oldMilk + #"\b.{0,25}\b((hurt|harm|make|made|get|gets) (her|him)|dangerous|harmful|bad for (her|him)|(she|he|baby)( \w+)? (drank|had|finished) (it|some|half|most|all))\b"#

    // MARK: Warm, mixed and in what order

    private static let warm = #"\bmicrowav\w*|\b(warm|heat|reheat|rewarm|re-warm|re-heat|warming|heating|reheating|rewarming)( up)? "# + its + aMilk + #"\b|^(?=.*\b(can|should|how|do|does|is|are|which)\b).*\bbottle warmers?\b|\b(drink|have|serve|take|like|give (her|him)|feed (her|him)) (\w+ )?(cold|room temp\w*) "# + aMilk + #"\b|\bhow (hot|warm|cold)\b.{0,20}\b"# + aMilk + #"\b|\b"# + aMilk + #"( (is|be|feels?|was))?( too)? (hot|cold|warm)\b"#
    private static let again = #"\b(re-?heat|re-?warm)(ed|ing)?\b|\b(warm|heat|microwave)(ed|ing)?( up)? .{0,20}\b(again|twice|second time)\b"#
    private static let cleaning = #"\b(steriliz\w*|sterilis\w*|sanitiz\w*|clean\w*|wash\w*|steam\w*|nipples?|parts|dishwasher)\b"#
    private static let mix = #"\b(mix\w*|combin\w*|add\w*|pour\w*|top(ping)? (up|off))\b(?=.*\b(fresh|freshly|warm|just pumped|today'?s|new)\b)(?=.*\b(cold|refrigerated|frozen|old|older|yesterday'?s|fridge|stored|pumped|already)\b)|\b(mix|combin\w*|pool\w*)\b.{0,40}\b(different (days|pumps?|sessions?|times)|pumping sessions?)\b"#
    private static let first = #"\b(which|what)\b.{0,20}\b(milk|bags?|formula|breast ?milk)\b.{0,25}\bfirst\b|\b(oldest|newest|older|newer) (\w+ )?(milk|bags?|breast ?milk)\b.{0,20}\bfirst\b|\b(use|thaw)\b.{0,15}\b(oldest|newest)\b"#
    private static let powder = #"\bpowder(ed)?\b"#
    private static let small = #"\b(newborn|preemie|premature|preterm|born early|nicu|sterile|germs?|cronobacter|boil\w*|hot water)\b"#
}
