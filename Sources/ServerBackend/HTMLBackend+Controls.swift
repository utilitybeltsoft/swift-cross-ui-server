import Foundation
@_spi(Backends) import SwiftCrossUI

extension HTMLBackend {
    func createTextField() -> Widget { input("text") }
    func createSecureField() -> Widget { input("password") }
    func createTextEditor() -> Widget { Widget("textarea") }

    func naturalSize(ofTextField textField: Widget, environment: EnvironmentValues) -> SIMD2<Int> {
        SIMD2(180, 38)
    }

    func updateTextField(_ widget: Widget, placeholder: String, environment: EnvironmentValues,
        onChange: @escaping (String) -> Void, onSubmit: @escaping () -> Void
    ) {
        configureTextField(widget, placeholder: placeholder, environment: environment)
        configureTextInput(widget, limit: environment.webTextLimit ?? 4_096,
            enabled: environment.isEnabled, onChange: onChange)
        widget.events["submit"] = environment.isEnabled ? { [weak widget] value in
            guard let change = widget?.events["input"], change(value) else { return false }
            onSubmit()
            return true
        } : nil
    }

    private func configureTextInput(_ widget: Widget, limit: Int, enabled: Bool,
        onChange: @escaping (String) -> Void
    ) {
        widget.attributes["maxlength"] = String(limit)
        widget.events["input"] = enabled ? { value in
            guard value.utf16.count <= limit else { return false }
            onChange(value)
            return true
        } : nil
    }

    private func configureTextField(_ widget: Widget, placeholder: String, environment: EnvironmentValues) {
        widget.attributes["placeholder"] = placeholder
        updateControl(widget, environment: environment)
        if let appearance = environment.webTextFieldAppearance {
            widget.attributes["class"] = "styled-field"
            applyTypography(to: widget, environment: environment, family: appearance.fontFamily)
            applyAppearance(to: widget, environment: environment, fill: appearance.fill,
                border: appearance.border, width: appearance.borderWidth, radius: appearance.cornerRadius,
                horizontal: appearance.horizontalPadding, vertical: appearance.verticalPadding)
            widget.style["--placeholder"] = appearance.placeholder.resolve(in: environment).cssColor
            widget.style["--field-focus"] = appearance.focusRing.resolve(in: environment).cssColor
        }
    }

    func setContent(ofTextField widget: Widget, to content: String) { widget.attributes["value"] = content }
    func getContent(ofTextField widget: Widget) -> String { widget.attributes["value"] ?? "" }

    func updateSecureField(_ widget: Widget, placeholder: String, environment: EnvironmentValues,
        onChange: @escaping (String) -> Void, onSubmit: @escaping () -> Void
    ) {
        configureTextField(widget, placeholder: placeholder, environment: environment)
        let mode = environment.webSecureFieldMode ?? (environment.onSubmit == nil ? .lengthOnly : .submit)
        widget.attributes["autocomplete"] = mode == .submit ? "current-password" : "off"
        widget.attributes["maxlength"] = mode == .lengthOnly ? "256" : nil
        widget.events.removeAll()
        guard environment.isEnabled else { return }
        switch mode {
            case .submit:
                // A distinct event prevents a queued password reaching a text
                // field that later occupies the same position in the view.
                widget.events[BrowserEvent.passwordSubmit] = { value in
                    guard value.utf8.count <= 1024 else { return false }
                    onChange(value)
                    defer { onChange("") }
                    onSubmit()
                    return true
                }
            case .lengthOnly:
                let update: (String) -> Bool = { value in
                    guard let count = Int(value), (0...256).contains(count), String(count) == value
                    else { return false }
                    onChange(String(repeating: "•", count: count))
                    return true
                }
                widget.events["input"] = update
                widget.events["submit"] = { value in
                    guard update(value) else { return false }
                    onSubmit()
                    return true
                }
        }
    }

    func setContent(ofSecureField widget: Widget, to content: String) {}
    func getContent(ofSecureField widget: Widget) -> String { "" }

    func updateTextEditor(_ widget: Widget, environment: EnvironmentValues, onChange: @escaping (String) -> Void) {
        updateControl(widget, environment: environment)
        configureTextInput(widget, limit: environment.webTextLimit ?? 10_000,
            enabled: environment.isEnabled, onChange: onChange)
    }

    func setContent(ofTextEditor widget: Widget, to content: String) { widget.text = content }
    func getContent(ofTextEditor widget: Widget) -> String { widget.text }

    func createCheckbox() -> Widget { input("checkbox") }

    func updateCheckbox(_ widget: Widget, environment: EnvironmentValues, onChange: @escaping (Bool) -> Void) {
        updateControl(widget, environment: environment)
        widget.events["change"] = environment.isEnabled ? { value in
            guard let checked = Bool(value) else { return false }
            onChange(checked)
            return true
        } : nil
    }

