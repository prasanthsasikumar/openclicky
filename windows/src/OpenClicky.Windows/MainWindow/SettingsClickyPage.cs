// Ports Dictation/UI/SettingsClickyPage.swift: Settings → Clicky's rows. Who answers and the Claude
// model, when the pointer shows (one picker over two settings, PointerShowsChoice), agent mode and its
// workspace, and the voice: the language Clicky speaks and listens in, who speaks the answers with
// Kokoro's and this PC's own rows, fast voice, hands-free and who runs them (Voice was a page of its
// own; SettingsLayout now puts it on Clicky). The voice picker's rules come from ISettingsServices (SpeechVoiceChoice); this PC's
// voice is Windows' own (ISystemVoice), the Mac voice's twin.

using System.IO;
using System.Windows;
using System.Windows.Controls;
using OpenClicky.Core.Agent;
using OpenClicky.Core.Answers;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Pointing;
using OpenClicky.Core.Providers;
using OpenClicky.Core.Settings;
using OpenClicky.Core.Shortcuts;
using OpenClicky.Core.Speech;
using OpenClicky.Core.Localization;

namespace OpenClicky.Windows.AppWindow;

internal sealed partial class SettingsRowFactory
{
    private UIElement? ClickyRow(SettingsItem item, string query)
    {
        var companion = services.Companion;
        switch (item.Id)
        {
            case "clicky.pointerColor":
            case "clicky.pointerStyle":
                // Tiles, each a glowing pointer: the colour row in the chosen shape, the shape row in the chosen colour.
                return new LiveContent(() => Ui.Card(PointerTiles.Row(item, query, services.Preferences)),
                    Changes.Preferences(services.Preferences, PointerLook.ColorPreferenceKey, PointerLook.StylePreferenceKey));
            case "keyboard.mouseTalk":
            {
                var picked = MouseTalkButtons.FromRawValue(services.Preferences.GetString(MouseTalkButtons.PreferenceKey));
                return Ui.Card(Ui.Row(item.Title, item.Detail, query,
                    Ui.Picker(MouseTalkButtons.AllCases.Select(button => (button, button.Title())), picked,
                        button => services.Preferences.Set(MouseTalkButtons.PreferenceKey, button.RawValue()), 200)));
            }
            case "clicky.assistantName":
                return Ui.Card(AssistantNameRow(item, query));
            case "clicky.answerSimpler":
                return AnswerStyleToggle(item, query, AnswerStyleChoice.Simpler);
            case "clicky.answerShorter":
                return AnswerStyleToggle(item, query, AnswerStyleChoice.Shorter);
            case "clicky.answerYesNoFirst":
                return AnswerStyleToggle(item, query, AnswerStyleChoice.YesOrNoFirst);
            case "clicky.answerSource":
                return new LiveContent(() => Ui.Card(AnswerSourceRow(item, query)), Changes.Shell);
            case "clicky.model":
                return new LiveContent(() => Ui.Card(Ui.Row(item.Title, item.Detail, query,
                    Ui.Picker(new[] { ("claude-sonnet-4-6", "Sonnet"), ("claude-opus-4-6", "Opus") }, companion.SelectedModel, companion.SetSelectedModel, 130))),
                    Changes.Of(companion, nameof(ICompanionSettings.SelectedModel)));
            case "clicky.pointer":
                // One picker over two settings: off is "while I talk"; on, the presence picks the rest.
                return new LiveContent(() =>
                {
                    var choice = PointerShowsChoices.From(companion.IsClickyCursorEnabled, companion.PointerPresence);
                    return Ui.Card(Ui.Row(item.Title, choice.Detail(), query,
                        Ui.Picker(PointerShowsChoices.AllCases.Select(option => (option, option.Title())), choice, newChoice =>
                        {
                            companion.SetClickyCursorEnabled(newChoice != PointerShowsChoice.WhileTalking);
                            if (newChoice.Presence() is { } presence) companion.SetPointerPresence(presence);
                        }, 200)));
                }, Changes.Of(companion, nameof(ICompanionSettings.PointerPresence), nameof(ICompanionSettings.IsClickyCursorEnabled)));

            case "clicky.agentMode":
                return CompanionToggle(item, query, () => companion.IsAgentModeEnabled, companion.SetAgentModeEnabled, nameof(ICompanionSettings.IsAgentModeEnabled));
            case "clicky.agentTool":
                return new LiveContent(() =>
                {
                    var picked = AgentTools.Picked;
                    return Ui.Card(Ui.Row(item.Title, MissingAgentSentence(picked) ?? item.Detail, query,
                        Ui.Picker(Enum.GetValues<AgentTool>().Select(tool => (tool, tool.DisplayName())), picked, tool =>
                        {
                            OpenClickyConfiguration.Update(shell => shell.AgentTool = tool == AgentTool.Codex ? null : tool.RawValue());
                            ShellSettingsRevision.NoteChanged();
                        }, 150)));
                }, Changes.Shell);
            case "clicky.workspace":
                return new LiveContent(() => Ui.Card(Ui.Row(item.Title, SettingsCatalog.DisplayPath(OpenClickyConfiguration.WorkspacePath), query,
                    Ui.HStack(8, Ui.Button(L.T("Show in Explorer"), () =>
                    {
                        Directory.CreateDirectory(OpenClickyConfiguration.WorkspacePath);
                        Ui.RevealInExplorer(OpenClickyConfiguration.WorkspacePath);
                    }), Ui.Button(L.T("Change…"), ChooseWorkspaceFolder)))), Changes.Shell);
            default:
                return null;
        }
    }

