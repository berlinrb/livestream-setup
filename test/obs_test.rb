require_relative "test_helper"
require "tmpdir"

class OBSTest < Minitest::Test
  V = Livestream::Devices::Video

  def meetup = Livestream::Meetup.load(File.join(FIXTURES, "meetups.yml"), number: 4, order: %w[Marco Alex Andrew])

  def obs(slides: nil, camera_audio: "camlink-audio", mic: "flow8", camera: V.new(path: "/dev/v4l/by-id/cam", name: "Cam Link 4K"))
    Livestream::OBS.new(meetup:, camera:, slides_device: slides, ninja_url: "https://vdo.ninja/?view=x", mic:,
                        mic_delay_ms: 95, camera_audio:, graphics: "/g", script: "/s/berlinrb.lua")
  end

  def hdmi = V.new(path: "/dev/v4l/by-id/hdmi", name: "USB Video")

  def scenes(collection) = collection["sources"].select { _1["id"] == "scene" }

  def items(collection, name) = collection["sources"].find { _1["name"] == name }["settings"]["items"]

  def test_the_scene_list_is_the_running_order
    assert_equal ["Starting soon", "Welcome",
                  "Marco Roth: intro", "Marco Roth: slides",
                  "Break, then Alex Adam", "Alex Adam: intro", "Alex Adam: slides",
                  "Break, then Andrew Culver", "Andrew Culver: intro", "Andrew Culver: slides",
                  "Ending", "Face cam", "Slides input", "Slides only"],
                 obs.scene_collection["scene_order"].map { _1["name"] }
  end

  def test_every_scene_item_points_at_a_source_and_names_are_unique
    [obs, obs(slides: hdmi), obs(camera: nil)].each do |o|
      collection = o.scene_collection
      uuids = collection["sources"].to_h { [_1["uuid"], _1["name"]] }
      scenes(collection).each do |scene|
        scene["settings"]["items"].each { assert_equal _1["name"], uuids[_1["source_uuid"]] }
        ids = scene["settings"]["items"].map { _1["id"] }
        assert_equal (1..ids.size).to_a, ids
      end
      names = collection["sources"].map { _1["name"] }
      assert_equal names.uniq, names
      assert_equal collection["scene_order"].map { _1["name"] }.sort, scenes(collection).map { _1["name"] }.sort
    end
  end

  def test_scenes
    collection = obs.scene_collection
    assert_equal ["Camera input", "Mic", "Camera audio"], items(collection, "Welcome").map { _1["name"] }
    assert_equal ["Camera input", "Marco Roth: name", "Mic", "Camera audio"], items(collection, "Marco Roth: intro").map { _1["name"] }
    slides = items(collection, "Marco Roth: slides")
    assert_equal ["Slides input", "Face cam", "Marco Roth: circle", "Mic", "Camera audio"], slides.map { _1["name"] }
    face = slides[1]
    assert_equal [420, 420], [face["crop_left"], face["crop_right"]]
    assert_in_delta 300.0 / 1080, face["scale"]["x"]
    assert_equal "mask_filter_v2", collection["sources"].find { _1["name"] == "Face cam" }["filters"].first["id"]
    assert_equal [{ "path" => "/s/berlinrb.lua", "settings" => {} }], collection["modules"]["scripts-tool"]
  end

  def test_screen_sharing_shows_without_a_capture_device
    assert_equal [["Slides (screen share)", true]], items(obs.scene_collection, "Slides input").map { [_1["name"], _1["visible"]] }
  end

  def test_a_capture_device_shows_with_screen_sharing_hidden_behind_it
    assert_equal [["Slides (screen share)", false], ["Slides (HDMI)", true]],
                 items(obs(slides: hdmi).scene_collection, "Slides input").map { [_1["name"], _1["visible"]] }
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
      assert JSON.parse(File.read(File.join(dir, "basic", "scenes", "Berlin.rb.json")))["sources"].any?
      assert Dir.glob(File.join(dir, "basic", "scenes", "*.bak")).any?
    end
  end
end
