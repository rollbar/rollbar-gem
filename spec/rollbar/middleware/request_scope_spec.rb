require 'spec_helper'
require 'rollbar/middleware/request_scope'

describe Rollbar::Middleware::RequestScope do
  subject(:request_scope) do
    described_class.new(:request => request_data, :framework => 'Rack')
  end

  let(:request_data) { proc { { :url => 'http://example.org/' } } }

  it 'keeps values that are not lazy' do
    expect(request_scope.scope[:framework]).to eq('Rack')
  end

  it 'reads lazy values while the request is running' do
    expect(request_scope.scope[:request].call).to eq(:url => 'http://example.org/')
    expect(request_scope.scope[:request]).not_to be_expired
  end

  it 'stops reading lazy values once the request has finished' do
    request_scope.finish!

    expect(request_data).not_to receive(:call)
    expect(request_scope.scope[:request].call).to be_nil
    expect(request_scope.scope[:request]).to be_expired
  end

  describe '.scoped' do
    it 'sets the scope for the block and expires it when the block returns' do
      scope = nil

      described_class.scoped(:request => request_data) do
        scope = Rollbar.notifier.scope_object.raw
        expect(Rollbar.notifier.scope_object[:request]).to eq(:url => 'http://example.org/')
      end

      expect(scope[:request]).to be_expired
    end

    it 'expires the scope when the block raises' do
      scope = nil

      expect do
        described_class.scoped(:request => request_data) do
          scope = Rollbar.notifier.scope_object.raw
          raise 'request failed'
        end
      end.to raise_error('request failed')

      expect(scope[:request]).to be_expired
    end
  end

  it 'drops values a LazyStore loaded before the request finished' do
    store = Rollbar::LazyStore.new(request_scope.scope)
    expect(store[:request]).to eq(:url => 'http://example.org/')

    request_scope.finish!

    expect(store[:request]).to be_nil
  end
end
