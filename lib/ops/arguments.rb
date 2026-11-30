# frozen_string_literal: true

module Ops
  # Parses `bin/ops` argv into the discrete intents the runner cares about.
  #
  # A pure value object: argv in, predicates out. No I/O, no mutation of the
  # caller's array, no knowledge of the task registry — validity of a command
  # name is the runner's concern, not ours.
  class Arguments
    LIST_FLAGS = %w[--help -h help -T --tasks].freeze
    TASK_HELP_FLAGS = %w[--help -h help].freeze

    def initialize(argv)
      @argv = argv.dup.freeze
    end

    def list_tasks?
      argv.empty? || LIST_FLAGS.include?(head)
    end

    def command_name
      return nil if list_tasks?

      head
    end

    def help_for_command?
      return false unless command_name

      TASK_HELP_FLAGS.include?(argv[1])
    end

    def task_argv
      return [] unless command_name

      argv.drop(1)
    end

    private

    attr_reader :argv

    def head
      argv.first
    end
  end
end
