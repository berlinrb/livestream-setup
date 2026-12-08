require "fileutils"
require "json"
require "securerandom"

module Livestream
  # Writes the "Berlin.rb" OBS profile (output, encoder, stream) and scene
  # collection, whose scene list is the evening's running order:
  #
  #   Starting soon, Welcome, then per talk "<Speaker>: intro" (camera with
  #   name and title, also for questions) and "<Speaker>: slides" (the slides
  #   full screen with the speaker in a circle), a break before each talk but
  #   the first, and Ending. After Ending come the tools: Face cam (where the
  #   circle's crop is set), Slides input (HDMI or screen sharing) and Slides
  #   only (no camera, for code).
  #
  # obs/berlinrb.lua steps through them with Page Down and Page Up and marks
  # each scene change in the recording.
  class OBS
    NAME = "Berlin.rb"
    WIDTH = 1920
    HEIGHT = 1080

    # The speaker's circle over the slides: its diameter and top-left corner.
    CIRCLE = 300
    CIRCLE_AT = { x: WIDTH - 56 - CIRCLE, y: HEIGHT - 56 - CIRCLE }.freeze

    FACE_CAM = "Face cam"
    SLIDES_INPUT = "Slides input"
    SLIDES_ONLY = "Slides only"
    LAST = "Ending"

    # OBS alignment flags and bounds types.
    TOP_LEFT = 5
    CENTER = 0
    SCALE_INNER = 2
    SCALE_OUTER = 3

    def self.config_dir = File.join(ENV.fetch("XDG_CONFIG_HOME", File.expand_path("~/.config")), "obs-studio")

    def self.intro(talk) = "#{talk.speaker}: intro"
    def self.slides(talk) = "#{talk.speaker}: slides"
    def self.break_before(talk) = "Break, then #{talk.speaker}"

    def initialize(meetup:, camera:, slides_device:, ninja_url:, mic:, mic_delay_ms:, camera_audio:, graphics:, script:)
      @meetup = meetup
      @camera = camera
      @slides_device = slides_device
      @ninja_url = ninja_url
      @mic = mic
      @mic_delay_ms = mic_delay_ms
      @camera_audio = camera_audio
      @graphics = graphics
      @script = script
      @uuids = {}
    end

    # The running order, then the tools.
    def scene_names
      talks = @meetup.talks.each_with_index.flat_map do |talk, index|
        [*(self.class.break_before(talk) if index.positive?), self.class.intro(talk), self.class.slides(talk)]
      end
      ["Starting soon", "Welcome", *talks, LAST, FACE_CAM, SLIDES_INPUT, SLIDES_ONLY]
    end

    # The scene collection, as OBS stores it in basic/scenes/<name>.json.
    def scene_collection
      @sources = []
      build_inputs
      build_scenes
      {
        "name" => NAME,
        "sources" => @sources,
        "groups" => [],
        "scene_order" => scene_names.map { { "name" => _1 } },
        "current_scene" => scene_names.first,
        "current_program_scene" => scene_names.first,
        "current_transition" => "Fade",
        "transition_duration" => 300,
        "transitions" => [],
        "quick_transitions" => [],
        "saved_projectors" => [],
        "preview_locked" => false,
        "scaling_enabled" => false,
        "modules" => { "scripts-tool" => [{ "path" => @script, "settings" => {} }] },
        "resolution" => { "x" => WIDTH, "y" => HEIGHT },
        "version" => 2
      }
    end

    # Writes the profile and the scene collection, keeping a copy of any
    # earlier ones. Returns the files written.
    def write(dir:, encoder:, encoder_settings:, record_settings:, stream_key:, recordings:, fps:, filename:)
      profile = File.join(dir, "basic", "profiles", NAME)
      scenes = File.join(dir, "basic", "scenes", "#{NAME}.json")
      FileUtils.mkdir_p([profile, File.dirname(scenes), recordings])
      backup(scenes)
      backup(File.join(profile, "basic.ini"))

      File.write(scenes, JSON.pretty_generate(scene_collection))
      File.write(File.join(profile, "basic.ini"), profile_ini(encoder:, recordings:, fps:, filename:))
      File.write(File.join(profile, "streamEncoder.json"), JSON.pretty_generate(encoder_settings))
      File.write(File.join(profile, "recordEncoder.json"), JSON.pretty_generate(record_settings))
      service = File.join(profile, "service.json")
      key = stream_key || (JSON.parse(File.read(service)).dig("settings", "key") if File.exist?(service))
      File.write(service, JSON.pretty_generate(
        "type" => "rtmp_common",
        "settings" => { "service" => "YouTube - RTMPS", "server" => "rtmps://a.rtmps.youtube.com:443/live2",
                        "key" => key.to_s, "bwtest" => false }
      ))
      File.chmod(0o600, service)
      [scenes, profile]
    end

    def profile_ini(encoder:, recordings:, fps:, filename:)
      <<~INI
        [General]
        Name=#{NAME}

        [Output]
        Mode=Advanced
        FilenameFormatting=#{filename}
        Reconnect=true
        RetryDelay=2
        MaxRetries=25

        [AdvOut]
        ApplyServiceSettings=true
        Encoder=#{encoder}
        TrackIndex=1
        Track1Bitrate=160
        RecType=Standard
        RecFilePath=#{recordings}
        RecFormat2=hybrid_mp4
        RecEncoder=#{encoder}
        RecTracks=1
        RecUseRescale=false
        UseRescale=false

        [Video]
        BaseCX=#{WIDTH}
        BaseCY=#{HEIGHT}
        OutputCX=#{WIDTH}
        OutputCY=#{HEIGHT}
        FPSType=0
        FPSCommon=#{fps}
        ScaleType=lanczos
        ColorFormat=NV12
        ColorSpace=709
        ColorRange=Partial

        [Audio]
        SampleRate=48000
        ChannelSetup=Stereo
      INI
    end

    private

    def build_inputs
      source("Camera input", "v4l2_input", video_device(@camera.path)) if @camera
      source("Slides (HDMI)", "v4l2_input", video_device(@slides_device.path)) if @slides_device
      source("Slides (screen share)", "browser_source",
             { "url" => @ninja_url, "width" => WIDTH, "height" => HEIGHT, "fps_custom" => false,
               "reroute_audio" => true, "restart_when_active" => false, "shutdown" => false })

      image("Starting soon card", "starting.png")
      image("Ending card", "ending.png")
      @meetup.talks.each do |talk|
        image("#{talk.speaker}: name", "lower-third-#{talk.number}.png")
        image("#{talk.speaker}: circle", "circle-#{talk.number}.png")
        image("#{talk.speaker}: break card", "break-#{talk.number}.png")
      end

      mic_delay = @camera_audio == @mic ? 0 : @mic_delay_ms
      source("Mic", "pulse_input_capture", { "device_id" => @mic }, sync: mic_delay * 1_000_000, mixers: 0xff,
             filters: [
               filter("Noise suppression", "noise_suppress_filter_v2", { "method" => "rnnoise" }),
               filter("Compressor", "compressor_filter", { "ratio" => 4.0, "threshold" => -20.0, "attack_time" => 6,
                                                           "release_time" => 60, "output_gain" => 3.0 }),
               filter("Limiter", "limiter_filter", { "threshold" => -2.0, "release_time" => 60 })
             ])
      return if @camera_audio.nil? || @camera_audio == @mic

      # A backup: the camera's own audio, muted until needed.
      source("Camera audio", "pulse_input_capture", { "device_id" => @camera_audio }, mixers: 0xff, muted: true)
    end

    def build_scenes
      audio = -> { [item("Mic"), (item("Camera audio") if find("Camera audio"))].compact }
      camera = -> { @camera ? [item("Camera input", **fill(0, 0, WIDTH, HEIGHT))] : [] }

      # The tools first: the other scenes are built from them.
      scene(SLIDES_INPUT, [
        item("Slides (screen share)", visible: @slides_device.nil?, **fit(0, 0, WIDTH, HEIGHT)),
        *(@slides_device ? [item("Slides (HDMI)", **fit(0, 0, WIDTH, HEIGHT))] : [])
      ])
      # The camera, cut to a circle around the middle of the picture: move and
      # zoom the camera in this scene to put the speaker's face there.
      scene(FACE_CAM, camera.(), filters: [
        filter("Circle", "mask_filter_v2", { "type" => "mask_alpha_filter.effect",
                                             "image_path" => File.join(@graphics, "mask.png"), "stretch" => true })
      ])
      scene(SLIDES_ONLY, [item(SLIDES_INPUT, **fit(0, 0, WIDTH, HEIGHT)), *audio.()])

      scene("Starting soon", [item("Starting soon card"), *audio.()])
      scene("Welcome", [*camera.(), *audio.()])
      @meetup.talks.each_with_index do |talk, index|
        scene(self.class.break_before(talk), [item("#{talk.speaker}: break card"), *audio.()]) if index.positive?
        scene(self.class.intro(talk), [*camera.(), item("#{talk.speaker}: name"), *audio.()])
        scene(self.class.slides(talk), [
          item(SLIDES_INPUT, **fit(0, 0, WIDTH, HEIGHT)),
          face_cam,
          item("#{talk.speaker}: circle"),
          *audio.()
        ])
      end
      scene(LAST, [item("Ending card"), *audio.()])
    end

    # Face cam shrunk into the circle: the middle square of the picture,
    # cropped and scaled to CIRCLE pixels.
    def face_cam
      side = (WIDTH - HEIGHT) / 2
      item(FACE_CAM, x: CIRCLE_AT[:x], y: CIRCLE_AT[:y], scale: CIRCLE.to_f / HEIGHT, crop_left: side, crop_right: side)
    end

    # A capture device left at whatever the signal is (OBS's "Leave
    # unchanged"), so a camera at 4K25 or a laptop at 1080p60 both just work,
    # and reset when the signal drops (a speaker unplugging, say).
    def video_device(path)
      { "device_id" => path, "input" => 0, "pixelformat" => -1, "resolution" => -1, "framerate" => -1,
        "buffering" => false, "auto_reset" => true, "timeout_frames" => 5 }
    end

    def image(name, file) = source(name, "image_source", { "file" => File.join(@graphics, file), "unload" => false })

    def source(name, id, settings, sync: 0, mixers: 0, muted: false, filters: [])
      uuid = (@uuids[name] ||= SecureRandom.uuid)
      @sources << {
        "name" => name, "uuid" => uuid, "id" => id, "versioned_id" => id, "settings" => settings,
        "mixers" => mixers, "sync" => sync, "flags" => 0, "volume" => 1.0, "balance" => 0.5, "enabled" => true,
        "muted" => muted, "hotkeys" => {}, "monitoring_type" => 0, "private_settings" => {}, "filters" => filters
      }.tap { _1.delete("filters") if filters.empty? }
    end

    def filter(name, id, settings)
      { "name" => name, "uuid" => SecureRandom.uuid, "id" => id, "versioned_id" => id, "settings" => settings,
        "enabled" => true, "mixers" => 0, "flags" => 0, "volume" => 1.0, "balance" => 0.5, "muted" => false,
        "hotkeys" => {}, "private_settings" => {} }
    end

    def scene(name, items, filters: [])
      items.each_with_index { |entry, index| entry["id"] = index + 1 }
      source(name, "scene", { "id_counter" => items.size, "custom_size" => false, "items" => items }, filters:)
      @sources.last["hotkeys"] = { "OBSBasic.SelectScene" => [] }
    end

    def find(name) = @sources.find { _1["name"] == name }

    def item(name, visible: true, x: 0, y: 0, scale: 1.0, bounds: nil, bounds_type: 0, crop: false,
             crop_left: 0, crop_right: 0)
      source = find(name) or raise "No source #{name}"
      {
        "name" => name, "source_uuid" => source["uuid"], "visible" => visible, "locked" => false, "rot" => 0.0,
        "pos" => { "x" => x.to_f, "y" => y.to_f }, "scale" => { "x" => scale, "y" => scale }, "align" => TOP_LEFT,
        "bounds_type" => bounds_type, "bounds_align" => CENTER, "bounds_crop" => crop,
        "bounds" => { "x" => (bounds || [0, 0])[0].to_f, "y" => (bounds || [0, 0])[1].to_f },
        "crop_left" => crop_left, "crop_top" => 0, "crop_right" => crop_right, "crop_bottom" => 0,
        "scale_filter" => "disable", "blend_method" => "default", "blend_type" => "normal",
        "private_settings" => {}
      }
    end

    # Fit inside a box, keeping the whole picture (slides).
    def fit(x, y, w, h) = { x:, y:, bounds: [w, h], bounds_type: SCALE_INNER }

    # Fill a box, cropping what sticks out (the camera).
    def fill(x, y, w, h) = { x:, y:, bounds: [w, h], bounds_type: SCALE_OUTER, crop: true }

    def backup(path)
      FileUtils.cp(path, "#{path}.#{Time.now.strftime("%Y%m%d-%H%M%S")}.bak") if File.exist?(path)
    end
  end
end
