require 'cgi'
require 'uri'

require 'rollbar/language_support'
require 'rollbar/scrubbers'

module Rollbar
  module Scrubbers
    class URL
      SCRUB_ALL = :scrub_all

      def self.call(*args)
        new.call(*args)
      end

      def call(options = {})
        url = ascii_encode(options[:url])
        whitelist = Rollbar::Scrubbers.whitelist_regex(options[:whitelist] || [])

        filter(url,
               build_regex(options[:scrub_fields], whitelist),
               options[:scrub_user],
               options[:scrub_password],
               options.fetch(:randomize_scrub_length, true),
               options[:scrub_fields].include?(SCRUB_ALL),
               whitelist)
      rescue StandardError => e
        message = '[Rollbar] There was an error scrubbing the url: ' \
          "#{e}, options: #{options.inspect}"
        Rollbar.logger.error(message)
        url
      end

      private

      def ascii_encode(url)
        # In some cases non-ascii characters won't be properly encoded, so we do it here.
        #
        # The standard encoders (the CGI and URI methods) are not reliable when
        # the query string is already embedded in the full URL, but the inconsistencies
        # are limited to issues with characters in the ascii range. (For example,
        # the '#' if it appears in an unexpected place.) For escaping non-ascii,
        # they are all OK, so we'll take care to skip the ascii chars.

        return url if url.ascii_only?

        # Iterate each char and only escape non-ascii characters.
        url.each_char.map { |c| c.ascii_only? ? c : CGI.escape(c) }.join
      end

      def filter(url, regex, scrub_user, scrub_password, randomize_scrub_length,
                 scrub_all, whitelist)
        uri = URI.parse(url)

        uri.user = filter_user(uri.user, scrub_user, randomize_scrub_length)
        uri.password = filter_password(uri.password, scrub_password,
                                       randomize_scrub_length)
        uri.query = filter_query(uri.query, regex, randomize_scrub_length, scrub_all,
                                 whitelist)

        uri.to_s
      end

      # Builds a matcher for any of the received fields.
      # The built regex will also match array params like 'user_ids[]'.
      # Regexp fields are matched as given, like Rails' filter_parameters: against
      # the whole key and against each name in it as Rack would parse it, so
      # /\A.+_token\z/ matches 'api_token[]' ('api_token') and 'user[api_token]'
      # ('user', 'api_token'), as it does for params. As for params, a name in
      # scrub_whitelist is not scrubbed for matching a Regexp, so with
      # /\A.+_token\z/ whitelisting 'next_page_token' keeps
      # 'filters[next_page_token]' visible. A Regexp that also matches the whole
      # key, as SENSITIVE_WORDS_REGEX does, still scrubs it unless the whole key
      # is whitelisted.
      #
      # The alternation of every field, in its original order, is kept exactly
      # as it has always been built, so that no key it scrubbed before stops
      # being scrubbed: `^` and `$` only anchor its first and last entries.
      def build_regex(fields, whitelist)
        names_regex, regex = Rollbar::Scrubbers.cached_regex(:url_fields, fields) do
          [Regexp.new("^#{fields.map { |field| "#{field}(\\[\\])?" }.join('|')}$"),
           Regexp.union(fields.grep(Regexp))]
        end
        ->(key) { names_regex === key || name_match?(key, regex, whitelist) }
      end

      # Tests the whole key, and each name in it as Rack parses it:
      # 'user[api_token][]' has the names 'user' and 'api_token'.
      def name_match?(key, regex, whitelist)
        [key, *key.scan(/[^\[\]]+/)].any? { |n| regex === n && !(whitelist === n) }
      end

      def filter_user(user, scrub_user, randomize_scrub_length)
        scrub_user && user ? filtered_value(user, randomize_scrub_length) : user
      end

      def filter_password(password, scrub_password, randomize_scrub_length)
        if scrub_password && password
          filtered_value(password,
                         randomize_scrub_length)
        else
          password
        end
      end

      def filter_query(query, regex, randomize_scrub_length, scrub_all, whitelist)
        return query unless query

        params = decode_www_form(query)

        encode_www_form(filter_query_params(params, regex, randomize_scrub_length,
                                            scrub_all, whitelist))
      end

      def decode_www_form(query)
        URI.decode_www_form(query)
      end

      def encode_www_form(params)
        restore_square_brackets(URI.encode_www_form(params))
      end

      def restore_square_brackets(query)
        # We want this to rebuild array params like foo[]=1&foo[]=2
        #
        # URI.encode_www_form follows the spec at
        # https://url.spec.whatwg.org/#concept-urlencoded-serializer
        # and percent encodes square brackets. Here we change them back.
        query.gsub('%5B', '[').gsub('%5D', ']')
      end

      def filter_query_params(params, regex, randomize_scrub_length, scrub_all,
                              whitelist)
        params.map do |key, value|
          [key,
           if filter_key?(key, regex, scrub_all,
                          whitelist)
             filtered_value(value, randomize_scrub_length)
           else
             value
           end]
        end
      end

      def filter_key?(key, regex, scrub_all, whitelist)
        !(whitelist === key) && (scrub_all || regex === key)
      end

      def filtered_value(value, randomize_scrub_length)
        if randomize_scrub_length
          random_filtered_value
        else
          '*' * (begin
            value.length
          rescue StandardError
            8
          end)
        end
      end

      def random_filtered_value
        '*' * rand(3..7)
      end
    end
  end
end
