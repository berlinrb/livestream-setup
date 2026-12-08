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

    def self.out_dir(meetup) = File.join(ROOT, "out", meetup.number.to_s)

    def self.current_dir = File.join(ROOT, "out", "current")
  end
end
