import AlarmKit
import DaylineCore
import DaylineKit
import SwiftUI

nonisolated struct MeetingAlarmMetadata: AlarmMetadata {
    var conferenceURL: URL
}

nonisolated enum MeetingAlarmScheduler {
    static var isDenied: Bool {
        AlarmManager.shared.authorizationState == .denied
    }

    static func authorize() async -> Bool {
        do {
            return try await AlarmManager.shared.requestAuthorization() == .authorized
        } catch {
            log("authorization failed: \(error)")
            return false
        }
    }

    static func apply(_ planned: [PlannedMeetingAlarm]) async {
        let manager = AlarmManager.shared
        let scheduled = ((try? manager.alarms) ?? []).filter { $0.state == .scheduled }.map(\.id)
        let changes = MeetingAlarmPlanner.changes(scheduled: scheduled, planned: planned)
        guard !changes.isEmpty else { return }
        for id in changes.cancel {
            try? manager.cancel(id: id)
        }
        guard manager.authorizationState == .authorized else {
            log("not scheduled: alarms are not allowed for Dayline")
            return
        }
        var scheduledCount = 0
        for alarm in changes.schedule {
            do {
                _ = try await manager.schedule(id: alarm.id, configuration: configuration(for: alarm))
                scheduledCount += 1
            } catch AlarmManager.AlarmError.maximumLimitReached {
                log("alarm limit reached after scheduling \(scheduledCount) of \(changes.schedule.count)")
                return
            } catch {
                log("scheduling an alarm failed: \(error.localizedDescription)")
            }
        }
        log("scheduled \(scheduledCount), cancelled \(changes.cancel.count)")
    }

    private static func configuration(for alarm: PlannedMeetingAlarm) -> AlarmManager.AlarmConfiguration<MeetingAlarmMetadata> {
        let title: LocalizedStringResource = "\(alarm.title) · \(alarm.start.formatted(date: .omitted, time: .shortened))"
        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert(title: title)),
            metadata: MeetingAlarmMetadata(conferenceURL: alarm.conferenceURL),
            tintColor: alarm.color.map(Color.init) ?? .accentColor
        )
        return .alarm(schedule: .fixed(alarm.fireDate), attributes: attributes, sound: .default)
    }

    private static func alert(title: LocalizedStringResource) -> AlarmPresentation.Alert {
        if #available(iOS 26.1, *) {
            return AlarmPresentation.Alert(title: title)
        }
        return AlarmPresentation.Alert(title: title, stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle"))
    }

    private static func log(_ message: String) {
        SyncLog.shared?.append(SyncLogEntry(at: .now, source: "app", account: nil, message: "meeting alarms: \(message)"), as: .app)
    }
}
