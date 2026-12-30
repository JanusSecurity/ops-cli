# frozen_string_literal: true

require "pathname"

require_relative "task"
require_relative "arguments"
require_relative "registry"

module Ops
  # Entry-point for `bin/ops`. One instance per invocation.
  class Runner
    # Resolution order for the `ops/` directory:
    #   ENV["OPS_ROOT"] → Bundler.root/ops → Dir.pwd/ops
    def self.default_ops_root
      return Pathname.new(ENV["OPS_ROOT"]) if ENV["OPS_ROOT"]

      base = defined?(Bundler) ? Bundler.root : Pathname.pwd
      base.join("ops")
    end

    def initialize(argv, ops_root: self.class.default_ops_root)
      @argv = argv
      @ops_root = Pathname.new(ops_root)
      load_lib!
    end

    def run
      return print_task_list.then { 0 } if arguments.list_tasks?

      klass = registry[arguments.command_name]
      return print_unknown_command.then { 1 } if klass.nil?

      task = klass.new(arguments.task_argv)
      return task.show_help.then { 0 } if arguments.help_for_command?

      result = task.perform
      return print_error(result.error, task).then { 1 } if result.failed?

      return 0
    end

    private

    attr_reader :argv, :ops_root

    def arguments
      @arguments ||= Arguments.new(argv)
    end

    def registry
      @registry ||= Registry.new(ops_root)
    end

    def load_lib!
      lib_root = ops_root.join("lib")
      return unless lib_root.directory?

      Dir.glob(lib_root.join("**", "*.rb")).each { |path| require path }
    end

    def print_unknown_command
      warn "Unknown command: #{arguments.command_name}"
      warn "Run `bin/ops -T` to list available commands."
    end

    def print_task_list
      entries = registry.map { |name, klass| [name, klass.task_description] }
      width = entries.map { |name, _| name.length }.max || 0
      entries.sort.each do |name, desc|
        puts "  bin/ops #{name.ljust(width)}  # #{desc}"
      end
      puts "\nRun `bin/ops help COMMAND` for a command's arguments and options." if entries.any?
    end

    def print_error(e, task)
      warn "ERROR: #{e.message}"
      warn "Usage: bin/ops #{task.opts.usage}" if e.is_a?(UsageError) && task.opts.usage
    end
  end
end
