# frozen_string_literal: true

require_relative "task_result"
require_relative "task_options"

module Ops
  # Base class for tasks dispatched by Ops::Runner. See README for the DSL.
  class Task
    class << self
      attr_reader :usage, :description

      def desc(usage, description)
        @usage = usage
        @description = description
      end

      def task_description
        @description || "(no description)"
      end
    end

    attr_reader :opts

    def initialize(argv = [])
      @opts = Ops::TaskOptions.new(argv)
      @opts.usage = self.class.usage
      @opts.description = self.class.description
      task_options
    end

    def task_options
    end

    def already_done?
      false
    end

    def call
      raise NotImplementedError, "#{self.class} must implement #call"
    end

    def perform
      opts.parsed.options # eager-validate argv; raises on unknown flags
      return Ops::TaskResult.skipped if already_done?

      value = call
      value.is_a?(Ops::TaskResult) ? value : Ops::TaskResult.successful(value)
    rescue => e
      Ops::TaskResult.failed(e)
    end

    def show_help
      puts opts.help_text
    end
  end
end
