require "json"
require "open3"
require "yaml"

module Livestream
  # Cuts one video per talk out of the evening's recording.
  #
  # obs/berlinrb.lua adds a chapter named after the scene at every scene
  # change, so a talk runs from the first of its speaker's scenes ("Marco
  # Roth: intro", "Marco Roth: slides") to the next scene that isn't one of
  # theirs. plan writes those times into a cuts file to check; export cuts.
  module Cut
    Chapter = Data.define(:time, :title)

    module_function

    def chapters(recording)
      out, status = Open3.capture2("ffprobe", "-v", "error", "-print_format", "json", "-show_chapters", recording)
      raise "ffprobe could not read #{recording}" unless status.success?

      JSON.parse(out)["chapters"].map { Chapter.new(time: _1["start_time"].to_f, title: _1.dig("tags", "title").to_s) }
                                 .sort_by(&:time)
    end

    def duration(recording)
      out, = Open3.capture2("ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", recording)
      out.to_f
    end

    # [start, end] of a speaker's talk: from their first scene to the next
    # scene that isn't theirs, or the end of the recording.
    def span(chapters, speaker, duration)
      own = ->(chapter) { chapter.title.start_with?("#{speaker}:") }
      first = chapters.index(&own) or return [nil, nil]
      after = chapters[first + 1..].find { !own.(_1) }
      [chapters[first].time, after ? after.time : duration]
    end

    def plan(meetup, recording)
      marks = chapters(recording)
      length = duration(recording)
      {
        "meetup" => meetup.number,
        "recording" => File.expand_path(recording),
        "scenes" => marks.map { "#{timestamp(_1.time)} #{_1.title}" },
        "talks" => meetup.talks.map do |talk|
          from, to = span(marks, talk.speaker, length)
          { "talk" => talk.number, "speaker" => talk.speaker, "title" => talk.title,
            "start" => from && timestamp(from), "end" => to && timestamp(to) }
        end
      }
    end

    def timestamp(seconds)
      whole = seconds.floor
      format("%02d:%02d:%02d.%03d", whole / 3600, whole % 3600 / 60, whole % 60, ((seconds - whole) * 1000).round)
    end

    def seconds(stamp)
      parts = stamp.to_s.split(":").map(&:to_f)
      parts.reverse.each_with_index.sum { |value, index| value * 60**index }
    end

    # ffmpeg arguments for one talk: re-encoded so the cut lands on the exact
    # frame, with a short fade in and out and the sound levelled to YouTube's
    # loudness. copy: true cuts without re-encoding (instant, but it starts on
    # the nearest keyframe, up to 2 seconds off).
    def ffmpeg_args(recording, from, to, output, encoder:, copy: false, fade: 0.5)
      length = to - from
      head = ["ffmpeg", "-hide_banner", "-y", "-ss", format("%.3f", from), "-to", format("%.3f", to)]
      return [*head, "-i", recording, "-c", "copy", "-movflags", "+faststart", output] if copy

      fades = "fade=t=in:st=0:d=#{fade},fade=t=out:st=#{format("%.3f", length - fade)}:d=#{fade}"
      audio = "afade=t=in:st=0:d=#{fade},afade=t=out:st=#{format("%.3f", length - fade)}:d=#{fade}," \
              "loudnorm=I=-14:TP=-1.5:LRA=11"
      video =
        case encoder
        when "h264_nvenc" then ["-vf", fades, "-c:v", "h264_nvenc", "-preset", "p6", "-cq", "21", "-b:v", "0"]
        when %r{\A/dev/dri/} then ["-vf", "#{fades},format=nv12,hwupload", "-c:v", "h264_vaapi", "-qp", "20"]
        else ["-vf", fades, "-c:v", "libx264", "-preset", "medium", "-crf", "19"]
        end
      prefix = encoder.to_s.start_with?("/dev/dri/") ? ["-vaapi_device", encoder] : []
      [*head[0, 3], *prefix, *head[3..], "-i", recording, *video, "-r", "30",
       "-af", audio, "-ar", "48000", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", output]
    end

    # The fastest encoder ffmpeg can use here: "h264_nvenc", a VAAPI render
    # node, or nil for x264.
    def encoder
      return "h264_nvenc" if Devices.encodes?("h264_nvenc")

      Dir.glob("/dev/dri/renderD*").sort.find { Devices.encodes?("h264_vaapi", device: _1) }
    end

    def description(meetup, talk)
      lines = []
      lines << talk.abstract.strip << "" unless talk.abstract.to_s.strip.empty?
      lines << "#{talk.speaker} at #{meetup.name}, #{meetup.date.strftime("%-d %B %Y")}#{" at #{meetup.venue}" if meetup.venue}."
      lines << "" << "Berlin.rb is Berlin's Ruby meetup. Next meetups, and how to give a talk: https://berlinrb.org"
      lines.join("\n")
    end
  end
end
