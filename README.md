# Murmure

Voice dictation for Mac that runs entirely on your device and lives in the notch. Hold a key, speak, release: the text is pasted into the active app. No account, no subscription, no usage limit. (*Murmure* is French for whisper.)

![The last dictation, opened with a click on the island](design/apercu-ile/p-dictee.png)

## What it does

- **Hold-to-talk dictation.** Hold the key to speak, release to paste. Two quick taps: hands-free mode. Esc cancels.
- **Several dictation keys.** One per keyboard if you like: Fn, Option, right Command, Control or a function key.
- **On-device AI cleanup.** Punctuation, capitalization, filler words removed, corrections applied ("no, I mean…"). You can set the tone for each app.
- **Paragraphs and lists.** Items you list become bullets, numbered steps become a numbered list, and an announced change of topic starts a new paragraph.
- **Output language.** Automatic: the text comes out in the language you speak, sentence by sentence, in English or French. Or always in English, or always in French: a sentence spoken in the other language is translated.
- **Automatic updates.** murmure checks GitHub once a day for a newer version, verifies its signature and installs it while you're away from your Mac. If you'd rather install updates with a click, change this in Settings > About.
- **Translated dictation.** A second key pastes the translation of what you say.
- **Audio files.** Drag a recording onto the island to transcribe it.
- **Safe pasting.** Text only goes into the app where the dictation started. If another app has come to the front, the text stays on the clipboard.
- **Retry.** Transcribe the last dictation again (even one canceled with Esc) from the menu or the palette, for example after switching engines. The audio stays in memory, never on disk.
- **Fix it everywhere.** In the palette, press ⌘E on a dictation to add a misheard word and its correct spelling to the dictionary.
- **Learns from your corrections.** When you correct the same word several times in pasted text, murmure suggests adding it to the dictionary.
- **And more.** Personal dictionary, searchable history, a shortcut to paste the last dictation again, music paused while you dictate, statistics. The interface follows your Mac's language (English or French).

Built for Quebec French mixed with English; it also works for dictating in English only.

The same dictation is available in [canif](https://github.com/fil-dum/canif), along with other tools around the notch. You only need one of the two.

## Privacy

Audio and text never leave your Mac. Transcription and cleanup run on the device. Murmure only goes online to check GitHub for a new version once a day, and to download the transcription model you choose, once, on first use. No tracking, no analytics.

## Requirements

- A Mac with Apple silicon.
- macOS 26 or later.
- Apple Intelligence turned on for AI cleanup. Without it, only the simple rules apply (filler words, dictionary).
- No notch needed: on a display without one, a pill appears at the top of the screen while you dictate.

## Installation

1. Download `Murmure.zip` from the **Releases** section of this repository and unzip it.
2. Drag `Murmure` to your Applications folder, then open it.
3. macOS blocks the first launch because the app isn't notarized by Apple (that requires a paid developer account). Open System Settings > Privacy & Security, scroll down to the message about Murmure and click **Open Anyway**.
4. The welcome assistant asks for two permissions: Microphone (to hear you) and Accessibility (to detect the key and paste the text).
5. The transcription model downloads on first launch.
6. If you dictate with the Fn key: in System Settings > Keyboard, set "Press 🌐 key to" to **Do Nothing**. Otherwise, tapping Fn opens the emoji picker.

If step 3 shows nothing, this command removes the block:

```bash
xattr -dr com.apple.quarantine /Applications/Murmure.app
```

Murmure has no Dock icon: look for the "m" in the menu bar.

## Transcription engines

| Engine | By |
|---|---|
| Parakeet Ultra (default) | [FluidAudio](https://github.com/FluidInference/FluidAudio) |
| Parakeet TDT v3 | FluidAudio |
| Whisper large-v3 turbo | [WhisperKit](https://github.com/argmaxinc/WhisperKit) |
| Apple (SpeechTranscriber) | macOS |

Cleanup, formatting and translation use the language model built into macOS (Foundation Models).

## Building from source

You need Apple's command line tools (`xcode-select --install`) or Xcode.

```bash
scripts/bundle.sh release
```

The app is assembled in `build/Murmure.app`. The script signs it with the "Murmure Dev" identity if it's in your keychain, and with an ad hoc signature otherwise. With an ad hoc signature, macOS asks for the Accessibility permission again after every build.

To run the tests:

```bash
scripts/test.sh
```

`murmure-bench` compares the engines on a folder of recordings and measures cleanup (`swift run murmure-bench`).

The code comments are in French.

## Known limitations

- This is a personal project, provided as is.
- The output language only distinguishes between English and French. The Apple engine listens to one language at a time.
- Translation uses Apple's small on-device model: it's accurate enough, not polished.
- A new paragraph only starts when you announce the change of topic ("by the way", "another thing", "anyway").

## Name

This project is not related to [Murmure by Kieirra](https://github.com/Kieirra/murmure), another local dictation app, for Windows and Linux.

## License

MIT. See [LICENSE](LICENSE). FluidAudio and WhisperKit have their own licenses, included with the app in `Contents/Resources/LICENCES.txt`.
