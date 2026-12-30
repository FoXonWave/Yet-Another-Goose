# Changelog

Notable changes to Yet Another Goose. Upcoming changes are listed under **Unreleased** until a release is published.

## Unreleased

## 0.23.4 — 2026-12-30

- Seal the body mesh ends of feathered and rubber ducks to eliminate tiny holes at the tail, preserving morphology, UVs and skinning.
- Replace press dimming on custom buttons with a subtle scale animation, align the settings sidebar with the content margin, and softly fade scrolling content only at the top edge, with two-sided fades for an overflowing sidebar.
- Rewrite the author introduction and replace plain resource links with accessible, responsive link cards.

## 0.23.3 — 2026-12-30

- Blend the native macOS titlebar with the selected settings theme while keeping the standard window controls.
- Extend the illustrated interface to the right-click interaction menu with raised ribbons, enamel-style icons, the same light/dark palette, and compact-screen scaling.

## 0.23.2 — 2026-12-30

- Added an optional storybook settings skin with parchment textures, ribbon section headers, botanical accents and warm light/dark palettes. Switch back to the classic UI at any time without changing other preferences. The ribbons are rounded and folded with raised surfaces; illustrated glyphs and five randomly distributed botanical ornaments add depth and variety.
- Correct skeletal neck deformation across custom body proportions with independently weighted neck bones and rigid head poses, including smooth transitions into and out of sleep.
- Redesign all five setup wizard screens with aligned cards, compact navigation, clearer explanations, live settings application, and responsive layouts that keep the default window uncluttered.
- Smooth off-screen delivery movement with continuous varied curves, gradual acceleration and deceleration, and safer multi-display routing.
- Add a brief panic run when a cursor catches the goose leaving muddy footprints, and occasional hide-and-peek scenes at exposed display edges with a bounded return time.
- Add an occasional boombox dance with rising musical notes and an original short tune; make idle animations slightly more frequent.
- Show acquisition dates in the wardrobe and sort by rarity or acquisition date. New purchases and capsule rewards record their dates; existing undated items remain undated.
- Add a local statistics screen with collection, favorite hat, cursor theft, separate content counters, steps, movement distances, naps, honks and running time.
- Refine settings with rounded navigation and softer surfaces, fewer outlines, and preserved rarity and selection accents.
- Sculpt real head recesses into 39 closed hats while preserving their silhouettes and fit. Refresh the shop and capsule previews from the corrected geometry.

## 0.23.1 — 2026-12-30

- Give the sage a longer, sculpted Old Master beard with swept moustaches.
- Add ten independent rubber-duck sizes, retaining the selected size when switching species.
- Align the hat-shop sorting label with its picker and add an optional standalone 3D hat preview for every accessory.

## 0.23.0 — 2026-12-30

- Add a five-step first-run setup wizard with naming, optional features, graphics presets, appearance, and behavior. Resume the saved wizard after macOS screen-recording permission requires a restart.
- Add General settings for feature availability, graphics quality, adjustable shadow strength, and the settings theme. Disabled features disappear from action menus and can be enabled again without deleting their settings or unlocked hats.
- Add two intermediate goose body sizes and a customizable body with independent size, age, plumpness, and neck-length controls. Older geese have longer necks, the largest goose is rounder, and the sage grows a beard.
- Move the rubber duck into species and plumage, give its custom-color tile a seven-color preview, add four patterns including Siamese-style shading, and make the idle rubber duck gently bob on the water. Pattern colors can be edited independently for every base color, and rubber-duck colors have their own settings card.
- Preserve the full soft shadow in all accessory previews; add five shadow-quality levels and smoother sticker outlines that are composited independently from the shadow.
- Animate QuackCoin rewards drifting upward and fading out above the goose.
- Rework the proportions, silhouette and details of twenty accessories, including a sculpted cowboy hat, longer wizard and witch hats, a full-head knight helmet, and a more substantial UFO and cake. Add a mallard helmet accessory with a larger single golden bill, smooth head, and extended white neck collar, a smoothly connected traffic cone, and gentle animated halo and crown effects.
- Raise the capsule cost to 75 QuackCoins. Keep rarities unchanged and raise uncommon, rare, epic and legendary prices by 25%, 50%, 100% and 250% respectively; the crown costs 6,666. Add shop sorting by rarity and price in both directions.
- Simplify the menu-bar menu to settings, the hat shop with the current balance, versioned update checks, cleanup, queue clearing, visibility, and exit, plus a direct conversation shortcut; other goose interactions remain in the right-click menu.
- Rebalance virtual QuackCoin rewards to one coin per five minutes, six for a cursor theft, and three for delivered content. New wallets start with 250 coins; earning stops at 6,666, with a gentle reminder to spend, wallet capacity indicators, and no loss of existing balances.
- Keep the latest 100 action history entries, omitting context and search fields when not applicable.
- Celebrate a finished capsule roll with two to six rarity-colored firework volleys behind the cabinet, honoring reduced-motion settings.
- Fix repeated edge teleportation caused by invalid desktop targets. Recover locally, clear stale goals after cursor pranks, and route safely between connected displays.
- Keep the goose’s latest response visible when continuing a conversation, with the input directly below the answer or image.

