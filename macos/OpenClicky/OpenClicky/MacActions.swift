//
//  MacActions.swift
//  OpenClicky
//
//  The fast lane: the local actions OpenClicky performs itself instead of handing them to the
//  Codex agent. Opening an app or making a folder is one round-trip on the Realtime session
//  (about two seconds) rather than two Codex model turns (about twelve).
//
//  Every action takes typed arguments — never a path, never a command. A voice model mishears; the
//  worst a mishearing can do here is create a wrongly *named* folder in a location the user asked
//  for. Anything outside this set still goes to `send_to_agent`, which has the sandbox, the routing
//  instructions, and the approval gate in front of it.
//
//  This file is the pure core: locations, validation, and the sentence said for each outcome.
//  `MacActionRunner` performs them.
//

import Foundation
import AppKit

/// The folders the fast lane will touch. A closed set, so no spoken phrase can widen it.
enum MacActionLocation: String, CaseIterable {
    case desktop
    case downloads
    case documents
    case workspace
    case home

    /// Parses the model's argument. Unknown values return nil so the caller can say so out loud
    /// rather than writing somewhere the user did not ask for.
    static func named(_ raw: String) -> MacActionLocation? {
        MacActionLocation(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    func directoryURL(homeDirectory: URL, workspaceDirectory: URL) -> URL {
        switch self {
        case .desktop: return homeDirectory.appendingPathComponent("Desktop")
        case .downloads: return homeDirectory.appendingPathComponent("Downloads")
        case .documents: return homeDirectory.appendingPathComponent("Documents")
        case .workspace: return workspaceDirectory
        case .home: return homeDirectory
        }
    }

    /// How the assistant refers to the folder when it speaks.
    var spokenName: String {
        switch self {
        case .desktop: return "your Desktop"
        case .downloads: return "your Downloads folder"
        case .documents: return "your Documents folder"
        case .workspace: return "your OpenClicky folder"
        case .home: return "your home folder"
        }
    }
}

/// What happened, and the single sentence the assistant says about it. The Realtime model speaks
/// this string back verbatim, so it is product copy: no jargon, no paths read out character by
/// character, no apologies.
enum MacActionOutcome: Equatable {
    case openedApp(String)
    case appNotFound(String)
    case createdFolder(name: String, location: MacActionLocation)
    case folderAlreadyExists(name: String, location: MacActionLocation)
    case revealed(name: String, location: MacActionLocation)
    case nothingToReveal(name: String, location: MacActionLocation)
    case openedURL(String)
    case volumeSet(Int)
    case mediaControlled(String)
    case playerControlled(String)
    case searched(query: String, site: WebSearchSite)
    case invalidQuery
    case minimizedWindows(count: Int, keptApp: String?)
    case restoredWindows(count: Int, app: String?)
    case windowAppNotRunning(String)
    case unreadMail([UnreadMail])
    case openedGmailInbox
    case mailUnavailable(MailScriptError)
    case draftedEmail(app: EmailApp, to: String, bodyLength: Int)
    case invalidRecipient
    case mailDraftFailed(MailScriptError)
    case playingTrack(name: String, artist: String)
    case openedSpotifySearch(query: String)
    case spotifyStarting
    case spotifyNotInstalled
    case playFailed
    case invalidName
    case invalidAppName
    case unknownLocation(String)
    case invalidURL
    case permissionDenied(MacActionLocation)
    case scrolled(ScrollDirection, ScrollAmount)
    case nothingToScroll
    case stoppedScrolling
    case wasNotScrolling
    case nothingInFront
    case needsAccessibility
    case openedFolder(name: String?, location: MacActionLocation)
    case foundFiles(query: String, files: [URL])
    case noFilesFound(query: String)
    case searchedPage(text: String)
    case noFindBar
    case switchedTab(title: String)
    case noBrowserOpen
    case browserTabDone(BrowserTabCommand)
    case noSuchTab
    case browserNotAllowed
    /// `type_text` typed this many characters into the field in front. The text itself is not
    /// kept: it may be private, and the outcome goes to the log.
    case typedText(characters: Int)
    case typingRefused(TaskTypingRefusal)
    case invalidText
    case pressedKey(String)
    /// Return where it could send or confirm something: asked about, not pressed.
    case keyNeedsConfirmation(String)
    case invalidKey
    case arrangedWindows(count: Int)
    case windowDone(WindowCommand)
    case noWindowToArrange
    case openedSideBySide(count: Int, kind: SideBySideKind, query: String)
    case noResults(query: String)
    case playingVideo(query: String)
    case openedFolderNamed(String)
    case noFolderNamed(String)
    case createdFolderIn(name: String, folder: String)
    case noFinderFolder
    case failed(String)

    /// True when the action did what was asked (the tour counts it as a task handed over).
    var didSomething: Bool {
        switch self {
        case .openedApp, .createdFolder, .folderAlreadyExists, .revealed, .openedURL, .volumeSet, .mediaControlled, .playerControlled, .searched, .minimizedWindows, .restoredWindows, .unreadMail, .openedGmailInbox, .draftedEmail, .playingTrack, .openedSpotifySearch, .scrolled, .stoppedScrolling, .openedFolder, .foundFiles, .searchedPage, .switchedTab, .browserTabDone, .typedText, .pressedKey,
             .arrangedWindows, .windowDone, .openedSideBySide, .playingVideo, .openedFolderNamed, .createdFolderIn: return true
        default: return false
        }
    }

    /// What the Realtime model is told in the tool's output. The same as the sentence unless an
    /// outcome has more to say to the model than to the person (a list to read out, a screenshot
    /// to look at).
    var toolOutput: String {
        switch self {
        case .searched(let query, _):
            return "The results for \(query) are on screen in the latest screenshot. If they asked for a fact (the weather, a score, a price), say that fact from the page; otherwise say what the first few results are. One sentence."
        case .unreadMail(let unread):
            guard !unread.isEmpty else { return spokenSentence }
            let lines = unread.map { "\($0.sender) — \($0.subject)" }.joined(separator: "\n")
            return "Unread in Mail:\n\(lines)\nRead out sender and subject briefly, in this order, at most five. Never invent what the emails say."
        case .openedGmailInbox:
            return "Gmail's inbox is open and attached as the latest screenshot. Unread rows are in bold. Read out sender and subject of the unread ones briefly, newest first, at most five, then stop."
        case .mailUnavailable:
            return spokenSentence + " Mail is on screen in the latest screenshot; read the unread rows if you can see them."
        case .draftedEmail:
            return spokenSentence + " It is a draft, open in front of them; you never send it on your own."
        case .windowAppNotRunning:
            return spokenSentence + " Call open_app if they want it opened."
        case .scrolled(_, .continuous):
            return spokenSentence + " It keeps going on its own. Say so in a few words; when they say stop (or 'that's enough', 'hold on'), call stop_scrolling."
        case .scrolled:
            return spokenSentence + " The latest screenshot shows the page now. If it looks the same as the one before, say the page didn't move (it may already be at the top or bottom, or a pop-up may be in the way) instead of saying it scrolled. Otherwise say only a word or two."
        case .failed("nothing is playing"):
            return "Nothing is playing in Spotify or Music, so nothing was paused. If they meant a video on a web page, call click on that video now (it pauses or plays the way a mouse click does); otherwise tell them nothing is playing."
        case .foundFiles(let query, let files):
            let lines = files.map { "\($0.lastPathComponent) — in \($0.deletingLastPathComponent().lastPathComponent)" }.joined(separator: "\n")
            return "Files whose names match \(query), best first (the first is selected in Finder, which is in the latest screenshot):\n\(lines)\nSay how many and name the first one or two briefly; never read folder paths character by character."
        case .searchedPage(let text):
            return "Searched the page for \(text) with the app's find bar; the first match is highlighted and the find bar shows how many there are. Say so in a few words."
        case .noFindBar:
            return spokenSentence + " Do not try again; if they want, point at the text in the screenshot instead."
        case .switchedTab(let title):
            return "Switched to the tab \(title). It is the latest screenshot; say in a few words what is on it."
        case .noSuchTab:
            return spokenSentence + " Name the open tabs you can see in the screenshot, briefly, so they can pick one."
        case .typedText:
            return "Typed it into the field in front; Return was not pressed. The latest screenshot shows the screen now. If the text is not in the field, say so instead of saying it was typed (the field may not have had the cursor: click it and type again). To submit a search or an address, call press_key with return."
        case .typingRefused(.notATextField):
            return spokenSentence + " Call click on the field first, then type_text again."
        case .typingRefused:
            return spokenSentence + " Do not try another way; tell them in a few words."
        case .pressedKey(let key):
            return "Pressed \(key). The latest screenshot shows the screen now. If it looks the same as before, say nothing happened instead of saying it worked."
        case .keyNeedsConfirmation(let key):
            return "Not pressed: \(key) here could send, post or confirm something. Ask them in a few words whether to go ahead (\"Shall I send it?\"). Only when they then say yes, call press_key with \(key) again; if they say anything else, leave it."
        case .invalidKey:
            return spokenSentence + " The keys are return, tab, escape, delete, up, down, left, right, pageup, pagedown, shift+tab, and cmd with l, t, n, f, a, c, v, z or r."
        default:
            return spokenSentence
        }
    }

    /// What goes in app.log. The same as the sentence unless it would carry something private
    /// (an email body or recipient).
    var logDescription: String {
        switch self {
        case .unreadMail(let unread):
            return "check_email: \(unread.count) unread in Mail"
        case .draftedEmail(let app, let recipient, let bodyLength):
            return "draft_email: \(app.rawValue), \(bodyLength)-character body, \(recipient.contains("@") ? "address" : "name") given"
        // An AppleScript error message can quote the expression that failed, body and all.
        case .mailDraftFailed:
            return "draft_email: mail script failed"
        case .mailUnavailable:
            return "check_email: mail script failed"
        // File names and searched words can be private.
        case .foundFiles(_, let files):
            return "find_files: \(files.count) found"
        case .noFilesFound:
            return "find_files: nothing found"
        case .searchedPage(let text):
            return "find_on_page: \(text.count)-character search typed"
        case .switchedTab:
            return "switch_tab: switched"
        case .browserTabDone(let command):
            return "browser_tab: \(command.rawValue)"
        // Typed text can be private.
        case .typedText(let characters):
            return "type_text: \(characters) characters typed"
        case .typingRefused(let refusal):
            return "type_text: refused, \(refusal)"
        case .pressedKey(let key):
            return "press_key: \(key)"
        case .keyNeedsConfirmation(let key):
            return "press_key: \(key) waits for a yes"
        default:
            return spokenSentence
        }
    }

    /// Whether the model should see a fresh screenshot before it speaks: true for an action that
    /// changed what is on screen in a way worth describing (a page opened), false for the rest.
    /// Whether that look can come at once: a scroll changes the window in front within a frame
    /// or two, unlike a page that has to load.
    var looksWithoutWaitingForAPage: Bool {
        switch self {
        // Typed text is in the field within a frame or two; a key press may load a page.
        case .scrolled, .typedText: return true
        default: return false
        }
    }

    var thenLooksAtScreen: Bool {
        switch self {
        // A continuous scroll is still moving, so a screenshot would show nothing settled.
        case .scrolled(_, let amount): return amount != .continuous
        case .openedURL, .searched, .openedGmailInbox, .mailUnavailable, .openedFolder, .foundFiles, .switchedTab, .typedText, .pressedKey, .arrangedWindows, .windowDone, .openedSideBySide, .playingVideo, .openedFolderNamed: return true
        case .draftedEmail(let app, _, _): return app == .gmail
        default: return false
        }
    }

    var spokenSentence: String {
        switch self {
        case .arrangedWindows(let count):
            return count == 1 ? "Done." : "Done, side by side."
        case .windowDone(let command):
            switch command {
            case .maximize: return "Made it as big as the screen."
            case .fullScreen: return "Full screen."
            case .exitFullScreen: return "Out of full screen."
            case .minimize: return "Minimized it."
            case .center: return "Centred it."
            }
        case .noWindowToArrange:
            return "I couldn't find a window to move."
        case .openedSideBySide(let count, let kind, let query) where count == 1:
            return "I found one \(String(kind.spokenNoun.dropLast())) for \(query)."
        case .openedSideBySide(let count, let kind, let query):
            return "Here are \(count) \(kind.spokenNoun) about \(query), side by side."
        case .noResults(let query):
            return "I couldn't find anything for \(query)."
        case .playingVideo:
            return "Playing it."
        case .openedFolderNamed(let name):
            return "Opened \(name)."
        case .noFolderNamed(let name):
            return "I couldn't find a folder called \(name)."
        case .createdFolderIn(let name, let folder):
            return "Created \(name) in \(folder)."
        case .noFinderFolder:
            return "I couldn't tell which folder is open in Finder. Say its name and I'll make it there."
        case .openedApp(let applicationName):
            return "Opened \(applicationName)."
        case .appNotFound(let applicationName):
            return "I couldn't find an app called \(applicationName)."
        case .createdFolder(let name, let location):
            return "Created \(name) on \(location.spokenName)."
        case .folderAlreadyExists(let name, let location):
            return "\(name) is already on \(location.spokenName)."
        case .revealed(let name, let location):
            return "Showing \(name) on \(location.spokenName)."
        case .nothingToReveal(let name, let location):
            return "I couldn't find \(name) on \(location.spokenName)."
        case .openedURL:
            return "Opened it in your browser."
        case .volumeSet(let level):
            return "Volume set to \(level) percent."
        case .mediaControlled:
            return "Done."
        case .playerControlled(let command):
            return command == "pause" ? "Paused." : "Playing."
        case .searched(let query, _):
            return "Searching for \(query)."
        case .invalidQuery:
            return "I didn't catch what to search for."
        case .minimizedWindows(let count, nil):
            return count == 0 ? "Nothing to minimize." : "Minimized \(count) window\(count == 1 ? "" : "s")."
        case .minimizedWindows(let count, let keptApp?):
            return count == 0 ? "Nothing else to minimize; \(keptApp) stays up." : "Minimized \(count) window\(count == 1 ? "" : "s"); \(keptApp) stays up."
        case .restoredWindows(let count, nil):
            return count == 0 ? "I hadn't minimized anything." : "Brought \(count) window\(count == 1 ? "" : "s") back."
        case .restoredWindows(let count, let app?):
            // Zero is not a failure: the app had nothing in the Dock and is now in front.
            return count == 0 ? "\(app) is in front now." : "Brought \(app) back."
        case .windowAppNotRunning(let app):
            return "\(app) isn't open."
        case .unreadMail(let unread):
            guard !unread.isEmpty else { return "No unread email in Mail." }
            let named = unread.prefix(3).map { "\($0.spokenSender) about \($0.subject)" }
            let more = unread.count - named.count
            let list = more > 0 ? named.joined(separator: ", ") + ", and \(more) more" : named.joined(separator: ", ")
            return "\(unread.count) unread: \(list)."
        case .openedGmailInbox:
            return "Here's your inbox."
        case .mailUnavailable(let error):
            return error == .notAllowed
                ? "macOS didn't let me control Mail. Allow OpenClicky under System Settings, Privacy & Security, Automation. I opened Mail instead."
                : "I couldn't read Mail in time, so I opened it instead."
        case .draftedEmail(_, let recipient, _):
            return "Drafted an email to \(recipient); it's open for you to check. I don't send email — you do."
        case .invalidRecipient:
            return "I didn't catch who it's for."
        case .playingTrack(let name, let artist):
            return artist.isEmpty ? "Playing \(name)." : "Playing \(name) by \(artist)."
        case .openedSpotifySearch(let query):
            return "I couldn't look that up, so I opened Spotify's search for \(query); pick one."
        case .spotifyStarting:
            return "Spotify is starting; give it a moment and ask again."
        case .spotifyNotInstalled:
            return "Spotify isn't installed on this Mac."
        case .playFailed:
            return "Spotify didn't play it."
        case .mailDraftFailed(let error):
            switch error {
            case .failed(let reason): return "Mail couldn't make the draft: \(reason)."
            case .notAllowed: return "macOS didn't let me control Mail. Allow OpenClicky under System Settings, Privacy & Security, Automation."
            case .timedOut: return "Mail didn't answer in time."
            case .recipientNotFilled: return "The draft is open, but I couldn't fill in the recipient; add it yourself."
            }
        case .invalidName:
            return "That name has characters a folder can't have."
        case .invalidAppName:
            return "That app name has characters an app name can't have."
        case .unknownLocation(let raw):
            return "I don't know where \(raw) is."
        case .invalidURL:
            return "That doesn't look like a web address I can open."
        case .permissionDenied(let location):
            return "macOS hasn't granted access to \(location.spokenName) yet. I asked for it."
        case .scrolled(let direction, .end):
            switch direction {
            case .up: return "Scrolled to the top."
            case .down: return "Scrolled to the bottom."
            case .left, .right: return "Scrolled all the way \(direction.rawValue)."
            }
        case .scrolled(let direction, .little):
            return "Scrolled \(direction.rawValue) a little."
        case .scrolled(let direction, .page):
            return "Scrolled \(direction.rawValue)."
        case .scrolled(let direction, .slow):
            return "Scrolled \(direction.rawValue) slowly."
        case .scrolled(let direction, .continuous):
            return "Scrolling \(direction.rawValue); say stop when you want me to stop."
        case .stoppedScrolling:
            return "Stopped."
        case .wasNotScrolling:
            return "I wasn't scrolling."
        case .nothingToScroll:
            return "There's no window in front for me to scroll."
        case .nothingInFront:
            return "There's no app in front for me to search."
        case .needsAccessibility:
            return "I need the Accessibility permission for that: System Settings, Privacy & Security, Accessibility."
        case .openedFolder(nil, let location):
            return "Opened \(location.spokenName)."
        case .openedFolder(let name?, let location):
            return "Opened \(name) on \(location.spokenName)."
        case .foundFiles(_, let files):
            let firstFileName = files.first?.lastPathComponent ?? ""
            return files.count == 1 ? "Found \(firstFileName); it's selected in Finder." : "Found \(files.count) matches; \(firstFileName) is selected in Finder."
        case .noFilesFound(let query):
            return "I couldn't find a file called \(query) on this Mac."
        case .searchedPage(let text):
            return "Looking for \(text) on the page."
        case .noFindBar:
            return "This app didn't open a find bar, so I didn't type anything."
        case .switchedTab(let title):
            return "Here's \(title)."
        case .browserTabDone(let command):
            switch command {
            case .close: return "Closed the tab."
            case .new: return "Opened a new tab."
            case .reopen: return "Reopened the tab."
            }
        case .noBrowserOpen:
            return "There's no browser open for me to switch tabs in."
        case .noSuchTab:
            return "I couldn't find that tab."
        case .browserNotAllowed:
            return "macOS didn't let me control the browser. Allow OpenClicky under System Settings, Privacy & Security, Automation."
        case .typedText:
            return "Typed it."
        case .typingRefused(let refusal):
            switch refusal {
            case .passwordField: return "That's a password field; I never type passwords. You type it."
            case .terminal: return "I don't type into a terminal; it would run what I type."
            case .notATextField: return "The cursor isn't in a text box, so I didn't type anything."
            case .nothingInFront: return "There's no app in front for me to type into."
            case .needsAccessibility: return "I need the Accessibility permission for that: System Settings, Privacy & Security, Accessibility."
            }
        case .invalidText:
            return "I didn't catch what to type, or it was too long to type in one go."
        case .pressedKey:
            return "Done."
        case .keyNeedsConfirmation:
            return "That could send or confirm something. Shall I go ahead?"
        case .invalidKey:
            return "That isn't a key I press."
        case .failed(let reason):
            return "That didn't work: \(reason)."
        }
    }
}

/// Argument checks. Both return nil for anything the fast lane will not act on.
enum MacActionValidation {

    /// A folder name the model spoke, or nil when it could reach outside the location it was given.
    /// `/` and `:` are the two separators macOS honours; a leading dot would create something the
    /// user cannot see; 255 characters is the filesystem's own limit. Also used to validate
    /// `open_app`'s name, since the same rules keep it from resolving to a path outside the
    /// application search directories (`../System/Applications/Calculator`, say).
    static func folderName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 255 else { return nil }
        guard !trimmed.contains("/"), !trimmed.contains(":") else { return nil }
        guard !trimmed.hasPrefix(".") else { return nil }
        return trimmed
    }

    /// Something to search for, or nil: trimmed, at most 200 characters, and nothing a control
    /// character (a newline, a NUL) could do to the URL or the page.
    static func searchQuery(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 200 else { return nil }
        guard trimmed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) }) else { return nil }
        return trimmed
    }

    /// Who an email is for: an address or a name as said, at most 80 characters, never an angle
    /// bracket (so it can only ever land in a To field). Nil when there is nothing usable.
    static func recipient(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 80, !trimmed.contains("<"), !trimmed.contains(">") else { return nil }
        return trimmed
    }

    static func emailSubject(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
    }

    /// Gmail's compose URL carries about this much; Mail takes the same cap so both behave alike.
    static func emailBody(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2_000))
    }

    /// An http(s) URL, or nil. Other schemes are refused: `file:` reads the disk and a custom scheme
    /// launches whichever app registered it, neither of which is "open this page for me".
    static func webURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else { return nil }
        guard scheme == "http" || scheme == "https" else { return nil }
        guard url.host?.isEmpty == false else { return nil }
        return url
    }
}

