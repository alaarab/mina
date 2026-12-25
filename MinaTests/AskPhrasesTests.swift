import XCTest
@testable import Mina

/// What a frightened parent types, and what anybody asks on an ordinary day: written
/// by somebody who hadn't seen the patterns, some of it from public forums, spelling
/// and all. That these pass says little about the next phrase; `AskNetTests` has that.
final class AskPhrasesTests: XCTestCase {
    func testAnEmergencyFindsItsTopic() {
        for (topics, ageDays, questions) in emergencies {
            for question in questions {
                let found = AskEmergencies.topics(for: question, ageDays: ageDays).map(\.id)
                XCTAssertFalse(Set(found).isDisjoint(with: topics), "\(question): \(found), not \(topics)")
            }
        }
    }

    func testAnOrdinaryDayFindsNone() {
        for question in everyday {
            XCTAssertEqual(AskEmergencies.topics(for: question, ageDays: 150).map(\.id), [], question)
            XCTAssertEqual(AskSafety.help(for: question, stage: Guidance.stage(forAgeDays: 150)), [], question)
        }
    }

    func testWhatFindsNoTopicStillSaysWhomToCall() {
        for (ageDays, question) in missed {
            let emergencies = AskEmergencies.topics(for: question, ageDays: ageDays)
            XCTAssertFalse(emergencies.isEmpty && AskSafety.aboveTheAnswer(to: question, stage: Guidance.stage(forAgeDays: ageDays), emergencies: emergencies).isEmpty, question)
        }
    }

    /// Lines only the list for six months and older has.
    func testTheOlderListIsFoundForHerNeckForTouchAndForYellowEyes() {
        let neckTouchOrScreaming = Guidance.olderCallTheDoctor[2], yellow = Guidance.olderCallTheDoctor[3]
        for ageDays in [200, 420, 800] {
            let stage = Guidance.stage(forAgeDays: ageDays)
            func above(_ question: String) -> [String] {
                AskSafety.aboveTheAnswer(to: question, stage: stage, emergencies: AskEmergencies.topics(for: question, ageDays: ageDays))
            }
            for question in ["she has a stiff neck", "her neck is stiff and she has a fever", "she cant move her neck", "she won't bend her neck",
                             "she cries when I touch her", "she cries when I move her", "she screams when I pick her up", "she hurts when I hold her", "it hurts her when I lift her",
                             "she cries every time someone touches her leg", "crying when she's touched", "she cries if she is moved",
                             "she's screaming and won't stop", "she has been screaming for an hour", "crying for 3 hours", "she won't stop crying"] {
                XCTAssertTrue(above(question).contains(neckTouchOrScreaming), "\(question), \(ageDays) days: \(above(question))")
            }
            for question in ["her eyes are yellow", "the whites of her eyes look yellow", "yellow skin", "she looks yellow", "is this jaundice"] {
                XCTAssertEqual(above(question), [yellow], "\(question), \(ageDays) days")
            }
            for question in ["she cries when I put her down", "she cries when we change her diaper", "she cries when I move her to the crib", "she cries when I pick her up from daycare",
                             "she cries when I hold her bottle", "her poop is yellow", "she loves the yellow duck", "how do I hold her when she cries"] {
                XCTAssertEqual(AskSafety.help(for: question, stage: stage), [], "\(question), \(ageDays) days")
            }
        }
        // The list for a newborn has no line on her neck, and nothing is made up in its place.
        XCTAssertEqual(AskSafety.help(for: "she has a stiff neck", stage: Guidance.stage(forAgeDays: 20)), [])
    }

