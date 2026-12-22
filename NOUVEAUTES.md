# What's New

## 0.3.1

Two fixes, both by [@ldubreuil04](https://github.com/ldubreuil04), murmure's first outside contributor. Thank you!

- Fixed: after a long dictation, a slow app no longer receives your previous clipboard instead of the text ([#2](https://github.com/fil-dum/murmure/pull/2)).
- Fixed: a word you correct just before sending a message now counts as a correction ([#3](https://github.com/fil-dum/murmure/pull/3)).

Requires a Mac with Apple silicon and macOS 26 or later.

## 0.3.0

- New island: redesigned animations, Compact and Standard sizes, and the last dictation opens with a click.
- Learns from corrections: when you correct a pasted word several times, murmure suggests adding it to the dictionary, or adds it on its own.
- The dictionary also recognizes variants that sound the same.
- Redesigned palette and settings.
- The microphone restarts on its own when it fails to start, for example after being plugged back in.
- Removing a word from the dictionary or an app no longer crashes murmure.
- Automatic updates: one check a day, installed while you're away from your Mac. A switch in Settings > About lets you install with a click instead.
- The same dictation is now available in [canif](https://github.com/fil-dum/canif), along with other tools around the notch.

Requires a Mac with Apple silicon and macOS 26 or later.
