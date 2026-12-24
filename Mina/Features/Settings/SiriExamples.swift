import Foundation

/// Things to say to Siri, in the units this phone uses. Siri knows the log only
/// as "Mina", "my baby", "the baby" and "our baby", so an example that starts
/// with another baby's name would not work.
enum SiriExamples {
    static func bottle(_ unit: VolumeUnit) -> String { unit == .ounces ? "3 ounces" : "90 milliliters" }
    static func weight(_ unit: BodyUnit) -> String { unit.isImperial ? "7 pounds 4 ounces" : "3.3 kilograms" }

    static func phrases(bottles: VolumeUnit, body: BodyUnit) -> [String] {
        [
            "My baby just ate \(bottle(bottles))",
            "Mina ate \(bottle(bottles))",
            "My baby nursed on the left",
            "My baby just peed",
            "My baby just pooped",
            "My baby is asleep",
            "My baby woke up",
            "My baby weighs \(weight(body))",
            "When did my baby last eat?",
            "Undo the last entry in Mina",
        ]
    }
}
