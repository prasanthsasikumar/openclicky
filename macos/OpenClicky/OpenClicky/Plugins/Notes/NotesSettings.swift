//
//  NotesSettings.swift
//  OpenClicky
//
//  The Notes plugin's rows in Settings.
//

import SwiftUI

extension SettingsCatalog {
    func notesSettingsItems() -> [SettingsItem] {
        [pluginItem(IslandPluginRegistry.notesID, keywords: ["notepad", "scratch", "jot", "text", "记事", "便签", "笔记", "草稿"])].compactMap { $0 }
    }
}
