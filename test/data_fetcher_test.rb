require_relative 'test_helper'
require_relative 'offline_apis'

# Covers which BLS answers DataFetcher accepts.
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
end
