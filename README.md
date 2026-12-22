# Breather

A break coach for the Omarchy shell: it tells you not just when to take a
break, but what to do with it.

A small ring on the bar fills while you work. When a break is due it pulses
softly, and at the next lull in your typing a card slides out of it with one
short exercise, chosen for the equipment you have. The card never takes the
keyboard and never covers the screen: **Done**, **In 10 min** or **Skip**.

<p>
  <img src="docs/card.png" alt="A break card offering a face pull with a yellow band" width="388">
  <img src="docs/winddown.png" alt="The evening wind-down card with three steps" width="388">
  <img src="docs/status.png" alt="Breather's status card with today's breaks and settings" width="388">
</p>

- Every exercise has a small moving pictogram on a grid of square pixels,
  like a little LED panel, in your theme's colours: the figure steps from the
  start position to the end one and back while the card is on screen, and
  takes on a new theme as soon as you switch.
- Work time counts only while you use the computer. Being away for 5 minutes
  counts as a break you took on your own, and the clock starts again.
- Watching a video is screen time too. While a browser or video player is
  playing, sitting still is not a break; music is left out, so an album with
  your eyes closed still is one. A due card offers **Pause the video**.
- **Taking a break** stops the clock by hand, for a meditation video or
  anything else the screen plays, until you are back at the keyboard.
- A due card waits for a pause in your typing (or 5 minutes at most), and
  stays hidden under fullscreen windows and on the lock screen.
- One card at a time, never beside another widget's panel. Opening another
  panel sends the break card away for at least 2 minutes, and it comes back
  only once no panel is open: it never closes one you are using. Clicking the
  ring brings it back at once; clicking again shows the status card, and once
  more returns to the break. A card taller than the screen scrolls.
- **Focus for an hour** holds breaks back; a due break comes at the next lull
  afterwards.
- Every second break is a change of position (sit, stand, walk). The others
  follow a daily plan: neck and shoulders, short vigorous "exercise snacks",
  then mobility and calm.
- Water rides along with the breaks rather than adding reminders of its own:
  a change-of-position break suggests refilling your glass, **Glass of water**
  counts one, and after 2½ hours without a glass the next break card says so.
  The status card shows today's glasses, with no goal unless you set one.
- **Evening wind-down**: at 22:30 (or your own time) a card asks you to wrap
  up the day: write down where you left off and what comes first tomorrow,
  close the kitchen, close the computer within half an hour. **Done for
  today** makes the rest of the evening's breaks calm ones; **In 30 min** and
  **Not today** are there too. Choose the time or switch it off on the status
  card.
- Your watch can buzz, through your phone, as the last step: once per break,
  when a card has waited 3 minutes unanswered or after a second snooze in a
  row. Never in focus mode, Do Not Disturb, quiet hours, or while you are
  away. Off by default; see [Watch](#watch).
- **Too easy** moves you to your next band, then adds repetitions.
  **Not for me** drops an exercise for good. **Another** swaps it.

<img src="docs/pictograms.png" alt="Pictograms of a lateral raise, a face pull, a squat and the cat and cow, each at its start, middle and end" width="860">

## Why these exercises

Each exercise carries a short note when it rests on a study:

- 2 minutes a day of band lateral raises eased neck and shoulder pain in
  office workers (Andersen et al. 2011, randomised trial). It is offered first
  each day.
- 2 minutes of light walking every 20 minutes lowered blood sugar after meals
  (Dunstan et al. 2012).
- Short bursts of vigorous everyday activity were linked to lower mortality
  (Stamatakis et al. 2022, observational).
- 5 minutes of cyclic sighing improved mood more than 5 minutes of meditation
  (Balban et al. 2023).
- 5 minutes writing tomorrow's to-do list before bed meant falling asleep
  sooner than writing about the day's finished tasks (Scullin et al. 2018,
  sleep lab study); the evening wind-down starts with it.
- There is no single correct posture; changing position is what matters
  (Slater et al. 2019).

The rest are common, safe exercises. This is not medical advice: if something
hurts, see a physiotherapist.

## Install

```bash
omarchy plugin add https://github.com/slothck/omarchy-breather --enable
```

Update it later with `omarchy plugin update ck2nb.breather`.

### Requirements

- Omarchy with its shell (Quickshell); nothing else for the breaks, water and
  wind-down.
