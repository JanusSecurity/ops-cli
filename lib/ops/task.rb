# frozen_string_literal: true

require_relative "task_result"
require_relative "task_options"

module Ops
  # Base class for tasks dispatched by Ops::Runner. See README for the DSL.
  class Task
    class << self
      attr_reader :description

      # desc "Deploy a tenant", with the usage line built from the task's declarations; or
      # desc "deploy NAME", "Deploy a tenant" to write the usage line by hand.
      def desc(*usage, description)
        raise ArgumentError, "desc takes [usage,] description" if usage.length > 1

        @usage = usage.first
        @description = description
      end

      # The usage line if desc gave one, otherwise the command name.
      def usage
        @usage || command_name
      end

      def handwritten_usage
        @usage
      end

      # The constant path under Ops::Tasks: segments join with ":", and CamelCase becomes
      # kebab-case inside each, so Ops::Tasks::Secrets::RotateMaster is "secrets:rotate-master".
      def command_name
        name&.delete_prefix("Ops::Tasks::")&.split("::")&.map { |segment| kebab_case(segment) }&.join(":")
      end

      def task_description
        @description || "(no description)"
      end

      private

      def kebab_case(str)
        str.gsub(/([A-Z]+)([A-Z][a-z])/, '\1-\2')
          .gsub(/([a-z\d])([A-Z])/, '\1-\2')
          .downcase
      end
    end

    attr_reader :opts

    def initialize(argv = [])
      @opts = Ops::TaskOptions.new(argv, command: self.class.command_name)
      @opts.usage = self.class.handwritten_usage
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
      opts.parsed.options # eager-validate argv; raises Ops::UsageError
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
