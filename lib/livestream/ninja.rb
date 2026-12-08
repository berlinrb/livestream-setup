require "securerandom"

module Livestream
  # Screen sharing through VDO.Ninja (https://docs.vdo.ninja): the speaker
  # opens a link in their browser and OBS shows that stream. Free, nothing to
  # install, works in Chrome, Edge and Firefox on macOS, Windows and Linux.
  module Ninja
    module_function

    # A stream ID nobody can guess, kept per meetup so links sent to speakers
    # before the event keep working when setup runs again.
    def stream_id(state_file, meetup)
      return File.read(state_file).strip if File.exist?(state_file)

      id = "berlinrb#{meetup.number}#{SecureRandom.alphanumeric(10).downcase}"
      File.write(state_file, id)
      id
    end

    # What the speaker opens: share a screen at 1080p, no camera, no mic.
    def speaker_url(id) = "https://vdo.ninja/?push=#{id}&screenshare&quality=0&maxframerate=30&audiodevice=0&label=Slides"

    # What OBS shows: only that stream, without VDO.Ninja's interface.
    def obs_url(id) = "https://vdo.ninja/?view=#{id}&cleanoutput&videobitrate=8000&scale=100&noaudio"
  end
end
