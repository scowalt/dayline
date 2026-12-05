import DaylineCore
import DaylineKit
import SwiftUI

struct EventDetailView: View {
    let model: AppModel
    let id: EventID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let snapshot = model.snapshot, let event = model.event(id) {
                EventDetails(event: event, calendarInfo: snapshot.calendar(event.calendarID), color: snapshot.color(of: event)) {
                    model.hideEvents(titled: event.title)
                    dismiss()
                } delete: { scope, notifyGuests in
                    dismiss()
                    Task { await model.delete(event, scope: scope, notifyGuests: notifyGuests) }
                } respond: { response, note, scope in
                    Task { await model.respond(event, with: response, note: note, scope: scope) }
                }
            } else {
                ContentUnavailableView(
                    "Event Not Found",
                    systemImage: "calendar.badge.exclamationmark",
                    description: Text("It may have moved or been deleted in Google Calendar.")
                )
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct EventDetails: View {
    let event: CalendarEvent
    let calendarInfo: CalendarInfo?
    let color: Color
    let hideTitle: () -> Void
    let delete: (DeletionScope, Bool) -> Void
    let respond: (EventResponse, String?, ResponseScope) -> Void
    @Environment(\.calendar) private var calendar
    @Environment(\.openURL) private var openURL
    @State private var isChoosingScope = false
    @State private var cancellationScope: DeletionScope?
    @State private var pendingResponse: EventResponse?
    @State private var isEditingNote = false
    @State private var showsAllGuests = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(event.title)
                        .font(.title2.bold())
                        .strikethrough(event.attendance == .declined)
                        .textSelection(.enabled)
                    if let calendarInfo {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(color)
                                .frame(width: 10, height: 10)
                                .accessibilityHidden(true)
                            Text(calendarInfo.title)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Calendar: \(calendarInfo.title)")
                    }
                }
                .padding(.vertical, 4)
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(when.date)
                        Text(when.time)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "calendar")
                }
                .accessibilityElement(children: .combine)
                LabeledContent("Availability", value: event.availability == .free ? "Free" : "Busy")
            }
            if let url = event.conferenceURL {
                Section {
                    Button {
                        openURL(url)
                    } label: {
                        Label(Self.joinTitle(for: url), systemImage: "video.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } footer: {
                    Text(Self.displayAddress(of: url))
                        .frame(maxWidth: .infinity)
                }
            }
            if let location = event.location, !location.isEmpty {
                Section {
                    Button {
                        openURL(Self.mapsURL(for: location))
                    } label: {
                        Label(location, systemImage: "mappin.and.ellipse")
                    }
                    .accessibilityHint("Opens in Maps")
                }
            }
            if event.canRespond || event.attendance != nil {
                Section {
                    if event.canRespond {
                        HStack(spacing: 8) {
                            ForEach(EventResponse.allCases, id: \.self) { choice in
                                let isSelected = event.attendance == choice.attendance
                                Button {
                                    chooseResponse(choice)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: choice.attendance.symbolName)
                                            .accessibilityHidden(true)
                                        Text(choice.shortLabel)
                                    }
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isSelected ? choice.attendance.tint.opacity(0.18) : Color(.tertiarySystemFill))
                                    )
                                    .foregroundStyle(isSelected ? choice.attendance.tint : .primary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                        Button {
                            isEditingNote = true
                        } label: {
                            HStack(spacing: 8) {
                                Text("Note")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(event.attendanceNote ?? "Add note…")
                                    .foregroundStyle(event.attendanceNote == nil ? .tertiary : .secondary)
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                        }
                    } else if let attendance = event.attendance {
                        LabeledContent("Your response") {
                            HStack(spacing: 6) {
                                Image(systemName: attendance.symbolName)
                                    .accessibilityHidden(true)
                                Text(attendance.label)
                            }
                            .foregroundStyle(attendance.tint)
                        }
                        if let note = event.attendanceNote {
                            LabeledContent("Note", value: note)
                        }
                    }
                }
            }
            if !event.attendees.isEmpty {
                Section {
                    ForEach(displayedGuests) { attendee in
                        AttendeeRow(attendee: attendee)
                    }
                    if event.attendees.count > 6 {
                        Button {
                            showsAllGuests.toggle()
                        } label: {
                            Text(showsAllGuests ? "Show fewer" : "Show all \(event.attendees.count) guests")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                } header: {
                    Text(Self.guestsHeader(for: event.attendees))
                        .textCase(nil)
                }
            }
            if let notes = event.notes, !notes.isEmpty {
                Section("Notes") {
                    Text(notes)
                        .textSelection(.enabled)
                }
            }
        }
        .listStyle(.insetGrouped)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    if let webURL = event.webURL {
                        Link(destination: webURL) {
                            Label("Open in Google Calendar", systemImage: "arrow.up.forward.app")
                        }
                    }
                    Button(action: hideTitle) {
                        Label("Hide Events Titled “\(event.title)”", systemImage: "eye.slash")
                        Text("Show them again in Settings.")
                    }
                    if !event.deletionScopes.isEmpty {
                        Section {
                            Button("Delete Event", systemImage: "trash", role: .destructive) {
                                isChoosingScope = true
                            }
                        }
                    }
                }
                .confirmationDialog("Delete “\(event.title)”?", isPresented: $isChoosingScope, titleVisibility: .visible) {
                    ForEach(event.deletionScopes, id: \.self) { scope in
                        Button(event.occurrence == nil ? "Delete Event" : scope.title, role: .destructive) {
                            choose(scope)
                        }
                    }
                } message: {
                    Text(event.occurrence == nil ? "It's also removed from Google Calendar." : "This is a repeating event.")
                }
                .confirmationDialog(
                    "Send cancellation to guests?",
                    isPresented: Binding(get: { cancellationScope != nil }, set: { if !$0 { cancellationScope = nil } }),
                    titleVisibility: .visible,
                    presenting: cancellationScope
                ) { scope in
                    Button("Send") { delete(scope, true) }
                    Button("Don't Send") { delete(scope, false) }
                    Button("Cancel", role: .cancel) {}
                } message: { _ in
                    Text("“\(event.title)” is cancelled for everyone invited.")
                }
                .confirmationDialog(
                    "Respond to “\(event.title)”?",
                    isPresented: Binding(get: { pendingResponse != nil }, set: { if !$0 { pendingResponse = nil } }),
                    titleVisibility: .visible,
                    presenting: pendingResponse
                ) { choice in
                    ForEach(event.responseScopes, id: \.self) { scope in
                        Button(scope.title) {
                            respond(choice, event.attendanceNote, scope)
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { _ in
                    Text("This is a repeating event.")
                }
            }
        }
        .sheet(isPresented: $isEditingNote) {
            ResponseNoteSheet(
                title: event.title,
                initialResponse: event.attendance.flatMap(EventResponse.init(attendance:)) ?? .accepted,
                initialNote: event.attendanceNote ?? "",
                scopes: event.responseScopes
            ) { response, note, scope in
                respond(response, note, scope)
            }
            .presentationDetents([.medium])
        }
    }

    private func chooseResponse(_ choice: EventResponse) {
        if event.responseScopes.count > 1 {
            pendingResponse = choice
        } else {
            respond(choice, event.attendanceNote, .thisEvent)
        }
    }

    private func choose(_ scope: DeletionScope) {
        if event.isOrganizer, event.attendeeCount > 1 {
            cancellationScope = scope
        } else {
            delete(scope, false)
        }
    }

    private var when: (date: String, time: String) {
        let days = event.time.days(in: calendar)
        let first = days.lowerBound.start(in: calendar)
        let last = days.upperBound.start(in: calendar)
        let dateRange = days.lowerBound == days.upperBound
            ? first.formatted(.dateTime.weekday(.wide).month(.wide).day())
            : "\(first.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) – \(last.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
        switch event.time {
        case .allDay:
            let count = (calendar.dateComponents([.day], from: first, to: last).day ?? 0) + 1
            return (dateRange, count > 1 ? "All day · \(count) days" : "All day")
        case .timed(let start, let end):
            guard end > start else { return (dateRange, start.timeText) }
            let length = Duration.seconds(end.timeIntervalSince(start))
                .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated))
            return (dateRange, "\(start.timeText) – \(end.timeText) · \(length)")
        }
    }

    private var displayedGuests: [Attendee] {
        if event.attendees.count > 6, !showsAllGuests {
            return Array(event.attendees.prefix(5))
        }
        return event.attendees
    }

    private static func guestsHeader(for attendees: [Attendee]) -> String {
        var yes = 0
        var maybe = 0
        var awaiting = 0
        var no = 0
        for attendee in attendees {
            switch attendee.attendance {
            case .accepted: yes += 1
            case .tentative: maybe += 1
            case .needsAction: awaiting += 1
            case .declined: no += 1
            }
        }
        var parts: [String] = []
        if yes > 0 { parts.append("\(yes) yes") }
        if maybe > 0 { parts.append("\(maybe) maybe") }
        if awaiting > 0 { parts.append("\(awaiting) awaiting") }
        if no > 0 { parts.append("\(no) no") }
        let base = "Guests (\(attendees.count))"
        return parts.isEmpty ? base : "\(base) · \(parts.joined(separator: ", "))"
    }

    private static func joinTitle(for url: URL) -> String {
        url.host() == "meet.google.com" ? "Join Google Meet" : "Join Video Call"
    }

    private static func displayAddress(of url: URL) -> String {
        (url.host() ?? "") + url.path()
    }

    private static func mapsURL(for location: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "maps.apple.com"
        components.path = "/"
        components.queryItems = [URLQueryItem(name: "q", value: location)]
        return components.url!
    }
}

