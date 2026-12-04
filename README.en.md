<p align="center">
  <img src="Resources/logo.png" width="160" alt="ScreenInk logo">
</p>

<h1 align="center">ScreenInk</h1>

<p align="center">A macOS menu bar app for drawing on top of your screen</p>

<p align="center"><a href="README.md">한국어</a> · <b>English</b></p>

<p align="center"><img src="docs/images/demo-en.gif" alt="A 28-second demo. Over an app window: a pen circle and a quick arrow, highlighter, numbers, a rounded rectangle, an arrow and text, then a right-drag erase. After that come the prism laser, the spotlight and a whiteboard diagram. The tool panel sits on the left."></p>

Draw pens, arrows, shapes, text and numbers over whatever is on screen while you present or record. Scrolling still reaches the app underneath while you draw, so you can point with the laser and scroll a document at the same time. The interface comes in English and Korean and follows your Mac's language.

## Features

- **Drawing**: pen, highlighter, line, arrow, rectangle, rounded rectangle, circle, ellipse, text and numbers (each click adds 1, 2, 3…). Rectangles and circles can be tinted or solid filled. Drag with the right button to erase with any tool. Move tool and 200 undo steps per screen
- **Laser**: a pen whose tail fades 0.25 s after you draw it. Ten gradients like aurora, champagne, rose gold, black & white and terminal green, adjustable transparency, neon glow, and falling stars, snow, glitter, code symbols or 0s and 1s
- **Presenting**: spotlight (only the area around the cursor stays lit), cursor ring (a ring around the cursor, even with drawing off), whiteboard
- **Pin drawings**: drawings stay on screen while clicks pass through to the app underneath. Hold `⌃` (Control) to draw again
- **Use the app below while drawing**: in drawing mode, scrolling still goes to the app underneath, so you can point with the laser while you scroll a document. `⌃`-click clicks the app underneath
- **Colors**: an 8-slot palette, per-slot transparency, 8 preset palettes
- **Shortcuts**: you can rebind every action. Keys are stored by physical position, so they work under any input source
- **Export**: copy only what you drew as a transparent PNG, or save it to `Pictures/ScreenInk`. After saving you can jump straight to the file in Finder
- **Multiple displays**: each display gets its own canvas. Unplug a display and plug it back in, and its drawings come back
- **Built-in hints**: hover over any icon in the tool panel and its name, shortcut and a one-line tip appear right next to it. The first launch also shows a one-page guide; the `?` button in the settings panel opens it again
- **English and Korean**: the app uses Korean when your Mac's language is Korean and English otherwise. To pick a language for this app alone, go to System Settings → General → Language & Region → Applications

## Install

