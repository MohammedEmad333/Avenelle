# Avatar animation states

| State | Application signal | Visual behavior |
|---|---|---|
| Idle | No active capture, playback, generation, or actionable voice error | Neutral resting pose with an occasional blink and slight rise. Empty-chat and settings poses can use a modest cheerful expression. |
| Listening | Native recognition readiness for the current capture | Teal ring pulse and the existing microphone-active text. |
| Transcribing | Voice capture end or user-initiated finish | Static portrait and transcribing text. |
| Thinking | A live chat or voice generation is in progress | Halo pulse. |
| Speaking | Current Android TTS utterance has started | Approximate mouth cycle and playback text until completion, cancellation, or failure. |
| Interrupted | User interruption or cancellation confirmed by the current turn or voice controller | Static, closed mouth. Existing cancellation feedback remains visible. |
| Muted | User has muted the active dialogue microphone | Closed mouth and microphone-muted text when capture, generation, and playback are inactive. |
| Offline | A voice or chat operation reports offline or timeout | Static portrait or offline icon. |
| Error | An eligible operation fails | Static portrait or error icon. Existing error text describes the cause. |

Permission prompts, TTS initialization, and microphone startup keep distinct textual labels. A muted microphone can coexist with permitted playback. The portrait never provides a success claim.

Neutral and cheerful modes change the mouth pose. Motion-disabled mode keeps the selected static pose and status text. The fallback uses localized statuses and static Flutter icons.