extension DeletionScope {
    fileprivate var title: String {
        switch self {
        case .thisEvent: "This Event"
        case .thisAndFollowing: "This and Following Events"
        case .allEvents: "All Events"
        }
    }
}

extension ResponseScope {
    fileprivate var title: String {
        switch self {
        case .thisEvent: "This Event"
        case .allEvents: "All Events"
        }
    }
}

extension EventResponse {
    fileprivate var shortLabel: String {
        switch self {
        case .accepted: "Yes"
        case .tentative: "Maybe"
        case .declined: "No"
        }
    }
}

private struct ResponseNoteSheet: View {
    let title: String
    let scopes: [ResponseScope]
    let send: (EventResponse, String?, ResponseScope) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var response: EventResponse
    @State private var note: String
    @State private var scope: ResponseScope = .thisEvent

    init(
        title: String,
        initialResponse: EventResponse,
        initialNote: String,
        scopes: [ResponseScope],
        send: @escaping (EventResponse, String?, ResponseScope) -> Void
    ) {
        self.title = title
        self.scopes = scopes
        self.send = send
        _response = State(initialValue: initialResponse)
        _note = State(initialValue: initialNote)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Response", selection: $response) {
                        ForEach(EventResponse.allCases, id: \.self) { choice in
                            Text(choice.shortLabel).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section("Note") {
                    TextField("Add a note (optional)", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                }
                if scopes.count > 1 {
                    Section {
                        Picker("Apply to", selection: $scope) {
                            ForEach(scopes, id: \.self) { option in
                                Text(option.title).tag(option)
                            }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        send(response, note, scope)
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct AttendeeRow: View {
    let attendee: Attendee

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: attendee.attendance.symbolName)
                .font(.subheadline)
                .foregroundStyle(attendee.attendance.tint)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(attendee.displayName)
                        .font(.body)
                        .foregroundStyle(attendee.attendance == .declined ? .secondary : .primary)
                        .lineLimit(1)
                    if let roles = roleSummary {
                        Text(roles)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
                if let note = attendee.note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var roleTags: [String] {
        var tags: [String] = []
        if attendee.isSelf { tags.append("You") }
        if attendee.isOrganizer { tags.append("Organizer") }
        if attendee.isOptional { tags.append("Optional") }
        return tags
    }

    private var roleSummary: String? {
        roleTags.isEmpty ? nil : roleTags.joined(separator: " · ")
    }

    private var accessibilitySummary: String {
        var parts = [attendee.displayName]
        if !roleTags.isEmpty {
            parts.append(roleTags.joined(separator: ", "))
        }
        parts.append(attendee.attendance.guestStatusLabel)
        if let note = attendee.note {
            parts.append(note)
        }
        return parts.joined(separator: ", ")
    }
}

extension Attendance {
    fileprivate var tint: Color {
        switch self {
        case .accepted: .green
        case .tentative: .orange
        case .declined: .red
        case .needsAction: .secondary
        }
    }

    fileprivate var guestStatusLabel: String {
        switch self {
        case .accepted: "Going"
        case .tentative: "Maybe"
        case .declined: "Declined"
        case .needsAction: "Awaiting reply"
        }
    }
}