    /// <summary>What the picked agent still needs on this PC, or null when it is there.</summary>
    private static string? MissingAgentSentence(AgentTool tool)
    {
        if (tool != AgentTool.Codex) return CommandLineAgentClient.IsInstalled(tool) ? null : CommandLineAgentClient.MissingSentence(tool);
        return new OpenClickyAgentClient(new Platform.ProcessRunner()).IsToolInstalled
            ? null : "Codex runs through the openclicky command-line tool, which isn't on this PC.";
    }

    /// <summary>One remembered answer style (shell.json's answerStyle): it follows a change made by asking, too.</summary>
    private static LiveContent AnswerStyleToggle(SettingsItem item, string query, AnswerStyleChoice choice) =>
        new(() => Ui.Card(Ui.Row(item.Title, item.Detail, query, Ui.Toggle(AnswerStyle.IsOn(choice), on => AnswerStyle.Set(choice, on)))), Changes.Shell);

    private LiveContent CompanionToggle(SettingsItem item, string query, Func<bool> read, Action<bool> write, string propertyName) =>
        new(() => Ui.Card(Ui.Row(item.Title, item.Detail, query, Ui.Toggle(read(), write))), Changes.Of(services.Companion, propertyName));

    /// <summary>The assistant's name: saved when the field loses focus or Enter is pressed; blank goes back to OpenClicky.</summary>
    private static Grid AssistantNameRow(SettingsItem item, string query)
    {
        var field = new Wpf.Ui.Controls.TextBox
        {
            Width = 190, Text = AssistantName.Cleaned(OpenClickyConfiguration.Settings.AssistantName) ?? "", PlaceholderText = AssistantName.Default,
            MaxLength = AssistantName.MaximumLength, VerticalAlignment = VerticalAlignment.Center,
        };
        Ui.AutomationProperties(field, L.T("Assistant name"));
        void Save()
        {
            var name = AssistantName.Cleaned(field.Text);
            if (name == AssistantName.Cleaned(OpenClickyConfiguration.Settings.AssistantName)) return;
            OpenClickyConfiguration.Update(shell => shell.AssistantName = name);
            ShellSettingsRevision.NoteChanged();
            field.Text = name ?? "";
        }
        field.LostFocus += (_, _) => Save();
        field.KeyDown += (_, arguments) => { if (arguments.Key == System.Windows.Input.Key.Enter) Save(); };
        return Ui.Row(item.Title, item.Detail, query, field);
    }

