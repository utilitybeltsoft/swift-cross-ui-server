import Foundation
import ServerBackend
import SwiftCrossUI
import Testing

private func instant(_ value: String) throws -> Date {
    try Date(value + "Z", strategy: .iso8601)
}

private func dateAction(_ html: String) throws -> String {
    let attribute = try #require(html.range(of: "data-action=\""))
    return String(html[attribute.upperBound...].prefix { $0 != "\"" })
}

@MainActor
@Test func dateAndTimePickerRendersAndEnforcesMinuteBounds() throws {
    var selected = try instant("2026-06-03T14:15:30")
    let min = try instant("2026-06-01T09:00:00")
    let max = try instant("2026-06-05T17:00:00")
    let binding = Binding(get: { selected }, set: { selected = $0 })
    let view = ServerView(DatePicker("Meeting", selection: binding, in: min...max)
        .webControlLabel("Meeting time"))
    let html = view.render()
    #expect(html.contains(#"type="datetime-local""#))
    #expect(html.contains(#"required="""#))
    #expect(html.contains(#"aria-label="Meeting time""#))
    #expect(html.contains(#"aria-description="UTC""#))
    #expect(html.contains(#"<small aria-hidden="true">UTC</small>"#))
    #expect(html.contains(#"value="2026-06-03T14:15""#))
    #expect(html.contains(#"min="2026-06-01T09:00""#))
    #expect(html.contains(#"max="2026-06-05T17:00""#))
    let action = try dateAction(html)
    for invalid in ["", "2026-06-01T08:59", "2026-06-05T17:01", "2026-06-04", "2026-06-04T25:00",
        "2026-06-04T10:15:59", "2026-06-04T10:15Z"] {
        #expect(!view.dispatch(action, event: "change", value: invalid))
    }
    #expect(try selected == instant("2026-06-03T14:15:30"))
    #expect(view.dispatch(action, event: "change", value: "2026-06-04T10:15"))
    #expect(try selected == instant("2026-06-04T10:15:30"))
    #expect(view.dispatch(action, event: "change", value: "2026-06-05T17:00"))
    #expect(selected == max)
}

@MainActor
@Test func dateOnlyPickerKeepsTheTimeWithinTheSelectedDay() throws {
    var selected = try instant("2024-02-28T17:42:12").addingTimeInterval(0.123456)
    let initial = selected
    let min = try instant("2024-02-27T19:00:00")
    let max = try instant("2024-03-01T00:00:00")
    let binding = Binding(get: { selected }, set: { selected = $0 })
    let view = ServerView(DatePicker("Day", selection: binding, in: min...max, displayedComponents: .date))
    let html = view.render()
    #expect(html.contains(#"type="date""#))
    #expect(html.contains(#"required="""#))
    #expect(!html.contains("aria-description"))
    #expect(!html.contains("<small"))
    #expect(html.contains(#"min="2024-02-27""#))
    #expect(html.contains(#"max="2024-03-01""#))
    let action = try dateAction(html)
    #expect(!view.dispatch(action, event: "change", value: "2024-02-30"))
    #expect(!view.dispatch(action, event: "change", value: "2024-02-26"))
    #expect(view.dispatch(action, event: "change", value: "2024-02-29"))
    #expect(selected == initial.addingTimeInterval(86_400))
    #expect(view.dispatch(action, event: "change", value: "2024-03-01"))
    #expect(selected == max)
    #expect(view.dispatch(action, event: "change", value: "2024-02-27"))
    #expect(selected == min)
}

@MainActor
@Test func dateOnlyPickerCanSelectADayThatSkipsTheHiddenHour() throws {
    let zone = try #require(TimeZone(identifier: "America/New_York"))
    var selected = try instant("2026-03-07T07:30:00") // 02:30 local
    let binding = Binding(get: { selected }, set: { selected = $0 })
    let view = ServerView(DatePicker("Day", selection: binding, displayedComponents: .date)
        .environment(\.timeZone, zone))
    let action = try dateAction(view.render())
    #expect(view.dispatch(action, event: "change", value: "2026-03-08"))
    #expect(try selected == instant("2026-03-08T07:30:00")) // 03:30 after the gap
}

