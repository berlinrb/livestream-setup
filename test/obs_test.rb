require_relative "test_helper"
require "tmpdir"

class OBSTest < Minitest::Test
  V = Livestream::Devices::Video

  def obs(slides: nil, camera_audio: "camlink-audio", mic: "flow8")
    Livestream::OBS.new(camera: V.new(path: "/dev/v4l/by-id/cam", name: "Cam Link 4K"), slides_device: slides,
                        ninja_url: "https://vdo.ninja/?view=x", mic:, mic_delay_ms: 95, camera_audio:,
                        graphics: "/g", current: "/c")
  end

  def scenes(collection) = collection["sources"].select { _1["id"] == "scene" }

  def items(collection, name) = collection["sources"].find { _1["name"] == name }["settings"]["items"]

  def test_every_scene_item_points_at_a_source
    [obs, obs(slides: V.new(path: "/dev/v4l/by-id/hdmi", name: "USB Video"))].each do |o|
      collection = o.scene_collection
      uuids = collection["sources"].to_h { [_1["uuid"], _1["name"]] }
      scenes(collection).each do |scene|
        scene["settings"]["items"].each { assert_equal _1["name"], uuids[_1["source_uuid"]] }
      end
      assert_equal collection["scene_order"].map { _1["name"] }.sort, scenes(collection).map { _1["name"] }.sort
    end
  end

  def test_scenes_and_hotkeys
    collection = obs.scene_collection
    Livestream::OBS::SCENES.each do |name, key|
      scene = collection["sources"].find { _1["name"] == name }
      assert_equal [{ "key" => key }], scene["hotkeys"]["OBSBasic.SelectScene"]
    end
    assert_equal "Starting soon", collection["current_scene"]
  end

  def test_screen_sharing_shows_without_a_capture_device
    slides = items(obs.scene_collection, "Slides input")
    assert_equal [["Slides (screen share)", true]], slides.map { [_1["name"], _1["visible"]] }
  end

  def test_a_capture_device_shows_with_screen_sharing_hidden_behind_it
    slides = items(obs(slides: V.new(path: "/dev/v4l/by-id/hdmi", name: "USB Video")).scene_collection, "Slides input")
    assert_equal [["Slides (screen share)", false], ["Slides (HDMI)", true]], slides.map { [_1["name"], _1["visible"]] }
  end

  def test_a_separate_mic_is_delayed_to_the_camera_and_the_camera_audio_kept_muted
    sources = obs.scene_collection["sources"]
    mic = sources.find { _1["name"] == "Mic" }
    assert_equal 95_000_000, mic["sync"]
    assert_equal %w[noise_suppress_filter_v2 compressor_filter limiter_filter], mic["filters"].map { _1["id"] }
    assert sources.find { _1["name"] == "Camera audio" }["muted"]
  end

  def test_the_camera_audio_as_mic_is_not_delayed
    sources = obs(mic: "camlink-audio").scene_collection["sources"]
    assert_equal 0, sources.find { _1["name"] == "Mic" }["sync"]
    assert_nil sources.find { _1["name"] == "Camera audio" }
  end

  def test_writes_the_profile_keeping_the_stream_key
    Dir.mktmpdir do |dir|
      args = { dir:, encoder: "ffmpeg_vaapi_tex", encoder_settings: { "bitrate" => 6000 }, record_settings: { "bitrate" => 12_000 },
               recordings: File.join(dir, "rec"), fps: 30, filename: "berlinrb-4 %CCYY" }
      obs.write(**args, stream_key: "secret")
      obs.write(**args, stream_key: nil)
      profile = File.join(dir, "basic", "profiles", "Berlin.rb")
      assert_equal "secret", JSON.parse(File.read(File.join(profile, "service.json")))["settings"]["key"]
      ini = File.read(File.join(profile, "basic.ini"))
      assert_includes ini, "Encoder=ffmpeg_vaapi_tex"
      assert_includes ini, "RecFormat2=hybrid_mp4"
      assert_includes ini, 'OBSBasic.AddChapterMarker={"bindings":[{"key":"OBS_KEY_F9"}]}'
      assert JSON.parse(File.read(File.join(dir, "basic", "scenes", "Berlin.rb.json")))["sources"].any?
      assert Dir.glob(File.join(dir, "basic", "scenes", "*.bak")).any?
    end
  end
end

class OBSNamesTest < Minitest::Test
  def test_source_names_are_unique
    obs = Livestream::OBS.new(camera: Livestream::Devices::Video.new(path: "/dev/a", name: "Cam"),
                              slides_device: Livestream::Devices::Video.new(path: "/dev/b", name: "HDMI"),
                              ninja_url: "u", mic: "m", mic_delay_ms: 95, camera_audio: "c", graphics: "/g", current: "/c")
    names = obs.scene_collection["sources"].map { _1["name"] }
    assert_equal names.uniq, names
  end
end
