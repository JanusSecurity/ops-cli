# frozen_string_literal: true

module Ops
  # Frozen outcome of running a task: one of successful / skipped / failed.
  class TaskResult
    def self.successful(value = nil)
      new(:successful, value: value)
    end

    def self.skipped
      new(:skipped)
    end

    def self.failed(error)
      new(:failed, error: error)
    end

    attr_reader :value, :error

    def initialize(state, value: nil, error: nil)
      @state = state
      @value = value
      @error = error
      freeze
    end

    def successful?
      @state == :successful
    end

    def skipped?
      @state == :skipped
    end

    def failed?
      @state == :failed
    end
  end
end
