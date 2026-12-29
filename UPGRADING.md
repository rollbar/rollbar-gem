# Upgrading

## From 3.8 or lower to 3.9

Reports contain less data by default: any field, query parameter or header whose name has a sensitive word in it (`token`, `auth`, `pass`, `api_key`, `credentials`, ...) as a whole word is now scrubbed. See [`scrub_fields`](docs/configuration.md#scrub_fields) for how names are matched, and `Rollbar::Scrubbers::SENSITIVE_WORDS` for the list.

### Check first: Regexps in `scrub_whitelist` now also apply to the URL

**This can show values in the reported URL that used to be scrubbed.** Regexps in `scrub_whitelist` always applied to params, but the query string of the reported `url` ignored them. Now they apply there too. For example, this keeps `?session_id=...` visible in the URL, which was scrubbed before:

```ruby
config.scrub_whitelist = [/_id\z/]
```

If your `scrub_whitelist` has Regexps, make sure none of them matches a name you want scrubbed. To leave one out:

```ruby
config.scrub_whitelist = [/\A(?!session_id\z).*_id\z/]
```

### Keep fields that are now scrubbed

Names such as `max_tokens` and `auth_method` match the new defaults. Add the ones you need in your reports to `scrub_whitelist`:

```ruby
config.scrub_whitelist |= [:auth_method, /\A(?:max|total)_tokens\z/]
```

A hash under a matching name, such as `credentials`, is replaced as a whole. If you whitelist its name, the hash is reported again and only the sensitive fields inside it are scrubbed:

```ruby
config.scrub_whitelist |= [:credentials]
# { :credentials => { :region => 'us-east-1', :password => 'secret' } } is reported as
# { :credentials => { :region => 'us-east-1', :password => '******' } }
```

### Keep headers that are now scrubbed

`scrub_whitelist` does not apply to headers. Set `scrub_headers` to a list that leaves out the ones you need, as shown in [`scrub_headers`](docs/configuration.md#scrub_headers).

### Go back to the previous defaults

```ruby
config.scrub_fields -= [Rollbar::Scrubbers::SENSITIVE_WORDS_REGEX]
config.scrub_headers = ['Authorization']
```

## From 1.1.0 or lower to 1.2.0

The public interface has been rewritten entirely in 1.2.0 to be more versatile and in-line with the new interface established recently in rollbar.js. The main `#report_message` and `#report_exception` methods are now deprecated in favor of the new `#log`, `#debug` `#info`, `#warn`, `#error` and `#critical` methods.

The new methods will accept any number of arguments. The last string argument is used as a message/description, the last exception argument is used as the reported exception, and the last hash is used as the extra data (except for `log` which requires an additional level string as the first argument).

The old methods will still function properly but it is recommended to migrate to the new interface whenever possible. You can migrate simply by doing the following:

1. Replace all occurrences of `#report_exception` with `#error`, or `#log` with a custom level if set in your existing `#report_exception` call.

2. Replace all occurrences of `#report_message` and `#report_message_with_request` with the one of the logging methods `#debug` through `#critical`.

3. The argument order can stay the same.

If using a Rack application, `request_data` and `person_data` will not longer be required to be passed in when logging messages or exceptions. The Rack, Sinatra or Rails middleware is responsible to extract the data and pass it to Rollbar.

If **not** using any Rack application, then you will need to use the `#scope` or `#scoped` method to set this data manually:

```ruby
notifier = Rollbar.scope({
  :request => rollbar_request_data,
  :person => rollbar_person_data
})

# will contain request parameters and person data
notifier.warning('User submitted invalid form data')
```

The `#scoped`method allows to change the payload options for a specific code block. This is the method used by the Rack and Rails middlewares.

```ruby
scope = { :request => rollbar_request_data,
	      :person => rollbar_person_data
}

Rollbar.scoped(scope) do
  begin
      # code that will raise
  rescue => e
    Rollbar.error(e)
  end
end
```
