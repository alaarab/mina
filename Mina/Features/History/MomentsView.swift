import CoreData
import ImageIO
import SwiftUI

/// Her firsts: every milestone and every photo, newest first, with how old she was. They
/// were in History between three thousand diapers. Nothing here is made up or put together
/// for her parents, it is what they logged, and the pictures are large enough to look at.

// MARK: What is on it

enum Moments {
    /// A photo that is there to show the pediatrician isn't one of them.
    static func request(for baby: Baby) -> NSFetchRequest<LogEntry> {
        let request = LogEntry.request()
        let isNotForTheVisit = NSCompoundPredicate(orPredicateWithSubpredicates: [
            NSPredicate(format: "label == nil"), NSPredicate(format: "label != %@ AND label != %@", VisitMark.open.rawValue, VisitMark.answered.rawValue)])
        let isMoment = NSCompoundPredicate(orPredicateWithSubpredicates: [
            NSPredicate(format: "kindRaw == %@", EntryKind.milestone.rawValue),
            NSCompoundPredicate(andPredicateWithSubpredicates: [NSPredicate(format: "photoThumb != nil"), isNotForTheVisit])])
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [NSPredicate(format: "baby == %@", baby), isMoment])
        return request
    }

    /// How many the list takes in at a time: finding the days reads each of them.
    static let page = 40

    /// "4 months, 2 weeks", over what happened on one day. Nil without a birthday, and for
    /// a picture from before it.
    static func age(on day: Date, birthDate: Date?, calendar: Calendar = .current) -> String? {
        guard let birthDate else { return nil }
        let days = ChildAge.days(birthDate: birthDate, on: day, calendar: calendar)
        if days <= 0 { return days == 0 ? "The day she was born" : nil }
        let age = ChildAge.description(birthDate: birthDate, on: day, calendar: calendar)
        return age.hasSuffix(" old") ? String(age.dropLast(4)) : age
    }

    /// What is written on the card. A milestone from the list is saved as "By 4 months:
    /// smiles on her own to get your attention.", and here it is over when she did.
    static func words(kind: EntryKind, label: String?, note: String?) -> (title: String?, text: String?) {
        func written(_ text: String?) -> String? {
            let text = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        guard kind == .milestone else { return (nil, written(note)) }
        let label = written(label)
        for list in Development.checklists {
            if let item = list.milestones.lazy.flatMap(\.items).first(where: { list.label($0) == label }) { return (item.prefix(1).uppercased() + item.dropFirst(), written(note)) }
        }
        return (label ?? kind.title, written(note))
    }

    /// As wide as the page, unless it is upright: then as wide as leaves it no taller than this.
    static func widest(_ size: CGSize, tallest: CGFloat = 480) -> CGFloat {
        size.height > 0 && size.width > 0 ? tallest * size.width / size.height : tallest
    }

    static let nothingYet = "Tick a milestone in the Guide, or add a photo to a note, and you'll find it here with how old she was."
}

// MARK: Screen

struct MomentsView: View {
    @ObservedObject var baby: Baby

    @FetchRequest(fetchRequest: Baby.request(), animation: .default) private var babies: FetchedResults<Baby>
    @FetchRequest private var entries: FetchedResults<LogEntry>
    @State private var shown = Moments.page
    @State private var editing: LogEntry?

    init(baby: Baby) {
        _baby = ObservedObject(wrappedValue: baby)
        let request = Moments.request(for: baby)
        request.fetchBatchSize = Moments.page
        _entries = FetchRequest(fetchRequest: request, animation: .default)
    }

    var body: some View {
        let days = DayGrouping.dayRuns(entries.prefix(shown))
        let canEdit = !PersistenceController.shared.isViewOnly(baby)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if entries.isEmpty {
                    Text(Moments.nothingYet)
                        .font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .minaCard()
                }
                ForEach(days, id: \.day) { group in
                    heading(group.day)
                    ForEach(entries[group.range], id: \.objectID) { entry in
                        MomentCard(entry: entry, canEdit: canEdit) { editing = entry }
                    }
                }
                if shown < entries.count {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Loading older moments")
                        .id(shown)
                        .onAppear { shown += Moments.page }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .readableWidth()
        }
        .minaCanvas()
        .navigationTitle(baby.title("Moments", of: babies.count))
        .navigationBarTitleDisplayMode(.inline)
        .entryEditor($editing)
    }

    private func heading(_ day: Date) -> some View {
        let date = day.formatted(.dateTime.month(.wide).day().year())
        let age = Moments.age(on: day, birthDate: baby.birthDate)
        return VStack(alignment: .leading, spacing: 2) {
            Text(age ?? date).font(.mina(.title3, weight: .bold)).foregroundStyle(MinaTheme.text)
            if age != nil { Text(date).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textMuted) }
        }
        .padding(.top, 12)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: Pieces

private struct MomentCard: View {
    @ObservedObject var entry: LogEntry
    let canEdit: Bool
    let onEdit: () -> Void

    var body: some View {
        let words = Moments.words(kind: entry.kind, label: entry.label, note: entry.note)
        VStack(alignment: .leading, spacing: 12) {
            if let thumb = entry.photoThumb { MomentPhoto(entry: entry, thumb: thumb) }
            // A picture nobody wrote anything about can get its words now.
            if canEdit || words.title != nil || words.text != nil {
                Button(action: onEdit) {
                    HStack(alignment: .top, spacing: 10) {
                        if entry.kind == .milestone {
                            Image(systemName: EntryKind.milestone.symbol).foregroundStyle(MinaTheme.warning).accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            if let title = words.title { Text(title).font(.mina(.body, weight: .semibold)).foregroundStyle(MinaTheme.text) }
                            if let text = words.text { Text(text).font(.mina(.body)).foregroundStyle(MinaTheme.text) }
                            if words.title == nil, words.text == nil { Text("Add a few words").font(.mina(.subheadline)).foregroundStyle(MinaTheme.textMuted) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        RowChevron().padding(.top, 5)
                    }
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the entry to edit")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard()
    }
}

/// The thumbnail is there at once and blurry. The picture itself is read when its card
/// comes on screen, away from the main thread, and let go of when the card leaves.
private struct MomentPhoto: View {
    @ObservedObject var entry: LogEntry
    let thumb: Data
    @State private var picture: UIImage?
    @State private var viewing = false

    var body: some View {
        Button { viewing = true } label: {
            if let image = picture ?? UIImage(data: thumb) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: Moments.widest(image.size))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .frame(maxWidth: .infinity)
            } else {
                Label("This photo couldn't be opened.", systemImage: "photo").font(.mina(.subheadline)).foregroundStyle(MinaTheme.textMuted)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Photo")
        .accessibilityHint("Opens it full screen")
        .task(id: thumb) { picture = await Self.read(entry.objectID) }
        .onDisappear { picture = nil }
        .fullScreenCover(isPresented: $viewing) { PhotoViewer(jpeg: entry.photo ?? thumb) }
    }

    /// No larger than the card: at its full size each would take 8 MB.
    private nonisolated static func read(_ id: NSManagedObjectID) async -> UIImage? {
        let context = PersistenceController.shared.newBackgroundContext()
        let jpeg = await context.perform { ((try? context.existingObject(with: id)) as? LogEntry)?.photo }
        guard let jpeg, !Task.isCancelled, let source = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1200]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}
