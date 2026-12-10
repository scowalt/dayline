import DaylineCore
import Foundation
import Testing

struct ModelTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    @Test func civilDateCrossesMonthAndDaylightSavingBoundaries() {
        let date = CivilDate(year: 2026, month: 10, day: 31)
        #expect(date.adding(days: 1, in: calendar) == CivilDate(year: 2026, month: 11, day: 1))
        #expect(date.adding(days: 2, in: calendar) == CivilDate(year: 2026, month: 11, day: 2))
        #expect(CivilDate(year: 2026, month: 11, day: 1) < CivilDate(year: 2026, month: 11, day: 2))
    }

    @Test func hexColorsParseWithOrWithoutHash() {
        #expect(RGBColor(hex: "#ff0000") == RGBColor(red: 1, green: 0, blue: 0))
        #expect(RGBColor(hex: "00ff00") == RGBColor(red: 0, green: 1, blue: 0))
        #expect(RGBColor(hex: "#fff") == nil)
    }

    @Test func visibilityOverridesGoogleSelection() {
        let shown = CalendarInfo(id: CalendarID(rawValue: "a"), title: "A", color: RGBColor(red: 0, green: 0, blue: 0), isPrimary: true, isSelectedInGoogle: true)
        let hidden = CalendarInfo(id: CalendarID(rawValue: "b"), title: "B", color: RGBColor(red: 0, green: 0, blue: 0), isPrimary: false, isSelectedInGoogle: false)
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let events = [shown, hidden].map {
            CalendarEvent(id: EventID(calendar: $0.id, event: "e"), title: $0.title, time: .timed(start: now, end: now))
        }
        let snapshot = Snapshot(
            accounts: [AccountSnapshot(account: Account(email: "a@b.c"), calendars: [shown, hidden], events: events)],
            range: DateInterval(start: now, duration: 0),
            fetchedAt: now
        )

        #expect(snapshot.events(visibleWith: CalendarVisibility()).map(\.title) == ["A"])
        #expect(snapshot.events(visibleWith: CalendarVisibility(overrides: [hidden.id: true, shown.id: false])).map(\.title) == ["B"])
    }

    @Test func hiddenTitlesRemoveMatchingEventsIgnoringCaseAndSpacing() {
        let work = CalendarInfo(id: CalendarID(rawValue: "a"), title: "Work", color: RGBColor(red: 0, green: 0, blue: 0), isPrimary: true, isSelectedInGoogle: true)
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let events = ["Personal event", "PERSONAL EVENT ", "Personal event with Sam", "Standup"].enumerated().map { index, title in
            CalendarEvent(id: EventID(calendar: work.id, event: "\(index)"), title: title, time: .timed(start: now, end: now))
        }
        let snapshot = Snapshot(
            accounts: [AccountSnapshot(account: Account(email: "a@b.c"), calendars: [work], events: events)],
            range: DateInterval(start: now, duration: 0),
            fetchedAt: now
        )

        var visibility = CalendarVisibility()
        visibility.hide(title: "  personal Event")
        #expect(visibility.hiddenTitles == ["personal Event"])
        #expect(snapshot.events(visibleWith: visibility).map(\.title) == ["Personal event with Sam", "Standup"])

        visibility.show(title: "Personal event")
        #expect(visibility.hiddenTitles.isEmpty)
        #expect(snapshot.events(visibleWith: visibility).count == 4)
    }

    @Test func hidingATitleTwiceOrBlankKeepsOneEntry() {
        var visibility = CalendarVisibility()
        visibility.hide(title: "Personal event")
        visibility.hide(title: "personal event")
        visibility.hide(title: "   ")
        #expect(visibility.hiddenTitles == ["Personal event"])
    }

    @Test func visibilitySavedBeforeHiddenTitlesStillDecodes() throws {
        let saved = Data(#"{"overrides":["a",false]}"#.utf8)
        let visibility = try JSONDecoder().decode(CalendarVisibility.self, from: saved)
        #expect(visibility == CalendarVisibility(overrides: [CalendarID(rawValue: "a"): false]))

        var hiding = visibility
        hiding.hide(title: "Personal event")
        let roundTripped = try JSONDecoder().decode(CalendarVisibility.self, from: JSONEncoder().encode(hiding))
        #expect(roundTripped == hiding)
    }

    @Test func attendeesSortByOrganizerStatusRequiredNameAndEmail() {
        let input = [
            Attendee(email: "declined@example.com", name: "Aaron", attendance: .declined),
            Attendee(email: "optional-accepted@example.com", name: "Alice", attendance: .accepted, isOptional: true),
            Attendee(email: "tie-b@example.com", name: "Sam Chen", attendance: .accepted),
            Attendee(email: "tie-a@example.com", name: "Sam Chen", attendance: .accepted),
            Attendee(email: "awaiting@example.com", name: "Maya", attendance: .needsAction),
            Attendee(email: "tentative@example.com", name: "Ben", attendance: .tentative),
            Attendee(email: "organizer@example.com", name: "Zoe", attendance: .declined, isOrganizer: true, isOptional: true),
            Attendee(email: "required-accepted@example.com", name: "chris@example.com", attendance: .accepted),
        ]

        let sorted = Attendee.sortedForDisplay(input)
        #expect(sorted.map(\.email) == [
            "organizer@example.com",
            "required-accepted@example.com",
            "tie-a@example.com",
            "tie-b@example.com",
            "optional-accepted@example.com",
            "tentative@example.com",
            "awaiting@example.com",
            "declined@example.com",
        ])
    }

    @Test func legacyCalendarEventWithoutAvailabilityDecodesAsBusy() throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let event = CalendarEvent(
            id: EventID(calendar: CalendarID(rawValue: "work"), event: "legacy-avail"),
            title: "Legacy sync",
            time: .timed(start: now, end: now.addingTimeInterval(1800))
        )
        let encoded = try JSONEncoder().encode(event)
        var json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        json.removeValue(forKey: "availability")
        let stripped = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(CalendarEvent.self, from: stripped)
        #expect(decoded.availability == .busy)
    }

    @Test func legacyCalendarEventWithoutAttendeesDecodesCleanly() throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let event = CalendarEvent(
            id: EventID(calendar: CalendarID(rawValue: "work"), event: "legacy"),
            title: "Legacy sync",
            time: .timed(start: now, end: now.addingTimeInterval(1800)),
            attendance: .accepted,
            canReschedule: false,
            isOrganizer: false,
            canDelete: true,
            canRespond: true
        )
        let encoded = try JSONEncoder().encode(event)
        var raw = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        raw.removeValue(forKey: "attendees")
        raw["attendeeCount"] = 4
        let legacyData = try JSONSerialization.data(withJSONObject: raw)

        let decoded = try JSONDecoder().decode(CalendarEvent.self, from: legacyData)
        #expect(decoded == event)
        #expect(decoded.attendees.isEmpty)
        #expect(decoded.attendeeCount == 0)
    }

    @Test func respondingUpdatesSelfAttendeeAttendanceNoteAndOrder() throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let work = CalendarInfo(id: CalendarID(rawValue: "work"), title: "Work", color: RGBColor(red: 0, green: 0, blue: 0), isPrimary: true, isSelectedInGoogle: true, access: .owner)
        let eventID = EventID(calendar: work.id, event: "planning")
        let organizer = Attendee(email: "elena@example.com", name: "Elena", attendance: .accepted, isOrganizer: true)
        let peer = Attendee(email: "sam@example.com", name: "Sam", attendance: .tentative, note: "Maybe late")
        let me = Attendee(email: "alex@example.com", name: "Alex", attendance: .needsAction, isSelf: true)
        let event = CalendarEvent(
            id: eventID,
            title: "Q1 planning",
            time: .timed(start: now, end: now.addingTimeInterval(3600)),
            attendance: .needsAction,
            attendees: Attendee.sortedForDisplay([organizer, peer, me]),
            canRespond: true
        )
        let snapshot = Snapshot(
            accounts: [AccountSnapshot(account: Account(email: "alex@example.com"), calendars: [work], events: [event])],
            range: DateInterval(start: now, duration: 3600),
            fetchedAt: now
        )

        let accepted = snapshot.responding(.event(eventID), with: .accepted, note: "  Will bring slides  ")
        let updated = try #require(accepted.events.first)
        #expect(updated.attendance == .accepted)
        #expect(updated.attendanceNote == "Will bring slides")
        #expect(updated.attendees == [
            organizer,
            Attendee(email: "alex@example.com", name: "Alex", attendance: .accepted, note: "Will bring slides", isSelf: true),
            peer,
        ])

        let declined = accepted.responding(.event(eventID), with: .declined, note: "   ")
        let cleared = try #require(declined.events.first)
        #expect(cleared.attendance == .declined)
        #expect(cleared.attendanceNote == nil)
        #expect(cleared.attendees == [
            organizer,
            peer,
            Attendee(email: "alex@example.com", name: "Alex", attendance: .declined, note: nil, isSelf: true),
        ])
    }
}