/// One action the Realtime model asked for, already parsed and typed.
enum MacAction: Equatable {
    case openApp(name: String)
    case openURL(raw: String)
    case createFolder(name: String, location: MacActionLocation)
    case revealInFinder(name: String, location: MacActionLocation)
    case setVolume(level: Int)
    /// "Volume down", "louder": a step from where the volume is now, never a guessed level.
    case changeVolume(by: Int)
    /// Close, open or reopen a tab in the browser in front (⌘W, ⌘T, ⇧⌘T); never in another app.
    case browserTab(BrowserTabCommand)
    case mediaControl(action: String)
    case webSearch(query: String, site: WebSearchSite)
    /// Every window to the Dock, except the named app's when there is one.
    case minimizeAll(keepApp: String?)
    /// What minimizeAll minimized, or only the named app's windows when there is one.
    case restoreWindows(app: String?)
    case checkEmail(app: String?)
    case draftEmail(to: String, subject: String, body: String, app: String?)
    case playMusic(query: String)
    /// Scrolls the window in front.
    case scroll(direction: ScrollDirection, amount: ScrollAmount)
    /// Ends a continuous scroll.
    case stopScrolling
    /// A whole folder in Finder ("open downloads"), or a folder inside it when one is named.
    case openFolder(name: String?, location: MacActionLocation)
    /// Spotlight: files under the home folder whose names hold every word said.
    case findFiles(query: String)
    /// The front app's find bar (⌘F) with these words.
    case findOnPage(text: String)
    /// Another tab of the browser in front.
    case switchTab(BrowserTabTarget)
    /// Types into the field that has the keyboard in the app in front. Never presses Return.
    case typeText(String)
    /// Presses one key of the closed set. `confirmed` is false as parsed; only the voice lane
    /// sets it, after the person said yes to this very press (`TaskConfirmation`).
    case pressKey(TaskKeyPress, confirmed: Bool)
    /// One window per app, left to right ("Premiere on the left, the terminal on the right"); with
    /// `allWindowsOf`, every window of that app in a grid.
    case arrangeWindows(apps: [String], allWindowsOf: String?, side: WindowSide?)
    /// Full screen, maximize and the like on the named app's window, or the one in front.
    case window(WindowCommand, app: String?)
    /// Found results, each in its own browser window, tiled on screen.
    case showSideBySide(query: String, kind: SideBySideKind, count: Int)
    /// The first YouTube video for the words, opened to play (not its search page).
    case playVideo(query: String)
    /// A folder inside a folder found by name, or "front" for the one open in Finder.
    case createFolderIn(name: String, folder: String)
}

