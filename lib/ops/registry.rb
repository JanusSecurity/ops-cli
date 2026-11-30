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
      @entries ||= {}.tap { |reg| collect_tasks(Tasks, [], reg) }
    end

    def load_tasks!
      return unless tasks_root.directory?

      Dir.glob(tasks_root.join("**", "*.rb")).each { |path| require path }
    end

    def collect_tasks(mod, path, reg)
      mod.constants.each do |sym|
        const = mod.const_get(sym)

        if const.is_a?(Class) && const < Ops::Task
          name = (path + [sym.to_s]).map { |s| kebab_case(s) }.join(":")
          reg[name] = const
        elsif const.is_a?(Module)
          collect_tasks(const, path + [sym.to_s], reg)
        end
      end
    end

    # Module path components join with ":" (the namespace separator); each
    # CamelCase component becomes lower-kebab inside its own segment. So
    # Ops::Tasks::Secrets::RotateMaster → "secrets:rotate-master".
    def kebab_case(str)
      str.gsub(/([A-Z]+)([A-Z][a-z])/, '\1-\2')
        .gsub(/([a-z\d])([A-Z])/, '\1-\2')
        .downcase
    end
  end
end