@MainActor
@Test func timeOnlyPickerKeepsTheDayAndUsesOnlyItsBounds() throws {
    var selected = try instant("2026-06-03T14:15:30")
    let min = try instant("2026-06-02T20:00:00")
    let max = try instant("2026-06-03T18:00:00")
    let binding = Binding(get: { selected }, set: { selected = $0 })
    let view = ServerView(DatePicker("Time", selection: binding, in: min...max, displayedComponents: .hourAndMinute))
    let html = view.render()
    #expect(html.contains(#"type="time""#))
    #expect(html.contains(#"aria-description="UTC""#))
    #expect(html.contains(">UTC</small>"))
    #expect(html.contains(#"value="14:15""#))
    #expect(!html.contains(" min="))
    #expect(html.contains(#"max="18:00""#))
    let action = try dateAction(html)
    #expect(!view.dispatch(action, event: "change", value: "18:01"))
    #expect(view.dispatch(action, event: "change", value: "09:37"))
    #expect(try selected == instant("2026-06-03T09:37:30"))
}

@MainActor
@Test func secondPrecisionPickerAcceptsNormalizedZeroSecondsInTheViewTimeZone() throws {
    var selected = try instant("2026-06-03T23:15:45")
    let binding = Binding(get: { selected }, set: { selected = $0 })
    let zone = try #require(TimeZone(secondsFromGMT: 7_200))
    let view = ServerView(DatePicker("Start", selection: binding, displayedComponents: [.date, .hourMinuteAndSecond])
        .environment(\.timeZone, zone))
    let html = view.render()
    #expect(html.contains(#"type="datetime-local""#))
    #expect(html.contains(#"step="1""#))
    #expect(html.contains(#"aria-description="UTC+02:00""#))
    #expect(html.contains(">UTC+02:00</small>"))
    #expect(html.contains(#"value="2026-06-04T01:15:45""#))
    #expect(!html.contains(" min="))
    #expect(!html.contains(" max="))
    let action = try dateAction(html)
    #expect(view.dispatch(action, event: "change", value: "2026-06-04T01:42:17"))
    #expect(try selected == instant("2026-06-03T23:42:17"))
    #expect(view.dispatch(action, event: "change", value: "2026-06-04T02:00"))
    #expect(try selected == instant("2026-06-04T00:00:00"))
}

@MainActor
@Test func pickerZoneTracksDaylightSavingOnTheSelectedDate() throws {
    var selected = try instant("2027-01-15T13:00:00")
    let binding = Binding(get: { selected }, set: { selected = $0 })
    let zone = try #require(TimeZone(identifier: "America/New_York"))
    let view = ServerView(DatePicker("Meeting", selection: binding).environment(\.timeZone, zone))
    let winter = view.render()
    #expect(winter.contains(#"value="2027-01-15T08:00""#))
    #expect(winter.contains("(UTC-05:00)</small>"))
    let action = try dateAction(winter)
    let summer = try #require(view.send(action, event: "change", value: "2027-07-15T08:00"))
    #expect(try selected == instant("2027-07-15T12:00:00"))
    #expect(summer.contains(#"value="2027-07-15T08:00""#))
    #expect(summer.contains("(UTC-04:00)</small>"))
    #expect(!summer.contains("UTC-05:00"))
}

@MainActor
@Test func disabledTimePickerShowsItsFractionalOffset() throws {
    let zone = try #require(TimeZone(secondsFromGMT: 19_800))
    let selected = try instant("2027-01-15T13:00:00")
    let binding = Binding(get: { selected }, set: { _ in Issue.record("Changed a disabled picker") })
    let view = ServerView(DatePicker("Time", selection: binding, displayedComponents: .hourAndMinute)
        .environment(\.timeZone, zone).disabled(true))
    let html = view.render()
    #expect(html.contains(#"value="18:30""#))
    #expect(html.contains(#"aria-description="UTC+05:30""#))
    #expect(html.contains(">UTC+05:30</small>"))
    #expect(html.contains(#"disabled="""#))
    #expect(!html.contains("data-action"))
}