/// Performs the fast-lane actions. The AppKit calls are injected so the whole runner can be tested
/// against a temporary directory without launching apps or moving the user's volume.
@MainActor
final class MacActionRunner {

    /// The system calls the newer actions need, each defaulted to "nothing happened" so a test
    /// passes only the ones it drives. `live` fills every one of them.
    struct Extras {
        /// Sends pause / play to a running music player; false when no player is running.
        var controlPlayer: (MediaCommand) async -> Bool
        /// Minimizes every ordinary window on screen except the named app's; returns how many,
        /// or nil when the named app is not running.
        var minimizeAllWindows: (String?) -> Int?
        /// Brings back what the last minimizeAllWindows minimized, or only the named app's windows;
        /// returns how many, or nil when the named app is not running.
        var restoreMinimizedWindows: (String?) -> Int?
        /// Which email app a check or draft goes to, given the app the person named (or nil).
        var chooseEmailApp: (String?) -> EmailApp
        /// Mail's unread inbox messages, newest first, or why they could not be read.
        var readUnreadMail: () async -> Result<[UnreadMail], MailScriptError>
        /// Runs a draft script in Mail; nil when it worked.
        var runMailDraft: (String) async -> MailScriptError?
        /// Brings Mail to the front (when it could not be read, so the screen shows it instead).
        var activateMail: () -> Void
        /// The catalogue lookup for play_music; empty when nothing answered.
        var lookUpTrack: (String) async -> [MusicTrack]
        var spotifyIsInstalled: () -> Bool
        var spotifyIsRunning: () -> Bool
        /// Opens Spotify and waits for it to answer; false when it did not in time.
        var launchSpotify: () async -> Bool
        /// Plays a track by URI; false when Spotify refused.
        var playTrack: (String) async -> Bool
        /// Opens Spotify's own search page for the words.
        var openSpotifySearch: (String) -> Void
        var scrollFrontWindow: (ScrollDirection, ScrollAmount) async -> ScrollResult
        /// Ends a continuous scroll; false when none was running.
        var stopScrolling: () -> Bool
        /// Opens a folder in Finder.
        var openFolder: (URL) -> Void
        /// The Mac's output volume now (0–100), or nil when it cannot be read.
        var readVolume: () -> Int?
        /// Spotlight's best matches for the words, best first.
        var findFiles: (String) async -> [URL]
        /// Selects a found file in Finder.
        var revealFiles: ([URL]) -> Void
        var findOnPage: (String) async -> FindOnPageResult
        var switchTab: (BrowserTabTarget) -> BrowserTabSwitchResult
        /// Presses the tab shortcut in the browser in front; false when no browser is in front.
        var browserTab: (BrowserTabCommand) -> Bool
        var typeText: (String) -> TaskTypingResult
        var pressKey: (TaskKeyPress, Bool) -> TaskKeyResult
        var arrangeWindows: ([String], String?, WindowSide?) async -> ArrangeResult
        var windowCommand: (WindowCommand, String?) async -> ArrangeResult
        /// Folders whose names hold the words, anywhere in the home folder, best first.
        var findFolders: (String) async -> [URL]
        /// The folder the front Finder window shows.
        var frontFinderFolder: () async -> URL?
        var findResults: (String, SideBySideKind, Int) async -> [URL]
        var openSideBySide: ([URL]) async -> ArrangeResult

