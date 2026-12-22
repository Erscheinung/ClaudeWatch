# Contributor guidance

## Scope and layout

The git repository is this directory; the Xcode project and Watch sources are in `ClaudeWatch/`. Read the root README before changing interaction behavior. Preserve unrelated user changes and keep keys out of source and logs.

## Watch UX contract

- One tap begins recording; a second tap on the send arrow finishes and sends. Do not restore hold-to-talk instructions, long-press discovery, or unlabeled color-only state changes.
- Keep ready, microphone preparation, listening, processing, and answer-reading states distinct. Listening needs an explicit label, duration, send affordance, and orbit animation. Processing needs progress and cancellation.
- Answers must remain unobstructed. Use the bottom Ask control to start a new question directly. Open new answers at their beginning, not their last line.
- Keep the left-edge settings cue subtle but tappable and accessible. Preserve the right-swipe gesture and non-gesture access.
- Honor persisted Read aloud for automatic speech. Manual playback remains available with a Stop action. Render Markdown through `AnswerText` and derive speech using `SpeechText` (from `AnswerFormatting.blocks`).
- Use Dynamic Type, meaningful VoiceOver labels, adequate hit targets, and Reduce Motion/reduced-luminance handling. Animate only active states.
- Cancel microphone preparation, recordings, speech, and pending requests on backgrounding/disappearance or Settings entry. Ignore stale asynchronous callbacks. Remove temporary recording files. Preserve failed-request audio only for an explicit retry.
- Text voice mode uses Gemini transcription, so it needs a Gemini key even with other answer providers. Audio mode requires Gemini. Keep setup guidance consistent with actual behavior.
- Questions are currently independent; do not imply conversation memory unless the request pipeline is updated to provide it.
- Because `ClaudeWatch Watch App` declares `WKCompanionAppBundleIdentifier = com.Erscheinung.ClaudeWatch`, keep `ClaudeWatch iPhone App` included in the Watch scheme's build entries and installed on the paired iPhone so watchOS companion sync does not uninstall the Watch app after a few hours.

## Implementation and delivery

Use existing source files where practical; the Xcode project explicitly tracks sources. Keep response rendering shared instead of displaying assistant strings with raw `Text(String)`. Update README and setup help whenever controls change.

Follow the user's validation instructions and do not claim production or device validation without evidence. Report what was built, run, or tested and keep unrun checks marked pending.

## Related AWS sync

The owner's public repo `Erscheinung/Todoist-Apple-Calendar-Sync` (local: `~/Documents/Todoist-Apple-Calendar`) is a one-way Todoist → iCloud Calendar sync: a Lambda on a 15-minute daytime EventBridge schedule, with DynamoDB mappings and secrets in SSM. See CLAUDE.md, "Related project", for details. Treat it as a separate repo: deploy only with `scripts/deploy.sh` there, and keep secrets in SSM. Never commit tokens, passwords, AWS account IDs or personal identifiers to either public repo. ClaudeWatch must not hold AWS or calendar credentials.
