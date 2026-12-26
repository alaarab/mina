import CoreData
@testable import Mina

extension LogEntry {
    /// The same entry once more, as iCloud brings it after both parents undid one
    /// deletion offline. Neither phone could see the other's when it was undone, so
    /// Undo, which leaves an entry alone that is back already, can't make this one.
    @discardableResult
    func arrivesAgain(for baby: Baby, in context: NSManagedObjectContext) throws -> LogEntry {
        let copy = NSEntityDescription.insertNewObject(forEntityName: "LogEntry", into: context) as! LogEntry
        (copy.id, copy.createdAt, copy.deviceID, copy.loggedBy) = (id, createdAt, deviceID, loggedBy)
        (copy.kindRaw, copy.sideRaw, copy.diaperRaw, copy.label) = (kindRaw, sideRaw, diaperRaw, label)
        (copy.startedAt, copy.endedAt, copy.note, copy.amountML) = (startedAt, endedAt, note, amountML)
        (copy.weightGrams, copy.lengthCM, copy.headCM, copy.temperatureC) = (weightGrams, lengthCM, headCM, temperatureC)
        (copy.photo, copy.photoThumb, copy.baby) = (photo, photoThumb, baby)
        try context.save()
        return copy
    }
}