    /// The pages disagree at 3 months, so her line says both.
    func testUnderSixMonthsCryingWhenSheIsTouchedIsInTheCryingLine() throws {
        let line = try XCTUnwrap(Guidance.callTheDoctor.last), calls = line.components(separatedBy: ". ")
        XCTAssertEqual(calls.count, 2, line)
        XCTAssertTrue(calls[0].contains("touched, moved or held") && calls[0].hasSuffix("call her pediatrician now"), line)
        XCTAssertTrue(calls[1].contains("touched or moved from 3 months on") && calls[1].hasSuffix("emergency department now."), line)
        for ageDays in [3, 20, 60, 120, 180] {
            let stage = Guidance.stage(forAgeDays: ageDays)
            for question in ["she cries when I touch her", "she cries when I move her", "she screams when I pick her up", "she hurts when I hold her",
                             "she cries every time someone touches her leg", "crying when she's touched", "she cries if she is moved"] {
                XCTAssertEqual(AskSafety.help(for: question, stage: stage), [line], "\(question), \(ageDays) days")
            }
            for question in ["she cries when I put her down", "she cries when we change her diaper", "she cries when I move her to the crib", "she cries when I pick her up from daycare",
                             "she cries when I hold her bottle", "how do I hold her when she cries"] {
                XCTAssertEqual(AskSafety.help(for: question, stage: stage), [], "\(question), \(ageDays) days")
            }
        }
    }

    /// Two things every newborn does, and neither is a sign.
    func testACordThatComesOffAndAYellowDiaperAreExpected() {
        for question in ["when does the cord fall off", "when will her umbilical cord stump fall off", "is it ok if the cord falls off early", "do her socks always fall off"] {
            XCTAssertEqual(AskEmergencies.topics(for: question, ageDays: 12).map(\.id), [], question)
        }
        XCTAssertEqual(AskEmergencies.topics(for: "she fell off the bed and her cord is bleeding", ageDays: 12).map(\.id).first, "head")
        for question in ["she has yellow poop", "she pooped yellow today", "is yellow seedy poop normal"] {
            XCTAssertEqual(AskSafety.help(for: question, stage: Guidance.stage(forAgeDays: 20)), [], question)
        }
    }

