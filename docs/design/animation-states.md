# Avatar animation states

| State | Application signal | Visual behavior |
|---|---|---|
| Idle | No active capture, playback, generation, or actionable voice error | Gentle smile with an occasional blink. |
| Listening | Native recognition readiness for the current capture | Attentive face, one teal ring pulse and the existing microphone-active text. |
| Transcribing | Voice capture end or user-initiated finish | Static attentive face and transcribing text. |
| Thinking | A live chat or voice generation is in progress | Eyes look up to one side, with one teal ring pulse. |
| Speaking | Current Android TTS utterance has started | Approximate mouth cycle, an occasional blink, a pulsing teal ring and playback text until completion, cancellation, or failure. |
| Interrupted | User interruption or cancellation confirmed by the current turn or voice controller | Static neutral face, closed mouth. Existing cancellation feedback remains visible. |
| Muted | User has muted the active dialogue microphone | Neutral face, closed mouth and microphone-muted text when capture, generation, and playback are inactive. |
| Offline | A voice or chat operation reports offline or timeout | Static concerned face. |
| Error | An eligible operation fails | Static concerned face. Existing error text describes the cause. |

Permission prompts, TTS initialization, and microphone startup keep distinct textual labels. A muted microphone can coexist with permitted playback. The portrait never provides a success claim.

A change of state blends between faces over 180 ms. Motion-disabled mode switches at once and keeps a static face and status text. If the images cannot be loaded, the earlier vector portrait is used, where neutral and cheerful modes change the mouth. If that fails too, or the portrait is hidden, the app shows localized statuses and static Flutter icons.

The 3D character in voice conversations follows the same states. She stands relaxed when idle, tilts her head while listening or transcribing, looks up to one side while thinking, gestures with moving lips while speaking, and looks concerned when offline or after an error. Her lip movement is approximate, like the portrait's.
