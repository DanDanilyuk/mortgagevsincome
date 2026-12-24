require_relative 'test_helper'
require_relative 'offline_apis'
require 'tmpdir'

# Runs the whole pipeline in an empty directory with only the network replaced, and checks the
# files it writes.
class PipelineRunTest < Minitest::Test
  def in_new_directory(&block)
    Dir.mktmpdir { |dir| Dir.chdir(dir, &block) }
  end

  # Same as `ruby weekly_case_shiller.rb <args>`. Returns what it printed.
  def run_pipeline(*args, apis: OfflineApis.new)
    argv = ARGV.dup
    ARGV.replace(['--bls-api-key', 'bls-key', '--fred-api-key', 'fred-key', *args])
    capture_io { apis.stub { WeeklyCaseShiller.new.run } }.join
  ensure
    ARGV.replace(argv)
  end

  def read_json(path)
    JSON.parse(File.read(path))
  end

  def index_rows
    read_json('data/index.json')['states'].to_h { |row| [row['state'], row] }
  end

  def test_full_run_writes_every_state_and_the_index
    in_new_directory do
      run_pipeline

      assert_equal 51, Dir.glob('data/??.json').length
      assert_equal 'US', read_json('weekly_case_shiller_output.json').dig('metadata', 'state')
      assert_equal 51, index_rows.length
    end
  end

  def test_single_state_run_updates_that_state_and_keeps_the_rest_of_the_index
    in_new_directory do
      run_pipeline
      before = index_rows
      flat_500k = OfflineApis::MONTHS.map { |d| { 'date' => d.to_s, 'value' => '500000' } }
      standard = OfflineApis.new
      apis = OfflineApis.new(fred: ->(path) {
        [200, path.include?('CAUCSFR') ? JSON.generate('observations' => flat_500k) : standard.fred_body(path)]
      })

      run_pipeline('--state', 'CA', apis: apis)

      assert_equal 51, index_rows.length
      assert_equal 500_000, index_rows['CA']['latest_home_price']
      assert_equal before['TX'], index_rows['TX']
    end
  end

  # The published numbers stay as they are. Their generated_at is still the old one, so
  # upstream_check.rb starts the run again at the next scheduled check.
  def test_run_without_qcew_data_stops_and_leaves_the_published_files_alone
    in_new_directory do
      run_pipeline
      published = Dir.glob('**/*').select { |path| File.file?(path) }.to_h { |path| [path, File.read(path)] }

      [->(_) { raise SocketError, 'down' }, ->(_) { [404, 'Not Found'] }, ->(_) { [200, 'own_code,area_fips'] }].each do |qcew|
        assert_raises(SocketError, RuntimeError) { run_pipeline(apis: OfflineApis.new(qcew: qcew)) }
        assert_equal published, Dir.glob('**/*').select { |path| File.file?(path) }.to_h { |path| [path, File.read(path)] }
      end
    end
  end

  def test_run_with_qcew_data_records_the_year_it_used
    in_new_directory do
      run_pipeline
      sources = read_json('data/CA.json').dig('metadata', 'data_sources')

      assert_equal Date.today.year - 1, sources['qcew_year']
      assert_equal 1.2, sources['qcew_income_multiplier']
    end
  end

  # upstream_check.rb runs the pipeline again when a source was updated after generated_at. An
  # update that lands while this run is still fetching may not be in the files, so it must be newer
  # than the time on every one of them.
  def test_files_carry_the_time_from_before_the_first_request
    real_now = Time.method(:now)
    clock = start = Time.new(2026, 7, 16, 12, 10, 0, '-04:00')
    standard = OfflineApis.new
    answer_a_minute_later = ->(body) { clock += 60; [200, body] }
    apis = OfflineApis.new(
      bls: ->(_) { answer_a_minute_later.(standard.bls_body) },
      fred: ->(path) { answer_a_minute_later.(standard.fred_body(path)) }
    )

    in_new_directory do
      Time.define_singleton_method(:now) { clock }
      run_pipeline(apis: apis)

      files = ['weekly_case_shiller_output.json', *Dir.glob('data/??.json')]
      times = files.map { |file| Time.parse(read_json(file).dig('metadata', 'generated_at')) }
      assert_equal 52, files.length
      assert_equal [start], times.uniq
    end
  ensure
    Time.define_singleton_method(:now, real_now)
  end
end