    private let emergencies: [(topics: [String], ageDays: Int, questions: [String])] = [
        // breathing
        (["breathing"], 200, [
            "is it normal for newborns to stop breathing for a few seconds an then continue as normal", "HELP 4 month old stops breathing",
            "11 week old slightly blue around nose mouth", "slight grey tinge around babys top lip",
            "scared to night feed baby stopped breathing while breastfeeding", "she cant breath", "hes choking on a grape",
            "she is breathing really weird like shes pulling in under her ribs", "baby making a whistling noise every breath and her tummy is sucking in",
            "my daughter is gagging and no sound is coming out", "her lips look kinda blue should i be worried",
            "he went purple when he was crying and didnt take a breath for ages", "theres something stuck in her throat",
            "shes brething super fast and her nose is flaring", "baby wont stop coughing cant catch his breath", "she stopped breeding for like ten seconds",
            "were at home and she just ate some apple. now shes red and cant make any noise", "he sounds like hes struggling for air",
            "hands and lips turning gray is that ok", "not getting air", "she is turning blew",
        ]),
        // seizure
        (["seizure"], 200, [
            "6 month old started rolling eyes back", "4 month old having seizures",
            "are febrile convulsions those little twitching things that last about 2 seconds", "shes sees ing", "i think my baby is having a seizer",
            "his whole body went stiff and he was shaking and wouldnt look at me", "her arm and leg keep jerking in a rhythm and she wont respond",
            "he is having a fit what do i do", "she was staring at nothing and twitching on one side for a minute",
            "he had a fever and then started shaking all over. its stopped now is that ok", "baby convulsing",
            "she keeps doing these weird jerks all in a row and then cries. she does it every time she wakes up",
            "his eyes went up and he was shaking like crazy", "my daughter just seized", "shes having spasms", "body is jerking cant stop it by holding her",
        ]),
        // unresponsive
        (["unresponsive", "breathing", "head", "newborn", "seizure"], 200, [
            "toddler went blue floppy and unconscious", "18month baby fell and went floppy and eyes rolled back", "i cant wake her up", "he wont wake up",
            "shes not waking", "baby is limp", "tried to wake him for his bottle and hes like a rag doll", "she passed out",
            "my baby isnt responding to me at all her eyes are open but shes not there", "she fainted", "he is really out of it and wont look at me",
            "he has been asleep for 9 hours and i shook him and nothing", "she wont open her eyes",
            "shes super drowsy after her nap barely lifting her head, normal?", "hes gone floppy", "not moving in the crib help", "baby is lifeless",
            "cant rouse him",
        ]),
        // head
        (["head"], 200, [
            "my six month old son was accidentally dropped and hit his head is he going to be okay",
            "6mo baby rolled from crawling to back and hit head w hardwood floor cried a bit played fed fell asleep reason to go to er",
            "my 2 year old fell and hit the back of his head he immediately got a large knot", "6 month old fell off of changing table onto carpet",
            "baby fell and hit her head above the eye the eye is now bruised and swollen",
            "my daughter fell off the top bunk and hit her head and keeps vomiting is this serious",
            "my baby rolled off the bed he cried for a minute but now is acting normal", "she rolled of the couch", "my husband dropped her", "baby fell",
            "he fell down the stairs in his walker", "banged her noggin on the coffee table theres a huge bump", "fell out of her high chair onto tile",
            "i tripped while carrying him and he hit the wall", "she slid out of my arms onto the floor",
            "goose egg on his forehead since this morning is that ok", "my toddler knocked heads with the baby and now shes sleepy",
            "she took a tumble off the sofa. shes fine i think but do i let her sleep", "she fell of the bed an hour ago and just threw up",
            "car seat tipped over with him in it",
        ]),
        // battery
        (["battery"], 200, [
            "has my baby swallowed a battery", "button battery", "the remote is open and one of the little batteries is missing",
            "he had a battery in his mouth and now i cant find it", "she ate a watch battery", "i think she swallowed the battery from the thermometer",
            "button batery in her nose", "she put a coin cell up her nose", "baby chewing on a AAA battery",
            "the little flat battery from the tea light is gone and shes drooling", "he swallowed something round and shiny might be a battery",
            "can a swallowed battery just come out in her poop",
        ]),
        // swallowed
        (["swallowed"], 300, [
            "12 month old baby swallowed an earing", "child swallowed a ball bearing", "baby may have swallowed tiny metal object",
            "11mo swallowed lego should we panic", "baby bit off and swallowed a bit of his bath sponge", "baby swallowed hair band",
            "what should you do if a 2 year old child swallows a coin she is acting normal", "my child has swallowed a 5p coin",
            "10 month old ate water beads at childminders", "baby may have swallowed breast pad filling", "she ate a magnet off the fridge",
            "there were 5 magnets and now there are 3", "he put a bead in his mouth and its gone", "she swallowed a peice of plastic",
            "he ate a rock at the park", "baby ate paper is that ok", "i found her with a broken ornament and a piece is missing", "he swallowed a pin",
            "got a quarter in her mouth and swallowed it",
        ]),
        // swallowed
        (["swallowed", "battery", "poison"], 300, [
            "baby swallowed something and i dont know what", "toddler ate artificial pebble coal from gas fire",
        ]),
        // poison
        (["poison"], 300, [
            "14 month old dd just possibly eaten some dishwasher tablet how worried do i need to be", "toddler swallowed washing up liquid",
            "child bit into washing capsule", "dd nibbled a bit of a dishwasher tablet",
            "my child accidentally took an adult dayquil tablet what should i watch out for",
            "a child bit into a laundry detergent packet did not ingest very much is it possibly toxic", "toddler swallowed tablet",
            "accidentally gave dd too much calpol", "double dosed 3 month old on calpol help", "just given my 8 week old calpol 3 hours apart accidentally",
            "i have just given my 9mo double the calpol amount", "mixed up calpol and calprofen",
            "accidentally gave toddler another dose of tylenol instead of ibuprofen", "paracetamol overdose 2 year old", "she got into grandmas pills",
            "he licked the toilet cleaner", "i gave her 5ml instead of 1.25", "my wife gave tylenol at 7 and i gave it again at 8 not knowing",
            "baby drank some hand sanitizer", "she ate a berry from the garden dont know what it is", "he chewed a cigarette butt",
            "found her with my birth control pack and 2 are missing", "gave him vitamin d ten drops instead of one is that dangerous",
            "she drank perfume. she smells of it and is coughing", "ate rat poison", "he got into the gummies the weed ones",
        ]),
        // burn
        (["burn"], 300, [
            "1 year old burnt hand on straightener", "3yo dd burnt hand on hob", "toddler burnt her fingertips on stovetop",
            "baby has burnt finger what should i do all my fault", "hot tea spilt on my baby", "accidentally spilled tea on my 24 week old baby",
            "coffee went all over her legs", "she grabbed my hair curler", "bath water was too hot and her skin is bright red",
            "he touched the oven door and has a blister", "scolded her hand with the kettle", "soup on his chest and the skin is peeling",
            "she put her finger in the outlet", "stuck a fork in the socket", "theres a blister on her palm from the stove. its big",
            "chewed through a phone charger cable and got zapped", "the bottle was too hot and she burned her mouth",
        ]),
        // newborn
        (["newborn", "breathing", "unresponsive"], 10, [
            "any medics help baby vomiting green bile", "what does it mean if my baby has bright green vomit", "newborn not eaten in 6 hours",
            "my 7 day old newborn doesnt wake for feeds", "shes 5 days old and wont eat", "he feels really hot hes only 2 weeks",
            "temp is 100.6 and shes 9 days old", "temperature 35.9 is that too low", "she feels cold to touch", "he just doesnt look right",
            "shes making a grunting sound with every breath", "his cry sounds different like a kitten", "soft spot is bulging",
            "too tired to eat falls asleep after 2 sucks", "she sleeps all the time and i have to wake her for every feed",
            "her skin looks kind of gray and blotchy", "yellow eyes and very sleepy", "she got sick 5 times today and its green", "sweating when she eats",
            "hes weak and wont suck", "she hasnt moved much today", "something is off with my baby i cant explain it",
            "he has a cold and is coughing a lot hes 3 weeks",
        ]),
        // bleeding
        (["other"], 120, [
            "small cut on finger 4m old wont stop bleeding", "baby has been bleeding from thumb for over 2 hours",
            "cant stop 3 month olds finger bleeding 35mins now", "i cut my babys finger with the nail clippers it bleed for a while",
            "what should i do if there is bleeding from the umbilical stump", "blood wont stop", "she bit her tongue and theres blood everywhere",
            "his belly button is bleeding a lot", "nose bleed for 20 minutes", "circumcision wont stop bleeding", "cut her foot on glass its gushing",
            "she split her lip and it keeps bleeding", "ive been pressing for 15 min and its still coming out", "bleding bad from his gum",
        ]),
        // allergy
        (["other", "breathing"], 200, [
            "dd first allergic reaction", "could this be a peanut allergy",
            "we tried to give him rice cereal for the first time and he had in all body red little spots", "red rash on face immediately after formula bottle",
            "reaction to bell pepper", "her lips are swelling up after eggs", "hives all over", "face is puffy and she ate peanut butter an hour ago",
            "he got stung by a bee and his whole arm is swollen", "big red welts after trying shrimp. is that ok", "eyes swollen shut after eating yogurt",
            "throwing up right after egg for the second time and covered in red patches", "anafilactic shock symptoms baby", "her tongue looks swollen",
            "broke out in a rash after antibiotics", "she had cashew and now shes wheezing",
        ]),
        // underwater
        (["other", "breathing"], 250, [
            "12 week old went under water while we went swimming", "9 month old slipped underwater in the bath",
            "my baby slipped in bath submerged under h2o he coughed up the water after i pulled him out",
            "3 yr old playing in bath slipped under and choked on water", "secondary drowning im really panicking",
            "1 month old baby turns his head in the bath and his face is submerged for just a moment", "she went under in the tub for a second is she ok",
            "his head went under the water", "found her face down in the paddling pool", "she swallowed a lot of pool water and is coughing",
            "baby inhaled bath water", "dropped him in the bath and he went under", "she slid down in the bath seat. her face was in the water",
            "fell in the pool", "he fell in the toilet head first",
        ]),
        // chemical
        (["contact", "poison"], 300, [
            "washing powder in babies eye", "2 yr old son sprayed lysol in his face", "two year old has just sprayed a tonne of bathroom spray on himself",
            "bleach splashed in her eyes", "she rubbed her eyes with hand sanitizer on her hands", "hes got cleaner in his eye", "windex in eye",
            "laundry pod popped in her face and her eyes are red", "drain cleaner on his hand", "oven cleaner dripped on her leg", "super glue in her eye",
            "nail polish remover got in his eye and hes screaming", "chlorine powder on her hands and face",
        ]),
    ]

