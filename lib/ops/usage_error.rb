# frozen_string_literal: true

module Ops
  # The command line doesn't fit what the task declares: an unknown flag, a missing or extra
  # argument, a value of the wrong type. The runner shows the task's usage line with it.
  class UsageError < StandardError; end
end