    func setState(ofCheckbox widget: Widget, to state: Bool) { widget.setFlag("checked", state) }

    func createSwitch() -> Widget {
        let widget = createCheckbox()
        widget.attributes["role"] = "switch"
        return widget
    }

    func updateSwitch(_ widget: Widget, environment: EnvironmentValues, onChange: @escaping (Bool) -> Void) {
        updateCheckbox(widget, environment: environment, onChange: onChange)
    }

    func setState(ofSwitch widget: Widget, to state: Bool) { setState(ofCheckbox: widget, to: state) }

    func createToggle() -> Widget { Widget("button") }

    func updateToggle(_ widget: Widget, label: String, environment: EnvironmentValues,
        onChange: @escaping (Bool) -> Void
    ) {
        updateControl(widget, environment: environment)
        widget.text = label
        widget.click = environment.isEnabled ? { [weak widget] in
            onChange(widget?.attributes["aria-pressed"] != "true")
        } : nil
    }

    func setState(ofToggle widget: Widget, to state: Bool) { widget.attributes["aria-pressed"] = String(state) }

    func createSlider() -> Widget { input("range") }

    func updateSlider(_ widget: Widget, minimum: Double, maximum: Double, decimalPlaces: Int,
        environment: EnvironmentValues, onChange: @escaping (Double) -> Void
    ) {
        updateControl(widget, environment: environment)
        widget.attributes["min"] = String(minimum)
        widget.attributes["max"] = String(maximum)
        widget.attributes["step"] = decimalPlaces > 0
            ? "0." + String(repeating: "0", count: decimalPlaces - 1) + "1" : "1"
        widget.events["input"] = environment.isEnabled ? { value in
            guard let number = Double(value), (minimum...maximum).contains(number) else { return false }
            onChange(number)
            return true
        } : nil
    }

    func setValue(ofSlider widget: Widget, to value: Double) { widget.attributes["value"] = String(value) }

    var supportedPickerStyles: [BackendPickerStyle] { [.menu] }
    func createPicker(style: BackendPickerStyle) -> Widget { Widget("select") }

    func updatePicker(_ widget: Widget, options: [String], environment: EnvironmentValues,
        onChange: @escaping (Int?) -> Void
    ) {
        updateControl(widget, environment: environment)
        let placeholder = Widget("option")
        placeholder.attributes = ["value": "", "disabled": "", "hidden": ""]
        placeholder.text = "No selection"
        widget.children = [placeholder] + options.enumerated().map { index, option in
            let child = Widget("option")
            child.attributes["value"] = String(index)
            child.text = option
            return child
        }
        widget.events["change"] = environment.isEnabled ? { value in
            guard let index = Int(value), options.indices.contains(index) else { return false }
            onChange(index)
            return true
        } : nil
    }

    func setSelectedOption(ofPicker widget: Widget, to selectedOption: Int?) {
        let selectedValue = selectedOption.map(String.init) ?? ""
        for option in widget.children {
            option.setFlag("selected", option.attributes["value"] == selectedValue)
        }
    }

    func createProgressBar() -> Widget { Widget("progress") }

    func updateProgressBar(_ widget: Widget, progressFraction: Double?, environment: EnvironmentValues) {
        widget.attributes["aria-label"] = environment.webControlLabel
        widget.attributes["value"] = progressFraction.map { String($0) }
    }

    func createProgressSpinner() -> Widget {
        let widget = createProgressBar()
        widget.attributes["aria-label"] = "Loading"
        return widget
    }

    func naturalSize(of widget: Widget) -> SIMD2<Int> {
        switch widget.tag {
            case "textarea": SIMD2(240, 88)
            case "select": SIMD2(122, 36)
            case "progress": SIMD2(120, 20)
            default:
                switch widget.attributes["type"] {
                    case "checkbox": SIMD2(24, 24)
                    case "color": SIMD2(44, 34)
                    case "range": SIMD2(140, 30)
                    default: SIMD2(180, 38)
                }
        }
    }

    func input(_ type: String) -> Widget {
        let widget = Widget("input")
        widget.attributes["type"] = type
        return widget
    }

    func updateControl(_ widget: Widget, environment: EnvironmentValues) {
        widget.attributes["aria-label"] = environment.webControlLabel
        widget.attributes["data-browser-focus"] = environment.browserFocusRequest.map { String($0) }
        widget.setFlag("disabled", !environment.isEnabled)
    }
}

extension HTMLBackend: BackendFeatures.ColorPickers, BackendFeatures.DatePickers {
    func createColorPicker() -> Widget { input("color") }