struct MultiAccountSnapshotTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)
    let first = Account(email: "first@example.com")
    let second = Account(email: "second@example.com")
    let third = Account(email: "third@example.com")

    func calendar(_ id: String, title: String? = nil, access: CalendarAccess = .reader, selected: Bool = true) -> CalendarInfo {
        CalendarInfo(id: CalendarID(rawValue: id), title: title ?? id, color: RGBColor(red: 0, green: 0, blue: 0), isPrimary: false, isSelectedInGoogle: selected, access: access)
    }

    func event(_ calendar: CalendarInfo, _ id: String, title: String) -> CalendarEvent {
        CalendarEvent(id: EventID(calendar: calendar.id, event: id), title: title, time: .timed(start: now, end: now))
    }

    func snapshot(_ accounts: [AccountSnapshot]) -> Snapshot {
        Snapshot(accounts: accounts, range: DateInterval(start: now, duration: 60), fetchedAt: now)
    }

    var sharedSnapshot: Snapshot {
        let own = calendar("own")
        let shared = calendar("shared", title: "from first")
        let sharedCopy = calendar("shared", title: "from second")
        let other = calendar("other")
        return snapshot([
            AccountSnapshot(
                account: first,
                calendars: [own, shared],
                events: [event(own, "1", title: "own"), event(shared, "2", title: "shared by first")]
            ),
            AccountSnapshot(
                account: second,
                calendars: [sharedCopy, other],
                events: [event(sharedCopy, "2", title: "shared by second"), event(other, "3", title: "other")]
            ),
        ])
    }

    @Test func aCalendarSharedWithEqualAccessComesFromTheFirstAccount() {
        let merged = sharedSnapshot

        #expect(merged.calendars.map(\.id.rawValue) == ["own", "shared", "other"])
        #expect(merged.calendar(CalendarID(rawValue: "shared"))?.title == "from first")
        #expect(merged.events.map(\.title) == ["own", "shared by first", "other"])
    }

    @Test func aSharedCalendarComesFromTheAccountWithTheMostAccessToIt() {
        let personal = "me@gmail.com"
        let merged = snapshot([
            AccountSnapshot(
                account: first,
                calendars: [calendar("work", access: .owner), calendar(personal, access: .freeBusyReader, selected: false)],
                events: [event(calendar("work"), "1", title: "standup")]
            ),
            AccountSnapshot(
                account: Account(email: personal),
                calendars: [calendar(personal, access: .owner)],
                events: [event(calendar(personal), "2", title: "dentist")]
            ),
        ])

        #expect(merged.calendars(of: first.id).map(\.id.rawValue) == ["work"])
        #expect(merged.calendars(of: personal).map(\.id.rawValue) == [personal])
        #expect(merged.account(owning: CalendarID(rawValue: personal))?.email == personal)
        #expect(merged.events(visibleWith: CalendarVisibility()).map(\.title) == ["standup", "dentist"])
    }

    @Test func anAccountDoesNotListACalendarAnotherAccountOwns() {
        let merged = sharedSnapshot

        #expect(merged.calendars(of: first.id).map(\.id.rawValue) == ["own", "shared"])
        #expect(merged.calendars(of: second.id).map(\.id.rawValue) == ["other"])
        #expect(merged.calendars(of: third.id).isEmpty)
    }

    @Test func removingTheOwnerHandsTheSharedCalendarToTheNextAccount() {
        let remaining = sharedSnapshot.removing(first.id)

        #expect(remaining.accounts.map(\.account) == [second])
        #expect(remaining.calendar(CalendarID(rawValue: "shared"))?.title == "from second")
        #expect(remaining.events.map(\.title) == ["shared by second", "other"])
        #expect(remaining.fetchedAt == sharedSnapshot.fetchedAt)
    }

    @Test func aRescheduledEventMovesInEveryAccountThatListsIt() {
        let shared = EventID(calendar: CalendarID(rawValue: "shared"), event: "2")
        let later = EventTime.timed(start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200))
        let moved = sharedSnapshot.rescheduling(shared, to: later)

        #expect(moved.accounts.flatMap(\.events).filter { $0.id == shared }.map(\.time) == [later, later])
        #expect(moved.accounts.flatMap(\.events).filter { $0.id != shared } == sharedSnapshot.accounts.flatMap(\.events).filter { $0.id != shared })
    }

    @Test func eachDeletionScopeRemovesItsOccurrencesFromEveryAccount() {
        let work = calendar("work")
        let series = EventID(calendar: work.id, event: "standup")
        let days = (0..<4).map { now.addingTimeInterval(Double($0) * 86_400) }
        let standups = days.enumerated().map { index, day in
            CalendarEvent(
                id: EventID(calendar: work.id, event: "standup_\(index)"),
                title: "standup \(index)",
                time: .timed(start: day.addingTimeInterval(index == 2 ? -7200 : 0), end: day),
                occurrence: Occurrence(series: series, originalStart: .moment(day))
            )
        }
        let lunch = event(work, "lunch", title: "lunch")
        let both = snapshot([
            AccountSnapshot(account: first, calendars: [work], events: standups + [lunch]),
            AccountSnapshot(account: second, calendars: [work], events: standups),
        ])
        func remaining(after scope: DeletionScope, of event: CalendarEvent) -> [[String]] {
            both.deleting(event.deletion(scope)).accounts.map { $0.events.map(\.title) }
        }

        #expect(remaining(after: .thisEvent, of: standups[1]) == [["standup 0", "standup 2", "standup 3", "lunch"], ["standup 0", "standup 2", "standup 3"]])
        #expect(remaining(after: .thisAndFollowing, of: standups[2]) == [["standup 0", "standup 1", "lunch"], ["standup 0", "standup 1"]])
        #expect(remaining(after: .allEvents, of: standups[3]) == [["lunch"], []])
        #expect(remaining(after: .allEvents, of: lunch) == [["standup 0", "standup 1", "standup 2", "standup 3"], ["standup 0", "standup 1", "standup 2", "standup 3"]])
    }

    @Test func anEventIsChangedThroughTheAccountThatOwnsItsCalendar() {
        #expect(sharedSnapshot.account(owning: CalendarID(rawValue: "shared")) == first)
        #expect(sharedSnapshot.account(owning: CalendarID(rawValue: "other")) == second)
        #expect(sharedSnapshot.removing(first.id).account(owning: CalendarID(rawValue: "shared")) == second)
        #expect(sharedSnapshot.account(owning: CalendarID(rawValue: "missing")) == nil)
    }

    @Test func visibilityAppliesAcrossAccounts() {
        let hidden = CalendarVisibility(overrides: [CalendarID(rawValue: "shared"): false])

        #expect(sharedSnapshot.events(visibleWith: hidden).map(\.title) == ["own", "other"])
    }

    @Test func theSampleSharesTheFamilyCalendarAcrossTwoAccounts() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let sample = Snapshot.sample(now: now, calendar: calendar)
        let family = CalendarID(rawValue: "family@group.calendar.google.com")

        #expect(sample.accounts.count == 2)
        #expect(sample.accounts.filter { $0.calendars.contains { $0.id == family } }.count == 2)
        #expect(sample.calendars.filter { $0.id == family }.count == 1)
        #expect(Set(sample.events.map(\.id)).count == sample.events.count)
    }

    @Test func onlyAccountsRangeAndFetchTimeAreEncoded() throws {
        let data = try JSONEncoder().encode(sharedSnapshot)
        let keys = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys

        #expect(Set(keys) == ["accounts", "range", "fetchedAt"])
        #expect(try JSONDecoder().decode(Snapshot.self, from: data) == sharedSnapshot)
    }
}
