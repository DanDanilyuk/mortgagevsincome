require 'date'
require 'json'
require 'net/http'

# Answers the pipeline's HTTP requests from memory, so a test can run the real fetch, retry,
# parse and write code without a network. Replace a source to change what it answers:
#   OfflineApis.new(qcew: ->(_path) { raise SocketError, 'down' })
# A source gets the request path and returns [status, body], or raises like a dropped connection.
class OfflineApis
  Response = Struct.new(:code, :body)
  HOSTS = { 'api.bls.gov' => :bls, 'api.stlouisfed.org' => :fred, 'data.bls.gov' => :qcew }.freeze

  MONTHS = (0..17).map { |i| Date.new(2025, 1, 1) >> i }.freeze # Jan 2025 to Jun 2026
  THURSDAYS = (Date.new(2025, 1, 2)..Date.new(2026, 7, 16)).step(7).to_a.freeze

  attr_reader :requests, :sleeps

  def initialize(**sources)
    @sources = { bls: ->(_) { [200, bls_body] }, fred: ->(path) { [200, fred_body(path)] }, qcew: ->(_) { [200, qcew_body] } }.merge(sources)
    @requests = []
    @sleeps = []
  end

  # Runs the block with Net::HTTP answered from here and retry delays recorded, not waited for.
  def stub
    apis = self
    real_new = Net::HTTP.method(:new)
    Net::HTTP.define_singleton_method(:new) { |host, *| Connection.new(apis, host) }
    Object.define_method(:sleep) { |seconds = 0| apis.sleeps << seconds }
    yield
  ensure
    Net::HTTP.define_singleton_method(:new, real_new)
    Object.remove_method(:sleep)
  end

  def answer(host, path)
    source = HOSTS.fetch(host)
    @requests << [source, path]
    status, body = @sources.fetch(source).call(path)
    Response.new(status.to_s, body)
  end

  class Connection
    attr_writer :use_ssl, :verify_mode, :open_timeout, :read_timeout

    def initialize(apis, host)
      @apis = apis
      @host = host
    end

    def get(path)
      @apis.answer(@host, path)
    end

    def request(req)
      @apis.answer(@host, req.path)
    end
  end

  def bls_body
    rows = MONTHS.map.with_index { |d, i| { 'year' => d.year.to_s, 'period' => d.strftime('M%m'), 'periodName' => d.strftime('%B'), 'value' => (1200 + i * 4).to_s } }
    JSON.generate('status' => 'REQUEST_SUCCEEDED', 'message' => [], 'Results' => { 'series' => [{ 'seriesID' => 'CES0500000011', 'data' => rows.reverse }] })
  end

  def fred_body(path)
    observations =
      if path.include?('MORTGAGE30US')
        THURSDAYS.map { |d| { 'date' => d.to_s, 'value' => '6.50' } }
      elsif path.include?('CPIAUCSL')
        MONTHS.map.with_index { |d, i| { 'date' => d.to_s, 'value' => (320 + i * 0.5).to_s } }
      else
        MONTHS.map.with_index { |d, i| { 'date' => d.to_s, 'value' => (400_000 + i * 1000).to_s } }
      end
    JSON.generate('observations' => observations)
  end

  def qcew_body
    rows = STATE_FIPS.map { |code, fips| "5,#{fips},#{code == 'CA' ? 1200 : 1000}" }
    ['own_code,area_fips,annual_avg_wkly_wage', *rows].join("\n")
  end
end
