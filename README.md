# Yet Another Goose

A little chaos, a lot of personality. Yet Another Goose is an interactive 3D desktop companion for macOS that wanders around your screen, brings you memes, steals your cursor and talks back.

<p align="center">
  <img src="Resources/GoosePreview.png" alt="Yet Another Goose, a 3D desktop companion" width="420">
</p>

[**Download the latest release**](https://github.com/FoXonWave/Yet-Another-Goose/releases/latest) · [Changelog](CHANGELOG.md) · [Suggest an idea](https://github.com/FoXonWave/Yet-Another-Goose/issues)

## Meet your goose

- **A living desktop companion.** A fully rigged 3D goose walks, runs, looks at your cursor, sleeps, dances and leaves fading footprints. It can wander above or below windows, and you can pick it up and move it.
- **A little mischief.** The goose honks, steals your cursor and occasionally races off-screen to bring back a meme, GIF, joke or piece of advice. Its discoveries appear in movable native macOS windows.
- **Chat and create.** Double-click to start a conversation, ask follow-up questions or request a drawing through Apple's Image Playground. Saved conversations can be continued directly in Settings and include formatted code blocks, copy controls and Markdown previews.
- **Give it a personality.** Customize activity, sass, attentiveness, content frequency, plumage, size and sound. Choose from seven plumage options, including mallard, Canada goose and Mandarin duck patterns, and light, dark or system appearance. Pick from five named body sizes and proportions or a rigid rubber duck, and accessorize with twenty 3D hats. Earn QuackCoins through the goose’s antics, unlock accessories in the shop, or try one on for 30 seconds. Santa’s hat is free. QuackCoins are earned in-app only and never involve real payments. Tune the rounded white sticker outline, antialiasing and rendering resolution independently of its on-screen size.
- **Context-aware fun.** Optionally let the goose look at your active window or screen for relevant jokes, memes, GIFs and advice. Without permission, it still entertains you with random antics.

## Install

**Requirements:** macOS 26 or later on Apple Silicon. Apple Intelligence is optional; its availability depends on your system and region.

1. Download the DMG from [Releases](https://github.com/FoXonWave/Yet-Another-Goose/releases).
2. Open it and drag **Yet Another Goose** into **Applications**.
3. Launch the app. Open its menu bar icon to change settings or trigger actions.

The app is self-contained; no separate Python, Node.js or AI server is required for the default experience. Current public builds are ad-hoc signed, not notarized by Apple, so macOS may ask you to explicitly approve opening the app. Only open a copy from the official repository.

| Control | Action |
| --- | --- |
| Double-click the goose | Start a conversation |
| Right-click | Open the radial action menu |
| Drag the goose | Pick it up and move it |
| Menu bar icon | Actions, settings, updates and quit |
| ⌘G | Quit the app |

## Intelligence & privacy

The default AI is Apple's on-device Foundation Models. You can also configure ChatGPT subscription access, Ollama, LM Studio or an OpenAI-compatible endpoint for conversations. External services may have their own account, access, quota or billing requirements.

Screen observation is **off by default** and requires explicit consent and macOS Screen Recording permission. Recognition uses local ScreenCaptureKit and Vision OCR/image classification; screenshots and raw OCR are not stored or sent to external AI providers. Optional external contextual generation receives only approved broad topic labels and fixed tags after separate consent. Internet media searches use general search terms rather than screen content. Manual conversations with a remote provider send the text you enter, the goose's persona and limited conversation history to that provider.

Saved conversations can be reviewed and deleted in settings. Pause observation at any time; sensitive system surfaces and the goose's own windows are excluded where possible. No automatic privacy filter can guarantee that every sensitive item is recognized. Screen Recording permission may need to be granted again after an ad-hoc-signed update.

## Updates

The goose checks GitHub Releases shortly after launch and every 12 hours while running. A new version is installed only after your approval, with an independently signed release manifest and SHA-256 verification of the DMG. You can postpone or skip a version, and see download progress and each installation stage.

## Build from source

Requires Xcode with the macOS 26 SDK and Python 3 for icon packaging.

```sh
./build.sh
```

The build produces `dist/Yet Another Goose.app` and runs the built-in self-tests. For stable public macOS signing, use a valid Developer ID Application identity via `GOOSE_SIGN_IDENTITY` and notarize the release. Release packaging also requires Python's `ds_store` and `mac_alias`; keep the independent updater signing key outside the repository.

## Credits

Crafted by **[Vlad Gorokhov · FoXonWave](https://foxonwave.dev)**.

[Support the project](https://foxonwave.dev/#support) · [Sound recording credits](Resources/SOUND_CREDITS.md)
