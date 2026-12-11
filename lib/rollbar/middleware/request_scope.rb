module Rollbar
  module Middleware
    # The scope a middleware sets for a request holds lazy values (request
    # data, person data) that read the request env when an item is built.
    # Threads started during the request inherit a copy of that scope (see the
    # thread plugin), and a pooled thread, like an ActiveJob async adapter
    # worker, can outlive the request. Once the request has finished, these
    # values stop reading it: a later report from that thread must not carry
    # this request's data, and the request may no longer be readable anyway
    # (Passenger closes rack.input).
    class RequestScope
      # Runs the block with the scope set, like Rollbar.scoped, and expires the
      # scope's lazy values when the block returns.
      def self.scoped(scope, &block)
        request_scope = new(scope)

        Rollbar.scoped(request_scope.scope, &block)
      ensure
        request_scope.finish! if request_scope
      end

      attr_reader :scope

      def initialize(scope)
        @finished = false
        @scope = {}

        scope.each do |key, value|
          @scope[key] = value.respond_to?(:call) ? Value.new(self, value) : value
        end
      end

      def finish!
        @finished = true
      end

      def finished?
        @finished
      end

      # A lazy scope value that is only read while the request is running.
      # LazyStore does not reuse a value it loaded once it has expired.
      class Value
        def initialize(request_scope, value)
          @request_scope = request_scope
          @value = value
        end

        def call
          @value.call unless expired?
        end

        def expired?
          @request_scope.finished?
        end
      end
    end
  end
end
