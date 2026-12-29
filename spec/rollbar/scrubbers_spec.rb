require 'spec_helper'

require 'rollbar/scrubbers'

describe Rollbar::Scrubbers do
  describe '.scrub_value' do
    context 'with random scrub length' do
      before do
        allow(Rollbar.configuration).to receive(:randomize_scrub_length).and_return(true)
      end

      let(:value) { 'herecomesaverylongvalue' }

      it 'randomizes the scrubbed string' do
        expect(described_class.scrub_value(value)).to match(/\*{3,8}/)
      end
    end

    context 'with no-random scrub length' do
      before do
        allow(Rollbar.configuration).to receive(:randomize_scrub_length).and_return(false)
      end

      let(:value) { 'herecomesaverylongvalue' }

      it 'replaces scrubbed string' do
        expect(described_class.scrub_value(value)).to match(/\*{6}/)
      end
    end
  end

  describe '.words_regex' do
    let(:regex) { described_class.words_regex(%w[token api_key]) }

    it 'matches the word alone, between separators or as a camelCase word' do
      %w[token TOKEN next_page_token token_foo X-Auth-Token user[token] user.token
         csrfToken JWTToken oauth2Token tokenExpiry tokens
         api_key apikey api-key apiKey X-Api-Key].each do |name|
        expect(regex).to match(name), "expected #{name} to match"
      end
    end

    it 'does not match the word inside another word' do
      %w[tokenizer Tokenizer myTokenizer stoken api_keyboard rapikey].each do |name|
        expect(regex).not_to match(name), "expected #{name} not to match"
      end
    end
  end

  describe 'SENSITIVE_WORDS_REGEX' do
    let(:regex) { described_class::SENSITIVE_WORDS_REGEX }

    it 'matches common sensitive names' do
      %w[next_page_token Access-Token X-Auth-Token Authorization Proxy-Authorization
         auth basic_auth pw newPw pwd pass db_pass ssn user_ssn otp otpCode
         X-Api-Key private_key aws_credentials sessionId card_number cvv2
         passcode credit_card creditCard encryption_key signing_key].each do |name|
        expect(regex).to match(name), "expected #{name} to match"
      end
    end

    it 'matches common compound names written without a separator' do
      %w[accesstoken apitoken authtoken bearertoken csrftoken idtoken refreshtoken
         sessiontoken usertoken xsrftoken apisecret appsecret clientsecret
         secretkey].each do |name|
        expect(regex).to match(name), "expected #{name} to match"
      end
    end

    it 'does not match short words that are part of longer ones' do
      %w[tokenizer author authority oauth classname footprint passenger compass
         passport cache_key primary_key].each do |name|
        expect(regex).not_to match(name), "expected #{name} not to match"
      end
    end
  end

  describe '.cached_regex' do
    before { described_class.instance_variable_set(:@regex_cache, {}.freeze) }

    def build(kind, fields)
      described_class.cached_regex(kind, fields) do
        @builds = @builds.to_i + 1
        Regexp.new(fields.join('|'))
      end
    end

    it 'builds the regex of a list only once' do
      regexes = Array.new(3) { build(:params, [:foo, 'bar', /baz/]) }

      expect(regexes.uniq).to eq([Regexp.new("foo|bar|#{/baz/}")])
      expect(@builds).to eq(1)
    end

    it 'caches a nil result' do
      calls = 0
      2.times { described_class.cached_regex(:params, []) { (calls += 1) && nil } }

      expect(calls).to eq(1)
    end

    it 'builds one regex per kind' do
      build(:params, [:foo])
      build(:url, [:foo])

      expect(@builds).to eq(2)
    end

    it 'builds the regex again when the list or one of its names is changed in place' do
      name = 'foo'.dup
      fields = [name]

      expect(build(:params, fields)).to eq(/foo/)
      fields << :bar
      expect(build(:params, fields)).to eq(/foo|bar/)
      name << 'd'
      expect(build(:params, fields)).to eq(/food|bar/)
    end

    it 'does not grow past its limit' do
      limit = described_class::REGEX_CACHE_LIMIT
      (limit * 2 + 1).times { |i| build(:params, ["field#{i}"]) }

      expect(described_class.instance_variable_get(:@regex_cache).size).to be <= limit
      expect(build(:params, ['field0'])).to eq(/field0/)
    end
  end
end