## 0.22.1 — 2026-12-30

- Correct the Blender OBJ axis convention for all 53 accessories so goggles, eyes, beaks, badges and visors face the goose's bill.
- Rework the Teemo-inspired scout cap with layered red goggles, leather straps, contrast edging and a shaped blue feather.
- Remove the circular bases from bunny and cat ears; give the ears their own sculpted shape.
- Remodel the cake, UFO, kasa, Panama, headphones, knight helmet, detective cap, traffic cone and fly agaric with new silhouettes, layered details and improved fit.
- Give individual accessories distinct wearable proportions, including larger wizard, witch and scout hats; regenerate the shop and capsule previews.
- Add regression checks for front-facing features and platform-free ears.

## 0.22.0 — 2026-12-30

- Expand the live rendering canvas to preserve tall hats and soft shadows throughout movement without changing the logical model size.
- Add custom sticker-outline colors; composite outlines at the actual display pixel scale, with bicubic upsampling and Lanczos supersampling for non-Retina and HiDPI displays.
- Add twelve rubber-duck colors, a custom color picker, and five patterns with independently configurable accent colors and 3D previews.
- Refine all 53 wearable accessories in Blender with smooth geometry, sculpted seams, trim and hardware, a hollow gem-set crown, and improved head-specific mounting.
- Add 33 further 3D accessories, including frog, ushanka, traffic cone, nine class-inspired Team Fortress 2 hats and 21 additional designs; show rarity-tinted backgrounds and borders in the shop and wardrobe.
- Vary water wake spacing, curves and opacity for the swimming rubber duck.
- Increase paid accessory prices by 50%; the crown costs 3,333 QuackCoins. Previously unlocked hats and the free Santa hat are unchanged.
- Add a virtual 50-QuackCoin capsule machine with five visible rarity tiers, no duplicate rewards, real 3D cabinet and physics-driven capsule pile, animated physical dispensing and reveal, and atomic local reward persistence.
- Add a red-and-white cabinet, animated coin insertion, a skippable 3–7 second rarity reel, base-anchored cabinet rocking, rotating rarity-colored light ribbons, synchronized dispensing, and explicit collect or roll-again actions.
- Add temperament-dependent reactions to manually closed delivered windows, with a brief anger effect and optional autonomous cursor pursuit. Automatic eviction, sleep, and disabled cursor pranks never trigger it.
- Simplify technical cursor-prank copy.

## 0.21.1 — 2026-12-30

### Fixed
- Corrected vertical orientation of the live Metal overlay at non-native render scales and when a sticker outline is enabled.
- Skipped updates are no longer offered again, including on a manual check.

### Changed
- Render resolution now ranges from 50% to 150%, including supersampling.
- Quiet hourly background release checks and the current version displayed in the Settings sidebar.
- The rigid rubber duck floats with gentle rocking and a fading directional water wake instead of a walking animation.
- Autonomous successful cursor theft earns 15 QuackCoins; delivered content earns five. Explicitly commanded antics earn one third, with fractional remainders saved locally.

## 0.21.0 — 2026-12-30

### Added
- A seventh plumage option inspired by the Mandarin duck, with curved, layered feathers, detailed plumage and a shorter neck.
- A configurable white, rounded sticker-style outline around the goose (0–12 px).
- Twenty 3D wearable hats and accessories, plus a no-hat option; move with the head and fit all body styles.
- QuackCoins: earn one per running minute, 30 for a successful cursor theft, and five per delivered meme, GIF, joke or tip. The local wallet preserves purchases, balance and equipped hat across updates; Santa’s hat is free, all others cost 15–500 coins, and 30-second try-ons never spend coins.
- Five named size and body proportion presets, from a tiny duckling to a plump goose, with size-specific animation tempo, plus a separate rigid rubber duck.
- Continue saved chats directly from the conversation history in Settings, with a shared, consent-aware provider flow.
- Adjustable rendering antialiasing and percentage-based render resolution.
- Visible download and installation progress during an approved update.
- An About section and menu action with links to the author, website, support and project issues.
- A clickable FoXonWave credit in Settings.