        init(
            controlPlayer: @escaping (MediaCommand) async -> Bool = { _ in false },
            minimizeAllWindows: @escaping (String?) -> Int? = { _ in 0 },
            restoreMinimizedWindows: @escaping (String?) -> Int? = { _ in 0 },
            chooseEmailApp: @escaping (String?) -> EmailApp = { _ in .gmail },
            readUnreadMail: @escaping () async -> Result<[UnreadMail], MailScriptError> = { .success([]) },
            runMailDraft: @escaping (String) async -> MailScriptError? = { _ in nil },
            activateMail: @escaping () -> Void = {},
            lookUpTrack: @escaping (String) async -> [MusicTrack] = { _ in [] },
            spotifyIsInstalled: @escaping () -> Bool = { false },
            spotifyIsRunning: @escaping () -> Bool = { false },
            launchSpotify: @escaping () async -> Bool = { false },
            playTrack: @escaping (String) async -> Bool = { _ in false },
            openSpotifySearch: @escaping (String) -> Void = { _ in },
            scrollFrontWindow: @escaping (ScrollDirection, ScrollAmount) async -> ScrollResult = { _, _ in .noWindow },
            stopScrolling: @escaping () -> Bool = { false },
            openFolder: @escaping (URL) -> Void = { _ in },
            readVolume: @escaping () -> Int? = { nil },
            findFiles: @escaping (String) async -> [URL] = { _ in [] },
            revealFiles: @escaping ([URL]) -> Void = { _ in },
            findOnPage: @escaping (String) async -> FindOnPageResult = { _ in .noApp },
            switchTab: @escaping (BrowserTabTarget) -> BrowserTabSwitchResult = { _ in .noBrowser },
            browserTab: @escaping (BrowserTabCommand) -> Bool = { _ in false },
            typeText: @escaping (String) -> TaskTypingResult = { _ in .refused(.nothingInFront) },
            pressKey: @escaping (TaskKeyPress, Bool) -> TaskKeyResult = { _, _ in .nothingInFront },
            arrangeWindows: @escaping ([String], String?, WindowSide?) async -> ArrangeResult = { _, _, _ in .noWindows },
            windowCommand: @escaping (WindowCommand, String?) async -> ArrangeResult = { _, _ in .noWindows },
            findFolders: @escaping (String) async -> [URL] = { _ in [] },
            frontFinderFolder: @escaping () async -> URL? = { nil },
            findResults: @escaping (String, SideBySideKind, Int) async -> [URL] = { _, _, _ in [] },
            openSideBySide: @escaping ([URL]) async -> ArrangeResult = { _ in .noWindows }
        ) {
            self.controlPlayer = controlPlayer
            self.minimizeAllWindows = minimizeAllWindows
            self.restoreMinimizedWindows = restoreMinimizedWindows
            self.chooseEmailApp = chooseEmailApp
            self.readUnreadMail = readUnreadMail
            self.runMailDraft = runMailDraft
            self.activateMail = activateMail
            self.lookUpTrack = lookUpTrack
            self.spotifyIsInstalled = spotifyIsInstalled
            self.spotifyIsRunning = spotifyIsRunning
            self.launchSpotify = launchSpotify
            self.playTrack = playTrack
            self.openSpotifySearch = openSpotifySearch
            self.scrollFrontWindow = scrollFrontWindow
            self.stopScrolling = stopScrolling
            self.openFolder = openFolder
            self.readVolume = readVolume
            self.findFiles = findFiles
            self.revealFiles = revealFiles
            self.findOnPage = findOnPage
            self.switchTab = switchTab
            self.browserTab = browserTab
            self.typeText = typeText
            self.pressKey = pressKey
            self.arrangeWindows = arrangeWindows
            self.windowCommand = windowCommand
            self.findFolders = findFolders
            self.frontFinderFolder = frontFinderFolder
            self.findResults = findResults
            self.openSideBySide = openSideBySide
        }

        static let inert = Extras()
    }

    private let homeDirectory: URL
    private let workspaceDirectory: URL
    private let findApplication: (String) -> URL?
    private let launchApplication: (URL) -> Void
    private let openURL: (URL) -> Void
    private let revealInFinder: (URL) -> Void
    private let setVolume: (Int) -> Void
    private let sendMediaKey: (String) -> Void
    private let extras: Extras

    init(
        homeDirectory: URL,
        workspaceDirectory: URL,
        findApplication: @escaping (String) -> URL?,
        launchApplication: @escaping (URL) -> Void,
        openURL: @escaping (URL) -> Void,
        revealInFinder: @escaping (URL) -> Void,
        setVolume: @escaping (Int) -> Void,
        sendMediaKey: @escaping (String) -> Void,
        extras: Extras = .inert
    ) {
        self.homeDirectory = homeDirectory
        self.workspaceDirectory = workspaceDirectory
        self.findApplication = findApplication
        self.launchApplication = launchApplication
        self.openURL = openURL
        self.revealInFinder = revealInFinder
        self.setVolume = setVolume
        self.sendMediaKey = sendMediaKey
        self.extras = extras
    }

    func perform(_ action: MacAction) async -> MacActionOutcome {
        switch action {
        case .openApp(let name):
            guard let applicationURL = findApplication(name) else { return .appNotFound(name) }
            launchApplication(applicationURL)
            return .openedApp(name)

        case .openURL(let raw):
            guard let url = MacActionValidation.webURL(raw) else { return .invalidURL }
            openURL(url)
            return .openedURL(url.absoluteString)

        case .createFolder(let rawName, let location):
            guard let name = MacActionValidation.folderName(rawName) else { return .invalidName }
            let directory = location.directoryURL(homeDirectory: homeDirectory, workspaceDirectory: workspaceDirectory)
            let target = directory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: target.path) {
                return .folderAlreadyExists(name: name, location: location)
            }
            do {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                return .createdFolder(name: name, location: location)
            } catch let error as NSError {
                // macOS answers a TCC-protected folder with EPERM until the user approves the prompt
                // it has just shown them.
                if error.domain == NSCocoaErrorDomain && error.code == NSFileWriteNoPermissionError {
                    return .permissionDenied(location)
                }
                return .failed(error.localizedDescription)
            }

        case .revealInFinder(let rawName, let location):
            guard let name = MacActionValidation.folderName(rawName) else { return .invalidName }
            let directory = location.directoryURL(homeDirectory: homeDirectory, workspaceDirectory: workspaceDirectory)
            let target = directory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: target.path) else {
                return .nothingToReveal(name: name, location: location)
            }
            revealInFinder(target)
            return .revealed(name: name, location: location)

        case .setVolume(let requestedLevel):
            let level = min(100, max(0, requestedLevel))
            setVolume(level)
            return .volumeSet(level)

        case .browserTab(let command):
            return extras.browserTab(command) ? .browserTabDone(command) : .noBrowserOpen

        case .changeVolume(let step):
            // Unreadable: step from the middle, so "down" can never mean silence.
            let level = min(100, max(0, (extras.readVolume() ?? 50) + step))
            setVolume(level)
            return .volumeSet(level)

        case .mediaControl(let mediaAction):
            // "Stop that song" goes to the player itself: the play/pause key toggles, so with
            // nothing playing it would start something.
            if mediaAction == "pause" || mediaAction == "play" {
                let playerTookIt = await extras.controlPlayer(mediaAction == "pause" ? .pause : .play)
                if playerTookIt { return .playerControlled(mediaAction) }
                if mediaAction == "pause" { return .failed("nothing is playing") }
            }
            guard ["playpause", "next", "previous", "play"].contains(mediaAction) else {
                return .failed("I don't know how to \(mediaAction)")
            }
            sendMediaKey(mediaAction)
            return .mediaControlled(mediaAction)

        case .webSearch(let query, let site):
            openURL(WebSearchSite.url(for: site, query: query))
            return .searched(query: query, site: site)

        case .minimizeAll(let keptApp):
            guard let count = extras.minimizeAllWindows(keptApp) else { return .windowAppNotRunning(keptApp ?? "") }
            return .minimizedWindows(count: count, keptApp: keptApp)