    /// <summary>Who answers questions: automatic, or one source that is set up. Shows who is answering now.</summary>
    private static Grid AnswerSourceRow(SettingsItem item, string query)
    {
        var credentials = ProviderCredentials.Current();
        var available = credentials.AnswerSourcesInOrder;
        var picked = AnswerSources.FromRawValue(OpenClickyConfiguration.Settings.AnswerSource);
        var options = new List<(string Id, string Title)> { ("auto", L.T("Automatic")) };
        options.AddRange(available.Select(source => (source.Id(), source.DisplayName())));
        // A pick that is no longer set up stays visible, so the menu does not jump.
        if (picked is { } stale && !available.Contains(stale)) options.Add((stale.Id(), L.F("{0} (not set up)", stale.DisplayName())));
        var picker = Ui.Picker(options, picked?.Id() ?? "auto", choice =>
        {
            OpenClickyConfiguration.Update(shell => shell.AnswerSource = choice == "auto" ? null : choice);
            ShellSettingsRevision.NoteChanged();
        }, 220);
        return Ui.Row(item.Title, L.F("Now: {0}", AccountRows.NowAnswering(credentials)), query, picker);
    }

    private void ChooseWorkspaceFolder()
    {
        var dialog = new Microsoft.Win32.OpenFolderDialog
        {
            Title = L.T("Choose the agents' workspace"),
            InitialDirectory = Directory.Exists(OpenClickyConfiguration.WorkspacePath) ? OpenClickyConfiguration.WorkspacePath : OpenClickyPaths.HomeDirectory,
        };
        if (dialog.ShowDialog(actions.OwnerWindow) != true) return;
        OpenClickyConfiguration.Update(shell => shell.Workspace = dialog.FolderName);
        ShellSettingsRevision.NoteChanged();
    }

    // MARK: - Voice