You need macOS 14 (Sonoma) or later. The app has no Apple developer signature, so there is no prebuilt download. The install script builds it on your Mac instead, and macOS opens apps you built yourself without a Gatekeeper warning.

Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/logcat-io/screen-ink/main/install.sh | bash
```

The script:

1. Checks your macOS version and the Xcode Command Line Tools. If the Command Line Tools are missing, it opens Apple's installer and stops. Run the same line again once that finishes. You don't need the Xcode app.
2. Downloads the source to `~/.screen-ink`, or pulls the latest if it's already there.
3. Builds the app, copies it to `~/Applications/ScreenInk.app` and launches it. It never uses sudo.

To update, run the same line again. To uninstall, run `bash ~/.screen-ink/install.sh --uninstall`.

If you already cloned the repo, run `./install.sh` from that folder.

### Install with Claude Code

Tell Claude Code:

> Install https://github.com/logcat-io/screen-ink

`CLAUDE.md` in the repo has the steps. Claude runs the script above and asks you to click through the Command Line Tools installer if it appears.

### Build it yourself

```sh
git clone https://github.com/logcat-io/screen-ink.git
cd screen-ink
./build.sh            # stops at build/ScreenInk.app
./build.sh install    # also copies it to ~/Applications
```

The build breaks if the Command Line Tools default to an SDK newer than the compiler. `build.sh` picks the SDK that matches your compiler to avoid this. To choose one yourself, pass it in: `SDKROOT=/path/to/MacOSX26.5.sdk ./build.sh`.

## Getting started

1. Launch the app. An arrow-stroke icon appears in the menu bar. It has no Dock icon. The first launch also opens a short guide.
2. Press `⌃⌥D` or left-click the icon to start drawing. The tool panel appears on the left.
3. Draw with the mouse. To stop, press `Esc` or `⌃⌥D`, or click ✕ at the bottom of the panel.

In drawing mode a transparent layer covers the whole screen, menu bar and Dock included, so you can't click the menu bar icon. Use the keys to leave.

### Settings panel

<img src="docs/images/settings-en.png" width="420" align="right" alt="Settings panel: Pin, Whiteboard, Spotlight and Cursor ring tiles, laser style, per-tool sizes, shape fill and colors, preset palettes">

Right-click the menu bar icon (or `⌃`/`⌥`-click it) to open the settings panel below it. While drawing, click the gear (⚙) in the tool panel or right-click an empty spot on it, and the settings panel opens beside the tool panel. Click outside or press `Esc` to close it.

- Tiles along the top: Pin, Whiteboard, Spotlight, Cursor ring. Each tile shows its shortcut, and an active tile fills with the accent color
- Pen & shapes: separate sizes for pen, highlighter, laser, shapes and text & numbers (the row for your current tool is highlighted), shape fill, 8 colors, edit the current color, open the color editor
- Laser style: color, neon glow, effect, and below them transparency and fade timing
- Palettes: 8 preset palettes
- Bottom row: clear all, save PNG, shortcuts, open at login, quit
- `?` at the top right: opens the getting-started guide again

| Icon | State |
|---|---|
| Arrow stroke | Idle |
| Arrow stroke + dot | Pinned. Your drawings stay on screen |
| Arrow stroke in a filled square | Drawing |

<br clear="right">

## Tools

The top of the tool panel holds eight tools, two to a row: pen, highlighter, laser, shapes, text, numbers, eraser and move. Hover over an icon and its name, shortcut and a one-line tip appear right beside it.

Line, arrow, rectangle, rounded rectangle, circle and ellipse share the **Shapes** button (the one with a small triangle in its corner). Click it to switch to the shape you used last and open the shape picker next to the panel. Click another shape there to switch and close it, or pick a fill for rectangles and circles in the bottom row. The picker also closes when you start drawing.

Below the tools sit Spotlight, Whiteboard and Pin. Click the pin to stop drawing and keep your drawings on screen. Clicks go straight to the app below. Then come the 8 colors, size −/+, undo/redo, and clear, settings and stop.

You can rebind every key. These are the defaults.

| Key | Tool | Notes |
|---|---|---|
| `P` | Pen | Freehand. With a tablet pen, pressure changes the width |
| `M` | Highlighter | A wide translucent band (22 pt by default, 6–80 pt). It doesn't get darker where one stroke crosses itself. Hold `Shift` for a straight horizontal, vertical or 45° line, handy for underlining. Colors that are already translucent, like the highlighter palette, keep their own transparency |
| `V` | Laser | Draws like a pen, then fades from the oldest part first. The cursor turns into a dot in the laser color instead of a crosshair |
| `L` | Line | |
| `A` | Arrow | |
| `R` | Rectangle | Hold `Shift` for a square |
| `⇧R` | Rounded rectangle | |
| `O` | Circle | Always round, whichever way you drag |
| `⇧O` | Ellipse | Hold `Shift` for a circle |
| `⇧F` | Shape fill | Cycles rectangles and circles through outline → tinted → solid. The shape picker and the settings panel do the same |
| `T` | Text | Type where you click. `↩` confirms, `Esc` cancels |
| `N` | Numbers | Each click stamps the next number (1, 2, 3…) in a circle. Erase or undo a number and counting resumes after the highest one left. Size follows the text size |
| `E` | Eraser | Removes any drawing it touches, whole. With any other tool, drag with the right button to erase |
| `H` | Move | Drag a drawing to a new spot |
| `F` | Spotlight | Darkens everything except the area around the cursor. It works only in drawing mode and turns off when you stop drawing |
| `C` | Cursor ring | Puts a ring around the cursor. It stays when you stop drawing |

### Modifiers that work with any tool

You can't rebind these.

- Hold `⌥` when you lift the pen to add an arrowhead to the end of the stroke.
- Drag with the right mouse button to erase, whatever tool you have. On a trackpad, press with two fingers and drag. The eraser end of a tablet pen does the same.
- Drag with `Shift` held to snap lines to 45° steps and keep rectangles and ellipses square or round.
- Hold `⌥` while drawing a rectangle or circle to grow it from the point you pressed.
- With the move tool you can grab a translucent or solid shape anywhere inside it.
- `⌃`-click to click through the drawing layer to the app below. Use it to press one button and keep drawing. Clicks pass through only while you hold `⌃`, and holding a mouse button down never switches it mid-drag. The app you click comes to the front, and the drawing layer takes keys back when you draw again. While pinned, `⌃` works the other way and lets you draw. The app below receives a `⌃`-click, so some apps open their right-click menu.
- Plain scrolling scrolls the app underneath. The drawing layer lets the mouse through while you scroll and takes drawing input again 0.35 s after you stop, so you can point with the laser while you scroll a document or move through slides. The first scroll step goes to the drawing layer to switch it over.
- Scroll with `⌥` held to change the current tool's width (1–40, or 6–80 for the highlighter). With the eraser it changes the eraser size; with the spotlight on, the spotlight radius. The −/+ buttons in the tool panel work the same way.

### Editing

| Key | Action |
|---|---|
| `-` `+` (also `=` and the keypad), or `[` `]` | Thinner / thicker for the current tool. Pen, highlighter, laser, shapes (line, arrow, rectangle, circle) and text & numbers each keep their own width, so widening the highlighter leaves the pen alone. Applies to the stroke you're drawing right now and shows the new width next to the cursor. Steps by 1 up to 10 pt, by 2 up to 20 pt, then by 4 (twice that for the highlighter). With the eraser it changes the eraser size; with the spotlight on, the spotlight radius |
| `⌘Z` / `⇧⌘Z` | Undo / redo (200 steps per screen) |
| `⌘⌫` | Clear this screen |
| `⇧⌘⌫` | Clear every screen |
| `W` | Whiteboard. Draw on a white background |
| `⌘C` | Copy the drawing to the clipboard |
| `⌘S` | Save the drawing to `Pictures/ScreenInk` as `ScreenInk <date> <time>.png` (the folder is created if needed). A note in the bottom-right corner offers to show it in Finder |
| `⌘I` | Change the current color in the color panel |
| `⌘,` | Open the settings panel next to the tool panel |
| `Esc` | Leave drawing mode |

### Laser style

| Key | Action |
|---|---|
| `⇧V` | Next laser color (current color → prism → … → terminal → back to the start) |
| `⌥V` | Next laser effect (none → stars → snow → glitter → code → 0·1 → back to the start) |
| `⌃V` | Toggle neon glow |

The cursor ring and laser style keys show the new value next to the cursor for a moment.

`⌘C` and `⌘S` export only your drawing as a transparent PNG and skip the screen behind it. With the whiteboard on, the white background goes in too. The app never captures the screen, so it doesn't need screen recording permission.

## Pin drawings

### When to use it

Use it when you need to keep working in an app while you explain something. Say you're sharing your screen: you circle a button ("click this"), then actually click it, and the circle stays put. In plain drawing mode the transparent layer covers the app underneath, so only a `⌃`-click reaches it, and leaving drawing mode hides your drawings. Pinning sits between the two.

1. Press `⌃⌥D` to start drawing and circle the button.
2. Click the pin in the tool panel or press `⌃⌥P` to pin your drawings. Drawing mode ends right away, the circle stays, and the app takes clicks as usual.
3. To add more, hold `⌃` (Control) and drag.
4. When you're done, press `⌃⌥P` again to unpin. If you pinned while drawing, you're back in drawing mode; otherwise your drawings hide. To delete them, press `⌘⌫` in drawing mode.

If you press Esc after drawing with `⌃` while pinned, ScreenInk unpins and hides your drawings.

Drawings stick to a fixed spot on the screen. If you scroll the app underneath, they don't move with it.

### How it works

While pinned, your drawings stay on screen after you leave drawing mode, and clicks go through them to the app below. You have two ways to draw:

- Hold `⌃` (Control) and drag. The canvas takes input only while you hold the key. If you let go of the key mid-stroke, the stroke continues until you release the mouse button. Drag with the right button to erase.
- Press `⌃⌥D` to enter drawing mode, draw, then press `Esc`. Your drawings are still pinned, so they stay.

Pinning from drawing mode ends drawing mode, so your drawings stay and clicks go straight to the app below. When you pin, a short version of these instructions appears next to the cursor for 3 seconds. If you leave drawing mode while pinned, a note explains why your drawings stay and which key unpins them. Pinning survives a relaunch, so if drawings won't go away, check the menu bar icon for a dot.

## Cursor ring

The cursor ring helps viewers follow the cursor in a presentation or recording. It is a lightly filled circle with a yellow rim and a thin dark outline, so it shows on light and dark screens. Once on, it stays visible with drawing off, and clicks pass straight to the app below. It starts off each time you launch the app.

- Anywhere: `⌃⌥H`
- While drawing: `C`
- The Cursor ring tile at the top of the settings panel

## Laser

Use the laser to point at something during a talk and let it disappear. Pick it with `V` or the button to the right of the pen in the tool panel. Like any other tool, only one can be active. Switch back to the pen or a shape and what you draw stays.

Each part of a laser stroke starts fading 0.25 s after you draw it and thins out over 0.3 s. The app times each point separately, so while you keep drawing, the oldest part of the tail fades first. If you move fast and the points spread out, the laser joins them with a smooth curve through every point instead of straight segments. It uses the current color and width, like the pen, and adding `⌥` when you lift gives it an arrowhead.

Change both times with the sliders at the bottom of Laser style in the settings panel. The delay before fading ranges from 0 to 3 s and the fade itself from 0.1 to 2 s, in 0.05 s steps, and changes apply as you drag. Click Default below them to go back to 0.25 s and 0.3 s.

### Laser style

<img src="docs/images/laser-styles.png" alt="Eight laser styles: prism with neon and stars, aurora with neon and glitter, deep sea with snow, champagne with neon and glitter, rose gold with stars and sunset with neon on white, terminal with falling 0s and 1s, black and white with code symbols on white">

Pick these under Laser style in the settings panel. The preview at the top updates right away.

- Color: Current draws with the color you picked from the palette. Prism, Aurora, Deep sea, Sunset, Ember, Champagne, Rose gold, Cyber, Mono and Terminal flow along the stroke and cycle back to the first color every 420 pt. The app blends between colors in the OKLab color space, so the midpoint between red and green stays clean instead of turning brown.
- Mono alternates between black and white along the stroke. Its edge takes the opposite brightness at each point (dark where the line is white, light where it's black), so the line stays visible on light and dark screens.
- Transparency: 0–80%. The screen shows through.
- Neon glow: light spreads around the stroke in several layers, with a bright core in the same hue. It reads as a beam of light on dark screens and as a neon tube on white ones.
- Effects drop decorations from the stroke while you draw:
  - Stars: thin four-pointed stars twinkle as they drift down.
  - Snow: soft-edged flakes sway from side to side as they fall. Big flakes fall faster and fainter, small ones slower.
  - Glitter: specks of light like gold dust spread out, flicker and go out.
  - Code: developer symbols like `{}` `</>` `=>` `&&` `λ` `0x` scatter and fall.
  - 0·1: columns of 0s and 1s pour down with fading trails, flipping between 0 and 1 as they fall. They pair well with the terminal color.

  Code and 0·1 glyphs sit on a faint glow of the opposite brightness, and stars, snow and glitter on a faint shade, so they show on a white screen too.

A stroke's color and neon glow are fixed when you start drawing it. If you change the settings, strokes already on screen fade out unchanged. Transparency applies right away, even to particles that are already falling.

Laser strokes don't go into undo history. The eraser and the move tool can't grab them, and `⌘C`/`⌘S` leave them out. `⌘⌫` clears whatever is still fading. Numbers from the number tool stay on screen; only laser strokes fade.

## Colors

### Palette

You get 8 color slots, mapped to keys `1`–`8` in order. You can change any slot.

- **Right-click** a color in the tool panel to open that slot in the color panel.
- Click the selected color in the tool panel again, or press `⌘I`, to open the current slot.
- Settings panel → Pen & shapes → Colors… shows all 8 slots at once.

The color panel is the standard macOS one, so its eyedropper can pick any color on screen. Lower the opacity to paint over text like a highlighter. The app saves transparency along with the color.

### Preset palettes

Click a preset under Palettes in the settings panel to replace all 8 slots at once. The current palette gets an outline. The color settings window lists them too.

| Name | Feel |
|---|---|
| Studio | The default. Clear on light and dark screens |
| Editorial | Muted colors that suit documents and slides |
| Pastel | Light, soft tones that stand out on dark screens |
| Neon | Loud colors for talks and recordings |
| Mocha | Catppuccin Mocha style |
| Nordic | Calm Nord-style colors |
| Highlighter | Six translucent colors plus red and black |
| Mono | Grayscale with red and blue accents |

## Changing shortcuts

Click Shortcuts at the bottom of the settings panel.

1. Click the button next to the action you want to change. It switches to "Press keys…".
2. Press the new combination. It takes effect right away.

- `Esc` cancels recording. `⌫` turns that shortcut off.
- If another action already used that combination, the app clears it from that action and names the action at the bottom of the window.
- ↺ resets one action to its default. "Restore All Defaults" resets everything.
- Global shortcuts like `⌃⌥D` and `⌃⌥P` must include `⌘`, `⌃` or `⌥`. A plain letter would stop you from typing that letter in other apps, so the window blocks it.
- The app stores keys by their position on the keyboard, not the character. They work the same under any input source.
- If an update adds an action whose default key you already gave to another action, the new action starts with no shortcut. Assign one in the shortcuts window.

The shortcuts window shows your current setup at a glance.

## Multiple displays

Each display has its own canvas. When you start drawing, the display under the cursor takes keyboard input; click another display to switch. Undo and `⌘⌫` apply only to the current display. Drag the tool panel by an empty spot or the handle at the top, and it remembers where you left it. If a resolution change would push that spot off screen, the panel moves back inside.

When you unplug a display, the app keeps its drawings for as long as it runs and restores them when the same display comes back. Undo history isn't kept. Clearing all screens with `⇧⌘⌫` while the display is out also drops the kept drawings.

## Development

```
install.sh                          install, update, uninstall
build.sh                            build (install: copy to ~/Applications; sandbox: sandboxed test app)
ScreenInk.entitlements              App Store sandbox entitlements (sandbox + Pictures read/write)
Sources/
  main.swift, AppController.swift   app startup, mode switching, menu bar icon
  L10n.swift                        picks Korean or English UI text (L("한국어", "English"))
  SettingsPanel.swift               settings panel (SwiftUI)
  Onboarding.swift                  first-run guide window
  SaveFeedback.swift                Finder prompt after saving PNGs
  LaserStyle.swift                  laser gradients (OKLab), stroke renderer, effect particles
  CanvasView.swift                  drawing, input, undo, export
  Item.swift                        shape of one drawing, rendering, hit testing
  Windows.swift                     full-screen overlay windows, tool panel
  Settings.swift                    saved settings like tool, color and width
  Shortcuts.swift, ShortcutsWindow.swift   shortcut definitions and storage, settings window
  Palettes.swift, ColorsWindow.swift       preset palettes, color editing
  HotKey.swift                      Carbon global hotkeys
  LogoMark.swift                    logo mark (shared by the app icon and menu bar icon)
