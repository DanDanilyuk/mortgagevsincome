require_relative 'test_helper'
require_relative 'offline_apis'

# Covers which BLS answers DataFetcher accepts, and what its errors show.
class DataFetcherTest < Minitest::Test
  # Fetches income with BLS answering `messages` next to normal data.
  def fetch_income_with(*messages)
    body = JSON.parse(OfflineApis.new.bls_body).merge('message' => messages)
    apis = OfflineApis.new(bls: ->(_) { [200, JSON.generate(body)] })
    result = nil
    capture_io { apis.stub { result = DataFetcher.new('key', 'key').fetch_bls_income_data } }
    result
  end

  # BLS reports success here but leaves out the newest years, which would then be extrapolated.
  def test_rejects_an_answer_that_leaves_out_years
    error = assert_raises(RuntimeError) do
      fetch_income_with('Year range has been reduced to the system-allowed limit of 20 years.')
    end
    assert_includes error.message, 'limit of 20 years'
  end

  # The request runs to the end of next year, so this message is on every normal answer.
  def test_accepts_an_answer_with_a_note_about_a_year_without_data
    result = fetch_income_with('No Data Available for Series CES0500000011 Year: 2027')
    assert_equal OfflineApis::MONTHS.length, result.dig('Results', 'series', 0, 'data').length
  end

  # Returns [error message, printed output] when BLS turns the request down.
  def turned_down(key, status, message)
    body = JSON.generate('status' => 'REQUEST_NOT_PROCESSED', 'message' => [message], 'Results' => {})
    apis = OfflineApis.new(bls: ->(_) { [status, body] })
    error = nil
    printed = capture_io do
      apis.stub { error = assert_raises(RuntimeError) { DataFetcher.new(key, 'key').fetch_bls_income_data } }
    end
    [error.message, printed.join]
  end

  # BLS quotes the key it rejects, and a failed run prints the error.
  def test_does_not_show_a_rejected_key
    quoted = 'The key:made-up-key-0001 provided by the User is invalid.'

    [200, 400].each do |status|
      error, printed = turned_down('made-up-key-0001', status, quoted)
      assert_includes error, 'provided by the User is invalid'
      refute_includes error, 'made-up-key-0001'
      refute_includes printed, 'made-up-key-0001'
    end
  end

  # Only the first 200 characters of a non-200 answer are shown, and this key starts 11 before that.
  def test_does_not_show_part_of_a_key_where_the_answer_is_cut
    error, = turned_down('made-up-key-0001', 400, "#{'x' * 135} The key:made-up-key-0001 is invalid.")
    assert_includes error, 'The key:'
    refute_includes error, 'made-up'
  end

  def test_shows_the_whole_error_when_there_is_no_key
    [nil, ''].each do |key|
      error, = turned_down(key, 200, 'The daily threshold has been reached.')
      assert_includes error, 'The daily threshold has been reached.'
    end
  end
end
