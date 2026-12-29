require 'spec_helper'
require 'rollbar/language_support'
require 'rollbar/scrubbers/url'

describe Rollbar::Scrubbers::URL do
  let(:options) do
    options = {
      :url => url,
      :scrub_fields => [:password, :secret],
      :scrub_user => false,
      :scrub_password => false,
      :randomize_scrub_length => true
    }

    options[:whitelist] = whitelist if defined? whitelist

    options
  end

  describe '#call' do
    context 'with a Regexp in scrub_fields' do
      let(:url) do
        query = URI.encode_www_form('next_page_token' => 1, 'tokenizer' => 2, 'q' => 3)

        "http://foo.com/?#{query}"
      end

      before do
        options[:scrub_fields] = [:password, Rollbar::Scrubbers.words_regex('token')]
      end

      it 'scrubs keys matching the Regexp anywhere in the key' do
        query = CGI.parse(URI.parse(subject.call(options)).query)

        expect(query['next_page_token'].first).to match(/\A\*+\z/)
        expect(query['tokenizer']).to eq(['2'])
        expect(query['q']).to eq(['3'])
      end

      context 'after a name that used to sit in the middle of the list' do
        let(:url) do
          query = URI.encode_www_form('pin_code' => 1, 'q' => 2)

          "http://foo.com/?#{query}"
        end

        before do
          # As when a Regexp from Rails' filter_parameters follows a name the
          # user added to scrub_fields.
          options[:scrub_fields] = [:password, :pin, /secret/]
        end

        it 'still scrubs the keys that name scrubbed before' do
          query = CGI.parse(URI.parse(subject.call(options)).query)

          expect(query['pin_code'].first).to match(/\A\*+\z/)
          expect(query['q']).to eq(['2'])
        end
      end
    end

    context 'cannot scrub URLs' do
      let(:url) { 'http://user:password@foo.com/some-interesting-path#fragment' }
      let(:new_url) { 'http://user@foo.com/some-interesting-path#fragment' }

      it 'returns the URL without any change' do
        if Gem::Version.new(RUBY_VERSION) < Gem::Version.new('3.3.10')
          expect(subject.call(options)).to be_eql(url)
        else
          # Starting in 3.3.10, Ruby removes the password field.
          expect(subject.call(options)).to be_eql(new_url)
        end
      end
    end

    context 'with ruby different from 1.8' do
      context 'without data to be scrubbed' do
        let(:url) { 'http://user:password@foo.com/some-interesting-path#fragment' }
        let(:new_url) { 'http://user@foo.com/some-interesting-path#fragment' }

        it 'returns the URL without any change' do
          if Gem::Version.new(RUBY_VERSION) < Gem::Version.new('3.3.10')
            expect(subject.call(options)).to be_eql(url)
          else
            # Starting in 3.3.10, Ruby removes the password field.
            expect(subject.call(options)).to be_eql(new_url)
          end
        end

        context 'with arrays in params' do
          let(:url) do
            'http://user:password@foo.com/some-interesting-path?foo[]=1&foo[]=2'
          end
          let(:new_url) do
            'http://user@foo.com/some-interesting-path?foo[]=1&foo[]=2'
          end

          it 'returns the URL without any change' do
            if Gem::Version.new(RUBY_VERSION) < Gem::Version.new('3.3.10')
              expect(subject.call(options)).to be_eql(url)
            else
              # Starting in 3.3.10, Ruby removes the password field.
              expect(subject.call(options)).to be_eql(new_url)
            end
          end
        end
      end

      context 'scrubbing user and password' do
        let(:options) do
          {
            :url => url,
            :scrub_fields => [],
            :scrub_password => true,
            :scrub_user => true
          }
        end

        let(:url) { 'http://user:password@foo.com/some-interesting-path#fragment' }

        it 'returns the URL without any change' do
          expected_url = %r{http://\*{3,8}:\*{3,8}@foo.com/some-interesting-path#fragment}
          expected_new_url = %r{http://\*{3,8}@foo.com/some-interesting-path#fragment}

          if Gem::Version.new(RUBY_VERSION) < Gem::Version.new('3.3.10')
            expect(subject.call(options)).to match(expected_url)
          else
            # Starting in 3.3.10, Ruby removes the password field.
            expect(subject.call(options)).to match(expected_new_url)
          end
        end
      end

      context 'with params to be filtered' do
        let(:url) do
          'http://foo.com/some-interesting-path' \
          '?foo=bar&password=mypassword&secret=somevalue#fragment'
        end

        it 'returns the URL with some params filtered' do
          expected_url = %r{http://foo.com/some-interesting-path
            \?foo=bar&password=\*{3,8}&secret=\*{3,8}#fragment}x

          expect(subject.call(options)).to match(expected_url)
        end

        context 'having array params' do
          let(:url) do
            'http://foo.com/some-interesting-path?foo=bar&password[]=mypassword' \
            '&password[]=otherpassword&secret=somevalue#fragment'
          end

          it 'returns the URL with some params filtered' do
            expected_url = %r{http://foo.com/some-interesting-path\?foo=bar
            &password\[\]=\*{3,8}&password\[\]=\*{3,8}&secret=\*{3,8}#fragment}x

            expect(subject.call(options)).to match(expected_url)
          end
        end
      end

      context 'with Regexp scrub fields' do
        let(:options) do
          {
            :url => url,
            :scrub_fields => [/email/, :pin, -> {}, /\ACaseSensitive\z/],
            :randomize_scrub_length => true
          }
        end
        let(:url) do
          'http://foo.com/some-interesting-path?foo=bar&pin=1234' \
          '&user_email=foo@bar.com&CaseSensitive=a&casesensitive=b#fragment'
        end

        it 'filters the params matching the regexps' do
          expected_url = %r{http://foo.com/some-interesting-path\?foo=bar
            &pin=\*{3,8}&user_email=\*{3,8}&CaseSensitive=\*{3,8}
            &casesensitive=b#fragment}x

          expect(subject.call(options)).to match(expected_url)
        end

        context 'with array and nested params' do
          let(:options) do
            {
              :url => url,
              :scrub_fields => [:pin, /email/, /\A.+_token\z/],
              :randomize_scrub_length => true
            }
          end
          let(:url) do
            'http://foo.com/some-interesting-path?api_token[]=abc' \
            '&user[api_token]=abc&user[name]=foo&token_count=1#fragment'
          end

          it 'matches the regexps against each param name' do
            expected_url = %r{http://foo.com/some-interesting-path\?
              api_token\[\]=\*{3,8}&user\[api_token\]=\*{3,8}
              &user\[name\]=foo&token_count=1#fragment}x

            expect(subject.call(options)).to match(expected_url)
          end

          context 'with a whitelisted name inside the key' do
            let(:options) do
              {
                :url => url,
                :scrub_fields => [:pin, /\A.+_token\z/],
                :whitelist => [:next_page_token],
                :randomize_scrub_length => true
              }
            end
            let(:url) do
              'http://foo.com/some-interesting-path?filters[next_page_token]=abc' \
              '&filters[api_token]=abc&next_page_token[]=abc#fragment'
            end

            it 'keeps the whitelisted names visible, as in params' do
              expected_url = %r{http://foo.com/some-interesting-path\?
                filters\[next_page_token\]=abc&filters\[api_token\]=\*{3,8}
                &next_page_token\[\]=abc#fragment}x

              expect(subject.call(options)).to match(expected_url)
            end

            context 'with the default scrub fields' do
              let(:options) do
                {
                  :url => url,
                  :scrub_fields => Rollbar::Configuration.new.scrub_fields,
                  :whitelist => whitelist,
                  :randomize_scrub_length => true
                }
              end
              let(:whitelist) { [:next_page_token] }

              it 'still scrubs the keys the default regex matches as a whole' do
                expected_url = %r{http://foo.com/some-interesting-path\?
                  filters\[next_page_token\]=\*{3,8}&filters\[api_token\]=\*{3,8}
                  &next_page_token\[\]=\*{3,8}#fragment}x

                expect(subject.call(options)).to match(expected_url)
              end

              context 'with the whole keys whitelisted' do
                let(:whitelist) do
                  [:next_page_token, 'filters[next_page_token]', 'next_page_token[]']
                end

                it 'keeps them visible' do
                  expected_url = %r{http://foo.com/some-interesting-path\?
                    filters\[next_page_token\]=abc&filters\[api_token\]=\*{3,8}
                    &next_page_token\[\]=abc#fragment}x

                  expect(subject.call(options)).to match(expected_url)
                end
              end
            end
          end
        end
      end

      context 'with no-random scrub length' do
        let(:options) do
          {
            :url => url,
            :scrub_fields => [:password, :secret],
            :scrub_user => false,
            :scrub_password => false,
            :randomize_scrub_length => false
          }
        end
        let(:password) { 'longpasswordishere' }
        let(:url) do
          "http://foo.com/some-interesting-path?foo=bar&password=#{password}#fragment"
        end

        it 'scrubs with same length than the scrubbed param' do
          expected_url = %r{http://foo.com/some-interesting-path
            \?foo=bar&password=\*{#{password.length}}#fragment}x

          expect(subject.call(options)).to match(expected_url)
        end
      end

      context 'with malformed URL or not able to be parsed' do
        let(:url) { '\this\is\not\a\valid\url' }
        before { reconfigure_notifier }

        it 'return the same url' do
          expect(Rollbar.logger).to receive(:error).and_call_original
          expect(subject.call(options)).to be_eql(url)
        end
      end

      context 'with non-ASCII UTF-8 encoded URL' do
        let(:url) { 'http://foo.com/some-path?foo=あああ'.force_encoding(Encoding::UTF_8) }
        before { reconfigure_notifier }

        it 'returns the URI encoded url' do
          expected_url = 'http://foo.com/some-path?foo=%E3%81%82%E3%81%82%E3%81%82'
          expect(subject.call(options)).to match(expected_url)
        end
      end

      context 'with non-ASCII ASCII-8BIT encoded URL' do
        let(:url) do
          'http://foo.com/some-path?foo=あああ'.force_encoding(Encoding::ASCII_8BIT)
        end
        before { reconfigure_notifier }

        it 'returns the URI encoded url' do
          expected_url = 'http://foo.com/some-path?foo=%E3%81%82%E3%81%82%E3%81%82'
          expect(subject.call(options)).to match(expected_url)
        end
      end

      context 'with URL with spaces and arrays' do
        let(:url) do
          'https://server.com/api/v1/assignments/4430038' \
          '?user_id=1&assignable_id=2' \
          '&starts_at=Wed%20Jul%2013%202016%2000%3A00%3A00%20GMT-0700%20(PDT)' \
          '&ends_at=Fri%20Jul%2029%202016%2000%3A00%3A00%20GMT-0700%20(PDT)' \
          '&allocation_mode=hours_per_day&percent=&fixed_hours=&hours_per_day=0' \
          '&auth=REMOVED&___uidh=2228207862&password[]=mypassword'
        end
        let(:options) do
          {
            :url => url,
            :scrub_fields => [:passwd, :password, :password_confirmation, :secret,
                              :confirm_password, :secret_token, :api_key, :access_token,
                              :auth, :SAMLResponse, :password, :auth],
            :scrub_user => true,
            :scrub_password => true,
            :randomize_scrub_length => true
          }
        end

        it 'doesnt logs error' do
          expect(Rollbar.logger).not_to receive(:error).and_call_original
          subject.call(options)
        end
      end
    end

    context 'with a Regexp in the whitelist' do
      let(:url) { 'http://foo.com/?max_tokens=1&page=2&access_token=3' }
      let(:whitelist) { [:page, /_tokens\z/] }

      before { options[:scrub_fields] = [:page, /token/] }

      it 'keeps the keys matching the Regexp and scrubs the rest' do
        query = CGI.parse(URI.parse(subject.call(options)).query)

        expect(query['max_tokens']).to eq(['1'])
        expect(query['page']).to eq(['2'])
        expect(query['access_token'].first).to match(/\A\*+\z/)
      end

      it 'scrubs a name the Regexp leaves out' do
        options[:url] = 'http://foo.com/?user_id=1&session_id=2'
        options[:scrub_fields] = [:user_id, :session_id]
        options[:whitelist] = [/\A(?!session_id\z).*_id\z/]

        query = CGI.parse(URI.parse(subject.call(options)).query)

        expect(query['user_id']).to eq(['1'])
        expect(query['session_id'].first).to match(/\A\*+\z/)
      end
    end

    context 'in whitelist mode' do
      let(:whitelist) { [:user, :secret] }

      context 'with ruby different from 1.8' do
        context 'cannot scrub URLs' do
          let(:url) { 'http://user:password@foo.com/some-interesting-path#fragment' }
          let(:new_url) { 'http://user@foo.com/some-interesting-path#fragment' }

          it 'returns the URL without any change' do
            if Gem::Version.new(RUBY_VERSION) < Gem::Version.new('3.3.10')
              expect(subject.call(options)).to be_eql(url)
            else
              # Starting in 3.3.10, Ruby removes the password field.
              expect(subject.call(options)).to be_eql(new_url)
            end
          end
        end

        context 'scrubbing user and password' do
          let(:options) do
            {
              :url => url,
              :scrub_fields => [],
              :scrub_password => true,
              :scrub_user => true,
              :whitelist => whitelist
            }
          end

          let(:url) { 'http://user:password@foo.com/some-interesting-path#fragment' }

          it 'returns the URL without any change' do
            expected_url = %r{http://\*{3,8}:\*{3,8}@foo.com/some-interesting-path#fragment}x
            expected_new_url = %r{http://\*{3,8}@foo.com/some-interesting-path#fragment}x

            if Gem::Version.new(RUBY_VERSION) < Gem::Version.new('3.3.10')
              expect(subject.call(options)).to match(expected_url)
            else
              # Starting in 3.3.10, Ruby removes the password field.
              expect(subject.call(options)).to match(expected_new_url)
            end
          end
        end

        context 'with scrub_all' do
          let(:options) do
            {
              :url => url,
              :scrub_fields => [:scrub_all],
              :scrub_password => false,
              :scrub_user => false,
              :whitelist => whitelist
            }
          end
          let(:url) do
            'http://foo.com/some-interesting-path?foo=bar&password=mypassword' \
            '&secret=somevalue&dont_scrub=foo#fragment'
          end

          it 'returns the URL with some params filtered' do
            expected_url = %r{http://foo.com/some-interesting-path\?foo=\*{3,8}
              &password=\*{3,8}&secret=somevalue&dont_scrub=\*{3,8}#fragment}x

            expect(subject.call(options)).to match(expected_url)
          end

          context 'having array params' do
            let(:url) do
              'http://foo.com/some-interesting-path?foo=bar&password[]=mypassword' \
              '&password[]=otherpassword&secret=somevalue&dont_scrub=foo#fragment'
            end

            it 'returns the URL with some params filtered' do
              expected_url = %r{http://foo.com/some-interesting-path\?foo=\*{3,8}
                &password\[\]=\*{3,8}&password\[\]=\*{3,8}&secret=somevalue
                &dont_scrub=\*{3,8}#fragment}x

              expect(subject.call(options)).to match(expected_url)
            end
          end
        end

        context 'with params to be filtered' do
          let(:options) do
            {
              :url => url,
              :scrub_fields => [:dont_scrub, :secret, :password, :foo],
              :scrub_password => false,
              :scrub_user => false,
              :whitelist => whitelist
            }
          end

          let(:url) do
            'http://foo.com/some-interesting-path?foo=bar&password=mypassword' \
            '&secret=somevalue&dont_scrub=foo#fragment'
          end

          it 'returns the URL with some params filtered' do
            expected_url = %r{http://foo.com/some-interesting-path\?foo=\*{3,8}
              &password=\*{3,8}&secret=somevalue&dont_scrub=\*{3,8}#fragment}x

            expect(subject.call(options)).to match(expected_url)
          end

          context 'having array params' do
            let(:url) do
              'http://foo.com/some-interesting-path?foo=bar&password[]=mypassword' \
              '&password[]=otherpassword&secret=somevalue&dont_scrub=foo#fragment'
            end

            it 'returns the URL with some params filtered' do
              expected_url = %r{http://foo.com/some-interesting-path\?foo=\*{3,8}
                &password\[\]=\*{3,8}&password\[\]=\*{3,8}&secret=somevalue
                &dont_scrub=\*{3,8}#fragment}x

              expect(subject.call(options)).to match(expected_url)
            end
          end
        end
      end
    end
  end
end