        case .restoreWindows(let app):
            guard let count = extras.restoreMinimizedWindows(app) else { return .windowAppNotRunning(app ?? "") }
            return .restoredWindows(count: count, app: app)

        case .checkEmail(let requestedApp):
            switch extras.chooseEmailApp(requestedApp) {
            case .gmail:
                openURL(GmailURLs.inbox)
                return .openedGmailInbox
            case .mail:
                switch await extras.readUnreadMail() {
                case .success(let unread):
                    return .unreadMail(unread)
                case .failure(let error):
                    // The screen shows Mail instead, and the model reads what it can.
                    extras.activateMail()
                    return .mailUnavailable(error)
                }
            }

        case .draftEmail(let rawRecipient, let rawSubject, let rawBody, let requestedApp):
            guard let recipient = MacActionValidation.recipient(rawRecipient) else { return .invalidRecipient }
            let subject = MacActionValidation.emailSubject(rawSubject)
            let body = MacActionValidation.emailBody(rawBody)
            guard !body.isEmpty else { return .failed("I need something to write") }
            switch extras.chooseEmailApp(requestedApp) {
            case .gmail:
                openURL(GmailURLs.compose(to: recipient, subject: subject, body: body))
                return .draftedEmail(app: .gmail, to: recipient, bodyLength: body.count)
            case .mail:
                if let error = await extras.runMailDraft(MailScripts.draftSource(to: recipient, subject: subject, body: body)) {
                    return .mailDraftFailed(error)
                }
                return .draftedEmail(app: .mail, to: recipient, bodyLength: body.count)
            }

        case .playMusic(let query):
            guard extras.spotifyIsInstalled() else { return .spotifyNotInstalled }
            if !extras.spotifyIsRunning() {
                guard await extras.launchSpotify() else { return .spotifyStarting }
            }
            let tracks = await extras.lookUpTrack(query)
            // No lookup answered, or it answered with something that is not a track (the backend
            // is not trusted with what Spotify is told to play): Spotify's own search leaves the
            // person one click away.
            guard let track = MusicTrackPicker.pick(tracks, for: query), track.uri.hasPrefix("spotify:track:") else {
                extras.openSpotifySearch(query)
                return .openedSpotifySearch(query: query)
            }
            guard await extras.playTrack(track.uri) else { return .playFailed }
            return .playingTrack(name: track.name, artist: track.artists.first ?? "")

        case .scroll(let direction, let amount):
            switch await extras.scrollFrontWindow(direction, amount) {
            case .scrolled: return .scrolled(direction, amount)
            case .noWindow: return .nothingToScroll
            case .notAllowed: return .needsAccessibility
            }

        case .stopScrolling:
            return extras.stopScrolling() ? .stoppedScrolling : .wasNotScrolling

        case .openFolder(let rawName, let location):
            let directory = location.directoryURL(homeDirectory: homeDirectory, workspaceDirectory: workspaceDirectory)
            guard let rawName else {
                extras.openFolder(directory)
                return .openedFolder(name: nil, location: location)
            }
            guard let name = MacActionValidation.folderName(rawName) else { return .invalidName }
            let target = directory.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                // Not there: anywhere in the home folder ("open the ChatGPT Dots video folder").
                guard let found = await extras.findFolders(name).first else { return .noFolderNamed(name) }
                extras.openFolder(found)
                return .openedFolderNamed(found.lastPathComponent)
            }
            extras.openFolder(target)
            return .openedFolder(name: name, location: location)

        case .findFiles(let query):
            let files = await extras.findFiles(query)
            guard let bestMatch = files.first else { return .noFilesFound(query: query) }
            extras.revealFiles([bestMatch])
            return .foundFiles(query: query, files: files)

        case .findOnPage(let text):
            switch await extras.findOnPage(text) {
            case .typed: return .searchedPage(text: text)
            case .noFindField: return .noFindBar
            case .noApp: return .nothingInFront
            case .notAllowed: return .needsAccessibility
            }

        case .switchTab(let target):
            switch extras.switchTab(target) {
            case .switched(let title): return .switchedTab(title: title)
            case .noBrowser: return .noBrowserOpen
            case .noSuchTab: return .noSuchTab
            case .notAllowed: return .browserNotAllowed
            }

        case .typeText(let text):
            switch extras.typeText(text) {
            case .typed: return .typedText(characters: text.count)
            case .refused(let refusal): return .typingRefused(refusal)
            }

        case .pressKey(let keyPress, let confirmed):
            switch extras.pressKey(keyPress, confirmed) {
            case .pressed: return .pressedKey(keyPress.name)
            case .needsConfirmation: return .keyNeedsConfirmation(keyPress.name)
            case .nothingInFront: return .nothingInFront
            case .needsAccessibility: return .needsAccessibility
            }

        case .arrangeWindows(let apps, let allWindowsOf, let side):
            return Self.outcome(await extras.arrangeWindows(apps, allWindowsOf, side)) { .arrangedWindows(count: $0) }

        case .window(let command, let app):
            return Self.outcome(await extras.windowCommand(command, app)) { _ in .windowDone(command) }

        case .showSideBySide(let query, let kind, let count):
            let found = await extras.findResults(query, kind, count)
            guard !found.isEmpty else { return .noResults(query: query) }
            return Self.outcome(await extras.openSideBySide(found)) { _ in .openedSideBySide(count: found.count, kind: kind, query: query) }

        case .playVideo(let query):
            guard let video = await extras.findResults(query, .videos, 1).first else { return .noResults(query: query) }
            openURL(video)
            return .playingVideo(query: query)

        case .createFolderIn(let rawName, let folder):
            guard let name = MacActionValidation.folderName(rawName) else { return .invalidName }
            let parent: URL
            if WindowArranger.frontWindowWords.contains(folder.lowercased()) || folder.lowercased() == "finder" {
                guard let front = await extras.frontFinderFolder() else { return .noFinderFolder }
                parent = front
            } else {
                guard let found = await extras.findFolders(folder).first else { return .noFolderNamed(folder) }
                parent = found
            }
            let target = parent.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: target.path) { return .createdFolderIn(name: name, folder: parent.lastPathComponent) }
            do {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
                return .createdFolderIn(name: name, folder: parent.lastPathComponent)
            } catch {
                return .failed(error.localizedDescription)
            }
        }
    }

    private static func outcome(_ result: ArrangeResult, done: (Int) -> MacActionOutcome) -> MacActionOutcome {
        switch result {
        case .arranged(let count): return done(count)
        case .appNotFound(let name): return .appNotFound(name)
        case .noWindows: return .noWindowToArrange
        case .notAllowed: return .needsAccessibility
        }
    }

    /// The music lookup's route is logged when it changes (own credentials added, say), not per call.
    private static var lastLoggedMusicRoute: String?

    /// Which player pause / play goes to: the one with the track (Music playing while Spotify sits
    /// idle gets Music, not Spotify); pause with nothing playing goes nowhere; play with nothing up
    /// goes to Spotify if it runs, else the first running player.
    nonisolated static func playerForControl(_ command: MediaCommand, playing: MediaPlayer?, running: [MediaPlayer]) -> MediaPlayer? {
        if let playing { return playing }
        guard command == .play else { return nil }
        return running.contains(.spotify) ? .spotify : running.first
    }

    /// The runner the app uses: real LaunchServices, real Finder, real volume.
    static func live(workspaceDirectory: URL) -> MacActionRunner {
        let minimizedWindows = MinimizedWindowsMemory()
        let musicLookup = { () -> MusicLookup in
            let route = MusicLookupRoute.route(credentials: OpenClickyConfiguration.settings.spotifyCredentials, backendURL: URL(string: OpenClickyConfiguration.settings.backendUrl))
            if route.logName != lastLoggedMusicRoute {
                lastLoggedMusicRoute = route.logName
                AppLog.append("route: music lookup → \(route.logName)")
            }
            return MusicLookup(route: route)
        }
        return MacActionRunner(
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser,
            workspaceDirectory: workspaceDirectory,
            findApplication: { name in
                // A bundle identifier if the model said one ("com.spotify.client"), otherwise the
                // display name the user actually spoke.
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) ?? Self.applicationURL(named: name)
            },
            launchApplication: { applicationURL in
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                NSWorkspace.shared.openApplication(at: applicationURL, configuration: configuration, completionHandler: nil)
            },
            openURL: { url in NSWorkspace.shared.open(url) },
            revealInFinder: { url in NSWorkspace.shared.activateFileViewerSelecting([url]) },
            setVolume: { level in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", "set volume output volume \(level)"]
                try? process.run()
            },
            sendMediaKey: { action in Self.postMediaKey(action) },
            extras: Extras(
                controlPlayer: { command in
                    let running = AppleScriptMediaSource.runningPlayers()
                    guard !running.isEmpty else { return false }
                    let source = AppleScriptMediaSource()
                    // The player with the track: the one playing for pause, the one paused too for play.
                    var playerWithTrack: MediaPlayer?
                    if case .track(let snapshot) = await source.readNowPlaying(), command == .play || snapshot.isPlaying {
                        playerWithTrack = snapshot.player
                    }
                    guard let player = Self.playerForControl(command, playing: playerWithTrack, running: running) else { return false }
                    await source.perform(command, on: player)
                    return true
                },
                minimizeAllWindows: { keptApp in minimizedWindows.minimizeEverything(keepingAppNamed: keptApp) },
                restoreMinimizedWindows: { app in minimizedWindows.restore(appNamed: app) },
                chooseEmailApp: { requested in
                    EmailApp.choose(requested: requested, setting: OpenClickyConfiguration.settings.emailApp, mailHasAccounts: EmailApp.mailHasAccounts())
                },
                readUnreadMail: {
                    await MailAppleScriptRunner.run(MailScripts.unreadInboxSource()).map(MailScripts.parseUnread)
                },
                runMailDraft: { script in
                    switch await MailAppleScriptRunner.run(script) {
                    case .failure(let error): return error
                    case .success(let reply): return reply == "no-recipient" ? .recipientNotFilled : nil
                    }
                },
                activateMail: {
                    guard let mailURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") else { return }
                    let configuration = NSWorkspace.OpenConfiguration()
                    configuration.activates = true
                    NSWorkspace.shared.openApplication(at: mailURL, configuration: configuration, completionHandler: nil)
                },
                lookUpTrack: { query in await musicLookup().search(query) },
                spotifyIsInstalled: { SpotifyPlayer.isInstalled() },
                spotifyIsRunning: { SpotifyPlayer.isRunning() },
                launchSpotify: { await SpotifyPlayer.launchAndWait() },
                playTrack: { uri in await SpotifyPlayer.play(uri: uri) },
                openSpotifySearch: { query in SpotifyPlayer.openSearch(for: query) },
                scrollFrontWindow: { direction, amount in await ScreenNavigation.scrollFrontWindow(direction, amount) },
                stopScrolling: { ScreenNavigation.stopContinuousScroll() },
                openFolder: { folderURL in NSWorkspace.shared.open(folderURL) },
                readVolume: {
                    let process = Process()
                    let output = Pipe()
                    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                    process.arguments = ["-e", "output volume of (get volume settings)"]
                    process.standardOutput = output
                    guard (try? process.run()) != nil else { return nil }
                    process.waitUntilExit()
                    let text = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
                },
                findFiles: { query in await ScreenNavigation.findFiles(named: query) },
                revealFiles: { fileURLs in NSWorkspace.shared.activateFileViewerSelecting(fileURLs) },
                findOnPage: { text in await ScreenNavigation.findOnPage(text) },
                switchTab: { target in BrowserControl.switchTab(to: target) },
                browserTab: { command in BrowserControl.press(command) },
                typeText: { text in TaskActions.type(text) },
                pressKey: { keyPress, confirmed in TaskActions.press(keyPress, confirmed: confirmed) },
                arrangeWindows: { apps, allOf, side in await WindowArranger.arrange(apps: apps, allWindowsOf: allOf, side: side) },
                windowCommand: { command, app in await WindowArranger.perform(command, app: app) },
                findFolders: { name in await FolderFinder.find(named: name) },
                frontFinderFolder: { FolderFinder.frontFinderFolder() },
                findResults: { query, kind, count in await WebResults.find(query, kind: kind, count: count) },
                openSideBySide: { urls in await BrowserWindows.openSideBySide(urls) }
            )
        )
    }

    /// Looks for `<name>.app` in the standard application folders. LaunchServices has no display-name
    /// lookup that does not also need a bundle identifier, and asking Spotlight would be slower than
    /// the action itself.
    static func applicationURL(named name: String) -> URL? {
        let searchDirectories = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            // Safari (and only Safari) lives here since macOS 26, not in /Applications.
            URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        ]
        let wanted = name.lowercased().hasSuffix(".app") ? name.lowercased() : "\(name.lowercased()).app"
        for directory in searchDirectories {
            let candidate = directory.appendingPathComponent(wanted)
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            // Fall back to a case-insensitive scan of that one folder: "vs code" never matches, but
            // "spotify" finding "Spotify.app" must not depend on the user's capitalisation.
            if let entries = try? FileManager.default.contentsOfDirectory(atPath: directory.path),
               let match = entries.first(where: { $0.lowercased() == wanted }) {
                return directory.appendingPathComponent(match)
            }
        }
        return nil
    }

    /// The media keys are NX system-defined events, not ordinary key codes.
    private static func postMediaKey(_ action: String) {
        let keyCode: Int32
        switch action {
        case "next": keyCode = 17        // NX_KEYTYPE_FAST
        case "previous": keyCode = 18    // NX_KEYTYPE_REWIND
        default: keyCode = 16            // NX_KEYTYPE_PLAY
        }
        for isKeyDown in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: isKeyDown ? 0xA00 : 0xB00)
            let data1 = Int((keyCode << 16) | ((isKeyDown ? 0xA : 0xB) << 8))
            guard let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1
            ) else { continue }
            event.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

