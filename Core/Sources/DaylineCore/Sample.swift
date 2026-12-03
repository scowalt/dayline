import Foundation

extension Snapshot {
    public static func sample(now: Date, calendar: Calendar) -> Snapshot {
        SampleBuilder(now: now, calendar: calendar).snapshot()
    }
}

private struct SampleBuilder {
    let now: Date
    let calendar: Calendar

    let work = CalendarInfo(
        id: CalendarID(rawValue: "alex@example.com"),
        title: "alex@example.com",
        color: RGBColor(hex: "#4285F4")!,
        isPrimary: true,
        isSelectedInGoogle: true,
        access: .owner
    )
    let personal = CalendarInfo(
        id: CalendarID(rawValue: "personal@group.calendar.google.com"),
        title: "Personal",
        color: RGBColor(hex: "#33B679")!,
        isPrimary: false,
        isSelectedInGoogle: true,
        access: .owner
    )
    let family = CalendarInfo(
        id: CalendarID(rawValue: "family@group.calendar.google.com"),
        title: "Family",
        color: RGBColor(hex: "#F4511E")!,
        isPrimary: false,
        isSelectedInGoogle: true,
        access: .writer
    )
    let holidays = CalendarInfo(
        id: CalendarID(rawValue: "en.usa#holiday@group.v.calendar.google.com"),
        title: "Holidays in United States",
        color: RGBColor(hex: "#0B8043")!,
        isPrimary: false,
        isSelectedInGoogle: false
    )

    var today: CivilDate { CivilDate(now, in: calendar) }

    func snapshot() -> Snapshot {
        let start = today.start(in: calendar)
        let end = today.adding(days: GoogleCalendarAPI.windowDays, in: calendar).start(in: calendar)
        let all = events()
        func eventsOf(_ calendars: [CalendarInfo]) -> [CalendarEvent] {
            let ids = Set(calendars.map(\.id))
            return all.filter { ids.contains($0.calendarID) }
        }
        let personalCalendars = [personal, family]
        let workCalendars = [work, holidays, family]
        return Snapshot(
            accounts: [
                AccountSnapshot(
                    account: Account(email: "alex.rivera@gmail.com", name: "Alex Rivera"),
                    calendars: personalCalendars,
                    events: eventsOf(personalCalendars)
                ),
                AccountSnapshot(
                    account: Account(email: work.id.rawValue, name: "Alex Rivera"),
                    calendars: workCalendars,
                    events: eventsOf(workCalendars)
                ),
            ],
            range: DateInterval(start: start, end: end),
            fetchedAt: now
        )
    }

