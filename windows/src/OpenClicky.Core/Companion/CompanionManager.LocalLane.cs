// Port of CompanionManager.performLocalDecision (macos/OpenClicky/OpenClicky/CompanionManager.swift)
//
// A simple request ("open Notepad", "volume up", "thanks") is done here before anything is captured, sent or paused for:
// a typed one in every mode, a spoken one on the Ctrl + Win lane and standard hands-free. The fast voice hears for itself
// and is not part of this yet.

using OpenClicky.Core.Actions;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Dictation;
using OpenClicky.Core.LocalLane;
using OpenClicky.Core.Localization;
using OpenClicky.Core.Platform;

namespace OpenClicky.Core.Companion;

public sealed partial class CompanionManager
{
    /// <summary>The composer has just given the keyboard back: the window behind it is in front a moment later, and a
    /// scroll or a closed tab is for that window.</summary>
    private static readonly TimeSpan ComposerClosing = TimeSpan.FromMilliseconds(150);

    private readonly LocalLane.LocalLane localLane;

    private LocalLane.LocalLane MakeLocalLane() => new(services.DesktopActions,
        replyLanguage: () => ReplyLanguage.CurrentCode,
        assistantName: () => AssistantName.Current,
        FastLaneVocabulary.Bundled());

    /// <summary>Does <paramref name="transcript"/> here when it is a simple request; false leaves it to the AI.</summary>
    private bool TryLocalCommand(string transcript)
    {
        if (!DictationSettings.AnswerSimpleRequestsHere || localLane.Decide(transcript) is not { } decision) return false;
        // A new request ends the fast voice's reply, as one sent to it would.
        if (RealtimeVoiceClient.IsBusy) RealtimeVoiceClient.StopSpeaking();
        var cancellation = new CancellationTokenSource();
        currentResponseCancellation = cancellation;
        IsAskInFlight = true;
        _ = RunLocalDecisionAsync(transcript, decision, lastQuestionWasTyped, cancellation);
        return true;
    }

    private async Task RunLocalDecisionAsync(string transcript, LocalDecision decision, bool wasTyped, CancellationTokenSource cancellation)
    {
        var cancellationToken = cancellation.Token;
        VoiceState = CompanionVoiceState.Processing;
        AnsweringSourceName = L.T("this PC");
        ShowAskCaption(L.F("“{0}” · on this PC", transcript), 6);
        try
        {
            var sentence = "";
            var isSaid = !wasTyped;
            var didIt = true;
            switch (decision)
            {
                case LocalDecision.Reply reply:
                    sentence = reply.Sentence;
                    break;
                case LocalDecision.Perform perform:
                    if (wasTyped) await Task.Delay(ComposerClosing, cancellationToken);
                    var outcome = await desktopActionRunner.PerformAsync(perform.Action);
                    AppLog.Write($"local lane: {outcome.LogDescription}");
                    didIt = outcome.DidSomething;
                    if (didIt) LastSuccessfulQuickActionAt = DateTimeOffset.Now;
                    sentence = outcome.SpokenSentence;
                    // What did not work is always said: nothing else would show it.
                    isSaid = !didIt || (isSaid && !perform.IsQuiet);
                    break;
            }
            // It was done whether or not they have moved on since, so the next question may build on it.
            AddToConversation(transcript, sentence);
            RealtimeVoiceClient.AddAssistantNote($"I did that on this PC: {sentence}");
            if (cancellationToken.IsCancellationRequested) return;
            if (isSaid)
            {
                await SpeakWholeReplyAsync(sentence, cancellationToken);
            }
            else
            {
                if (didIt) services.Earcons.Play(DictationEarcon.Complete);
                ShowAskCaption(sentence, 3);
            }
        }
        catch (OperationCanceledException)
        {
            // They asked something else, or pressed esc.
        }
        catch (Exception error)
        {
            AppLog.Write($"local lane: failed ({error.GetType().Name})");
            if (!cancellationToken.IsCancellationRequested) ShowAskCaption(L.T("That didn't work. Try again."), 4);
        }
        finally
        {
            if (!cancellationToken.IsCancellationRequested)
            {
                IsAskInFlight = false;
                VoiceState = CompanionVoiceState.Idle;
                Overlay.ScheduleTransientHideIfNeeded();
            }
            if (currentResponseCancellation == cancellation) currentResponseCancellation = null;
        }
    }
}