tools/
  sdk.sh                            picks the SDK that matches the compiler
  make-icon.sh, icon/main.swift     generate Resources/AppIcon.icns and logo.png
  make-demo.sh, demo/main.swift     generate the demo videos (build/demo-*.mp4) and README GIFs (docs/images/demo-*.gif), needs ffmpeg
Resources/
  en.lproj, ko.lproj                tell macOS which languages the app supports
```

If you change the logo, run `./tools/make-icon.sh` to regenerate the icons, then build. When the UI or features change, run `./tools/make-demo.sh` to remake the demo videos. It draws each frame with the app's own canvas and tool panel code, so nothing records your screen.

Some launch arguments help with testing:

```sh
open -n build/ScreenInk.app --args --demo --start   # load sample drawings and start drawing
open -n build/ScreenInk.app --args --shortcuts      # shortcuts window
open -n build/ScreenInk.app --args --colors         # color settings window
open -n build/ScreenInk.app --args --settings       # settings panel
```

To force one language, run the binary directly: `SCREENINK_LANG=ko build/ScreenInk.app/Contents/MacOS/ScreenInk --settings`.

`./build.sh sandbox` builds `build/ScreenInk-sandbox.app` with the App Store sandbox turned on. Its bundle ID is `io.logcat.screenink.sandbox`, so it doesn't share settings with your installed copy. Regular builds (`./build.sh`, `install.sh`) leave the sandbox off, because turning it on would not carry existing settings into the sandbox container.

## License

[MIT](LICENSE)
