require "date"
require "net/http"
require "uri"
require "yaml"

module Livestream
  # A meetup and its talks, read from berlinrb.org's data/meetups.yml.
  class Meetup
    Talk = Data.define(:number, :speaker, :title, :format, :abstract) do
      def lightning? = format.to_s.match?(/lightning/i)

      # The part before a colon, the way berlinrb.org lists talks.
      def short_title = title.to_s.split(": ", 2).first

      # berlinrb.org's sync attaches a video to a talk by this title.
      def youtube_title = "#{title} – #{speaker} | Berlin.rb"

      def slug = speaker.to_s.downcase.unicode_normalize(:nfkd).gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
    end

    attr_reader :number, :date, :starts_at, :venue, :address, :talks

    # order: speakers' names (or a part of each, such as a first name) in the
    # order they speak, when it isn't the order berlinrb.org lists them in.
    def self.load(source, number: nil, today: Date.today, order: nil)
      list = YAML.safe_load(read(source), permitted_classes: [Date])
      data =
        if number
          list.find { _1["number"] == number } or abort "No meetup ##{number} in #{source}"
        else
          list.select { Date.parse(_1["date"].to_s) >= today }.min_by { Date.parse(_1["date"].to_s) } ||
            list.max_by { _1["number"] }
        end
      new(data, order:)
    end

    def self.read(source)
      return File.read(source) unless source.match?(%r{\Ahttps?://})

      response = Net::HTTP.get_response(URI(source))
      raise "Could not read #{source}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      response.body
    end

    def initialize(data, order: nil)
      @number = data["number"]
      @date = Date.parse(data["date"].to_s)
      @starts_at = data["starts_at"]
      @venue = data["venue"]
      @address = data["address"]
      talks = data["talks"] || []
      talks = reorder(talks, order) if order && !order.empty?
      @talks = talks.each_with_index.map do |talk, index|
        Talk.new(number: index + 1, speaker: talk["speaker"], title: talk["title"] || "Talk to be announced",
                 format: talk["format"], abstract: talk["abstract"])
      end
    end

    def reorder(talks, order)
      picked = order.map do |name|
        matches = talks.select { _1["speaker"].to_s.downcase.include?(name.strip.downcase) }
        raise ArgumentError, "No talk by #{name.strip} at ##{@number}" if matches.empty?
        raise ArgumentError, "#{name.strip} matches #{matches.map { _1["speaker"] }.join(" and ")}" if matches.size > 1

        matches.first
      end
      picked.uniq + (talks - picked)
    end

    def name = "Berlin.rb ##{number}"

    def livestream_title = "Berlin.rb ##{number} Livestream"

    def date_label = date.strftime("%-d %b %Y")

    def talk(number) = talks.find { _1.number == number } || abort("Meetup ##{self.number} has no talk #{number}")
  end
end
