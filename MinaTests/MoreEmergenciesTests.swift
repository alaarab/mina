import XCTest
@testable import Mina

/// Bites, eyes, crushed fingers, arms and legs, and a bead in her nose: what a
/// toddler's parent types, and what the pages of the CDC and of journals allow Mina to say.
final class MoreEmergenciesTests: XCTestCase {
    private func ids(_ question: String, ageDays: Int = 700) -> [String] { AskEmergencies.topics(for: question, ageDays: ageDays).map(\.id) }

    private func text(_ id: String) throws -> String {
        try XCTUnwrap(Emergencies.topics.first { $0.id == id }, id).aloud.joined(separator: " ")
    }

    private func lines(_ id: String, _ step: Emergencies.Step) throws -> String {
        try XCTUnwrap(Emergencies.topics.first { $0.id == id }, id).groups.filter { $0.step == step }.flatMap(\.lines).map(\.text).joined(separator: " ")
    }

    // MARK: Found

    func testABiteIsFound() {
        for question in ["a dog bit her on the face", "neighbors dog bit her hand and it's bleeding", "she got bitten by a dog", "she was bit by our cat", "the cat scratched her arm", "dog bite", "a stray cat scratched her",
                         "the hamster bit her finger", "she got scrached by the cat", "a dog biten her", "our puppy nipped her cheek", "she has a cat scratch on her leg", "a squirrel bit her", "there was a bat in her room", "could she get rabies"] {
            XCTAssertTrue(ids(question).contains("bite"), "\(question): \(ids(question))")
        }
    }

    func testAnArmOrALegSheWontUseIsFound() {
        for question in ["she won't put any weight on her leg after the slide", "she won't use her arm since i pulled her up by the hand", "she won't walk since she fell", "she's limping", "she has a limp", "she wont stand on her left foot",
                         "she can't move her arm", "i pulled her by the hand and now she's crying", "her ankle is swollen", "i think her arm is broken", "is her leg broken", "nursemaids elbow", "she hurt her foot on the trampoline",
                         "her arm is hanging and she won't use it", "she won't put any wieght on her foot", "she broke her collarbone", "her knee is all swollen"] {
            XCTAssertTrue(ids(question).contains("limb"), "\(question): \(ids(question))")
        }
        XCTAssertFalse(ids("she has a limp").contains("unresponsive"), "that is how she walks")
        XCTAssertTrue(ids("she's limp").contains("unresponsive"))
        XCTAssertTrue(ids("baby went limp").contains("unresponsive"))
    }

    func testAHurtEyeIsFound() {
        for question in ["our cat scratched her eye", "she has something in her eye", "she got sand in her eyes", "she poked herself in the eye with a stick", "her brother poked her in the eye", "she got hit in the eye with a ball",
                         "there's a splinter in her eye", "she scratched her eye", "there's blood in her eye", "her eye is bleeding", "she won't open her left eye", "something in her eey", "the ball hit her eye", "i think i scratched her eye with my nail"] {
            XCTAssertTrue(ids(question).contains("eye"), "\(question): \(ids(question))")
        }
        XCTAssertEqual(ids("our cat scratched her eye"), ["eye"], "no soap in there")
        XCTAssertEqual(ids("she got bleach in her eye"), ["contact"], "that one starts with rinsing")
        XCTAssertEqual(ids("bug spray in her eyes"), ["contact"])
    }

    func testCrushedFingersAreFound() {
        for question in ["her fingers got slammed in the car door", "she shut her finger in the door and it's bleeding a lot", "i closed the door on her hand", "she caught her finger in the drawer", "the door slammed on her fingers",
                         "she smashed her thumb", "there's blood under her fingernail", "the tip of her finger came off", "her fingr got shut in the door", "her toe got crushed", "i think her finger is broken", "her finger is stuck in the door"] {
            XCTAssertTrue(ids(question).contains("finger"), "\(question): \(ids(question))")
        }
    }

    func testABeadInHerNoseOrEarIsFound() {
        for question in ["she put a bead up her nose", "she stuck a pea in her ear", "a pea is stuck in her nose", "there's something in her ear", "she shoved a piece of foam up her nose", "it's stuck in her nose", "she has a bug in her ear",
                         "she put a lego in her nostril", "a bean up her nsoe", "one side of her nose smells really bad"] {
            XCTAssertEqual(ids(question), ["nose"], question)
        }
        XCTAssertEqual(ids("there's a battery stuck in her nose"), ["battery"], "that has its own")
        XCTAssertTrue(ids("she put a bead in her mouth").contains("swallowed"))
    }