- For the watch only: KDE Connect on the computer and on the phone (see
  [Watch](#watch)). Breather asks for nothing it does not use.
- For the tests only: Node.js.

### Remove

```bash
omarchy plugin remove ck2nb.breather
rm -rf ~/.config/breather ~/.local/state/breather   # your settings and log
```

## Settings

Click the ring for today's breaks, then open **Settings** for the place you
are (home or office, each with its own equipment), the time between breaks,
and the evening wind-down. Everything else lives in
`~/.config/breather/settings.json`:

```json
{
  "workMinutes": 50,
  "snoozeMinutes": 10,
  "naturalBreakMinutes": 5,
  "profile": "home",
  "profiles": {
    "home":   { "equipment": ["desk", "loop_band", "door_anchor", "mat"], "floor": true,  "noisy": true },
    "office": { "equipment": [], "floor": false, "noisy": false }
  },
  "bands": [
    { "type": "loop", "label": "yellow", "kg": 4 },
    { "type": "loop", "label": "red", "kg": 10 },
    { "type": "mini", "label": "green mini", "kg": 12 }
  ],
  "links": { "band_face_pull": "~/Documents/band-guide.pdf" },
  "videoApps": [],
  "audioApps": [],
  "water": { "enabled": true, "glassMl": 250, "goalGlasses": 0, "nudgeMinutes": 150 },
  "watch": { "method": "off", "device": "", "when": "escalate", "escalateMinutes": 3,
             "quietFrom": "", "quietTo": "", "duringDnd": false },
  "windDown": { "enabled": true, "at": "22:30" }
}
```

- `equipment`: `desk` (height-adjustable), `loop_band`, `tube_band`,
  `mini_band`, `door_anchor`, `pushup_handles`, `rehab_ball`, `massage_ball`,
  `mat`, `balance_disc`, `stairs`.
- `bands`: your own bands, `type` one of `loop`, `tube`, `mini`. Give the
  maker's kilograms when you know them; Breather orders bands by them and
  never guesses from colour, since every maker uses its own colours.
- `links`: your own instructions for an exercise (a web address or a file),
  shown as **My instructions** on its card. Exercise ids are in
  `exercises.json`.
- `videoApps`, `audioApps`: player names to add to what counts as watching a
  video, or to leave out of it (`"audioApps": ["firefox"]` if your browser
  mostly plays music). Browsers and video players count by default.
- `water`: `glassMl` is your glass or bottle, for the litres shown;
  `goalGlasses` 0 means no goal; `nudgeMinutes` is how long without a glass
  before a break card mentions it; `enabled: false` hides it all. There is no
  "8 glasses" rule in the research: for healthy adults EFSA puts total water at
  about 2.0 l a day for women and 2.5 l for men, a fifth of it from food.

- `windDown`: `at` is any time as `21:45`; an evening runs until 5 in the
  morning, so a card after midnight still belongs to it.
- `watch`: `method` is `off` or `kdeconnect`; `device` a KDE Connect device
  id (empty: the first phone in reach); `when` is `escalate` or `always`;
  `quietFrom` and `quietTo` as `21:00` and `08:00`; `duringDnd: true` lets it
  buzz under Do Not Disturb.

The log of breaks is in `~/.local/state/breather/state.json` and never leaves
the machine.

## Watch

Linux cannot reach a watch directly, so Breather sends one short message to
your phone with [KDE Connect](https://kdeconnect.kde.org/), and any watch that
mirrors the phone's notifications (Wear OS, Garmin, and others) buzzes. Nothing
goes through the internet: the computer and the phone talk over your own
network.

1. Install KDE Connect on the computer and the phone, open its ports in the
   firewall, and pair them. [OmaConnect](https://github.com/jitendradara12/omaconnect)
   does all of this from the Omarchy bar.
2. On the phone, let KDE Connect's notifications through to the watch.
3. Click the ring, open **Settings**, choose **KDE Connect** under **Watch**,
   and **Send a test**.

The message is the break's category and exercise, nothing else.

## Keyboard and scripts

```bash
omarchy-shell breather breakNow
omarchy-shell breather focus 60
omarchy-shell breather endFocus
omarchy-shell breather rest       # taking a break; endRest to come back
omarchy-shell breather water      # one glass of water
omarchy-shell breather watchTest  # a test message to the phone
omarchy-shell breather windDown   # the evening card now; windDownReset forgets tonight's answer
omarchy-shell breather done      # or snooze, skip, while a card is open
omarchy-shell breather status
```

## Development

```bash
node tests/model.test.js                         # the logic
tests/preview-card.sh break band_face_pull out.png  # the card, offscreen
tests/pictogram-sheet.sh out.png [ids...]        # pictograms at start, middle, end
omarchy agent look plugin .                      # the ring on a strip of bar
tests/lint.sh                                    # qmllint with Omarchy's settings
```

Exercises are data in `exercises.json`, in English and Polish; a new language
is a new key in each `name`, `dose` and `cues`, plus a file in `i18n/`.
New exercises and translations are welcome as pull requests.

Pictograms are data too, in `pictograms.json`, one per exercise: a start and
an end pose on a 120 × 100 canvas with the floor at y 94, and the props around
the figure (`line`, `band`, `ball`, `disc`, `loop`, `headphones`, `breath`,
`gaze`, `note`). A pose gives the `pelvis`, the lean of the `trunk` and
`head` in degrees, and each of `arms` and `legs` as a target for the hand or
ankle `[x, y, bend]` (planted feet stay put while the body moves), as angles
`{ "deg": [upper, lower] }`, or through a fixed joint `{ "via": [x, y], "to":
[x, y] }`. `BreatherModel.js` turns a pose into joints and lays them on the
pixel grid; `Pictogram.qml` paints the pixels, each a whole number of screen
pixels so they stay sharp. A frame is worked out once and kept, and the
animation runs only while the card shows: about 1–2 % of one core while it
moves, nothing otherwise.

## Licence

MIT. Use it, change it, share it.

---

**Po polsku:** Breather to wtyczka do paska Omarchy, która przypomina o
aktywnych przerwach bez blokowania ekranu. Interfejs i ćwiczenia są po polsku,
gdy Omarchy ma ustawiony język polski.
