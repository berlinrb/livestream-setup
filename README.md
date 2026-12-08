# Berlin.rb livestream setup

Everything to stream and record a Berlin.rb meetup with OBS on a Linux laptop,
then cut the recording into one video per talk for YouTube.

- `bin/setup` finds the camera, the slides input and the microphone, picks the
  fastest encoder (NVENC, VAAPI or x264), renders the graphics for the next
  meetup from [berlinrb.org's data](https://github.com/berlinrb/berlinrb.org/blob/main/data/meetups.yml),
  and writes a "Berlin.rb" profile and scene collection into OBS.
- `bin/start` opens OBS with them.
- `bin/talk N` switches the speaker overlays to talk N.
- `bin/cut` cuts the recording into talks, with YouTube titles, descriptions
  and thumbnails.

It needs OBS 30 or later, ffmpeg, v4l-utils, PulseAudio or PipeWire, Ruby 3.3+
and Chromium. On Arch/Omarchy: `sudo pacman -S obs-studio ffmpeg v4l-utils chromium ruby`.

## Scenes

| Key | Scene | What's in it |
| --- | --- | --- |
| F1 | Starting soon | The meetup and its talks |
| F2 | Camera | The camera, with the speaker's name and talk |
| F3 | Slides + camera | Slides on the left, speaker on the right, talk underneath |
| F4 | Slides | Only the slides, for code and demos |
| F5 | Break | "Back in a few minutes", with the next speaker |
| F6 | Ending | Thanks, and where the recordings go |
| F9 | | Marks a chapter in the recording |

Hotkeys work while the OBS window has focus.

The scenes take the slides from the **Slides input** scene, which holds two
sources:

- **Slides (HDMI)**: a second capture device (a Cam Link or any USB HDMI
  capture stick) on an HDMI splitter between the speaker's laptop and the
  projector. `bin/setup` uses it whenever one is plugged in.
- **Slides (screen share)**: [VDO.Ninja](https://vdo.ninja). The speaker opens
  a link in their browser and shares their screen; nothing to install, free,
  works in Chrome, Edge and Firefox on macOS, Windows and Linux. With no
  second capture device, this is what shows.

To switch between them during the evening, open the Slides input scene and
toggle the eye next to each.

## Before the meetup

1. `git pull`, plug in the camera's capture device (and the slides capture
   device, if there is one), and run `bin/setup`. It asks for the YouTube stream
   key the first time (YouTube Studio > Go live > Stream > Stream key; it
   stays in OBS), or reads it from 1Password when `stream_key` in
   `config.local.yml` names it.
2. Send each speaker the link `bin/setup` prints (also in
   `out/<meetup>/speaker-link.txt`), if the slides come by screen sharing. Ask
   them to open it in Chrome or Edge before their talk and share the screen
   their slides are on. On a Mac, the first share asks for Screen Recording
   permission in System Settings and the browser must restart: do that before
   the talk.
3. `bin/start`, then check every scene and that the Mic meter moves.
4. In YouTube Studio, set the stream's title to `Berlin.rb #N Livestream`
   (berlinrb.org links it from the meetup page by that title) and upload
   `out/<meetup>/thumbnail-stream.png` as its thumbnail.

## During the meetup

1. **Start Streaming** (it starts the recording too) on Starting soon (F1).
2. Welcome: Camera (F2). `bin/talk 0` shows Berlin.rb's name.
3. Each talk: `bin/talk N`, then Slides + camera (F3) once their slides are up.
   Press **F9 when the talk starts and again when it ends**: `bin/cut` finds the
   talks by those markers. Use Slides (F4) for code that needs the whole screen,
   Camera (F2) for questions.
4. Between talks: Break (F5) shows the next speaker.
5. At the end: Ending (F6), then Stop Streaming.

If the slides freeze over HDMI, unplug and replug the speaker's cable: the
source resets itself.

## After the meetup

```sh
bin/cut plan              # reads the F9 markers of the latest recording
                          # check the .cuts.yml it writes; fix or fill in times
bin/cut export            # one video per talk, beside the recording
```

Each talk gets `NN-speaker.mp4`, `NN-speaker.txt` (the title on the first line,
then the description) and `NN-speaker.png` (the thumbnail). Upload them to the
channel with the title as it is: `Talk title – Speaker | Berlin.rb` is how
berlinrb.org's daily sync attaches the video to the talk. `bin/cut export
--copy` cuts instantly without re-encoding, a couple of seconds less exact.

To find a time by eye, scrub the recording in mpv or Omacut.

## Configuration

`config.yml` holds the defaults: devices, microphone delay, bitrates and where
recordings go. Put changes for one machine in `config.local.yml` (not
committed), or pass them to `bin/setup` (`bin/setup --help`):

- `--swap` when the camera and slides capture devices come out the wrong way
  round (two identical Cam Links, say).
- `--slides ninja` to always use screen sharing.
- `--mic SOURCE` to pick the microphone (`pactl list short sources`).
- `--mic-delay MS` for how far the camera's picture lags behind a separate
  microphone (95 ms for an a6400 at 4K25 through a Cam Link 4K).

## Development

`bin/test` runs the tests. `bin/graphics` renders the graphics alone, into
`out/<meetup>/`; the templates are in `templates/`.