    func events() -> [CalendarEvent] {
        let standupGuests = Attendee.sortedForDisplay([
            guest("alex@example.com", "Alex Rivera", .accepted, organizer: true, isSelf: true),
            guest("sam@example.com", "Sam Chen", .accepted),
            guest("jordan@example.com", "Jordan Patel", .accepted),
            guest("priya@example.com", "Priya Nair", .accepted),
            guest("devon@example.com", "Devon Brooks", .tentative, note: "Might be 2 min late"),
            guest("elena@example.com", "Elena Rossi", .needsAction),
            guest("marcus@example.com", "Marcus Wu", .declined, note: "Doctor appointment"),
            guest("tessa@example.com", "Tessa Kim", .accepted, optional: true),
        ])
        let designGuests = Attendee.sortedForDisplay([
            guest("sam@example.com", "Sam Chen", .accepted, organizer: true),
            guest("alex@example.com", "Alex Rivera", .accepted, isSelf: true),
            guest("jordan@example.com", "Jordan Patel", .tentative, note: "Reviewing mocks now"),
            guest("priya@example.com", "Priya Nair", .needsAction),
            guest("devon@example.com", "Devon Brooks", .declined, optional: true),
        ])
        let interviewGuests = Attendee.sortedForDisplay([
            guest("priya@example.com", "Priya Nair", .accepted, organizer: true),
            guest("alex@example.com", "Alex Rivera", .tentative, note: "Joining 5 min late", isSelf: true),
            guest("sam@example.com", "Sam Chen", .accepted),
            guest("elena@example.com", "Elena Rossi", .needsAction, optional: true),
        ])
        let planningGuests = Attendee.sortedForDisplay([
            guest("elena@example.com", "Elena Rossi", .accepted, organizer: true),
            guest("alex@example.com", "Alex Rivera", .needsAction, isSelf: true),
            guest("sam@example.com", "Sam Chen", .accepted),
            guest("jordan@example.com", "Jordan Patel", .accepted),
            guest("priya@example.com", "Priya Nair", .accepted, note: "Bringing hiring spreadsheet"),
            guest("marcus@example.com", "Marcus Wu", .accepted),
            guest("tessa@example.com", "Tessa Kim", .accepted, optional: true),
            guest("devon@example.com", "Devon Brooks", .tentative, note: "Have a conflict at 3pm"),
            guest("noah@example.com", "Noah Alvarez", .tentative),
            guest("hannah@example.com", "Hannah Lin", .needsAction),
            guest("omar@example.com", "Omar Hassan", .needsAction, optional: true),
            guest("claire@example.com", "Claire Bennett", .declined, note: "Out on PTO"),
        ])
        let vendorGuests = Attendee.sortedForDisplay([
            guest("rep@vendor.example", "Taylor Morgan", .accepted, organizer: true),
            guest("alex@example.com", "Alex Rivera", .declined, isSelf: true),
            guest("sam@example.com", "Sam Chen", .tentative),
        ])
        let oneOnOneGuests = Attendee.sortedForDisplay([
            guest("alex@example.com", "Alex Rivera", .accepted, organizer: true, isSelf: true),
            guest("jordan@example.com", "Jordan Patel", .accepted),
        ])
        let tokyoGuests = Attendee.sortedForDisplay([
            guest("kenji@example.jp", "Kenji Sato", .accepted, organizer: true),
            guest("alex@example.com", "Alex Rivera", .accepted, isSelf: true),
            guest("mika@example.jp", "Mika Tanaka", .accepted),
            guest("haruto@example.jp", "Haruto Suzuki", .tentative),
            guest("yui@example.jp", "Yui Takahashi", .needsAction),
            guest("sam@example.com", "Sam Chen", .declined, optional: true),
        ])
        let offsiteGuests = Attendee.sortedForDisplay(
            planningGuests.map { attendee in
                Attendee(
                    email: attendee.email,
                    name: attendee.name,
                    attendance: attendee.isSelf ? .accepted : attendee.attendance,
                    note: attendee.note,
                    isOrganizer: attendee.isSelf,
                    isOptional: attendee.isOptional,
                    isSelf: attendee.isSelf
                )
            } + [
                guest("leo@example.com", "Leo Park", .accepted),
                guest("zoe@example.com", "Zoe Adams", .accepted),
            ]
        )
        return [
            timed(work, "focus", "Focus time", day: 0, at: 8, 0, minutes: 90, attendance: .accepted),
            timed(work, "standup", "Team standup", day: 0, at: 9, 30, minutes: 15, meet: "abc-defg-hij", attendees: standupGuests, attendance: .accepted, series: "standup-series"),
            timed(work, "design", "Design review: onboarding", day: 0, at: 11, 0, minutes: 60, location: "Room 4B", meet: "kmn-opqr-stu", attendees: designGuests, attendance: .accepted),
            timed(work, "interview", "Interview loop sync", day: 0, at: 11, 30, minutes: 30, attendees: interviewGuests, attendance: .tentative, attendanceNote: "Joining 5 min late"),
            timed(personal, "lunch", "Lunch with Sam", day: 0, at: 12, 30, minutes: 60, location: "Tartine Manufactory"),
            timed(work, "planning", "Q1 planning", day: 0, at: 14, 0, minutes: 90, notes: "Bring the draft roadmap and the hiring plan.", meet: "vwx-yzab-cde", attendees: planningGuests, attendance: .needsAction),
            timed(work, "skip", "Vendor demo", day: 0, at: 16, 0, minutes: 30, attendees: vendorGuests, attendance: .declined),
            timed(family, "pickup", "Pick up Maya", day: 0, at: 17, 15, minutes: 30, location: "Lincoln Elementary"),
            timed(personal, "climb", "Climbing", day: 0, at: 19, 0, minutes: 120, location: "Mission Cliffs"),
            allDay(family, "trash", "Trash night", day: 0),
            timed(work, "standup-1", "Team standup", day: 1, at: 9, 30, minutes: 15, meet: "abc-defg-hij", attendees: standupGuests, attendance: .accepted, series: "standup-series"),
            timed(work, "oneonone", "1:1 with Jordan", day: 1, at: 10, 0, minutes: 30, meet: "fgh-ijkl-mno", attendees: oneOnOneGuests, attendance: .accepted),
            timed(personal, "dentist", "Dentist", day: 1, at: 15, 0, minutes: 45, location: "450 Sutter St"),
            timed(work, "late", "Sync with Tokyo team", day: 1, at: 22, 30, minutes: 60, meet: "pqr-stuv-wxy", attendees: tokyoGuests, attendance: .accepted),
            allDay(holidays, "holiday", "Company holiday", day: 3),
            timed(family, "dinner", "Family dinner", day: 3, at: 18, 30, minutes: 120, location: "Grandma's"),
            allDay(personal, "trip", "Trip to Portland", day: 5, through: 7),
            timed(personal, "flight", "Flight AS 1123 SFO → PDX", day: 5, at: 7, 10, minutes: 105, location: "SFO Terminal 2"),
            timed(work, "standup-8", "Team standup", day: 8, at: 9, 30, minutes: 15, meet: "abc-defg-hij", attendees: standupGuests, attendance: .accepted, series: "standup-series"),
            timed(work, "offsite", "Team offsite", day: 9, at: 9, 0, minutes: 480, location: "Presidio Officers' Club", attendees: offsiteGuests, attendance: .accepted),
        ]
    }

