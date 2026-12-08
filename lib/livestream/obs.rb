require "fileutils"
require "json"
require "securerandom"

module Livestream
  # Writes the "Berlin.rb" OBS profile (output, encoder, stream) and scene
  # collection (sources and scenes) into OBS's configuration folder.
  class OBS
    NAME = "Berlin.rb"
    WIDTH = 1920
    HEIGHT = 1080

    # Where things sit in "Slides + camera": the slides on the left, the
    # speaker on the right, the talk strip below (drawn into strip.png).
    SLIDES_BOX = { x: 40, y: 40, w: 1440, h: 810 }.freeze
    CAMERA_BOX = { x: 1504, y: 40, w: 376, h: 810 }.freeze

    # Scene name => hotkey. Hotkeys work while the OBS window has focus.
    SCENES = {
      "Starting soon" => "OBS_KEY_F1",
      "Camera" => "OBS_KEY_F2",
      "Slides + camera" => "OBS_KEY_F3",
      "Slides" => "OBS_KEY_F4",
      "Break" => "OBS_KEY_F5",
      "Ending" => "OBS_KEY_F6"
    }.freeze
    CHAPTER_KEY = "OBS_KEY_F9"
    SLIDES_INPUT = "Slides input"

    # OBS alignment flags.
    TOP_LEFT = 5
    CENTER = 0
    # OBS bounds types.
    SCALE_INNER = 2
    SCALE_OUTER = 3

    def self.config_dir = File.join(ENV.fetch("XDG_CONFIG_HOME", File.expand_path("~/.config")), "obs-studio")

    def initialize(camera:, slides_device:, ninja_url:, mic:, mic_delay_ms:, camera_audio:, graphics:, current:)
      @camera = camera
      @slides_device = slides_device
      @ninja_url = ninja_url
      @mic = mic
      @mic_delay_ms = mic_delay_ms
      @camera_audio = camera_audio
      @graphics = graphics
      @current = current
      @sources = []
      @uuids = {}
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
        "scene_order" => [*SCENES.keys, SLIDES_INPUT].map { { "name" => _1 } },
        "current_scene" => SCENES.keys.first,
        "current_program_scene" => SCENES.keys.first,
        "current_transition" => "Fade",
        "transition_duration" => 300,
        "transitions" => [],
        "quick_transitions" => [],
        "saved_projectors" => [],
        "preview_locked" => false,
        "scaling_enabled" => false,
        "modules" => {},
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
      hotkey = ->(key) { JSON.generate("bindings" => [{ "key" => key }]) }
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

        [Hotkeys]
        OBSBasic.AddChapterMarker=#{hotkey.(CHAPTER_KEY)}
      INI
    end

    private

    def build_inputs
      source("Camera input", "v4l2_input", video_device(@camera.path)) if @camera
      source("Slides (HDMI)", "v4l2_input", video_device(@slides_device.path)) if @slides_device
      source("Slides (screen share)", "browser_source",
             { "url" => @ninja_url, "width" => WIDTH, "height" => HEIGHT, "fps_custom" => false,
               "reroute_audio" => true, "restart_when_active" => false, "shutdown" => false })

      image("Background", "background.png")
      image("Starting soon card", "starting.png")
      image("Ending card", "ending.png")
      source("Talk strip", "image_source", { "file" => File.join(@current, "strip.png"), "unload" => false })
      source("Lower third", "image_source", { "file" => File.join(@current, "lower-third.png"), "unload" => false })
      source("Break card", "image_source", { "file" => File.join(@current, "break.png"), "unload" => false })

      mic_delay = @camera_audio == @mic ? 0 : @mic_delay_ms
      source("Mic", "pulse_input_capture", { "device_id" => @mic }, sync: mic_delay * 1_000_000, mixers: 0xff,
             filters: [
               filter("Noise suppression", "noise_suppress_filter_v2", { "method" => "rnnoise" }),
               filter("Compressor", "compressor_filter", { "ratio" => 4.0, "threshold" => -20.0, "attack_time" => 6,
                                                           "release_time" => 60, "output_gain" => 3.0 }),
               filter("Limiter", "limiter_filter", { "threshold" => -2.0, "release_time" => 60 })
             ])
      return if @camera_audio.nil? || @camera_audio == @mic

      # A backup: the camera's own microphone, muted until needed.
      source("Camera audio", "pulse_input_capture", { "device_id" => @camera_audio }, mixers: 0xff, muted: true)
    end

    def build_scenes
      slides_items = []
      slides_items << item("Slides (screen share)", visible: @slides_device.nil?, **fit(0, 0, WIDTH, HEIGHT))
      slides_items << item("Slides (HDMI)", **fit(0, 0, WIDTH, HEIGHT)) if @slides_device
      scene(SLIDES_INPUT, slides_items)

      audio = [item("Mic"), (item("Camera audio") if find("Camera audio"))].compact
      camera = ->(**box) { @camera ? [item("Camera input", **box)] : [] }

      scene("Starting soon", [item("Starting soon card"), *audio], hotkey: SCENES["Starting soon"])
      scene("Camera", [*camera.(**fill(0, 0, WIDTH, HEIGHT)), item("Lower third"), *audio], hotkey: SCENES["Camera"])
      scene("Slides + camera", [
        item("Background"),
        item(SLIDES_INPUT, **fit(*SLIDES_BOX.values)),
        *camera.(**fill(*CAMERA_BOX.values)),
        item("Talk strip"),
        *audio
      ], hotkey: SCENES["Slides + camera"])
      scene("Slides", [item(SLIDES_INPUT, **fit(0, 0, WIDTH, HEIGHT)), *audio], hotkey: SCENES["Slides"])
      scene("Break", [item("Break card"), *audio], hotkey: SCENES["Break"])
      scene("Ending", [item("Ending card"), *audio], hotkey: SCENES["Ending"])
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

    def scene(name, items, hotkey: nil)
      items.each_with_index { |entry, index| entry["id"] = index + 1 }
      source(name, "scene", { "id_counter" => items.size, "custom_size" => false, "items" => items })
      @sources.last["hotkeys"] = { "OBSBasic.SelectScene" => hotkey ? [{ "key" => hotkey }] : [] }
    end

    def find(name) = @sources.find { _1["name"] == name }

    def item(name, visible: true, x: 0, y: 0, bounds: nil, bounds_type: 0, crop: false, align: TOP_LEFT)
      source = find(name) or raise "No source #{name}"
      {
        "name" => name, "source_uuid" => source["uuid"], "visible" => visible, "locked" => false, "rot" => 0.0,
        "pos" => { "x" => x.to_f, "y" => y.to_f }, "scale" => { "x" => 1.0, "y" => 1.0 }, "align" => align,
        "bounds_type" => bounds_type, "bounds_align" => CENTER, "bounds_crop" => crop,
        "bounds" => { "x" => (bounds || [0, 0])[0].to_f, "y" => (bounds || [0, 0])[1].to_f },
        "crop_left" => 0, "crop_top" => 0, "crop_right" => 0, "crop_bottom" => 0,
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