    /// The same words on an ordinary day.
    func testAnOrdinaryDayFindsNoneOfThem() {
        for question in ["she bit the dog", "how do i stop her from biting the cat", "she loves our dog", "can we get a dog with a baby", "the dog bit her toy", "the cat scratched the couch", "she ate a hot dog and bit her tongue", "she fed the cat a bite of her sandwich",
                         "animal crackers for a one year old", "is the dog's rabies shot a problem", "the dog ate her snack",
                         "she isn't walking yet", "she can't stand on one foot yet", "she doesn't put weight on her legs yet", "she won't put her arm in the sleeve", "she won't walk to the car", "she won't stand still", "will the shot hurt her leg", "is it normal that her leg is swollen after the shots",
                         "her arms are chubby", "she won't use a spoon", "the leg of her doll is broken", "she broke the leg of her doll", "how do i put on her shoes",
                         "her hair gets in her eyes", "she rubs her eyes when she's tired", "does screen time hurt her eyes", "shampoo in her eyes", "she poked me in the eye", "i hurt my eye", "she looks me in the eye", "what color will her eyes be", "her eye is goopy and she can't open her eye",
                         "she loves opening and closing the door", "how do i keep her fingers from getting caught in the door", "finger foods", "she sucks her fingers", "she closed the door", "how do i cut her nails", "she holds my hand at the door",
                         "she sticks her finger in her nose", "how do i get boogers out of her nose", "she has water in her ear", "saline drops in her nose", "her nose is stuffy", "she keeps touching her ear", "can i use a q-tip in her ear", "can i put a cotton ball in her ear in the bath", "the thermometer in her ear says 98", "she put her hand in her ear",
                         "i whispered something in her ear"] {
            for days in [200, 700, 1000] { XCTAssertTrue(Set(ids(question, ageDays: days)).isDisjoint(with: ["bite", "limb", "eye", "finger", "nose"]), "\(question): \(ids(question, ageDays: days))") }
        }
    }

    /// Two topics say it in the same words.
    func testABleedingBiteSaysOnceToCall911() {
        for question in ["neighbors dog bit her hand and it's bleeding", "she shut her finger in the door and it's bleeding a lot"] {
            let said = AskEmergencies.topics(for: question, ageDays: 700).flatMap(\.lines).map(\.text)
            XCTAssertEqual(said.filter { $0 == "She's bleeding and you can't stop it." }.count, 1, question)
            XCTAssertFalse(ids(question).contains("other"), question)
        }
        XCTAssertEqual(ids("she's bleeding"), ["other"])
        XCTAssertEqual(ids("the dog bit her and she has hives"), ["bite", "other"], "what else is wrong stays")
    }

    // MARK: Said

    func testWhomToCallIsWhatThePagesSay() throws {
        XCTAssertTrue(try lines("bite", .call911).contains("can't stop it"))
        for words in ["It's deep", "a stray", "rabies shots", "even if it looks small"] { XCTAssertTrue(try lines("bite", .pediatrician).contains(words), words) }
        XCTAssertTrue(try lines("bite", .whatToDo).contains("soap and water, for 15 minutes"))
        XCTAssertTrue(try lines("limb", .call911).contains("hit her head too"))
        for words in ["fever", "joint is red, warm or swollen", "bent out of shape", "cold or pale"] { XCTAssertTrue(try lines("limb", .emergencyDepartment).contains(words), words) }
        for words in ["even if she didn't fall", "won't use an arm"] { XCTAssertTrue(try lines("limb", .pediatrician).contains(words), words) }
        for words in ["Something sharp", "can't see well", "blood in the colored part"] { XCTAssertTrue(try lines("eye", .emergencyDepartment).contains(words), words) }
        for words in ["scratched, poked or hit", "won't rinse out"] { XCTAssertTrue(try lines("eye", .pediatrician).contains(words), words) }
        for words in ["don't press on it", "don't try to take it out"] { XCTAssertTrue(try lines("eye", .whatToDo).contains(words), words) }
        for words in ["skin is split", "nail is torn", "bone shows"] { XCTAssertTrue(try lines("finger", .emergencyDepartment).contains(words), words) }
        XCTAssertTrue(try lines("finger", .pediatrician).contains("blood under the nail"))
        XCTAssertTrue(try lines("nose", .call911).contains("trouble breathing"))
        XCTAssertTrue(try lines("nose", .emergencyDepartment).contains("battery"))
        XCTAssertTrue(try lines("nose", .pediatrician).contains("even if it doesn't bother her"))
        XCTAssertTrue(try lines("nose", .whatToDo).contains("Don't try to get it out yourself."))
    }

    /// The pages of the CDC and the journals name no time to take, so nothing here does.
    func testNoneOfThemGivesHerParentsTimeToTake() throws {
        for id in ["bite", "limb", "eye", "finger", "nose"] {
            for words in ["within", "hours", "a day", "if it doesn't get better", "keep an eye"] { XCTAssertFalse(try text(id).contains(words), "\(id): \(words)") }
        }
    }

    // MARK: Whose words

    func testTheCardNamesWhoseWordsTheyAre() {
        func credit(_ question: String) -> String { Emergencies.credit(for: AskEmergencies.topics(for: question, ageDays: 700)) }
        XCTAssertEqual(credit("she had a seizure"), "Source: American Academy of Pediatrics.")
        XCTAssertEqual(credit("a dog bit her"), "Sources: American Academy of Pediatrics and CDC.")
        XCTAssertEqual(credit("her finger got slammed in the door"), "Sources: American Academy of Pediatrics and medical journals.")
        XCTAssertEqual(credit("she has sand in her eye"), "Sources: American Academy of Pediatrics, CDC and medical journals.")
    }
}
