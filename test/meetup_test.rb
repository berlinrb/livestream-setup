require_relative "test_helper"

class MeetupTest < Minitest::Test
  def meetups = File.join(FIXTURES, "meetups.yml")

  def test_picks_the_next_meetup
    meetup = Livestream::Meetup.load(meetups, today: Date.new(2026, 11, 20))
    assert_equal 4, meetup.number
    assert_equal ["Andrew Culver", "Alex Adam", "Marco Roth"], meetup.talks.map(&:speaker)
  end

  def test_falls_back_to_the_latest_meetup_once_all_are_past
    assert_equal 4, Livestream::Meetup.load(meetups, today: Date.new(2027, 1, 1)).number
  end

  def test_picks_a_meetup_by_number
    assert_equal 3, Livestream::Meetup.load(meetups, number: 3).number
  end

  def test_youtube_title_matches_what_berlinrb_org_sync_reads
    talk = Livestream::Meetup.load(meetups, number: 4).talk(3)
    title = talk.youtube_title
    match = title.match(/\A(?<title>.+?)\s+[–—-]\s+(?<speaker>[^–—|]+?)\s*\|\s*Berlin\.rb\z/)
    assert_equal "Reactive Rails Views, No Rewrite Required", match[:title]
    assert_equal "Marco Roth", match[:speaker]
  end

  def test_running_order_by_first_names
    meetup = Livestream::Meetup.load(meetups, number: 4, order: %w[Marco Alex Andrew])
    assert_equal ["Marco Roth", "Alex Adam", "Andrew Culver"], meetup.talks.map(&:speaker)
    assert_equal [1, 2, 3], meetup.talks.map(&:number)
  end

  def test_running_order_names_only_some
    assert_equal ["Marco Roth", "Andrew Culver", "Alex Adam"], Livestream::Meetup.load(meetups, number: 4, order: ["marco"]).talks.map(&:speaker)
  end

  def test_running_order_with_an_unknown_name
    assert_raises(ArgumentError) { Livestream::Meetup.load(meetups, number: 4, order: ["Nobody"]) }
  end

  def test_talk_details
    meetup = Livestream::Meetup.load(meetups, number: 4)
    assert meetup.talk(1).lightning?
    refute meetup.talk(2).lightning?
    assert_equal "alex-adam", meetup.talk(2).slug
    assert_equal "Berlin.rb #4 Livestream", meetup.livestream_title
  end
end
