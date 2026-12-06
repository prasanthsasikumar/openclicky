//
//  WeatherSettings.swift
//  OpenClicky
//
//  The Weather plugin's rows in Settings: the switch, the unit, and where the weather is for.
//

import SwiftUI

extension SettingsCatalog {
    func weatherSettingsItems() -> [SettingsItem] {
        [
            SettingsItem(
                id: "weather.enabled",
                title: L.t("Weather"), detail: L.t("Today's weather on the island, from Open-Meteo."),
                keywords: ["weather", "temperature", "forecast", "widget", "tile", "天气", "温度", "预报", "小组件"],
                view: AnyView(WeatherEnabledRow())),
            SettingsItem(
                id: "weather.unit",
                title: L.t("Temperature"), detail: L.t("Clicking the tile switches it too."),
                keywords: ["weather", "unit", "celsius", "fahrenheit", "degrees", "天气", "单位", "摄氏度", "华氏度"],
                view: AnyView(WeatherUnitRow())),
            // The place field lives in the same item as the location switch so it can appear the
            // moment the switch goes off; a separate item would only show after the window redraws.
            SettingsItem(
                id: "weather.location",
                title: L.t("Use my location"), detail: L.t("Or type the place you want the weather for."),
                keywords: ["weather", "location", "city", "place", "town", "where", "天气", "位置", "城市", "地点"],
                view: AnyView(WeatherLocationRows())),
        ]
    }
}

private struct WeatherEnabledRow: View {
    @AppStorage(WeatherSettingsKeys.enabled) private var isEnabled = false
    @AppStorage(WeatherSettingsKeys.useLocation) private var useLocation = true

    var body: some View {
        SettingsRow(title: L.t("Weather"), detail: L.t("Today's weather on the island, from Open-Meteo."), icon: SettingsFeatureTile(symbol: "cloud.sun.fill", tint: Color(red: 0.0, green: 0.478, blue: 1.0))) {
            SettingsSwitch(isOn: Binding(get: { isEnabled }, set: { newValue in
                isEnabled = newValue
                // Turning it on is the person's action, so this is the moment to ask for the location.
                if newValue && useLocation { WeatherStore.shared.requestLocationPermission() }
            }))
            .accessibilityLabel(L.t("Weather"))
        }
    }
}

private struct WeatherUnitRow: View {
    @AppStorage(WeatherSettingsKeys.unit) private var unit: WeatherUnit = .defaultForCurrentLocale

    var body: some View {
        SettingsRow(title: L.t("Temperature"), detail: L.t("Clicking the tile switches it too.")) {
            Picker("", selection: $unit) {
                Text(WeatherUnit.fahrenheit.title).tag(WeatherUnit.fahrenheit)
                Text(WeatherUnit.celsius.title).tag(WeatherUnit.celsius)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .tint(SettingsLook.accent)
            .pointerCursor()
            .accessibilityLabel(L.t("Temperature unit"))
        }
    }
}

private struct WeatherLocationRows: View {
    @AppStorage(WeatherSettingsKeys.useLocation) private var useLocation = true
    @AppStorage(WeatherSettingsKeys.place) private var storedPlace = ""
    @AppStorage(WeatherSettingsKeys.enabled) private var isEnabled = false
    /// What is being typed; saved on Return or when the field loses focus, so the store does not
    /// look up every half-typed name.
    @State private var placeDraft = ""
    @FocusState private var isPlaceFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow(title: L.t("Use my location"), detail: L.t("Or type the place you want the weather for.")) {
                SettingsSwitch(isOn: Binding(get: { useLocation }, set: { newValue in
                    useLocation = newValue
                    if newValue && isEnabled { WeatherStore.shared.requestLocationPermission() }
                }))
                .accessibilityLabel(L.t("Use my location"))
            }
            if !useLocation {
                Divider()
                SettingsRow(title: L.t("Place"), detail: L.t("A city or town, like Lisbon or Austin.")) {
                    TextField(L.t("City"), text: $placeDraft, prompt: Text(L.t("City")))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 180)
                        .focused($isPlaceFieldFocused)
                        .onSubmit(savePlace)
                        .accessibilityLabel(L.t("Place"))
                }
            }
        }
        .onAppear { placeDraft = storedPlace }
        .onChange(of: isPlaceFieldFocused) { _, isFocused in
            if !isFocused { savePlace() }
        }
        .onDisappear(perform: savePlace)
    }

    private func savePlace() {
        let trimmed = placeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != storedPlace { storedPlace = trimmed }
    }
}
