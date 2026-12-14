import DaylineCore
import Foundation
import Testing

struct MeetingAlarmTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)
    let minute: TimeInterval = 60
    let meet = URL(string: "https://meet.google.com/abc-defg-hij")!
    let mine = CalendarInfo(id: CalendarID(rawValue: "me@example.com"), title: "Me", color: RGBColor(red: 0, green: 0, blue: 1), isPrimary: true, isSelectedInGoogle: true, access: .owner)
    let colleague = CalendarInfo(id: CalendarID(rawValue: "colleague@example.com"), title: "Colleague", color: RGBColor(red: 1, green: 0, blue: 0), isPrimary: false, isSelectedInGoogle: true, access: .reader)
    var on: MeetingAlarmSettings { MeetingAlarmSettings(isOn: true, lead: 60) }

    func event(
        _ id: String,
        on calendar: CalendarInfo? = nil,
        title: String = "Standup",
        in minutes: Double = 10,
        time: EventTime? = nil,
        url: URL? = URL(string: "https://meet.google.com/abc-defg-hij"),
        attendance: Attendance? = .accepted
    ) -> CalendarEvent {
        let start = now.addingTimeInterval(minutes * minute)
        return CalendarEvent(
            id: EventID(calendar: (calendar ?? mine).id, event: id),
            title: title,
            time: time ?? .timed(start: start, end: start.addingTimeInterval(30 * minute)),
            conferenceURL: url,
            color: RGBColor(red: 0, green: 1, blue: 0),
            attendance: attendance
        )
    }

    func snapshot(_ events: [CalendarEvent], calendars: [CalendarInfo]? = nil) -> Snapshot {
        Snapshot(
            accounts: [AccountSnapshot(account: Account(email: "me@example.com"), calendars: calendars ?? [mine, colleague], events: events)],
            range: DateInterval(start: now, duration: 90 * 24 * 3600),
            fetchedAt: now
        )
    }

    func plan(_ events: [CalendarEvent], settings: MeetingAlarmSettings? = nil, visibility: CalendarVisibility = CalendarVisibility()) -> [PlannedMeetingAlarm] {
        MeetingAlarmPlanner.plan(snapshot: snapshot(events), visibility: visibility, settings: settings ?? on, now: now)
    }

    @Test func settingsDefaultToOffWithOneMinuteLeadAndDecodeFromPartialJSON() throws {
        #expect(MeetingAlarmSettings() == MeetingAlarmSettings(isOn: false, lead: 60))
        #expect(MeetingAlarmSettings.leadChoices == [15, 30, 45, 60, 90, 120, 180, 300, 600])
        #expect(try JSONDecoder().decode(MeetingAlarmSettings.self, from: Data("{}".utf8)) == MeetingAlarmSettings())
        #expect(try JSONDecoder().decode(MeetingAlarmSettings.self, from: Data(#"{"isOn":true}"#.utf8)) == MeetingAlarmSettings(isOn: true, lead: 60))
    }

    @Test func aMeetingRingsAtStartMinusLead() throws {
        let planned = try #require(plan([event("a", in: 10)]).first)
        #expect(planned.fireDate == now.addingTimeInterval(9 * minute))
        #expect(planned.start == now.addingTimeInterval(10 * minute))
        #expect(planned.title == "Standup")
        #expect(planned.conferenceURL == meet)
        #expect(planned.event == EventID(calendar: mine.id, event: "a"))
        #expect(planned.color == RGBColor(red: 0, green: 1, blue: 0))

        let thirtySeconds = plan([event("a", in: 10)], settings: MeetingAlarmSettings(isOn: true, lead: 30))
        #expect(thirtySeconds.map(\.fireDate) == [now.addingTimeInterval(10 * minute - 30)])
    }

    @Test func settingsOffPlansNothingAndKeepsTheLead() {
        #expect(plan([event("a")], settings: MeetingAlarmSettings(isOn: false, lead: 300)).isEmpty)
        var settings = MeetingAlarmSettings(isOn: true, lead: 300)
        settings.isOn = false
        #expect(settings.lead == 300)
    }

    @Test func eventsWithoutAMeetingLinkAreSkipped() {
        #expect(plan([event("a", url: nil)]).isEmpty)
    }

    @Test func allDayEventsAreSkipped() {
        let day = CivilDate(year: 2026, month: 9, day: 21)
        #expect(plan([event("a", time: .allDay(first: day, last: day))]).isEmpty)
    }

    @Test func declinedEventsAreSkippedButUnansweredAndOwnEventsRing() {
        let planned = plan([
            event("declined", attendance: .declined),
            event("tentative", in: 20, attendance: .tentative),
            event("needs", in: 30, attendance: .needsAction),
            event("own", in: 40, attendance: nil),
        ])
        #expect(planned.map(\.event.event) == ["tentative", "needs", "own"])
    }

    @Test func onlyCalendarsTheUserOwnsRing() {
        let planned = plan([event("mine"), event("theirs", on: colleague)])
        #expect(planned.map(\.event.event) == ["mine"])
    }

    @Test func hiddenCalendarsAndHiddenTitlesAreSkipped() {
        let hiddenCalendar = CalendarVisibility(overrides: [mine.id: false])
        #expect(plan([event("a")], visibility: hiddenCalendar).isEmpty)
        let hiddenTitle = CalendarVisibility(hiddenTitles: ["standup"])
        #expect(plan([event("a"), event("b", title: "Review")], visibility: hiddenTitle).map(\.title) == ["Review"])
    }

    @Test func alarmsAreOnlyPlannedForTheFutureWithinSevenDays() {
        let planned = plan([
            event("fires-exactly-now", in: 1),
            event("lead-passed", in: 0.5),
            event("started", in: -5),
            event("in-window", in: 7 * 24 * 60),
            event("too-far", in: 7 * 24 * 60 + 1),
        ])
        #expect(planned.map(\.event.event) == ["in-window"])
    }

    @Test func aMeetingOnTwoCalendarsRingsOnce() {
        let other = CalendarInfo(id: CalendarID(rawValue: "other@example.com"), title: "Other", color: RGBColor(red: 0, green: 0, blue: 0), isPrimary: false, isSelectedInGoogle: true, access: .owner)
        let events = [event("copy-2", on: other), event("copy-1"), event("later", in: 60)]
        let first = MeetingAlarmPlanner.plan(snapshot: snapshot(events, calendars: [mine, other]), visibility: CalendarVisibility(), settings: on, now: now)
        let reversed = MeetingAlarmPlanner.plan(snapshot: snapshot(events.reversed(), calendars: [other, mine]), visibility: CalendarVisibility(), settings: on, now: now)
        #expect(first.map(\.event.event) == ["copy-1", "later"])
        #expect(reversed == first)
    }

    @Test func differentMeetingsAtTheSameTimeBothRing() {
        let planned = plan([event("a"), event("b", url: URL(string: "https://meet.google.com/zzz-zzzz-zzz"))])
        #expect(planned.count == 2)
    }

    @Test func alarmsAreSortedByFireDateAndCapped() {
        let events = (0..<30).map { event("e\($0)", in: Double(60 - $0) + 1) }
        let planned = plan(events)
        #expect(planned.count == MeetingAlarmPlanner.maxScheduled)
        #expect(planned.map(\.fireDate) == planned.map(\.fireDate).sorted())
        #expect(planned.first?.event.event == "e29")
        #expect(planned.last?.event.event == "e10")
    }

    @Test func alarmIDIsStableAndChangesWithStartLeadTitleOrEvent() {
        let base = event("a", in: 10)
        let id = MeetingAlarmPlanner.alarmID(for: base, start: now.addingTimeInterval(10 * minute), lead: 60)
        #expect(id == MeetingAlarmPlanner.alarmID(for: base, start: now.addingTimeInterval(10 * minute), lead: 60))
        #expect(id != MeetingAlarmPlanner.alarmID(for: base, start: now.addingTimeInterval(11 * minute), lead: 60))
        #expect(id != MeetingAlarmPlanner.alarmID(for: base, start: now.addingTimeInterval(10 * minute), lead: 30))
        #expect(id != MeetingAlarmPlanner.alarmID(for: event("b", in: 10), start: now.addingTimeInterval(10 * minute), lead: 60))
        #expect(id != MeetingAlarmPlanner.alarmID(for: event("a", title: "Renamed", in: 10), start: now.addingTimeInterval(10 * minute), lead: 60))
        #expect(id.uuidString.count == 36)
    }

    @Test func plannedIDsFollowTheEventsStartAndTheLead() throws {
        let original = try #require(plan([event("a", in: 10)]).first)
        #expect(try #require(plan([event("a", in: 10)]).first).id == original.id)
        #expect(try #require(plan([event("a", in: 11)]).first).id != original.id)
        #expect(try #require(plan([event("a", in: 10)], settings: MeetingAlarmSettings(isOn: true, lead: 30)).first).id != original.id)
    }

    @Test func changesCancelUnplannedAndScheduleMissingAlarms() {
        let planned = plan([event("keep", in: 10), event("new", in: 20)])
        let keep = planned[0]
        let stale = UUID()
        let changes = MeetingAlarmPlanner.changes(scheduled: [keep.id, stale], planned: planned)
        #expect(changes.cancel == [stale])
        #expect(changes.schedule == [planned[1]])
    }

    @Test func changesAreEmptyWhenScheduledMatchesPlannedAndCancelEverythingWhenNothingIsPlanned() {
        let planned = plan([event("a"), event("b", in: 20)])
        #expect(MeetingAlarmPlanner.changes(scheduled: planned.map(\.id), planned: planned).isEmpty)
        let ids = [UUID(), UUID(), UUID()]
        let teardown = MeetingAlarmPlanner.changes(scheduled: ids, planned: [])
        #expect(Set(teardown.cancel) == Set(ids))
        #expect(teardown.schedule.isEmpty)
    }
}
