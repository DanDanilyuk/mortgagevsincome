require_relative 'test_helper'

class HomePriceEnhancerTest < Minitest::Test
  def obs(date_str, value)
    { 'date' => date_str, 'value' => value.to_s }
  end

  def thursdays_between(start_date, end_date)
    days = []
    d = start_date
    while d <= end_date
      days << d if d.thursday?
      d += 1
    end
    days
  end

  def silence_io
    original_stdout = $stdout
    $stdout = StringIO.new
    yield
  ensure
    $stdout = original_stdout
  end

  def test_matches_thursdays_and_marks_observed_within_range
    monthly = [
      obs('2025-01-01', '300000'),
      obs('2025-02-01', '310000'),
      obs('2025-03-01', '320000')
    ]
    thursdays = thursdays_between(Date.new(2025, 1, 1), Date.new(2025, 3, 31))

    result = silence_io { HomePriceEnhancer.match_thursday_dates(monthly, thursdays) }
    assert_equal thursdays.length, result.length

    observed_points = result.select { |r| r['observed'] }
    assert observed_points.any?, 'expected at least one observed point'

    interpolated_points = result.select { |r| r['interpolated'] }
    assert interpolated_points.any?, 'expected at least one interpolated point'
  end

  def test_raises_when_last_observation_value_is_invalid
    monthly = [
      obs('2025-01-01', '300000'),
      obs('2025-02-01', 'not-a-number')
    ]
    thursdays = thursdays_between(Date.new(2025, 1, 1), Date.new(2025, 2, 28))

    silence_io do
      assert_raises(RuntimeError) do
        HomePriceEnhancer.match_thursday_dates(monthly, thursdays)
      end
    end
  end

  def test_skips_middle_observations_with_invalid_values
    monthly = [
      obs('2025-01-01', '300000'),
      obs('2025-02-01', 'not-a-number'),
      obs('2025-03-01', '320000')
    ]
    thursdays = thursdays_between(Date.new(2025, 1, 1), Date.new(2025, 3, 31))

    result = silence_io { HomePriceEnhancer.match_thursday_dates(monthly, thursdays) }
    assert_equal thursdays.length, result.length

    observed_points = result.select { |r| r['observed'] }
    observed_values = observed_points.map { |r| r['value'].to_f }
    refute_includes observed_values, 0.0, 'invalid observation must not appear as 0.0'
  end

  def test_does_not_corrupt_growth_rate_when_anchor_invalid
    monthly = (1..6).map do |m|
      next obs("2025-0#{m}-01", 'not-a-number') if m == 1 # anchor 6 months back is invalid
      obs("2025-0#{m}-01", (300_000 + m * 1000).to_s)
    end
    thursdays = thursdays_between(Date.new(2025, 1, 1), Date.new(2025, 9, 30))

    result = silence_io { HomePriceEnhancer.match_thursday_dates(monthly, thursdays) }

    extrapolated = result.select { |r| r['estimated'] && r['estimation_method'] == 'trend_only' }
    extrapolated.each do |row|
      assert_in_delta 0.0, row['monthly_growth_rate'], 0.0001,
        "expected 0.0% growth when 6-months-ago anchor is invalid, got #{row['monthly_growth_rate']}"
    end
  end

  # The 10-year window opens mid-month, so its first week can be three weeks after a release.
  def test_first_week_does_not_borrow_a_release_from_weeks_earlier
    monthly = [obs('2016-12-01', 100_000), obs('2017-01-01', 103_100), obs('2017-02-01', 106_200)]
    thursdays = thursdays_between(Date.new(2016, 12, 22), Date.new(2017, 1, 26))

    first = silence_io { HomePriceEnhancer.match_thursday_dates(monthly, thursdays) }.first

    refute first['observed'], 'December 22 is not the December 1 release'
    assert_in_delta 102_100, first['value'].to_f, 1, '21 of the 31 days from 100,000 to 103,100'
  end

  # Thanksgiving week is published on Wednesday, so December 1, 2024 is 4 days from both neighbours.
  def test_release_four_days_from_the_nearest_week_is_still_observed
    monthly = [obs('2024-11-01', 100_000), obs('2024-12-01', 103_000), obs('2025-01-01', 106_000)]
    weeks = %w[2024-11-07 2024-11-14 2024-11-21 2024-11-27 2024-12-05 2024-12-12].map { |d| Date.parse(d) }

    rows = silence_io { HomePriceEnhancer.match_thursday_dates(monthly, weeks) }.to_h { |r| [r['date'], r] }

    assert rows['2024-11-27']['observed']
    assert_equal 103_000.0, rows['2024-11-27']['value'].to_f
  end

  # Prices rise 3% a month through the 2026-08-01 release; the weeks run on past it.
  def rows_around_the_last_release
    monthly = (1..8).map { |m| obs("2026-0#{m}-01", (300_000 * 1.03**(m - 1)).round(2)) }
    thursdays = thursdays_between(Date.new(2026, 7, 2), Date.new(2026, 9, 24))
    silence_io { HomePriceEnhancer.match_thursday_dates(monthly, thursdays) }
  end

  def test_weeks_after_the_last_release_are_estimated_not_interpolated
    estimated, before = rows_around_the_last_release.partition { |r| r['price_estimated'] }

    assert_equal '2026-08-06', estimated.first['date'], 'the first week after the 2026-08-01 release'
    assert_equal '2026-07-30', before.last['date']
    assert estimated.all? { |r| r['estimated'] && !r['interpolated'] }
  end

  # The rest of the release month used to stay flat, then take the whole month's growth in one week.
  def test_price_keeps_its_pace_past_the_last_release
    prices = rows_around_the_last_release.last(8).map { |r| r['value'].to_f }
    weekly_growth = prices.each_cons(2).map { |a, b| (b / a - 1) * 100 }

    # 3% a month is about 0.69% a week.
    weekly_growth.each { |g| assert_in_delta 0.69, g, 0.05, "weekly steps: #{weekly_growth.map { |x| x.round(2) }}" }
  end
end