    func guest(
        _ email: String,
        _ name: String? = nil,
        _ attendance: Attendance,
        note: String? = nil,
        organizer: Bool = false,
        optional: Bool = false,
        isSelf: Bool = false
    ) -> Attendee {
        Attendee(
            email: email,
            name: name,
            attendance: attendance,
            note: note,
            isOrganizer: organizer,
            isOptional: optional,
            isSelf: isSelf
        )
    }

    func timed(
        _ owner: CalendarInfo,
        _ id: String,
        _ title: String,
        day: Int,
        at hour: Int,
        _ minute: Int,
        minutes: Int,
        location: String? = nil,
        notes: String? = nil,
        meet: String? = nil,
        attendees: [Attendee] = [],
        attendance: Attendance? = nil,
        attendanceNote: String? = nil,
        series: String? = nil
    ) -> CalendarEvent {
        let start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today.adding(days: day, in: calendar).start(in: calendar))!
        let isOrganizer = owner.canEditEvents && (attendees.first(where: \.isSelf)?.isOrganizer ?? (attendance == nil || attendance == .accepted))
        return CalendarEvent(
            id: EventID(calendar: owner.id, event: id),
            title: title,
            time: .timed(start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60))),
            location: location,
            notes: notes,
            conferenceURL: meet.flatMap { URL(string: "https://meet.google.com/\($0)") },
            webURL: URL(string: "https://calendar.google.com/calendar/event?eid=\(id)"),
            attendance: attendance,
            attendanceNote: attendanceNote,
            attendees: attendees,
            canReschedule: isOrganizer,
            occurrence: series.map { Occurrence(series: EventID(calendar: owner.id, event: $0), originalStart: .moment(start)) },
            isOrganizer: isOrganizer,
            canDelete: owner.canEditEvents,
            canRespond: owner.canEditEvents && attendance != nil
        )
    }

    func allDay(_ owner: CalendarInfo, _ id: String, _ title: String, day: Int, through last: Int? = nil) -> CalendarEvent {
        CalendarEvent(
            id: EventID(calendar: owner.id, event: id),
            title: title,
            time: .allDay(first: today.adding(days: day, in: calendar), last: today.adding(days: last ?? day, in: calendar)),
            webURL: URL(string: "https://calendar.google.com/calendar/event?eid=\(id)"),
            canDelete: owner.canEditEvents
        )
    }
}
