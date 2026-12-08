require_relative "test_helper"

class CutTest < Minitest::Test
  def test_pairs_markers_into_talks
    assert_equal [[10, 20], [30, 40], [50, nil]], Livestream::Cut.pair([10, 20, 30, 40, 50], 3)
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
