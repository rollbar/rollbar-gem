module Rollbar
  module Scrubbers
    # Characters that separate the words of a field or header name: the `_` in
    # `next_page_token`, the `-` in `X-Auth-Token`, the `[` in `user[pass]`...
    WORD_SEPARATOR = '[-_.\s\[\]]'.freeze

    # A camelCase hump between two words: `csrf|Token`, `oauth2|Token`,
    # `JWT|Token`. Always case sensitive, even inside a case insensitive regex.
    CAMEL_CASE_BOUNDARY = '(?-i:(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z]))'.freeze

    WORD_START = "(?:\\A|(?<=#{WORD_SEPARATOR})|#{CAMEL_CASE_BOUNDARY})".freeze
    WORD_END = "(?:\\z|(?=#{WORD_SEPARATOR})|#{CAMEL_CASE_BOUNDARY})".freeze

    # Words scrubbed by default wherever they appear as a whole word in a field,
    # query param or header name. Unlike the plain names in scrub_fields, which
    # match any substring, `token` here scrubs `next_page_token`, `token_foo`,
    # `csrfToken` and the `Access-Token` header, but leaves `tokenizer` alone.
    # Multi-word entries match with or without a separator: `api_key` covers
    # `apikey`, `api-key` and `apiKey`. A trailing plural `s` is allowed.
    #
    # The `*_token` and `*_secret` entries are for names written as one lowercase
    # word, where `token` and `secret` aren't whole words. That includes headers:
    # Rack upcases their names, so `X-CSRFToken` gets here as `X-Csrftoken`.
    SENSITIVE_WORDS = %w[
      token auth authorization jwt otp
      access_token api_token auth_token bearer_token csrf_token id_token
      refresh_token session_token user_token xsrf_token
      pw pwd pass passwd password passphrase passcode secret credential
      api_secret app_secret client_secret
      api_key access_key encryption_key private_key secret_key signing_key
      session_id
      ssn credit_card card_number cc_number cvv cvv2 cvc cvc2
    ].freeze

    module_function

    def scrub_value(_value)
      if Rollbar.configuration.randomize_scrub_length
        random_filtered_value
      else
        '*' * 6
      end
    end

    def random_filtered_value
      '*' * rand(3..7)
    end

    # Builds a case insensitive Regexp matching names that contain any of
    # +words+ as a whole word (see SENSITIVE_WORDS). The result can be added to
    # scrub_fields or scrub_headers.
    #
    #   config.scrub_fields |= [Rollbar::Scrubbers.words_regex(%w[pin account_number])]
    def words_regex(words)
      alternatives = Array(words).map do |word|
        word.to_s.split(/[-_]/).map { |part| Regexp.escape(part) }
            .join("#{WORD_SEPARATOR}?")
      end

      Regexp.new("#{WORD_START}(?:#{alternatives.join('|')})s?#{WORD_END}",
                 Regexp::IGNORECASE)
    end

    SENSITIVE_WORDS_REGEX = words_regex(SENSITIVE_WORDS)

    # Every report scrubs with the same few lists, so this only has to hold those.
    # The limit is for lists that change on every call.
    REGEX_CACHE_LIMIT = 20

    @regex_cache = {}.freeze

    # Returns the Regexp the block builds from +fields+, building it only the
    # first time. Compiling the combined Regexp of a scrubber costs far more than
    # matching with it.
    #
    # +kind+ tells apart the Regexps that are built differently from the same
    # list. A list changed in place, as in `scrub_fields << :pin`, is a new key.
    #
    # The cache is replaced, never modified, so threads can read it without a
    # lock. Two threads storing at once can only lose an entry, to be built again.
    def self.cached_regex(kind, fields)
      cache = @regex_cache
      cache.fetch([kind, fields]) do
        regex = yield
        cache = {} if cache.size >= REGEX_CACHE_LIMIT
        key = [kind, fields.map { |field| field.is_a?(String) ? field.dup : field }]
        @regex_cache = cache.merge(key => regex).freeze

        regex
      end
    end

    # Builds the Regexp for scrub_whitelist: names match exactly, Regexps match
    # as they are. Returns nil if there is nothing to match.
    def self.whitelist_regex(whitelist)
      fields = whitelist.find_all do |field|
        field.is_a?(String) || field.is_a?(Symbol) || field.is_a?(Regexp)
      end
      return unless fields.any?

      cached_regex(:whitelist, fields) do
        Regexp.new(fields.map do |field|
                     field.is_a?(Regexp) ? field : /\A#{Regexp.escape(field.to_s)}\z/
                   end.join('|'))
      end
    end
  end
end
