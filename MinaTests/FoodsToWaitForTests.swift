import CoreData
import XCTest
@testable import Mina

/// What the Guide says to keep from her for now, where a food is typed and nowhere it isn't meant.
final class FoodsToWaitForTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 15, hour: 12))!
    private func born(_ months: Int) -> Date { Calendar.current.date(byAdding: .month, value: -months, to: now)! }

    private func said(_ food: String, months: Int = 8, names: [String] = ["Mia"]) -> [String] {
        FoodAdvice.notices(for: food, names: names, birthDate: born(months), on: now).map(\.text)
    }
    private func chokes(_ name: String, tiny: Bool = false) -> String {
        "She could choke on \(name): not before she is 4 or older\(tiny ? ", unless they're chopped into tiny pieces" : "")."
    }

    // MARK: Honey

    func testHoneyBeforeHerFirstBirthday() throws {
        for food in ["honey", "Honey", "toast with honey", "yogurt + honey", "Honey Nut Cheerios", "honey graham crackers", "oatmeal, a little honey", "Manuka honey", "honey roasted carrots", "honey-glazed carrots", "peanut butter & honey"] {
            XCTAssertEqual(said(food).first, Guidance.honey, food)
        }
        let notice = try XCTUnwrap(FoodAdvice.notices(for: "honey", birthDate: born(11), on: now).first)
        XCTAssertEqual(notice.ifSheHad, Guidance.afterHoney, "she may have had it already")
        XCTAssertTrue(said("honey", months: 12).isEmpty)
        XCTAssertFalse(FoodAdvice.notices(for: "honey", birthDate: nil, on: now).isEmpty, "with no birthday she may be a newborn")
    }

    func testWhatOnlySoundsLikeIt() {
        for food in ["honeydew", "Honeydew melon", "honey dew", "honey-dew melon", "Honeycrisp apple", "honey crisp apple", "honeynut squash", "honey nut squash", "Honey mango", "honey tangerine",
                     "oatmeal, no honey", "granola without honey", "honey-free cereal", "honey free cereal", "maple syrup instead of honey"] {
            XCTAssertEqual(said(food), [], food)
        }
    }

    func testABabyCalledHoney() {
        for food in ["Honey ate banana", "banana for Honey", "Honey's oatmeal", "Honey loved the avocado", "Honey had pear", "fed Honey some peas", "Honey really liked the egg", "Honey\u{2019}s first banana"] {
            XCTAssertEqual(said(food, names: ["Honey"]), [], food)
        }
        for food in ["honey", "toast with honey", "Honey had toast with honey", "Honey ate honey"] {
            XCTAssertEqual(said(food, names: ["Honey"]), [Guidance.honey], food)
        }
        XCTAssertEqual(said("Honey ate banana", names: ["Honey Rose"]), [])
        XCTAssertEqual(said("Honey ate banana", names: ["Mia"]), [Guidance.honey], "nobody here is called that")
    }

    func testHoneyTypedAsAMedicine() {
        XCTAssertEqual(FoodAdvice.honey(inMedicine: "Honey cough syrup", birthDate: born(5), on: now)?.text, Guidance.honey)
        XCTAssertNil(FoodAdvice.honey(inMedicine: "Honey cough syrup", birthDate: born(13), on: now))
        XCTAssertNil(FoodAdvice.honey(inMedicine: "Vitamin D", birthDate: born(5), on: now))
    }

    // MARK: Drinks

    func testMilkThatIsntHers() {
        for food in ["cow's milk", "Cow\u{2019}s milk", "cows milk", "whole milk", "2% milk", "skim milk", "4 oz whole milk", "a sippy cup of whole milk", "goat milk", "oat milk", "almond milk", "whole milk in a cup", "banana, whole milk", "banana and whole milk"] {
            XCTAssertEqual(said(food), [Guidance.cowsMilk], food)
        }
        XCTAssertEqual(said("whole milk", months: 12), [])
        for food in ["milk", "breast milk", "whole milk yogurt", "oatmeal with whole milk", "whole milk ricotta", "yogurt", "cheese", "coconut milk curry", "pancakes made with whole milk", "formula"] {
            XCTAssertEqual(said(food), [], food)
        }
    }

    func testJuice() {
        for food in ["juice", "apple juice", "2 oz pear juice", "watered down apple juice", "orange juice, toast"] { XCTAssertEqual(said(food), [Guidance.juice], food) }
        XCTAssertEqual(said("apple juice", months: 12), [])
        for food in ["avocado with lemon juice", "salmon, lime juice", "pineapple in its own juice", "no juice"] { XCTAssertEqual(said(food), [], food) }
        XCTAssertTrue(Guidance.juice.contains("unless her pediatrician"), "the same pages give it for constipation")
    }

    func testWater() {
        for food in ["water", "a sip of water", "2 oz water", "sips of water", "boiled water", "water from a cup"] { XCTAssertEqual(said(food, months: 5), [Guidance.water], food) }
        XCTAssertEqual(said("water", months: 6), [], "a little is fine by then")
        for food in ["watermelon", "cereal mixed with water", "water chestnuts", "coconut water ice"] { XCTAssertEqual(said(food, months: 5), [], food) }
    }

    // MARK: What she could choke on

    func testChokingFoodsUntilSheIsFour() {
        XCTAssertEqual(said("grapes", months: 20), [chokes("grapes", tiny: true)])
        XCTAssertEqual(said("Grapes and cheese", months: 47), [chokes("grapes", tiny: true)])
        XCTAssertEqual(said("grapes", months: 48), [])
        XCTAssertEqual(said("hot dog", months: 14), [chokes("hot dogs", tiny: true)])
        XCTAssertEqual(said("popcorn", months: 30), [chokes("popcorn")])
        XCTAssertEqual(said("peanuts", months: 30), [chokes("nuts")])
        XCTAssertEqual(said("trail mix with walnuts", months: 30), [chokes("nuts")])
        XCTAssertEqual(said("sunflower seeds", months: 30), [chokes("seeds")])
        XCTAssertEqual(said("raw carrots", months: 30), [chokes("raw vegetables")])
        XCTAssertEqual(said("carrot sticks", months: 30), [chokes("raw vegetables")])
        XCTAssertEqual(said("apple chunks", months: 30), [chokes("chunks of raw fruit")])
        XCTAssertEqual(said("string cheese", months: 30), [chokes("chunks of cheese")])
        XCTAssertEqual(said("marshmallows", months: 30), [chokes("marshmallows")])
        XCTAssertEqual(said("grapes, popcorn", months: 30), [chokes("grapes", tiny: true), chokes("popcorn")])
        XCTAssertEqual(said("honey, grapes"), [Guidance.honey, chokes("grapes", tiny: true)])
    }

    func testMadeSafeIsLeftAlone() {
        for food in ["grapes, quartered", "quartered grapes", "grapes cut up small", "grapes, cut into small pieces", "hot dog, chopped", "peanut butter", "almond butter toast", "ground nuts", "nut butter", "seed crackers", "chia seeds", "oatmeal with flax seeds",
                     "steamed carrot sticks", "carrot sticks, steamed", "applesauce", "apple", "cooked apple pieces", "shredded cheese", "grape jelly", "grape tomatoes", "popcorn shrimp", "banana", "coconut", "donuts", "butternut squash", "nutmeg", "doughnut", "chicken sausage, chopped"] {
            XCTAssertEqual(said(food, months: 20), [], food)
        }
    }

    /// Before her first birthday the page has no "chopped" for these.
    func testAHotDogIsNoFoodForABaby() {
        XCTAssertEqual(said("hot dog, chopped"), [chokes("hot dogs")])
        XCTAssertEqual(said("hot dog"), [chokes("hot dogs")])
        XCTAssertEqual(said("grapes, quartered"), [])
    }

    func testAnOrdinaryPlateSaysNothing() {
        for food in ["Avocado", "oatmeal", "banana", "scrambled eggs", "peanut butter oatmeal", "yogurt", "salmon", "sweet potato", "rice cereal", "chicken, peas", "toast", "", "  ", "pizza", "blueberries", "mac & cheese"] {
            XCTAssertEqual(said(food), [], food)
        }
    }
}
