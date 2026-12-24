require_relative 'test_helper'
require_relative 'offline_apis'
require 'stringio'

# Covers QCEWFetcher.parse_multipliers - the pure CSV -> multipliers transform - and what happens
# when the data can't be fetched. A multiplier is never guessed: the run stops instead.
class QCEWFetcherTest < Minitest::Test
  def silence_io
    original_stdout = $stdout
    $stdout = StringIO.new
    yield
  ensure
    $stdout = original_stdout
  end

  # Every area at 1000 a week except the given ones; nil leaves the area out. own_code 5 = private
  # sector, 1 = federal government.
  def csv_with(wages = {})
    all = STATE_FIPS.keys.to_h { |code| [code, 1000] }.merge(wages).compact
    ['own_code,area_fips,annual_avg_wkly_wage', *all.map { |code, wage| "5,#{STATE_FIPS[code]},#{wage}" }, '1,US000,9999'].join("\n")
  end

  def parse(csv)
    silence_io { QCEWFetcher.parse_multipliers(csv, 2024) }
  end

  def test_computes_state_to_national_ratios
    result = parse(csv_with('CA' => 1250, 'TX' => 800))

    assert_equal({ value: 1.0, source: 'qcew_2024' }, result['US'])
    assert_equal({ value: 1.25, source: 'qcew_2024' }, result['CA'])
    assert_equal({ value: 0.8, source: 'qcew_2024' }, result['TX'])
  end

  def test_ignores_non_private_sector_rows
    # The own_code 1 row for US000 (wage 9999) must not become the national base;
    # otherwise CA's ratio would be 1250/9999, not 1250/1000.
    assert_equal 1.25, parse(csv_with('CA' => 1250))['CA'][:value]
  end

  def test_returns_a_multiplier_for_every_known_state
    assert_equal STATE_FIPS.keys.sort, parse(csv_with).keys.sort
  end

  def test_raises_when_an_area_has_no_usable_wage
    [{ 'NY' => nil }, { 'NY' => 'N/A' }, { 'NY' => 0 }].each do |wages|
      error = assert_raises(RuntimeError, wages.inspect) { parse(csv_with(wages)) }
      assert_match(/no wage for NY$/, error.message)
    end
    assert_match(/no wage for US$/, assert_raises(RuntimeError) { parse(csv_with('US' => nil)) }.message)
  end

  # ---- fetching ----------------------------------------------------------------

  LAST_YEAR = Date.today.year - 1

  # Returns [year used, years requested, retry delays] with QCEW answered by `source`.
  def fetch_with(source)
    apis = OfflineApis.new(qcew: source)
    _, year = silence_io { apis.stub { QCEWFetcher.fetch_state_multipliers } }
    [year, apis.requests.map { |_, path| path[/\d{4}/].to_i }, apis.sleeps]
  end

  # Answers with each of `failures` in turn, then with real data.
  def failing_first(*failures)
    lambda do |_path|
      failure = failures.shift
      raise failure if failure.is_a?(Class)
      failure || [200, OfflineApis.new.qcew_body]
    end
  end

  def test_dropped_connection_is_retried_for_the_same_year
    year, requested, = fetch_with(failing_first(Errno::ECONNRESET, Net::ReadTimeout))
    assert_equal LAST_YEAR, year
    assert_equal [LAST_YEAR] * 3, requested
  end

  def test_server_error_is_retried_for_the_same_year
    year, requested, = fetch_with(failing_first([503, 'Service Unavailable']))
    assert_equal LAST_YEAR, year
    assert_equal [LAST_YEAR] * 2, requested
  end

  # BLS answers 404 until it publishes a year, about June of the next one.
  def test_unpublished_year_goes_straight_to_the_year_before
    year, requested, delays = fetch_with(failing_first([404, 'Not Found']))
    assert_equal LAST_YEAR - 1, year
    assert_equal [LAST_YEAR, LAST_YEAR - 1], requested
    assert_empty delays
  end

  # The older year would shift every state's income, so it is not a substitute for a failed request.
  def test_stops_after_three_failed_tries_instead_of_using_the_older_year
    apis = OfflineApis.new(qcew: ->(_) { raise SocketError, 'down' })
    assert_raises(SocketError) { silence_io { apis.stub { QCEWFetcher.fetch_state_multipliers } } }
    assert_equal [LAST_YEAR] * 3, apis.requests.map { |_, path| path[/\d{4}/].to_i }
  end

  def test_stops_when_neither_year_is_published
    error = assert_raises(RuntimeError) { fetch_with(->(_) { [404, 'Not Found'] }) }
    assert_includes error.message, "#{LAST_YEAR} or #{LAST_YEAR - 1}"
  end
end
