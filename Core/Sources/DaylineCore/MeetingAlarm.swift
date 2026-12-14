import Foundation

public struct MeetingAlarmSettings: Hashable, Codable, Sendable {
    public static let defaultLead = 60
    public static let leadChoices = [15, 30, 45, 60, 90, 120, 180, 300, 600]

    public var isOn: Bool
    public var lead: Int

    public init(isOn: Bool = false, lead: Int = MeetingAlarmSettings.defaultLead) {
        self.isOn = isOn
        self.lead = lead
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isOn: try container.decodeIfPresent(Bool.self, forKey: .isOn) ?? false,
            lead: try container.decodeIfPresent(Int.self, forKey: .lead) ?? Self.defaultLead
        )
    }

    public var leadInterval: TimeInterval { TimeInterval(lead) }
}

public struct PlannedMeetingAlarm: Hashable, Sendable {
    public let id: UUID
    public let fireDate: Date
    public let event: EventID
    public let title: String
    public let start: Date
    public let conferenceURL: URL
    public let color: RGBColor?

    public init(id: UUID, fireDate: Date, event: EventID, title: String, start: Date, conferenceURL: URL, color: RGBColor?) {
        self.id = id
        self.fireDate = fireDate
        self.event = event
        self.title = title
        self.start = start
        self.conferenceURL = conferenceURL
        self.color = color
    }
}

public struct MeetingAlarmChanges: Hashable, Sendable {
    public var cancel: [UUID]
    public var schedule: [PlannedMeetingAlarm]

    public init(cancel: [UUID], schedule: [PlannedMeetingAlarm]) {
        self.cancel = cancel
        self.schedule = schedule
    }

    public var isEmpty: Bool { cancel.isEmpty && schedule.isEmpty }
}

public enum MeetingAlarmPlanner {
    public static let maxScheduled = 20
    public static let horizon: TimeInterval = 7 * 24 * 60 * 60

    public static func plan(
        snapshot: Snapshot,
        visibility: CalendarVisibility,
        settings: MeetingAlarmSettings,
        now: Date
    ) -> [PlannedMeetingAlarm] {
        guard settings.isOn else { return [] }
        let owned = Set(snapshot.calendars.filter { $0.access == .owner }.map(\.id))
        let candidates = snapshot.events(visibleWith: visibility)
            .filter { owned.contains($0.calendarID) && $0.attendance != .declined }
            .compactMap { plannedAlarm(for: $0, lead: settings.leadInterval, now: now) }
            .sorted { ($0.event.calendar.rawValue, $0.event.event) < ($1.event.calendar.rawValue, $1.event.event) }
        var seen: Set<MeetingKey> = []
        let unique = candidates.filter { seen.insert(MeetingKey(url: $0.conferenceURL, start: $0.start)).inserted }
        return Array(unique.sorted { ($0.fireDate, $0.id.uuidString) < ($1.fireDate, $1.id.uuidString) }.prefix(maxScheduled))
    }

    public static func changes(scheduled: [UUID], planned: [PlannedMeetingAlarm]) -> MeetingAlarmChanges {
        let plannedIDs = Set(planned.map(\.id))
        let scheduledIDs = Set(scheduled)
        return MeetingAlarmChanges(
            cancel: scheduledIDs.subtracting(plannedIDs).sorted { $0.uuidString < $1.uuidString },
            schedule: planned.filter { !scheduledIDs.contains($0.id) }
        )
    }

    public static func alarmID(for event: CalendarEvent, start: Date, lead: TimeInterval) -> UUID {
        let key = [
            event.id.calendar.rawValue,
            event.id.event,
            String(Int64(start.timeIntervalSince1970)),
            String(Int64(lead)),
            event.title,
            event.conferenceURL?.absoluteString ?? "",
        ].joined(separator: "\u{1F}")
        return uuid(hashing: Array(key.utf8))
    }

    private struct MeetingKey: Hashable {
        let url: URL
        let start: Date
    }

    private static func plannedAlarm(for event: CalendarEvent, lead: TimeInterval, now: Date) -> PlannedMeetingAlarm? {
        guard case .timed(let start, _) = event.time, let url = event.conferenceURL else { return nil }
        let fireDate = start.addingTimeInterval(-lead)
        guard fireDate > now, start <= now.addingTimeInterval(horizon) else { return nil }
        return PlannedMeetingAlarm(
            id: alarmID(for: event, start: start, lead: lead),
            fireDate: fireDate,
            event: event.id,
            title: event.title,
            start: start,
            conferenceURL: url,
            color: event.color
        )
    }

    private static func uuid(hashing bytes: [UInt8]) -> UUID {
        var raw = fnv1a(bytes, basis: 0xcbf2_9ce4_8422_2325).bigEndianBytes + fnv1a(bytes, basis: 0x8422_2325_cbf2_9ce4).bigEndianBytes
        raw[6] = (raw[6] & 0x0F) | 0x80
        raw[8] = (raw[8] & 0x3F) | 0x80
        return UUID(uuid: (
            raw[0], raw[1], raw[2], raw[3], raw[4], raw[5], raw[6], raw[7],
            raw[8], raw[9], raw[10], raw[11], raw[12], raw[13], raw[14], raw[15]
        ))
    }

    private static func fnv1a(_ bytes: [UInt8], basis: UInt64) -> UInt64 {
        bytes.reduce(basis) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01B3 }
    }
}

extension UInt64 {
    fileprivate var bigEndianBytes: [UInt8] {
        (0..<8).map { UInt8(truncatingIfNeeded: self >> UInt64(56 - 8 * $0)) }
    }
}
