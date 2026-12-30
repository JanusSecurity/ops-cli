# frozen_string_literal: true

module Ops
  # Parses `bin/ops` argv into the discrete intents the runner cares about.
  #
  # A pure value object: argv in, predicates out. No I/O, no mutation of the
  # caller's array, no knowledge of the task registry — validity of a command
  # name is the runner's concern, not ours.
  class Arguments
    LIST_FLAGS = %w[--help -h help -T --tasks].freeze
    TASK_HELP_FLAGS = %w[--help -h].freeze

    def initialize(argv)
      @argv = argv.dup.freeze
    end

    def list_tasks?
      argv.empty? || (LIST_FLAGS.include?(head) && !help_command?)
    end

    def command_name
      return nil if list_tasks?

      help_command? ? argv[1] : head
    end

    def help_for_command?
      return false unless command_name

      help_command? || argv[1] == "help" || flags.intersect?(TASK_HELP_FLAGS)
    end

    def task_argv
      return [] unless command_name

      argv.drop(help_command? ? 2 : 1)
    end

    private

    attr_reader :argv

    # `bin/ops help COMMAND`
    def help_command?
      head == "help" && !argv[1].nil? && !LIST_FLAGS.include?(argv[1])
    end

    # Everything before a bare "--": what follows it is never a flag.
    def flags
      argv.drop(1).take_while { |word| word != "--" }
    end

    def head
      argv.first
    end
  end
end
