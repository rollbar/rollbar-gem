require 'stringio'

module RequestThreadHelpers
  # Stands in for Passenger's rack.input (TeeInput). Passenger closes it once
  # the request has finished, and any later access raises
  # `IOError: closed stream` (#1069).
  class ClosableInput
    def initialize(body)
      @io = StringIO.new(body)
      @closed = false
      @accessed_after_close = false
    end

    def close
      @closed = true
    end

    def accessed_after_close?
      @accessed_after_close
    end

    def respond_to_missing?(name, include_all = false)
      @io.respond_to?(name, include_all) || super
    end

    def method_missing(name, *args, &block)
      return super unless @io.respond_to?(name)

      if @closed
        @accessed_after_close = true
        raise IOError, 'closed stream'
      end

      @io.send(name, *args, &block)
    end
  end

  # A thread pool worker like the ones ActiveJob's async adapter starts: it is
  # created by the request that enqueues the first job, then keeps running
  # jobs after that request has finished.
  class Worker
    def initialize
      @jobs = Queue.new
      @reports = Queue.new
      @thread = Thread.new do
        while (message = @jobs.pop)
          @reports << begin
            Rollbar.error(message)
          rescue Exception => e # rubocop:disable Lint/RescueException
            e
          end
        end
      end
    end

    # Fails a job on the worker and returns the item data it reported.
    def report(message)
      @jobs << message
      result = @reports.pop
      raise result if result.is_a?(Exception)

      result
    end

    def stop
      @jobs << nil
      @thread.join
    end
  end
end

# Expects the including group to define `wrap_app`, a lambda that takes a Rack
# app and returns it wrapped by the middleware under test.
RSpec.shared_examples 'a request scope that ends with the request' do # rubocop:disable Metrics/BlockLength
  let(:input) { RequestThreadHelpers::ClosableInput.new('job=1') }
  let(:env) do
    Rack::MockRequest.env_for(
      '/jobs',
      :method => 'POST',
      :input => 'job=1',
      'CONTENT_TYPE' => 'application/x-www-form-urlencoded'
    ).merge(
      'rack.input' => input,
      'rollbar.person_data' => { :id => 1, :username => 'request-user' }
    )
  end
  let(:report_during_request) { false }

  # Enqueues a job, which starts the worker thread, like the first
  # `perform_later` with ActiveJob's async adapter does.
  let(:app) do
    lambda do |_env|
      @worker = RequestThreadHelpers::Worker.new
      @report_during_request = @worker.report('during request') if report_during_request

      [200, {}, ['OK']]
    end
  end

  after { @worker.stop if @worker }

  def finish_request
    wrap_app.call(app).call(env)
    input.close
  end

  it 'does not report the request from a thread it started, once it has finished' do
    finish_request

    report = @worker.report('job failed')

    expect(report[:request]).to be_nil
    expect(report[:person]).to be_nil
    expect(input).not_to be_accessed_after_close
  end

  context 'when the thread reports while the request is running' do
    let(:report_during_request) { true }

    it 'includes the request in that report' do
      finish_request

      expect(@report_during_request[:request][:url]).to eq('http://example.org/jobs')
      expect(@report_during_request[:person]).to eq(:id => 1, :username => 'request-user')
    end

    it 'does not report the request from that thread after it has finished' do
      finish_request

      report = @worker.report('job failed')

      expect(report[:request]).to be_nil
      expect(report[:person]).to be_nil
      expect(input).not_to be_accessed_after_close
    end
  end
end
