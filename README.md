# Berlin.rb livestream setup

Everything to stream and record a Berlin.rb meetup with OBS on a Linux laptop,
then cut the recording into one video per talk for YouTube.

- `bin/setup` finds the camera, the slides input and the microphone, picks the
  fastest encoder (NVENC, VAAPI or x264), renders the graphics for the next
  meetup from [berlinrb.org's data](https://github.com/berlinrb/berlinrb.org/blob/main/data/meetups.yml),
  and writes a "Berlin.rb" profile and scene collection into OBS.
- `bin/start` opens OBS with them. **Page Down** goes to the next scene and
  **Page Up** to the previous one (presentation clickers send these too).
- `bin/cut` cuts the recording into talks, with YouTube titles, descriptions
  and thumbnails.

It needs OBS 30 or later, ffmpeg, v4l-utils, PulseAudio or PipeWire, Ruby 3.3+
and Chromium. On Arch/Omarchy: `sudo pacman -S obs-studio ffmpeg v4l-utils chromium ruby`.

## Scenes

The scene list is the evening in order, for Marco, Alex and Andrew say:

| Scene | What's in it |
| --- | --- |
| Starting soon | The meetup and its talks |
| Welcome | The camera, nothing on top |
| Marco Roth: intro | The camera with Marco's name and talk (also for questions) |
| Marco Roth: slides | The slides full screen, Marco in a circle in the corner |
| Break, then Alex Adam | "Back in a few minutes", with the next speaker |
| Alex Adam: intro, Alex Adam: slides, ... | The same for every talk |
| Ending | Thanks, and where the recordings go |

After Ending come the tools, out of the Page Down order:

- **Face cam**: the camera cut to a circle around the middle of the picture.
  Move and zoom the camera in this scene (drag, or Alt-drag to crop) to put the
  speaker's face in the circle; every slides scene uses it.
- **Slides input**: where the slides come from. **Slides (HDMI)** is a second
  capture device (a Cam Link or any USB HDMI capture stick) on an HDMI splitter
  between the speaker's laptop and the projector; `bin/setup` uses it whenever
  one is plugged in. **Slides (screen share)** is [VDO.Ninja](https://vdo.ninja):
  the speaker opens a link in their browser and shares their screen; free,
  nothing to install, works in Chrome, Edge and Firefox on macOS, Windows and
  Linux. Toggle the eye next to each to switch.
- **Slides only**: the slides without the circle, for code that needs the whole
  screen.

Every scene change while recording adds a chapter named after the scene;
`bin/cut` finds each talk by them.

## Before the meetup

1. Quit OBS, `git pull`, plug in the camera's capture device (and the slides
   capture device, if there is one) into a USB 3 port (a Cam Link on a
   slower port gives no picture), and run `bin/setup` (add
   `--order Marco,Alex,Andrew` when the running order differs from
   berlinrb.org's; it's kept for later runs). It asks for the YouTube stream
   key the first time (YouTube Studio > Go live > Stream > Stream key; it
   stays in OBS), or reads it from 1Password when `stream_key` in
   `config.local.yml` names it.
2. Send each speaker the link `bin/setup` prints (also in
   `out/<meetup>/speaker-link.txt`), if the slides come by screen sharing. Ask
   them to open it in Chrome or Edge before their talk and share the screen
   their slides are on. On a Mac, the first share asks for Screen Recording
   permission in System Settings and the browser must restart: do that before
   the talk.
3. `bin/start`, check every scene, and set the face in Face cam.
4. Set the sound level at the venue, every time: with the mic clipped on the
   first speaker (or someone standing where they will), talk at a speaking
   voice and raise the level until the Mic meter peaks around -12 dB. With
   the wireless mic going into the camera, that level is on the camera
   (a6400: movie mode, Menu > Camera Settings 2 > Audio Rec Level, with Audio
   Out Timing on Live) and the receiver's output gain, not in OBS.
5. In YouTube Studio, set the stream's title to `Berlin.rb #N Livestream`
   (berlinrb.org links it from the meetup page by that title) and upload
   `out/<meetup>/thumbnail-stream.png` as its thumbnail.

## During the meetup

1. **Start Streaming** (it starts the recording too) on Starting soon.
2. Then just Page Down: Welcome, the first speaker's intro, their slides
   (Page Up back to the intro for questions), the break, and so on to Ending.
3. Stop Streaming.

If the slides freeze over HDMI, unplug and replug the speaker's cable: the
source resets itself.

## After the meetup

```sh
bin/cut plan              # finds the talks in the latest recording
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
`out/<meetup>/`; the templates are in `templates/`. `obs/berlinrb.lua` is the
OBS script behind Page Down, Page Up and the chapters.

If the camera belongs to another program (v4l2-relayd turning a Cam Link into
a webcam, say), `bin/setup` uses that program's copy and prints how to free
the camera for the full picture. Its picture is only as large as that program
makes it: Omarchy's Cam Link relay sends 720p for video calls, so set
`WIDTH=1920` and `HEIGHT=1080` in `/etc/v4l2-relayd.d/camlink.conf` and
restart `v4l2-relayd@camlink`. Check the sync with a clap: record a few sharp
claps in view of the camera, and the sound should land in the frame where the
hands meet.
