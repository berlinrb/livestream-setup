require_relative "test_helper"
require "tmpdir"

# Makes a short recording with chapter markers, the way OBS writes them on
# F9, and cuts it with bin/cut.
class CutEndToEndTest < Minitest::Test
  def test_plan_and_export
    Dir.mktmpdir do |dir|
      recording = File.join(dir, "berlinrb-4 2026-12-08 18-55-00.mp4")
      metadata = File.join(dir, "chapters.txt")
      marks = [2, 5, 7, 11, 13, 17]
      File.write(metadata, ";FFMETADATA1\n" + [0, *marks].each_cons(2).map { "[CHAPTER]\nTIMEBASE=1/1000\nSTART=#{_1 * 1000}\nEND=#{_2 * 1000}\n" }.join +
                           "[CHAPTER]\nTIMEBASE=1/1000\nSTART=17000\nEND=20000\n")
      assert system("ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=20",
                    "-f", "lavfi", "-i", "sine=frequency=440:duration=20", "-i", metadata, "-map_metadata", "2",
                    "-map_chapters", "2", "-c:v", "libx264", "-g", "60", "-c:a", "aac", "-shortest", recording)

      bin = File.expand_path("../bin/cut", __dir__)
      fixture = File.join(FIXTURES, "meetups.yml")
      assert system(bin, "plan", recording, "--meetups", fixture, out: File::NULL)
      plan = YAML.safe_load_file(recording.sub(/\.mp4\z/, ".cuts.yml"))
      assert_equal 4, plan["meetup"]
      assert_equal [["00:00:02.000", "00:00:05.000"], ["00:00:07.000", "00:00:11.000"], ["00:00:13.000", "00:00:17.000"]],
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
