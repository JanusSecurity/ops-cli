# frozen_string_literal: true

require "optparse"

module Ops
  # Holds a task's option declarations and renders them as either a parsed
  # value object or a help string. See README for the DSL.
  class TaskOptions
    # Option names that would shadow public methods on this class and silently
    # bypass method_missing. Declaring one raises at the call site.
    RESERVED_NAMES = %i[
      declarations declare option
      usage description
      parsed positional help_text
    ].freeze

    attr_accessor :usage, :description
    attr_reader :declarations

    def initialize(argv = [])
      @argv = argv
      @declarations = {}
    end

    def declare(name, **opts)
      raise ArgumentError, "Reserved option name: :#{name}" if RESERVED_NAMES.include?(name)

      @declarations[name] = opts
      self
    end

    alias_method :option, :declare

    def parsed
      @parsed ||= Parsed.new(@declarations, @argv)
    end

    def positional
      parsed.positional
    end

    def method_missing(name, *args)
      return parsed.options[name] if @declarations.key?(name)

      super
    end

    def respond_to_missing?(name, include_private = false)
      @declarations.key?(name) || super
    end

    def help_text
      String.new.tap do |s|
        s << "Usage: bin/ops #{usage}\n" if usage
        s << "\n#{description}\n" if description
        # The option lines only: OptionParser#help would add its own "Usage: <program> [options]"
        # banner under ours.
        s << "\nOptions:\n#{option_parser.summarize.join}" unless declarations.empty?
      end
    end

    private

    def option_parser
      OptionParserBuilder.build(declarations)
    end

    class Parsed
      def initialize(declarations, argv)
        @declarations = declarations
        @argv = argv
      end

      def options
        parse[:options]
      end

      def positional
        parse[:positional]
      end

      private

      def parse
        @parse ||= compute
      end

      def compute
        options = defaults_from(@declarations)
        positional = build_parser(options).parse(@argv)
        { options: options, positional: positional }
      end

      def defaults_from(declarations)
        declarations.each_with_object({}) do |(name, opts), acc|
          acc[name] = opts[:default]
        end
      end

      def build_parser(options)
        OptionParserBuilder.build(@declarations) do |name, value|
          options[name] = value
        end
      end
    end

    module OptionParserBuilder
      extend self

      def build(declarations, &on_match)
        OptionParser.new do |opts|
          declarations.each { |name, opt_def| register(opts, name, opt_def, &on_match) }
        end
      end

      def register(opts, name, opt_def, &on_match)
        flag_strings = flags_for(name, opt_def)
        desc = opt_def[:desc]
        args = desc ? [*flag_strings, desc] : flag_strings
        opts.on(*args) { |value| on_match&.call(name, coerce(value, opt_def[:type])) }
      end

      def flags_for(name, opt_def)
        long_name = name.to_s.gsub("_", "-")
        long = case opt_def[:type]
        when :boolean then "--[no-]#{long_name}"
        else "--#{long_name}=VALUE"
        end
        [*Array(opt_def[:aliases]), long]
      end

      def coerce(value, type)
        case type
        when :numeric then Integer(value)
        else value
        end
      end
    end
  end
end