/// What the tool call turned out to be.
enum MacActionParseResult: Equatable {
    case action(MacAction)
    /// Not one of the fast-lane tools: the caller's existing handling applies.
    case notAFastAction
    /// A fast-lane tool with arguments that cannot be acted on; the outcome carries what to say.
    case badArguments(MacActionOutcome)
}

extension MacAction {

    /// How far one "volume up" or "volume down" moves the volume, in percent.
    nonisolated static let volumeStep = 15

    /// The local actions OpenClicky performs itself. Typed arguments only: `location` is a closed
    /// set and there is no path or command anywhere in the schema, so a mishearing cannot widen
    /// what the fast lane is able to do. `parse` below reads the calls these produce.
    // nonisolated so the test target can build the definitions without a main-actor hop; it touches no state.
    /// The two tools that let the voice model get through a task on screen: typing and keys.
    /// Offered to the Realtime voice lane only, which looks at the screen again after each
    /// action and can hear the person's yes; the other lanes run at most two quick actions
    /// from one screenshot.
    nonisolated static func taskToolDefinitions() -> [[String: Any]] {
        [
            [
                "type": "function",
                "name": "type_text",
                "description": "Type text into the text box that has the cursor in the app in front, as part of doing a task on screen for them ('search for flights to Boston' after clicking the search box, filling in a form field). Click the box first if the cursor is not in it. It never presses Return and never types passwords. Not for rewriting text they wrote (write_in_place) and not for dictation.",
                "parameters": ["type": "object", "properties": ["text": ["type": "string", "description": "Exactly what to type."]], "required": ["text"]],
            ],
            [
                "type": "function",
                "name": "press_key",
                "description": "Press one key in the app in front, as part of doing a task on screen: return to submit a search or an address, tab to go to the next field, escape to close a pop-up, cmd+l for the browser's address bar, cmd+t for a new tab. Return in a message or an email may send it: the tool then answers that it needs their yes, and you ask them.",
                "parameters": ["type": "object", "properties": ["key": ["type": "string", "enum": TaskKeyPress.offeredKeyNames, "description": "The key, or the shortcut written with a plus."]], "required": ["key"]],
            ],
        ]
    }

