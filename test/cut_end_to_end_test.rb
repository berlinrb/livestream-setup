require_relative "test_helper"
require "tmpdir"

# Makes a short recording with a chapter per scene change, the way
# obs/berlinrb.lua marks them, and cuts it with bin/cut.
class CutEndToEndTest < Minitest::Test
  def test_plan_and_export
    Dir.mktmpdir do |dir|
      recording = File.join(dir, "berlinrb-4 2026-12-08 18-55-00.mp4")
      metadata = File.join(dir, "chapters.txt")
      scenes = [[0, "Starting soon"], [2, "Andrew Culver: intro"], [3, "Andrew Culver: slides"], [5, "Welcome"],
                [7, "Alex Adam: intro"], [11, "Break, then Marco Roth"], [13, "Marco Roth: slides"]]
      ends = scenes.drop(1).map(&:first) + [20]
      File.write(metadata, ";FFMETADATA1\n" + scenes.zip(ends).map { |(start, title), finish|
        "[CHAPTER]\nTIMEBASE=1/1000\nSTART=#{start * 1000}\nEND=#{finish * 1000}\ntitle=#{title}\n"
      }.join)
      assert system("ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=20",
                    "-f", "lavfi", "-i", "sine=frequency=440:duration=20", "-i", metadata, "-map_metadata", "2",
                    "-map_chapters", "2", "-c:v", "libx264", "-g", "60", "-c:a", "aac", "-shortest", recording)

      bin = File.expand_path("../bin/cut", __dir__)
      fixture = File.join(FIXTURES, "meetups.yml")
      assert system(bin, "plan", recording, "--meetups", fixture, out: File::NULL)
      plan = YAML.safe_load_file(recording.sub(/\.mp4\z/, ".cuts.yml"))
      assert_equal 4, plan["meetup"]
      assert_equal [["00:00:02.000", "00:00:05.000"], ["00:00:07.000", "00:00:11.000"], ["00:00:13.000", "00:00:20.000"]],
                   plan["talks"].map { [_1["start"], _1["end"]] }

      assert system(bin, "export", recording.sub(/\.mp4\z/, ".cuts.yml"), "--meetups", fixture, out: File::NULL)
      video = File.join(dir, "02-alex-adam.mp4")
      length = `ffprobe -v error -show_entries format=duration -of csv=p=0 "#{video}"`.to_f
      assert_in_delta 4.0, length, 0.15
      assert_equal "Who Builds the Traffic Lights? What the automobile teaches us about AI – Alex Adam | Berlin.rb",
                   File.readlines(File.join(dir, "02-alex-adam.txt")).first.chomp
    end
  end
end
