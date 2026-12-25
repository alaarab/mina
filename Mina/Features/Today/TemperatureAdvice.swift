import Foundation

/// What the Guide says about a reading, where the reading is typed: at 3 AM
/// nobody looks it up. It goes by her age on the day of the reading, and says
/// nothing that isn't in the Guide.
enum TemperatureAdvice {
    static func text(typed: Double, birthDate: Date?, on date: Date) -> String? {
        if EntryInput.isFever(typed: typed) {
            // At six months the Guide says "Call her pediatrician about fever". For three to six months it says
            // nothing, and the AAP's page on fever has "Contact Doctor Within 24 Hours: Age 3-6 months old with fever".
            return isUnderThreeMonths(birthDate, on: date) ? Guidance.feverUnderThreeMonths : "Call her pediatrician about a fever."
        }
        if isLow(typed), Emergencies.isFirstMonth(ageDays: birthDate.map { ChildAge.days(birthDate: $0, on: date) }) {
            let line = Emergencies.lowTemperature.text, step = Emergencies.Step.pediatrician.title
            return "In her first month, \(step.prefix(1).lowercased())\(step.dropFirst()) \(line.prefix(1).lowercased())\(line.dropFirst())"
        }
        return nil
    }

    /// So does a baby whose birthday nobody has entered.
    static func isUnderThreeMonths(_ birthDate: Date?, on date: Date) -> Bool {
        (birthDate.flatMap { ChildAge.months(birthDate: $0, on: date) } ?? 0) < 3
    }

    /// Below what `Emergencies.lowTemperature` says, on the scale it was read from.
    private static func isLow(_ typed: Double) -> Bool {
        BodyUnit.allCases.contains { Quantity.temperature($0).takes(typed) && EntryInput.tenths(typed) < ($0.isImperial ? 96.8 : 36) }
    }
}