    private UIElement? VoiceRow(SettingsItem item, string query)
    {
        var companion = services.Companion;
        switch (item.Id)
        {
            case "clicky.screenLanguage":
                return Ui.Card(Ui.Row(item.Title, item.Detail, query,
                    Ui.Picker(Core.Localization.AppLanguage.Choices,
                        services.Preferences.GetString(Core.Localization.AppLanguage.PreferenceKey) ?? Core.Localization.AppLanguage.SameAsSpoken,
                        value => services.Preferences.Set(Core.Localization.AppLanguage.PreferenceKey, value), 220)));
            case "clicky.language":
                return new LiveContent(() =>
                {
                    var currentCode = ReplyLanguage.CurrentCode;
                    return Ui.Card(Ui.Row(item.Title, L.T("Clicky speaks and listens in this. Dictation has its own, on the Dictation page."), query,
                        Ui.Picker(ReplyLanguage.ChoicesFor(Settings.Region, currentCode).Select(choice => (choice.Code, choice.Name)), currentCode, code =>
                        {
                            OpenClickyConfiguration.Update(shell => shell.Language = code);
                            ShellSettingsRevision.NoteChanged();
                        }, 150)));
                }, Changes.Shell, Changes.Of(Settings, nameof(Core.Dictation.DictationSettings.Region)));
            case "clicky.speechVoice":
                return new LiveContent(() => SpeechVoiceRows(item, query), Changes.Shell, Changes.Of(Settings, nameof(Core.Dictation.DictationSettings.Region)),
                    Changes.Of(services.Services.Kokoro));
            case "clicky.nextQuestions":
                return Ui.Card(Ui.Row(item.Title, item.Detail, query,
                    Ui.Toggle(Core.Answers.NextQuestions.IsOn(services.Preferences), isOn => Core.Answers.NextQuestions.SetOn(services.Preferences, isOn))));
            case "clicky.captions":
                return new LiveContent(() => Ui.Card(Ui.Row(item.Title, item.Detail, query,
                    Ui.Picker(AnswerCaptions.AllCases.Select(choice => (choice, choice.Title())), AnswerCaptions.Current, choice =>
                    {
                        AnswerCaptions.Set(choice);
                        ShellSettingsRevision.NoteChanged();
                    }, 200))), Changes.Shell);
            case "clicky.captionColor":
                return Ui.Card(Ui.Row(item.Title, item.Detail, query,
                    Ui.Picker(CaptionLook.Colors.Select(color => (color.Name, color.Title)),
                        CaptionLook.ColorFrom(services.Preferences.GetString(CaptionLook.ColorPreferenceKey)),
                        name => services.Preferences.Set(CaptionLook.ColorPreferenceKey, name), 160)));
            case "clicky.captionGlow":
                return Ui.Card(Ui.Row(item.Title, item.Detail, query,
                    Ui.Picker(CaptionLook.Glows.Select(glow => (glow, glow.Title())),
                        CaptionLook.GlowFrom(services.Preferences.GetString(CaptionLook.GlowPreferenceKey)),
                        glow => services.Preferences.Set(CaptionLook.GlowPreferenceKey, glow.RawValue()), 160)));
            case "clicky.emailApp":
                // emailApp in shell.json: automatic saves nothing; anything unknown (the Mac's "mail") shows as automatic.
                return new LiveContent(() =>
                {
                    var picked = Core.Actions.EmailApps.Named(OpenClickyConfiguration.Settings.EmailApp)?.RawValue() ?? "auto";
                    return Ui.Card(Ui.Row(item.Title, item.Detail, query,
                        Ui.Picker(new[] { ("auto", L.T("Automatic")), ("gmail", "Gmail"), ("outlook", "Outlook") }, picked, choice =>
                        {
                            OpenClickyConfiguration.Update(shell => shell.EmailApp = choice == "auto" ? null : choice);
                            ShellSettingsRevision.NoteChanged();
                        }, 150)));
                }, Changes.Shell);
            case "clicky.fastVoice":
                return CompanionToggle(item, query, () => companion.IsRealtimeVoiceEnabled, companion.SetRealtimeVoiceEnabled, nameof(ICompanionSettings.IsRealtimeVoiceEnabled));
            case "clicky.alwaysListening":
                return CompanionToggle(item, query, () => companion.IsAlwaysListening, companion.SetAlwaysListening, nameof(ICompanionSettings.IsAlwaysListening));
            case "clicky.realtimeProvider":
                return new LiveContent(() => Ui.Card(Ui.Row(item.Title, item.Detail, query,
                    Ui.Picker(SettingsCatalog.RealtimeProviderChoices, SettingsCatalog.RealtimeProviderChoice(OpenClickyConfiguration.Settings.RealtimeProvider), choice =>
                    {
                        OpenClickyConfiguration.Update(shell => shell.RealtimeProvider = choice == "auto" ? null : choice);
                        ShellSettingsRevision.NoteChanged();
                        companion.RealtimeProviderChanged();
                    }, 170))), Changes.Shell);
            case "clicky.fastVoiceNeedsKey":
                return Ui.Card(Ui.Row(item.Title, item.Detail, query, Ui.Button(L.T("Add Key…"), () => actions.ShowSettings(DictationSettingsPage.Account))));
            default:
                return null;
        }
    }

    /// <summary>
    /// Who speaks the answers: Automatic, every voice there is a key or an account for, Kokoro and
    /// this PC; the line under it names who speaks now. Kokoro and this PC's voice each get their own
    /// rows under it, and "More voices" points at Keys & Account.
    /// </summary>
    private StackPanel SpeechVoiceRows(SettingsItem item, string query)
    {
        var voices = services.Services;
        var picker = voices.VoicePicker(Settings.Region);
        var stack = new StackPanel();
        stack.Children.Add(Ui.Card(Ui.Row(item.Title, L.F("Now: {0}", picker.NowSpeakingSentence), query,
            Ui.Picker(picker.Offered.Select(option => (option.Id, option.Title)), picker.PickedId, voiceId =>
            {
                voices.PickVoice(voiceId);
                ShellSettingsRevision.NoteChanged();
            }, 200))));
        if (AccountVoiceChoice.GalleryIsShown(OpenClickyConfiguration.HasAccountToken, SpeechVoiceChoices.Current()))
        {
            stack.Children.Add(AccountVoiceTiles.Card(voices, services.AudioPlayer, freeVoiceSpeaks: true));
        }
        if (picker.ShowsKokoroRows) foreach (var row in KokoroRows()) stack.Children.Add(row);
        if (!string.IsNullOrWhiteSpace(OpenClickyConfiguration.Settings.GeminiApiKey)) stack.Children.Add(GeminiVoiceRow());
        if (picker.ShowsSystemVoiceRow) foreach (var row in SystemVoiceRows()) stack.Children.Add(row);
        if (picker.HasMoreVoices)
        {
            var vendors = Settings.Region.OffersIndianOptions()
                ? L.T("OpenAI, ElevenLabs, Gemini, Google Cloud, Amazon Polly or Sarvam")
                : L.T("OpenAI, ElevenLabs, Gemini, Google Cloud or Amazon Polly");
            stack.Children.Add(Ui.Card(Ui.Row(L.T("More voices"), L.F("Add an {0} key under Keys & Account, and its voice shows up here.", vendors), query,
                Ui.Button(L.T("Add a Key…"), () => actions.ShowSettings(DictationSettingsPage.Account)))));
        }
        return stack;
    }