    nonisolated static func realtimeToolDefinitions() -> [[String: Any]] {
        let locations = MacActionLocation.allCases.map(\.rawValue)
        let locationProperty: [String: Any] = [
            "type": "string",
            "enum": locations,
            "description": "Which folder. Leave it out for OpenClicky's own workspace folder.",
        ]
        return [
            [
                "type": "function",
                "name": "open_app",
                "description": "Open or switch to a Mac app by its name, e.g. 'Spotify'. Use this instead of the agent for simply opening an app.",
                "parameters": ["type": "object", "properties": ["name": ["type": "string", "description": "The app's name as the user said it."]], "required": ["name"]],
            ],
            [
                "type": "function",
                "name": "open_url",
                "description": "Open a web page in the user's browser. http and https only.",
                "parameters": ["type": "object", "properties": ["url": ["type": "string", "description": "The full https URL."]], "required": ["url"]],
            ],
            [
                "type": "function",
                "name": "create_folder",
                "description": "Make a new folder. Use this instead of the agent for a single folder.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string", "description": "The folder's name as they said it, with its spaces and capitals ('Premiere Pro Files'), without slashes."],
                        "location": locationProperty,
                        "in_folder": ["type": "string", "description": "To make it inside another folder: that folder's name as they said it; when they just opened or named a folder ('open my Holiday Videos folder and make two folders in it'), that folder's name. 'front' only for the folder already open in Finder when they named none ('make a folder in here'). Leave location out then."],
                    ],
                    "required": ["name"],
                ],
            ],
            [
                "type": "function",
                "name": "reveal_in_finder",
                "description": "Show an existing file or folder in Finder, selected inside the location. To open a whole folder ('open downloads') use open_folder.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string", "description": "The file or folder's name."],
                        "location": locationProperty,
                    ],
                    "required": ["name"],
                ],
            ],
            [
                "type": "function",
                "name": "set_volume",
                "description": "Set the Mac's output volume. For louder, quieter, volume up or down, send change and no level. Level 0 only when they ask to mute.",
                "parameters": ["type": "object", "properties": [
                    "level": ["type": "integer", "description": "0 to 100, only when they said a number, mute or full."],
                    "change": ["type": "string", "enum": ["up", "down"], "description": "A step up or down from the volume now."],
                ]],
            ],
            [
                "type": "function",
                "name": "media_control",
                "description": "Pause, resume, or skip music in Spotify or Music. Use pause for 'stop', 'pause', 'be quiet'; play to resume; playpause only when they say play/pause without saying which. A video on a web page is not this tool: click on the video to pause or play it.",
                "parameters": ["type": "object", "properties": ["action": ["type": "string", "enum": ["playpause", "next", "previous", "pause", "play"]]], "required": ["action"]],
            ],
            [
                "type": "function",
                "name": "web_search",
                "description": "Search the web (or YouTube, Wikipedia, Google Maps, Amazon) for what the user said and show the results in their browser. Use for 'search for…', 'look up…', 'google…', and for live facts you cannot know: the weather, news, scores, prices, opening hours.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "query": ["type": "string", "description": "What to search for, as the user said it."],
                        "site": ["type": "string", "enum": WebSearchSite.allCases.map(\.rawValue), "description": "Where to search. Leave it out for the web."],
                    ],
                    "required": ["query"],
                ],
            ],
            [
                "type": "function",
                "name": "minimize_all",
                "description": "Minimize every open window so the desktop is clear. For 'minimize everything', 'clear my screen', 'hide all windows'; with keep for 'everything except Terminal', 'leave just Safari'.",
                "parameters": [
                    "type": "object",
                    "properties": ["keep": ["type": "string", "description": "Only when they named an app to leave on screen: its name, e.g. 'Terminal'."]],
                    "required": [String](),
                ],
            ],
            [
                "type": "function",
                "name": "check_email",
                "description": "Show the user's unread email. Use when they say check my email, any new mail, what's in my inbox.",
                "parameters": ["type": "object", "properties": ["app": ["type": "string", "enum": ["mail", "gmail"], "description": "Only when they named one: 'mail' for Apple Mail, 'gmail' for Gmail."]], "required": [String]()],
            ],
            [
                "type": "function",
                "name": "draft_email",
                "description": "Start a new email with the recipient and a short body written from what the user said, and leave it open for them to read and send themselves. Never sends.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "to": ["type": "string", "description": "The recipient's email address, or their name exactly as the user said it."],
                        "subject": ["type": "string", "description": "A short subject. Leave it out if nothing fits."],
                        "body": ["type": "string", "description": "The email's text, short and in the user's voice, saying what they asked you to say. No invented facts."],
                        "app": ["type": "string", "enum": ["mail", "gmail"], "description": "Only when they named one."],
                    ],
                    "required": ["to", "body"],
                ],
            ],
            [
                "type": "function",
                "name": "play_music",
                "description": "Play a specific song, album or artist in Spotify. Pass what they said, e.g. 'Blinding Lights by The Weeknd'. For pause, resume or skip use media_control.",
                "parameters": ["type": "object", "properties": ["query": ["type": "string", "description": "The song (and artist, if said), as the user said it."]], "required": ["query"]],
            ],
            [
                "type": "function",
                "name": "restore_windows",
                "description": "Bring windows back from the Dock. Without app: every window minimize_all minimized ('bring them back', 'restore my windows'). With app: that app's windows only, nothing else ('show just the terminal', 'bring back Safari').",
                "parameters": [
                    "type": "object",
                    "properties": ["app": ["type": "string", "description": "Only when they named one app: its name, e.g. 'Terminal'. Never leave it out when they named one."]],
                    "required": [String](),
                ],
            ],
            [
                "type": "function",
                "name": "scroll",
                "description": "Scroll the window in front, the way the person would with a trackpad. For 'scroll down', 'go down', 'next page', 'back to the top', 'scroll a bit'. Do it; never explain how to scroll.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "direction": ["type": "string", "enum": ScrollDirection.allCases.map(\.rawValue)],
                        "amount": ["type": "string", "enum": ScrollAmount.allCases.map(\.rawValue), "description": "page (the default) for a screenful, little for 'a bit', end for 'to the top' / 'to the bottom', slow for 'scroll down slowly' (a screenful that glides), continuous for 'keep scrolling' / 'scroll slowly so I can read' (keeps going until stop_scrolling)."],
                    ],
                    "required": ["direction"],
                ],
            ],
            [
                "type": "function",
                "name": "stop_scrolling",
                "description": "Stop a continuous scroll: 'stop', 'that's enough', 'hold on' while the page is still scrolling.",
                "parameters": ["type": "object", "properties": [String: Any](), "required": [String]()],
            ],
            [
                "type": "function",
                "name": "open_folder",
                "description": "Open a folder in a Finder window: 'open downloads', 'show my desktop', 'open the Projects folder in Documents', 'open the folder called X' (a named folder is looked for everywhere when it is not in the location; use location home when they did not say where).",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "location": ["type": "string", "enum": locations, "description": "Which folder, or where the named folder is."],
                        "name": ["type": "string", "description": "Only for a folder inside the location: its name. Leave it out to open the location itself."],
                    ],
                ],
            ],
            [
                "type": "function",
                "name": "find_files",
                "description": "Look for files on the Mac by name with Spotlight and select the best match in Finder: 'find my tax return', 'look for the budget spreadsheet', 'where is resume.pdf'. Not for text on the screen.",
                "parameters": ["type": "object", "properties": ["query": ["type": "string", "description": "Words from the file's name, e.g. 'tax return 2025'."]], "required": ["query"]],
            ],
            [
                "type": "function",
                "name": "find_on_page",
                "description": "Find words on the page or document in front with its find bar (command F) and jump to the first match: 'find price on this page', 'look for shipping here'. Not for files.",
                "parameters": ["type": "object", "properties": ["text": ["type": "string", "description": "The words to find, as said."]], "required": ["text"]],
            ],
            [
                "type": "function",
                "name": "browser_tab",
                "description": "Close the tab in front ('close this tab'), open a new tab, or reopen the tab just closed, in the browser in front. Not for closing windows or apps.",
                "parameters": ["type": "object", "properties": ["action": ["type": "string", "enum": BrowserTabCommand.allCases.map(\.rawValue)]], "required": ["action"]],
            ],
            [
                "type": "function",
                "name": "switch_tab",
                "description": "Go to another tab of the browser: 'go to that tab', 'show me the new tab', 'next tab', 'go back to the YouTube tab'. Use newest for the tab that just opened.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "which": ["type": "string", "enum": ["named", "next", "previous", "newest", "first"], "description": "named when they said the tab's site or title."],
                        "name": ["type": "string", "description": "For named: the site or title words they said, e.g. 'cars and bids'."],
                    ],
                    "required": ["which"],
                ],
            ],
        ] + windowAndResultToolDefinitions()
    }

    nonisolated static func windowAndResultToolDefinitions() -> [[String: Any]] {
        [
            [
                "type": "function",
                "name": "arrange_windows",
                "description": "Place windows side by side or in a grid on the screen: 'Premiere on the left and the terminal on the right' (apps: Premiere Pro, Terminal), 'put this next to Chrome' (apps: front, Google Chrome), 'move the terminal to the right' (apps: Terminal, side: right), 'tile my Chrome windows' (all_windows_of: Google Chrome). Apps that are not open are opened. Do this, never explain how to drag windows.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "apps": ["type": "array", "items": ["type": "string"], "description": "App names in order, left to right then row by row; 'front' for the window in front. Name an app twice for two of its windows."],
                        "all_windows_of": ["type": "string", "description": "Instead of apps: every window of this one app."],
                        "side": ["type": "string", "enum": WindowSide.allCases.map(\.rawValue), "description": "When they named one app and a side ('move the terminal to the right', 'put Chrome on the left'): apps is just that app and side is where it goes; the window behind it takes the other half."],
                    ],
                ],
            ],
            [
                "type": "function",
                "name": "window",
                "description": "Change one window: full screen, leave full screen ('exit full screen', 'get out of full screen'), maximize ('make it bigger', 'fill the screen'), minimize, or center it.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "action": ["type": "string", "enum": WindowCommand.allCases.map(\.rawValue)],
                        "app": ["type": "string", "description": "The app whose window, when they named one. Leave it out for the window in front."],
                    ],
                    "required": ["action"],
                ],
            ],
            [
                "type": "function",
                "name": "show_side_by_side",
                "description": "Find several results and open each in its own browser window, tiled across the screen so all are visible at once: 'find six videos about iPhone cases and show them side by side' (kind videos, count 6; they start playing), 'show me six restaurants side by side' (kind places), 'open four articles about X next to each other' (kind web).",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "query": ["type": "string", "description": "What to search for, e.g. 'iphone case review', 'restaurants', 'ramen near me'."],
                        "kind": ["type": "string", "enum": SideBySideKind.allCases.map(\.rawValue)],
                        "count": ["type": "integer", "description": "How many, 2 to 9. 4 when they did not say."],
                    ],
                    "required": ["query"],
                ],
            ],
            [
                "type": "function",
                "name": "play_video",
                "description": "Open and play one video by what it is: 'play the Avengers Doomsday trailer', 'open a video on how to tie a tie'. Opens the first YouTube video for it, not a page of results.",
                "parameters": ["type": "object", "properties": ["query": ["type": "string", "description": "What the video is."]], "required": ["query"]],
            ],
        ]
    }

    /// The same quick actions as Anthropic tool definitions, for the ask lane wherever the agent
    /// lane does not run (and, through PlanToolProtocol, the plans).
    nonisolated static func anthropicToolDefinitions() -> [[String: Any]] {
        realtimeToolDefinitions().map { definition in
            [
                "name": definition["name"] as? String ?? "",
                "description": definition["description"] as? String ?? "",
                "input_schema": definition["parameters"] as? [String: Any] ?? ["type": "object", "properties": [String: Any]()],
            ]
        }
    }

    /// Turns the Realtime tool call into a typed action. The model controls these values: nothing
    /// here trusts them beyond the enum and the validation in `MacActionValidation`.
    static func parse(toolName: String, arguments: [String: Any]) -> MacActionParseResult {
        let string = { (key: String) -> String in
            (arguments[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Locations are optional: the workspace is the only one that never triggers a macOS
        // permission prompt, so an unspecified location goes there rather than to the Desktop.
        let location = { () -> MacActionLocation? in
            let raw = string("location")
            if raw.isEmpty { return .workspace }
            return MacActionLocation.named(raw)
        }

        switch toolName {
        case "open_app":
            guard let name = MacActionValidation.folderName(string("name")) else { return .badArguments(.invalidAppName) }
            return .action(.openApp(name: name))

        case "open_url":
            return .action(.openURL(raw: string("url")))

        case "create_folder" where !string("in_folder").isEmpty:
            return .action(.createFolderIn(name: string("name"), folder: string("in_folder")))

        case "create_folder":
            guard let location = location() else { return .badArguments(.unknownLocation(string("location"))) }
            return .action(.createFolder(name: string("name"), location: location))

        case "reveal_in_finder":
            guard let location = location() else { return .badArguments(.unknownLocation(string("location"))) }
            return .action(.revealInFinder(name: string("name"), location: location))

        case "set_volume":
            let raw = arguments["level"]
            if let number = raw as? NSNumber { return .action(.setVolume(level: number.intValue)) }
            if let text = raw as? String, let number = Int(text.trimmingCharacters(in: .whitespaces)) {
                return .action(.setVolume(level: number))
            }
            // A direction, in `change` or (the model's slip) in `level`: a step, not a level.
            for direction in [arguments["change"] as? String, raw as? String].compactMap({ $0?.lowercased().trimmingCharacters(in: .whitespaces) }) {
                if direction == "up" { return .action(.changeVolume(by: volumeStep)) }
                if direction == "down" { return .action(.changeVolume(by: -volumeStep)) }
            }
            return .badArguments(.failed("I need a volume between 0 and 100"))

        case "media_control":
            return .action(.mediaControl(action: string("action").lowercased()))

        case "web_search":
            guard let query = MacActionValidation.searchQuery(string("query")) else { return .badArguments(.invalidQuery) }
            let rawSite = string("site").lowercased()
            let site: WebSearchSite? = rawSite.isEmpty ? .web : WebSearchSite(rawValue: rawSite)
            guard let site else { return .badArguments(.invalidQuery) }
            return .action(.webSearch(query: query, site: site))

        case "minimize_all", "restore_windows":
            // An app name is only matched against running apps, never resolved to a path, but it
            // gets open_app's checks all the same.
            let rawAppName = string(toolName == "minimize_all" ? "keep" : "app")
            var appName: String?
            if !rawAppName.isEmpty {
                guard let validName = MacActionValidation.folderName(rawAppName) else { return .badArguments(.invalidAppName) }
                appName = validName
            }
            return .action(toolName == "minimize_all" ? .minimizeAll(keepApp: appName) : .restoreWindows(app: appName))

        case "play_music":
            guard let query = MacActionValidation.searchQuery(string("query")) else { return .badArguments(.invalidQuery) }
            return .action(.playMusic(query: query))

        case "check_email":
            let app = string("app")
            return .action(.checkEmail(app: app.isEmpty ? nil : app))

        case "draft_email":
            guard let recipient = MacActionValidation.recipient(string("to")) else { return .badArguments(.invalidRecipient) }
            let body = MacActionValidation.emailBody(string("body"))
            guard !body.isEmpty else { return .badArguments(.failed("I need something to write")) }
            let app = string("app")
            return .action(.draftEmail(to: recipient, subject: string("subject"), body: body, app: app.isEmpty ? nil : app))

        case "scroll":
            guard let direction = ScrollDirection(rawValue: string("direction").lowercased()) else {
                return .badArguments(.failed("I need up, down, left or right"))
            }
            let rawAmount = string("amount").lowercased()
            let amount = rawAmount.isEmpty ? .page : (ScrollAmount(rawValue: rawAmount) ?? .page)
            return .action(.scroll(direction: direction, amount: amount))

        case "stop_scrolling":
            return .action(.stopScrolling)

        case "open_folder":
            let rawLocation = string("location")
            guard let location = rawLocation.isEmpty ? .home : MacActionLocation.named(rawLocation) else { return .badArguments(.unknownLocation(rawLocation)) }
            let name = string("name")
            return .action(.openFolder(name: name.isEmpty ? nil : name, location: location))

        case "find_files":
            guard let query = MacActionValidation.searchQuery(string("query")) else { return .badArguments(.invalidQuery) }
            return .action(.findFiles(query: query))

        case "browser_tab":
            guard let command = BrowserTabCommand(rawValue: string("action").lowercased().trimmingCharacters(in: .whitespaces)) else {
                return .badArguments(.failed("I can close, open or reopen a tab"))
            }
            return .action(.browserTab(command))

        case "switch_tab":
            switch string("which").lowercased() {
            case "next": return .action(.switchTab(.next))
            case "previous": return .action(.switchTab(.previous))
            case "newest", "": return string("name").isEmpty ? .action(.switchTab(.newest)) : .action(.switchTab(.named(string("name"))))
            case "first": return .action(.switchTab(.first))
            case "named":
                guard let name = MacActionValidation.searchQuery(string("name")) else { return .badArguments(.noSuchTab) }
                return .action(.switchTab(.named(name)))
            default: return .badArguments(.noSuchTab)
            }

        case "find_on_page":
            // Typed into a find bar, so a shorter cap than a web search's.
            guard let text = MacActionValidation.searchQuery(string("text")), text.count <= 100 else { return .badArguments(.invalidQuery) }
            return .action(.findOnPage(text: text))

        case "type_text":
            // Not trimmed like the other arguments: a leading space can be part of what to type.
            guard let text = TaskActions.typedText(arguments["text"] as? String ?? "") else { return .badArguments(.invalidText) }
            return .action(.typeText(text))

        case "press_key":
            guard let keyPress = TaskKeyPress.parse(string("key")) else { return .badArguments(.invalidKey) }
            return .action(.pressKey(keyPress, confirmed: false))

        case "arrange_windows":
            let apps = (arguments["apps"] as? [Any] ?? []).compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }.prefix(12)
            let allOf = string("all_windows_of")
            guard !apps.isEmpty || !allOf.isEmpty else { return .badArguments(.failed("Which windows should I arrange?")) }
            return .action(.arrangeWindows(apps: Array(apps), allWindowsOf: allOf.isEmpty ? nil : allOf, side: WindowSide(rawValue: string("side").lowercased())))

        case "window":
            guard let command = WindowCommand(rawValue: string("action").lowercased()) else {
                return .badArguments(.failed("I can make a window full screen, bigger, smaller or centred"))
            }
            let app = string("app")
            return .action(.window(command, app: app.isEmpty ? nil : app))

        case "show_side_by_side":
            guard let query = MacActionValidation.searchQuery(string("query")) else { return .badArguments(.invalidQuery) }
            let kind = SideBySideKind(rawValue: string("kind").lowercased()) ?? .web
            let rawCount = (arguments["count"] as? NSNumber)?.intValue ?? Int(string("count")) ?? 4
            return .action(.showSideBySide(query: query, kind: kind, count: min(9, max(2, rawCount))))

        case "play_video":
            guard let query = MacActionValidation.searchQuery(string("query")) else { return .badArguments(.invalidQuery) }
            return .action(.playVideo(query: query))

        default:
            return .notAFastAction
        }
    }
}
