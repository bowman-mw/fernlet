import Foundation

/// What a trainee gets of their own from the coach, to keep: the clips the coach ticked with what was drawn on them, measurements, and for each
/// exercise what to work on.
///
/// **There is no place in here for any other note.** The coach writes more about a trainee than the trainee should read by accident, and nothing of it can be
/// put in: beside ``Exercise/workOn`` and the exercise's name there are only ids, numbers, days and fixed words. Nothing more is ever added as text.
public struct CopyDocument: Equatable, Codable, Sendable {
    /// Of this document.
    public static let version = 1
    static let formatTag = "fernlet.coach.copy"

    /// Exercises, clips in all of them, marks on one clip, and measurements.
    public static let mostExercises = 50, mostClips = 90, mostMarks = 100, mostMeasurements = 500
    public static let nameLength = 120, workOnLength = 500

    /// Why bytes aren't a copy.
    public enum Unreadable: Error, Equatable, Sendable {
        case cannotRead
        case needsUpdate
    }

    /// Why none could be made.
    public enum NotMade: Error, Equatable, Sendable {
        /// Something beyond the bounds here.
        case notValid
        /// More than one message holds. Lines drawn by hand take the most room: the coach's app leaves out points of those.
        case tooLarge(bytes: Int)
    }

    /// Always the id of the ``HandOverItem``.
    public var id: UUID
    /// In whole seconds since 1970.
    public var made: Int
    public var exercises: [Exercise]
    public var measurements: [Measured]

    public init(id: UUID, made: Int, exercises: [Exercise] = [], measurements: [Measured] = []) {
        (self.id, self.made, self.exercises, self.measurements) = (id, made, exercises, measurements)
    }

    /// The clips and the words for one exercise.
    public struct Exercise: Equatable, Codable, Sendable {
        public var name: String
        /// The field with this name on the coach's screen, and no other.
        public var workOn: String?
        public var clips: [Clip]
        public init(name: String, workOn: String? = nil, clips: [Clip] = []) { (self.name, self.workOn, self.clips) = (name, workOn, clips) }
    }

    /// A clip that comes as a ``HandOverFile`` with the same id, and what was drawn on it.
    public struct Clip: Equatable, Codable, Sendable {
        /// Where the camera stood. **The words here are never changed.**
        public enum Angle: String, Codable, CaseIterable, Sendable { case side, front, behind }

        public static let mostMilliseconds = 30_000

        public var id: UUID
        public var day: CalendarDay
        public var angle: Angle
        public var milliseconds: Int
        public var marks: [Mark]

        public init(id: UUID, day: CalendarDay, angle: Angle, milliseconds: Int, marks: [Mark] = []) {
            (self.id, self.day, self.angle, self.milliseconds, self.marks) = (id, day, angle, milliseconds, marks)
        }
    }

    /// Something drawn on a clip.
    public struct Mark: Equatable, Codable, Sendable {
        /// **The words here are never changed.**
        public enum Shape: String, Codable, CaseIterable, Sendable {
            case pen, line, angle, circle, arrow

            /// How many points it has.
            public var points: ClosedRange<Int> {
                switch self {
                case .pen: 2...2_000
                case .line, .circle, .arrow: 2...2
                case .angle: 3...3
                }
            }
        }

        /// **The words here are never changed.**
        public enum Ink: String, Codable, CaseIterable, Sendable { case yellow, white, red }

        /// Where in the picture, in ten-thousandths of its width and height from the top left.
        public struct Point: Hashable, Sendable {
            public var x: Int, y: Int
            public init(x: Int, y: Int) { (self.x, self.y) = (x, y) }
            fileprivate var isGood: Bool { (0...10_000).contains(x) && (0...10_000).contains(y) }
        }

        /// The moment it was drawn at, in milliseconds.
        public var at: Int
        public var shape: Shape
        public var ink: Ink
        public var points: [Point]

        public init(_ shape: Shape, _ ink: Ink, at: Int, points: [Point]) { (self.shape, self.ink, self.at, self.points) = (shape, ink, at, points) }

        /// Points are one list of numbers, x and y in turn: a line drawn by hand has many.
        public init(from decoder: any Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self), numbers = try box.decode([Int].self, forKey: .points)
            guard numbers.count.isMultiple(of: 2) else { throw DecodingError.dataCorruptedError(forKey: .points, in: box, debugDescription: "half a point") }
            points = stride(from: 0, to: numbers.count, by: 2).map { Point(x: numbers[$0], y: numbers[$0 + 1]) }
            (at, shape, ink) = (try box.decode(Int.self, forKey: .at), try box.decode(Shape.self, forKey: .shape), try box.decode(Ink.self, forKey: .ink))
        }

        public func encode(to encoder: any Encoder) throws {
            var box = encoder.container(keyedBy: CodingKeys.self)
            try box.encode(at, forKey: .at)
            try box.encode(shape, forKey: .shape)
            try box.encode(ink, forKey: .ink)
            try box.encode(points.flatMap { [$0.x, $0.y] }, forKey: .points)
        }

        /// The keys in the document. Never changed.
        private enum CodingKeys: String, CodingKey { case at, shape, ink, points }
    }
}

extension CopyDocument {
    /// What every version of the document has.
    private struct Head: Codable { var format: String, version: Int }
    /// The document with its head in front.
    private struct Whole: Encodable {
        let copy: CopyDocument
        func encode(to encoder: any Encoder) throws {
            try copy.encode(to: encoder)
            try Head(format: CopyDocument.formatTag, version: CopyDocument.version).encode(to: encoder)
        }
    }

    /// The item to hand over. Its clips are given after it, as files.
    public func item() throws(NotMade) -> HandOverItem {
        guard let item = HandOverItem(id: id, kind: .copy, document: try data()) else { throw .notValid }
        return item
    }

    /// JSON with its keys in order, so that one copy has one spelling.
    func data() throws(NotMade) -> Data {
        guard isGood else { throw .notValid }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(Whole(copy: self)) else { throw .notValid }
        guard data.count <= HandOverItem.mostBytes else { throw .tooLarge(bytes: data.count) }
        return data
    }

    /// The copy in an item that was handed over.
    public init(_ item: HandOverItem) throws(Unreadable) {
        let decoder = JSONDecoder()
        guard item.kind == .copy, let head = try? decoder.decode(Head.self, from: item.document), head.format == Self.formatTag, head.version > 0 else { throw .cannotRead }
        guard head.version == Self.version else { throw .needsUpdate }
        guard let copy = try? decoder.decode(CopyDocument.self, from: item.document), copy.id == item.id, copy.isGood else { throw .cannotRead }
        self = copy
    }

    /// Every clip in it.
    public var clips: [Clip] { exercises.flatMap(\.clips) }

    private var isGood: Bool {
        (0...Int(UInt32.max)).contains(made) && exercises.count <= Self.mostExercises && measurements.count <= Self.mostMeasurements
            && clips.count <= Self.mostClips && Set(clips.map(\.id)).count == clips.count && clips.allSatisfy(\.isGood)
            && exercises.allSatisfy { PlainText.isGood($0.name, most: Self.nameLength) && PlainText.areGood($0.workOn.map { [$0] }, count: 1, most: Self.workOnLength, lines: true) }
    }
}

extension CopyDocument.Clip {
    fileprivate var isGood: Bool {
        (1...Self.mostMilliseconds).contains(milliseconds) && marks.count <= CopyDocument.mostMarks
            && marks.allSatisfy { (0...milliseconds).contains($0.at) && $0.shape.points.contains($0.points.count) && $0.points.allSatisfy(\.isGood) }
    }
}