    func updateColorPicker(_ widget: Widget, supportsOpacity: Bool, environment: EnvironmentValues,
        onChange: @escaping (Color.Resolved) -> Void
    ) {
        updateControl(widget, environment: environment)
        widget.events["input"] = environment.isEnabled ? { [weak widget] value in
            let opacity = widget?.attributes["data-opacity"].flatMap(Float.init) ?? 1
            guard let color = Color.Resolved(htmlColor: value, opacity: opacity) else { return false }
            onChange(color)
            return true
        } : nil
    }

    func setValue(ofColorPicker widget: Widget, to color: Color.Resolved) {
        widget.attributes["value"] = color.htmlColor
        widget.attributes["data-opacity"] = String(color.opacity)
    }

    nonisolated var supportedDatePickerStyles: [DatePickerStyle] { [.automatic, .compact] }
    func createDatePicker() -> Widget {
        let picker = Widget("div", children: [input("date")])
        picker.attributes["class"] = "date-picker"
        return picker
    }

    func updateDatePicker(_ picker: Widget, environment: EnvironmentValues, date: Date,
        range: ClosedRange<Date>, components: DatePickerComponents, onChange: @escaping (Date) -> Void
    ) {
        let widget = picker.children[0]
        updateControl(widget, environment: environment)
        let hasTime = components.contains(.hourAndMinute)
        let hasDate = components.contains(.date) || !hasTime
        if hasTime {
            let zone = Widget("small")
            zone.text = timeZoneLabel(for: date, environment: environment)
            zone.attributes["aria-hidden"] = "true"
            widget.attributes["aria-description"] = zone.text
            picker.children = [widget, zone]
        } else {
            widget.attributes["aria-description"] = nil
            picker.children = [widget]
        }
        #if os(iOS) || os(visionOS)
        let hasSeconds = false
        #else
        let hasSeconds = components.contains(.hourMinuteAndSecond)
        #endif
        let timeFormat = hasSeconds ? "HH:mm:ss" : "HH:mm"
        let (type, format) = if !hasTime {
            ("date", "yyyy-MM-dd")
        } else if hasDate {
            ("datetime-local", "yyyy-MM-dd'T'" + timeFormat)
        } else {
            ("time", timeFormat)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = environment.timeZone
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        // A daylight-saving gap can skip the hidden time on a valid day.
        // The round trip below still requires every visible field to match.
        formatter.isLenient = !hasTime

        // Fill unedited components from the selection. Keep fractional seconds
        // outside DateFormatter so it cannot round across a second or day.
        func wholeSecond(_ instant: Date) -> Date {
            Date(timeIntervalSinceReferenceDate: instant.timeIntervalSinceReferenceDate.rounded(.down))
        }
        let base = wholeSecond(date)
        formatter.defaultDate = base
        let fraction = date.timeIntervalSince(base)

        func fieldValue(_ endpoint: Date) -> String? {
            // A time input cannot represent a restriction on a different day.
            guard hasDate || calendar.isDate(endpoint, inSameDayAs: date) else { return nil }
            return formatter.string(from: wholeSecond(endpoint))
        }

        widget.attributes["type"] = type
        widget.attributes["value"] = formatter.string(from: base)
        widget.attributes["min"] = range.lowerBound == .distantPast ? nil : fieldValue(range.lowerBound)
        widget.attributes["max"] = range.upperBound == .distantFuture ? nil : fieldValue(range.upperBound)
        widget.attributes["step"] = hasSeconds ? "1" : nil
        // SwiftCrossUI's selection is a Binding<Date> and cannot be empty.
        widget.setFlag("required", true)
        widget.events["change"] = environment.isEnabled ? { value in
            // Browsers can omit zero seconds even with step="1".
            let text = hasSeconds && value.filter({ $0 == ":" }).count == 1 ? value + ":00" : value
            guard let parsed = formatter.date(from: text), formatter.string(from: parsed) == text else {
                return false
            }
            let proposed = parsed.addingTimeInterval(fraction)
            let result = min(max(proposed, range.lowerBound), range.upperBound)
            // At a partial day or minute, only hidden fields may be adjusted.
            guard fieldValue(result) == text else { return false }
            onChange(result)
            return true
        } : nil
    }

    private func timeZoneLabel(for date: Date, environment: EnvironmentValues) -> String {
        let zone = environment.timeZone
        // Use the offset on the selected date, including daylight saving.
        let seconds = zone.secondsFromGMT(for: date)
        let minutes = abs(seconds) / 60
        var offset = "UTC"
        if seconds != 0 {
            offset += seconds < 0 ? "-" : "+"
            offset += String(format: "%02d:%02d", minutes / 60, minutes % 60)
        }
        guard zone.identifier.contains("/"), !zone.identifier.hasPrefix("Etc/") else { return offset }
        let name = zone.localizedName(for: .generic, locale: environment.locale) ?? zone.identifier
        return "\(name) (\(offset))"
    }
}
