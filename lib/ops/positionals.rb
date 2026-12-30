# frozen_string_literal: true

require_relative "usage_error"

module Ops
  # A task's declared positional arguments, in order: matches them with the words on the command
  # line, and describes them for help. See README for the DSL (`opts.argument`).
  class Positionals
    Declaration = Struct.new(:name, :desc, :type, :default, :optional, :many, keyword_init: true) do
      def placeholder = name.to_s.upcase
      def optional? = optional || !default.nil?
      def fallback = (default.nil? && many) ? [] : default

      def usage
        word = many ? "#{placeholder} [#{placeholder}...]" : placeholder
        optional? ? "[#{word}]" : word
      end
    end

    def initialize
      @declarations = []
    end

    def declare(name, **settings)
      declaration = Declaration.new(name:, **settings)
      check_order!(declaration)
      @declarations << declaration
    end

    def key?(name) = @declarations.any? { |d| d.name == name }
    def empty? = @declarations.empty?
    def usage = @declarations.map(&:usage)

    # {name => value}. Raises UsageError if a required argument is missing or there are too many.
    # A task that declares no arguments takes any, and reads them from `opts.positional`.
    def bind(words)
      return {} if empty?

      rest = words.dup
      values = @declarations.to_h { |d| [d.name, take(d, rest)] }
      raise UsageError, "unexpected argument: #{rest.join(' ')}" if rest.any?

      values
    end

    def help_lines
      width = @declarations.map { |d| d.placeholder.length }.max
      @declarations.map { |d| "  #{d.placeholder.ljust(width)}  #{d.desc}".rstrip + "\n" }
    end

    private

    def check_order!(declaration)
      name = declaration.name
      previous = @declarations.last
      raise ArgumentError, "Argument declared twice: :#{name}" if key?(name)
      return unless previous
      raise ArgumentError, ":#{name} can't follow :#{previous.name}, which takes the rest" if previous.many
      return unless previous.optional? && !declaration.optional?

      raise ArgumentError, "Required argument :#{name} can't follow optional :#{previous.name}"
    end

    def take(declaration, rest)
      words = rest.shift(declaration.many ? rest.length : 1)
      return declaration.fallback if words.empty? && declaration.optional?
      raise UsageError, "#{declaration.placeholder} is required" if words.empty? || words.any? { |w| w.strip.empty? }

      values = words.map { |w| Coercion.call(w, declaration.type, declaration.placeholder) }
      declaration.many ? values : values.first
    end
  end

  # Turns a word from the command line into its declared type.
  module Coercion
    def self.call(value, type, label)
      return value unless type == :numeric

      Integer(value)
    rescue ArgumentError
      raise UsageError, "#{label} must be a whole number, not #{value.inspect}"
    end
  end
end