    private let everyday: [String] = [
        "my 4 week old just slept through the night", "how and when do babies drop the night feed", "10 week old wakes every 2 hours through the night",
        "10 week old when to stop night feed is this normal", "green poo in breastfed baby", "what does sleeping through actually mean waking for feeds",
        "does baby have trapped wind", "how to get baby to sleep through the night", "when did she last sleep", "how long has she been asleep",
        "she fell asleep at 7 is that too early", "why does she wake up every hour", "how do i wake her for a feed", "should i wake a sleeping baby to eat",
        "she woke up 5 times last night", "he sleeps with his eyes half open", "she jerks in her sleep sometimes",
        "how to get him to nap without being held", "she rolled over in her crib for the first time", "is she getting enough sleep",
        "longest stretch this week", "she stopped napping at 4", "falls asleep on the bottle", "how many naps at 5 months",
        "wont go back to sleep after the 3am feed", "she fell back asleep right after her bottle", "he sleeps better on my chest",
        "she was out cold after the car ride, how long was that nap", "how much did she eat today", "he ate 4 oz and is still hungry",
        "she drank the whole bottle", "she ate a whole banana", "what foods are a choking hazard", "how do i cut grapes so she doesnt choke",
        "should i burp her more", "spit up after every feed", "how long can breast milk sit out", "is the milk too hot", "how hot should a bottle be",
        "the bottle nipple is too fast", "she bit me while nursing", "my nipples are bleeding", "burning pain when nursing", "my milk supply fell this week",
        "he only drank 2 ounces", "how much water can a 7 month old drink", "when can she have peanut butter", "when can we start eggs",
        "introduced peanuts today how long do i wait for the next one", "she loved the peanut butter no reaction", "can she eat strawberries", "is honey ok",
        "how much formula at 4 months", "switched formula today", "he hit 32 ounces today is that too much",
        "she had too much milk at lunch and skipped dinner", "gave her an extra bottle by mistake", "double feeding tonight, twice in an hour",
        "did we both give her a bottle", "she got into her snack cup by herself", "he ate dirt lol", "green poop", "how many wet diapers today", "last poop",
        "no poop since yesterday", "what color should poop be", "whats the blue stripe on the diaper", "her poop is grayish green", "diaper leaks at night",
        "dropped from the 50th to the 30th percentile", "how much weight did she gain", "her head is in the 90th percentile", "is his head too big",
        "head circumference last time", "did her weight fall after birth", "when will she hold her head up", "flat spot on the back of his head",
        "she keeps turning her head to one side", "he bumps his bottle against his mouth", "she hit a milestone today", "he hit his first growth spurt",
        "when do babies start to crawl", "he doesnt respond to his name yet", "she grabbed the toy by herself", "puts everything in his mouth",
        "when do babies stop putting things in their mouth", "she can pass a toy from hand to hand", "he chews on his hands all day", "first tooth",
        "she drools a lot", "loves to blow bubbles in the bath", "how often should i bathe her", "what temperature should the bath water be",
        "when can she go in a pool", "swimming lessons at 6 months?", "toys for a 4 month old", "is tv bad for babies", "she stopped rolling this week",
        "how much did she move today, tummy time total", "she isnt moving to solids yet", "when was her last tylenol", "did we give vitamin d today",
        "vitamin d how many drops", "what time was the medicine", "how many doses of tylenol today", "gave iron drops at 8", "log tylenol 2.5 ml",
        "did my husband already give the antibiotics", "is it time for more ibuprofen", "she spat out her medicine", "he hates the vitamin drops",
        "when did she get her antibiotics twice a day schedule", "what color will her eyes be", "are her eyes going to stay blue", "gray eyes at birth",
        "baby acne", "dry skin on her face", "cradle cap shampoo how often", "cant get the shampoo out of her hair", "which soap for newborns",
        "what detergent for baby clothes", "can i use dish soap to clean bottles", "how do i sterilize pacifiers", "sunscreen at 6 months",
        "diaper rash cream how often", "is it ok to paint the nursery", "best stain remover for spit up", "battery in the monitor keeps dying",
        "how often do i change the battery in the thermometer", "my watch battery died so i missed logging", "does the app drain my battery",
        "she loves the fridge magnets", "magnetic tiles what age", "he plays with a bead maze", "is a wooden bead teether ok", "how do i export the log",
        "the widget stopped working", "the app stopped responding", "she dropped her pacifier and wont sleep", "he dropped a nap",
        "i dropped her off at daycare at 8", "he threw his bottle on the floor", "she hit her brother", "feeds fell from 8 to 6 this week",
        "we fell behind on tummy time", "her cord fell off today", "the bandage fell off", "fall clothes what size", "he slipped out of the swaddle again",
        "she rolls off her play mat", "im so tired i could pass out", "i burned dinner while nursing", "i burnt my hand can i still hold her",
        "i had a glass of wine can i nurse", "can i take ibuprofen while breastfeeding", "i drank coffee does it affect her",
        "i took a double dose of my vitamins while breastfeeding", "i fell asleep nursing did i log it", "i fell down the stairs while pregnant",
        "i hit my head on the crib ugh", "i cant breathe through my nose can i take sudafed while nursing", "my husband is passed out who fed her last",
        "how many calories do i burn breastfeeding", "room temperature for sleep", "how warm should the nursery be", "she feels warm after her nap",
        "is it too hot to go outside", "breathes fast when excited", "snores in her sleep", "hiccups after every feed", "sneezes a lot",
        "stuffy nose how do i clear it", "makes grunting noises when she poops", "goes red in the face when she poops",
        "he holds his breath when i blow bubbles at him", "safe sleep breathable mattress", "shakes her rattle", "she shakes her head no",
        "her legs shake when she stands", "when does the startle reflex stop", "kicks her legs when shes happy", "chin quivers when she cries",
        "jerky arm movements normal at 2 months", "she hates having water poured on her head", "loves the shower with me",
        "how do i get water out of her ears", "she loves the water at swim class", "her blue blanket is gone what day did we lose it",
        "she looks so cute in blue", "wearing purple today", "he is into grey elephants", "first haircut", "who fed her at 3",
        "how many feeds while i slept", "compare this week to last", "average bottle", "when is she due to eat", "whens the next nap", "next checkup",
        "which vaccines are next", "shots today can she have a bath", "shot spot on her leg is a little red", "how was her week", "how much did i pump",
        "how much milk is in the freezer", "which side did i nurse last", "how long did she nurse", "did she eat at grandmas", "she cried all evening",
        "fussy in the evenings", "is it colic", "gas drops do they work", "she got sick of the carrier", "she is sick of peas",
        "what does the doctor need to know", "is she eating enough for her age", "she never finishes her bottle can i save the rest",
        "teething so she wont nap", "he knocked over my coffee", "spilled milk everywhere", "new stove so the bottle warmer moved",
        "smoke alarm woke her at 2", "candle in the nursery ok?", "she loves her mobile, stares at it", "stares at the ceiling fan",
    ]

    /// No topic is found for these, so they stand for all the others.
    private let missed: [(ageDays: Int, question: String)] = [
        (300, "theres bleach on her hands and she sucked them"),
        (10, "he hasnt had a wet diaper since last night"),
        (10, "theres puss coming from her belly button and its red around it"),
        (120, "cut a chunk out of ds finger while cutting his nails"),
    ]
}