    /// <summary>Gemini's voice (with a Gemini key): which of its voices speaks, and a preview of it in the language Clicky speaks.
    /// The same voice speaks for the fast voice on Gemini.</summary>
    private UIElement GeminiVoiceRow()
    {
        var shell = OpenClickyConfiguration.Settings;
        var current = CloudVoiceRequests.GeminiVoiceFor(shell);
        var picker = Ui.Picker(CloudVoiceRequests.GeminiVoices.Select(voice => (voice.Name, $"{voice.Name} · {voice.Trait}")), current, name =>
        {
            OpenClickyConfiguration.Update(saved => saved.GeminiVoice = name);
            ShellSettingsRevision.NoteChanged();
            _ = services.Services.PreviewVoiceAsync("gemini");
        }, 200, maxWidth: 240);
        var language = ReplyLanguage.EnglishName(ReplyLanguage.CurrentCode);
        var detail = L.F("Gemini speaks {0} natively, without an English accent. Picking one says a line in it; the fast voice on Gemini uses it too.", language);
        if (ReplyLanguage.CurrentCode != "en" && SpeechVoiceChoices.FromStored(shell.SpeechVoice) != SpeechVoiceChoice.Gemini)
        {
            detail += L.F(" Pick “{0}” above for {1} answers in it.", SpeechVoiceChoice.Gemini.Title(), language);
        }
        return Ui.Card(Ui.Row(L.T("Gemini voice"), detail, "", Ui.HStack(8, picker, Ui.Button(L.T("Preview"), () => _ = services.Services.PreviewVoiceAsync("gemini")))));
    }

