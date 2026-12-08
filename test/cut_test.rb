require_relative "test_helper"

class CutTest < Minitest::Test
  C = Livestream::Cut::Chapter

  def chapters
    [C.new(time: 0, title: "Starting soon"), C.new(time: 300, title: "Welcome"),
     C.new(time: 400, title: "Marco Roth: intro"), C.new(time: 460, title: "Marco Roth: slides"),
     C.new(time: 2800, title: "Marco Roth: intro"), C.new(time: 3100, title: "Break, then Alex Adam"),
     C.new(time: 3700, title: "Alex Adam: intro"), C.new(time: 3720, title: "Alex Adam: slides")]
  end

  def test_a_talk_runs_from_its_first_scene_to_the_next_scene_of_someone_else
    assert_equal [400, 3100], Livestream::Cut.span(chapters, "Marco Roth", 5000)
  end

  def test_a_talk_still_running_ends_with_the_recording
    assert_equal [3700, 5000], Livestream::Cut.span(chapters, "Alex Adam", 5000)
  end

  def test_a_talk_never_shown
    assert_equal [nil, nil], Livestream::Cut.span(chapters, "Andrew Culver", 5000)
  end

  def test_timestamps_round_trip
    assert_equal "01:02:03.500", Livestream::Cut.timestamp(3723.5)
    assert_in_delta 3723.5, Livestream::Cut.seconds("01:02:03.500")
    assert_in_delta 90, Livestream::Cut.seconds("1:30")
  end

  def test_ffmpeg_args_fade_and_level
    args = Livestream::Cut.ffmpeg_args("in.mp4", 60, 120, "out.mp4", encoder: nil)
    assert_equal %w[ffmpeg -hide_banner -y -ss 60.000 -to 120.000 -i in.mp4], args.first(9)
    assert_includes args.join(" "), "fade=t=out:st=59.500:d=0.5"
    assert_includes args.join(" "), "loudnorm=I=-14"
    assert_includes args, "libx264"
  end

  def test_ffmpeg_args_vaapi_puts_the_device_before_the_input
    args = Livestream::Cut.ffmpeg_args("in.mp4", 0, 10, "out.mp4", encoder: "/dev/dri/renderD128")
    assert_operator args.index("-vaapi_device"), :<, args.index("-i")
    assert_includes args, "h264_vaapi"
  end

  def test_copy_skips_encoding
    assert_includes Livestream::Cut.ffmpeg_args("in.mp4", 0, 10, "out.mp4", encoder: nil, copy: true), "copy"
  end
end
