require "open3"

module Livestream
  # Finds the camera, the slides capture device, the microphone and the best
  # H.264 encoder on this machine.
  module Devices
    Video = Data.define(:path, :name) do
      def readable? = File.readable?(File.realpath(path)) rescue false
    end
    Audio = Data.define(:name, :description)

    module_function

    # Capture devices by their stable /dev/v4l/by-id path. Loopback devices
    # (virtual cameras) have none, so they never show up here.
    def video
      Dir.glob("/dev/v4l/by-id/*-video-index0").sort.map do |path|
        info, = Open3.capture2e("v4l2-ctl", "-d", path, "--info")
        card = info[/Card type\s*:\s*(.+)/, 1].to_s.strip
        Video.new(path:, name: card.empty? ? File.basename(path) : card.split(": ").uniq.join(": "))
      end
    end

    # Laptops' own cameras: never picked by "auto".
    BUILT_IN = /webcam|integrated|ir camera|facetime|built-?in|hd camera/i

    # Picks the camera and the slides device from the capture devices.
    # Returns [camera, slides]; slides is nil when there is no second device
    # (screen sharing then brings in the slides).
    def assign(devices, camera: "auto", slides: "auto", camera_match: "Cam Link", swap: false)
      find = ->(want) { devices.find { _1.path == want || File.realpath(_1.path) == File.realpath(want) } || Video.new(path: want, name: want) }
      external = devices.reject { _1.name.match?(BUILT_IN) }
      cam = camera == "auto" ? (external.find { _1.name.match?(/#{camera_match}/i) } || external.first) : find.(camera)
      rest = external.reject { _1.path == cam&.path }
      slide =
        case slides
        when "ninja" then nil
        when "auto" then rest.first
        else find.(slides)
        end
      cam, slide = slide, cam if swap && slide
      [cam, slide]
    end

    # A virtual camera re-exposing a device this user can't open (such as
    # v4l2-relayd's copy of a Cam Link), by its name.
    def loopback_for(device)
      short = device.name.split(": ").first
      real = Dir.glob("/dev/v4l/by-id/*").map { File.realpath(_1) rescue nil }
      Dir.glob("/sys/class/video4linux/video*").sort_by { _1[/\d+\z/].to_i }.each do |sys|
        node = "/dev/#{File.basename(sys)}"
        next if real.include?(node) || !File.readable?(node)
        next unless (File.read(File.join(sys, "name")).strip rescue "") == short

        return Video.new(path: node, name: "#{short} (virtual camera)")
      end
      nil
    end

    def audio_sources
      out, status = Open3.capture2e("pactl", "list", "short", "sources")
      return [] unless status.success?

      descriptions = {}
      current = nil
      details, = Open3.capture2e("pactl", "list", "sources")
      details.each_line do |line|
        current = line[/^\s*Name: (.+)/, 1] || current
        descriptions[current] = line[/^\s*Description: (.+)/, 1].strip if current && line.match?(/^\s*Description:/)
      end
      out.lines.map { _1.split("\t")[1] }.compact.reject { _1.end_with?(".monitor") }
         .map { Audio.new(name: _1, description: descriptions[_1] || _1) }
    end

    # Returns [microphone source name, whether it is the camera's own audio].
    # auto prefers the camera's audio (a wireless mic into the camera arrives
    # in sync with the picture), then a USB audio interface, then the default.
    def microphone(sources, preference: "auto", camera_match: "Cam Link")
      return [preference, preference.match?(/#{camera_match.gsub(" ", "_")}/i)] unless preference == "auto"

      camera_audio = sources.find { _1.name.match?(/#{camera_match.gsub(" ", "_")}/i) }
      return [camera_audio.name, true] if camera_audio

      interface = sources.find do |source|
        source.name.start_with?("alsa_input.usb-") && !source.name.match?(/webcam|camera|capture/i)
      end
      return [interface.name, false] if interface

      ["default", false]
    end

    # The camera's audio through its capture device, for a muted backup when
    # the microphone is something else.
    def camera_audio(sources, camera_match: "Cam Link")
      sources.find { _1.name.match?(/#{camera_match.gsub(" ", "_")}/i) }&.name
    end

    # The best H.264 encoder that actually works here: NVENC, then VAAPI, then
    # x264. Returns [OBS encoder id, settings for it].
    def encoder(bitrate:)
      common = { "rate_control" => "CBR", "bitrate" => bitrate, "keyint_sec" => 2 }
      return ["obs_nvenc_h264_tex", common.merge("preset2" => "p5", "profile" => "high", "bf" => 2)] if encodes?("h264_nvenc")

      device = Dir.glob("/dev/dri/renderD*").sort.find { encodes?("h264_vaapi", device: _1) }
      return ["ffmpeg_vaapi_tex", common.merge("vaapi_device" => device)] if device

      ["obs_x264", common.merge("preset" => "veryfast", "profile" => "high")]
    end

    def encodes?(codec, device: nil)
      input = %w[-f lavfi -i testsrc2=size=1280x720:rate=30 -t 1]
      args =
        if device
          ["-vaapi_device", device, *input, "-vf", "format=nv12,hwupload", "-c:v", codec]
        else
          [*input, "-c:v", codec]
        end
      _, status = Open3.capture2e("ffmpeg", "-hide_banner", "-loglevel", "error", *args, "-f", "null", "-")
      status.success?
    rescue Errno::ENOENT
      false
    end
  end
end
