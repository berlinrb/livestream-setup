require "fileutils"
require "yaml"

module Livestream
  ROOT = File.expand_path("../..", __dir__)

  # config.yml holds the defaults; config.local.yml (not committed) overrides
  # them for one machine.
  module Config
    def self.load
      base = YAML.safe_load_file(File.join(ROOT, "config.yml"))
      local = File.join(ROOT, "config.local.yml")
      File.exist?(local) ? base.merge(YAML.safe_load_file(local) || {}) : base
    end

    # The meetup, in the running order set with bin/setup --order (kept in
    # out/<meetup>/order), or berlinrb.org's order.
    def self.meetup(source, number: nil, order: nil)
      meetup = Meetup.load(source, number:)
      file = File.join(out_dir(meetup), "order")
      if order
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, order.join("\n") + "\n")
      end
      saved = File.exist?(file) ? File.readlines(file, chomp: true).reject(&:empty?) : []
      saved.empty? ? meetup : Meetup.load(source, number: meetup.number, order: saved)
    end

    def self.out_dir(meetup) = File.join(ROOT, "out", meetup.number.to_s)
  end
end