### Changed
- Ambient thinking is animation-only; textual progress appears in chat.
- Idle animations happen more often and include a short post-nap wake-up routine.
- Reworked breakdance into a full backspin with a foot push and two rotations.
- Moved the local conversation-history note out of the composer.
- The README now focuses on installation, features, controls and privacy in English.
- Release documentation and the changelog are maintained in English.
- The author's name uses its Latin spelling, Vlad Gorokhov.

## 0.20.0

- Refined the six plumage options: white, light gray, yellow, mallard, Canada goose and black with white eyes.
- Added bone-bound patterned plumage, distinct bill and foot materials, and actual model thumbnails.
- Added a one-time, short-lived continuation of explicitly enabled local observation after an accepted in-app update, subject to macOS permission verification. Ordinary launches still leave observation off.
- Added optional Developer ID Application signing for builds. Ad-hoc signing may invalidate Screen Recording permission between versions.

## 0.19.0

- Replaced the goose's calls with four variations of the owner-provided sound recording; separated master, honk and speech volume.
- Added the Appearance section, six colors, size, footprints and system/light/dark themes.
- Added five rare skeletal idle animations: breakdance, stretch, waltz, hops and preening.
- Improved burrowing and emergence animations.
- Added separate content priorities for jokes, memes, GIFs and advice in personality-driven mode; manual frequency settings remain independent.
- Updated the greeting and introduced occasional settings tips.

## 0.18.0

- Improved local contextual recognition using Vision image classification and OCR together, including cats, dogs, birds, rabbits, wild animals, astronomy, cars, sports and gardening.
- Grounded jokes, tips and media in the recognized subject, with topical text fallback instead of unrelated images.
- Kept external searches limited to approved general terms.

## 0.17.0

- Opened Image Playground in a standalone, cancellable native window, with system appearance and available external styles managed by Apple.
- Added two CC0 goose recordings (superseded in 0.19.0).
- Added automatic model discovery, model selection and explicit connection tests for Ollama, LM Studio and compatible servers.
- Added code syntax highlighting, copying and Markdown preview/source toggles in chat and conversation history.

## 0.16.0

- Refined dialogue bubbles with two dots pointing toward the beak and enlarged the Settings window.
- Improved ChatGPT streaming-response compatibility and privacy-safe error diagnostics.
- Added permission continuation after a required initial Screen Recording restart.
- Added a separately consented choice of contextual AI provider, limited to approved topic labels and tags. Default context recognition and generation remain local.

## 0.15.0

- Added ChatGPT subscription sign-in using the official OAuth flow, plus Ollama, LM Studio and OpenAI-compatible providers for explicitly initiated conversations.
- Added provider configuration, model selection, and local credential storage; manual remote conversations require a provider-specific choice.
- Improved active-window observation by ignoring the goose's own windows.
- Added content priority selection, separated Personality and Sound settings, volume control and a random-only advice option.

## 0.14.0

- Removed Apple Private Cloud Compute and obsolete cloud model preferences; retained Apple Intelligence on-device processing, Image Playground, personas and saved conversations.

## 0.13.0

- Clarified that the persona field describes the goose, not its owner.
- Simplified conversation bubbles and added idle dance, thinking and talking animations.
- Added a compact drawing canvas leading to the official Image Playground interface.
- Reorganized Settings and added observation status indicators and creator credit.

## 0.12.0

- Added model routing and Apple Intelligence mode settings (cloud mode later removed in 0.14.0).
- Added Image Playground conversation attachments and saved images.
- Displayed actual processing stages and elapsed time.
- Added a Settings action to quit the app.

## 0.11.0

- Added anchored conversations above the goose and local, deletable conversation history.
- Added configurable activity and attentiveness levels.
- Added separate timers and enable/disable controls for jokes, memes, GIFs and advice.

## 0.10.0

- Added six frequency levels and six sass levels.
- Added separate random, contextual and mixed sources for automatic content and privacy-limited search history.
- Added the radial right-click menu, double-click conversation and configurable persona.
- Added signed GitHub release updates, skip-version controls and a verified DMG fallback.
- Improved neck articulation, sleep pose and backward-walking footprints.

## Earlier prototypes

- **0.9:** Named the app Yet Another Goose, added a DMG installer, settings, priority-based action queue, consent for full-screen observation and diverse trending GIFs.
- **0.8:** Added a real animated-model shadow, expanded gaze range, smoother cursor pursuit, contextual GIF action and 30-second to 5-minute naps.
- **0.7:** Added skeletal body, neck and head animation, articulated legs, distance-based footsteps and independent head movement when lifted.