    /// <summary>Kokoro's rows: the download (progress, cancel, retry), then which speaker, a preview, and removing the download.</summary>
    private IEnumerable<UIElement> KokoroRows()
    {
        var kokoro = services.Services.Kokoro;
        var state = kokoro.State;
        switch (state.Kind)
        {
            case ModelDownloadState.Stage.NotInstalled:
                yield return Ui.Card(Ui.Row("Kokoro", L.F("An open voice model that runs on this PC, free and offline. {0} to download.", kokoro.DownloadSizeText), "",
                    Ui.Button(L.T("Download"), kokoro.Download)));
                break;
            case ModelDownloadState.Stage.Downloading:
                yield return Ui.Card(Ui.Row(L.T("Downloading Kokoro"), L.F("{0}% of {1}. Answers keep the current voice until it’s ready.", (int)Math.Round(state.Fraction * 100), kokoro.DownloadSizeText), "",
                    Ui.HStack(8, new ProgressBar { Width = 120, Maximum = 1, Value = state.Fraction }, Ui.Button(L.T("Cancel"), kokoro.CancelDownload))));
                break;
            case ModelDownloadState.Stage.Unpacking:
                yield return Ui.Card(Ui.Row(L.T("Unpacking Kokoro"), L.T("Almost there."), "", new Wpf.Ui.Controls.ProgressRing { IsIndeterminate = true, Width = 18, Height = 18 }));
                break;
            case ModelDownloadState.Stage.Failed:
                yield return Ui.Card(Ui.Row("Kokoro", state.Message, "", Ui.Button(L.T("Try Again"), kokoro.Download), SettingsLook.Danger));
                break;
            default:
                var language = ReplyLanguage.CurrentCode;
                var speakers = services.Services.KokoroSpeakers(language);
                var current = services.Services.CurrentKokoroSpeaker(language);
                UIElement speakerControls = Ui.HStack(8,
                    speakers.Count > 0
                        ? Ui.Picker(speakers.Select(speaker => (speaker.Id, speaker.Title)), current ?? "", speakerId =>
                        {
                            if (int.TryParse(speakerId, out var speakerNumber)) OpenClickyConfiguration.Update(shell => shell.KokoroSpeaker = speakerNumber);
                            ShellSettingsRevision.NoteChanged();
                            _ = services.Services.PreviewVoiceAsync("kokoro");
                        }, 180, maxWidth: 220)
                        : null,
                    Ui.Button(L.T("Preview"), () => _ = services.Services.PreviewVoiceAsync("kokoro")));
                yield return Ui.Card(Ui.Row(L.T("Kokoro voice"), L.T("The first answer after launch takes a few seconds while the model loads."), "", speakerControls));
                yield return Ui.Card(Ui.Row(L.T("Kokoro download"), L.T("About 400 MB in %LOCALAPPDATA%\\OpenClicky."), "", Ui.Button(L.T("Remove"), () =>
                {
                    kokoro.Remove();
                    if (OpenClickyConfiguration.Settings.SpeechVoice == "kokoro")
                    {
                        OpenClickyConfiguration.Update(shell => shell.SpeechVoice = null);
                        ShellSettingsRevision.NoteChanged();
                    }
                })));
                break;
        }
    }

    /// <summary>This PC's voice: which one, a preview, and where Windows downloads the better ones.</summary>
    private IEnumerable<UIElement> SystemVoiceRows()
    {
        var systemVoice = services.SystemVoice;
        var language = ReplyLanguage.CurrentCode;
        IReadOnlyList<Core.Platform.SystemVoiceInfo> installed;
        try { installed = systemVoice.Voices(language); }
        catch (Exception error)
        {
            AppLog.Write($"voice: couldn't list this PC's voices: {error.Message}");
            installed = [];
        }
        var pickedId = OpenClickyConfiguration.Settings.MacVoiceIdentifier;
        var current = installed.Count == 0 ? null : systemVoice.CurrentVoice(language, pickedId);
        var picker = Ui.Picker(installed.Select(voice => (voice.Id, voice.Name)), current?.Id ?? "", voiceId =>
        {
            OpenClickyConfiguration.Update(shell => shell.MacVoiceIdentifier = voiceId);
            ShellSettingsRevision.NoteChanged();
            _ = PreviewSystemVoiceAsync(voiceId);
        }, 200, maxWidth: 240);
        yield return Ui.Card(Ui.Row(L.T("This PC’s voice"), installed.Count == 0 ? L.T("No voice for this language is installed yet.") : L.T("Picking one says a line in it."), "",
            Ui.HStack(8, picker, Ui.Button(L.T("Preview"), () => _ = PreviewSystemVoiceAsync(OpenClickyConfiguration.Settings.MacVoiceIdentifier)))));
        yield return Ui.Card(Ui.Row(L.T("Better voices"),
            L.T("Windows downloads more natural voices once, then they run offline. Get Voices opens Settings › Time & language › Speech."), "",
            Ui.Button(L.T("Get Voices…"), () => Ui.OpenExternal("ms-settings:speech"))));
    }

    private async Task PreviewSystemVoiceAsync(string? voiceId)
    {
        try
        {
            var wav = await services.SystemVoice.RenderWavAsync(L.T("hi, i'm clicky. this is how i sound."), ReplyLanguage.CurrentCode, voiceId);
            await services.AudioPlayer.PlayToCompletionAsync(wav);
        }
        catch (Exception error)
        {
            AppLog.Write($"voice: preview failed: {error.Message}");
        }
    }
}
