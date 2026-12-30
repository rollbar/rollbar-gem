# json 2.7.0 (released 2023-12-01, reverted in 2.7.1) declared
#
#   def dump(obj, anIO = nil, limit = nil, strict: NOT_SET)
#
# On Ruby 3, a call with an unbraced hash, such as `JSON.dump(:a => 1)`, then
# binds the hash to the keyword arguments and leaves `obj` empty:
#
#   ArgumentError: wrong number of arguments (given 0, expected 1..3)
#
# This is how Capistrano deploys failed to update the deploy status in #1139.
# Including this context gives JSON.dump that signature whichever json version
# is installed, so specs can prove that callers pass an explicit Hash.
shared_context 'with the json 2.7.0 JSON.dump signature' do
  before do
    if RUBY_VERSION < '3'
      # Ruby 2 passes a trailing hash as the required positional argument
      # when one is missing, so json 2.7.0 never broke these calls there.
      skip 'json 2.7.0 only broke unbraced JSON.dump calls on Ruby 3'
    end

    allow(::JSON).to receive(:dump).and_wrap_original do |original, *args, **kwargs|
      # Any keyword parameter is enough to reproduce it; json 2.7.0's was strict:.
      json_2_7_0_dump = lambda do |obj, an_io = nil, limit = nil, **_options|
        original.call(obj, an_io, limit)
      end

      json_2_7_0_dump.call(*args, **kwargs)
    end
  end
end
