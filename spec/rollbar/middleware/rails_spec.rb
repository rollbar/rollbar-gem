require 'spec_helper'
require 'rollbar/middleware/rails/rollbar'

describe Rollbar::Middleware::Rails::RollbarMiddleware, :reconfigure_notifier => true do
  describe 'threads started during a request' do
    let(:wrap_app) { lambda { |app| described_class.new(app) } }

    # Reading person data from the worker thread would check out the test's
    # database connection there, which DatabaseCleaner can't release on
    # Rails < 7. Person data comes from the env here, so skip the pool.
    before { allow(ActiveRecord::Base).to receive(:connected?).and_return(false) }

    it_behaves_like 'a request scope that ends with the request'

    # ShowExceptions reports routing errors with this scope after the
    # middleware has returned.
    it 'keeps the request in the rollbar.scope env key after it has finished' do
      env = Rack::MockRequest.env_for('/missing')
      wrap_app.call(MockApp.new).call(env)

      expect(env['rollbar.scope'][:request].call[:url]).to eq('http://example.org/missing')
    end
  end
end
