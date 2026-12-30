# frozen_string_literal: true

require "pathname"

require_relative "task"

module Ops
  # Lazy {colon_name => Ops::Task subclass} map built from {ops_root}/tasks/**/*.rb.
  class Registry
    include Enumerable

    def initialize(ops_root)
      @ops_root = Pathname.new(ops_root)
      load_tasks!
    end

    def [](name)
      entries[name]
    end

    def each(&)
      entries.each(&)
    end

    private

    attr_reader :ops_root

    def tasks_root
      ops_root.join("tasks")
    end

    def entries
      @entries ||= {}.tap { |reg| collect_tasks(Tasks, reg) }
    end

    def load_tasks!
      return unless tasks_root.directory?

      Dir.glob(tasks_root.join("**", "*.rb")).each { |path| require path }
    end

    def collect_tasks(mod, reg)
      mod.constants.each do |sym|
        const = mod.const_get(sym)

        if const.is_a?(Class) && const < Ops::Task
          reg[const.command_name] = const
        elsif const.is_a?(Module)
          collect_tasks(const, reg)
        end
      end
    end
  end
end
