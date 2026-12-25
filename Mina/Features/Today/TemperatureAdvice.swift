import Foundation

/// What the Guide says about a reading, where the reading is typed: at 3 AM
/// nobody looks it up. It goes by her age on the day of the reading, and by the
/// Guide's limits and whom it says to call, never by any of its own.
enum TemperatureAdvice {
    static func text(typed: Double, birthDate: Date?, on date: Date) -> String? {
        let stage = birthDate.map { Guidance.stage(birthDate: $0, on: date) }
        if EntryInput.isFever(typed: typed) {
            guard let stage, !stage.isUnderThreeMonths else { return Guidance.feverUnderThreeMonths }
            if isOnEitherScale(typed, { $0 > ($1 ? 104 : 40) }) { return "A fever higher than 104°F (40°C): call her pediatrician now." }
            return stage.startMonth == nil ? Guidance.feverFromThreeMonths : "Call her pediatrician about a fever, and now if it's higher than 104°F (40°C)."
        }
        if stage?.isUnderThreeMonths ?? true, isOnEitherScale(typed, { $0 >= ($1 ? 99 : 37.2) }) { return Guidance.armpitFeverUnderThreeMonths }
        // Below what `Emergencies.lowTemperature` says.
        if isOnEitherScale(typed, { $0 < ($1 ? 96.8 : 36) }), Emergencies.isFirstMonth(ageDays: birthDate.map { ChildAge.days(birthDate: $0, on: date) }) {
            let line = Emergencies.lowTemperature.text, step = Emergencies.Step.pediatrician.title
            return "In her first month, \(step.prefix(1).lowercased())\(step.dropFirst()) \(line.prefix(1).lowercased())\(line.dropFirst())"
        }
        return nil
    }

    /// So does a baby whose birthday nobody has entered.
    static func isUnderThreeMonths(_ birthDate: Date?, on date: Date) -> Bool {
        birthDate.map { Guidance.stage(birthDate: $0, on: date).isUnderThreeMonths } ?? true
    }

    /// On the scale it was read from, whatever Mina is set to. No reading is on both.
    private static func isOnEitherScale(_ typed: Double, _ matches: (_ reading: Double, _ isImperial: Bool) -> Bool) -> Bool {
        BodyUnit.allCases.contains { Quantity.temperature($0).takes(typed) && matches(EntryInput.tenths(typed), $0.isImperial) }
    }
}
