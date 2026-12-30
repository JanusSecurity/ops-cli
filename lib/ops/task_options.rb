# frozen_string_literal: true

require "optparse"

require_relative "positionals"
require_relative "usage_error"

module Ops
  # Holds a task's argument and option declarations and renders them as either
  # a parsed value object or a help string. See README for the DSL.
  class TaskOptions
    # Argument and option names that would shadow public methods on this class and silently
    # bypass method_missing. Declaring one raises at the call site.
    RESERVED_NAMES = %i[
      declarations declare option argument
      usage description
      parsed positional help_text
    ].freeze

    OPTION_SETTINGS = %i[type default desc aliases].freeze
    OPTION_TYPES = [nil, :string, :numeric, :boolean].freeze
    ARGUMENT_TYPES = [nil, :string, :numeric].freeze

    attr_writer :usage
    attr_accessor :description
    attr_reader :declarations

    # command: the task's command name, which the generated usage line starts with.
    def initialize(argv = [], command: nil)
      @argv = argv
      @command = command
      @declarations = {}
      @positionals = Positionals.new
    end

    # The usage line set by hand, or else one built from the declarations.
    def usage
      return @usage if @usage
      return unless @command

      [@command, *@positionals.usage, ("[options]" if declarations.any?)].compact.join(" ")
    end

    def argument(name, desc: nil, type: nil, default: nil, optional: false, many: false)
      check_name!(name)
      check_type!(name, type, ARGUMENT_TYPES)
      raise ArgumentError, "Already an option: :#{name}" if @declarations.key?(name)

      @positionals.declare(name, desc:, type:, default:, optional:, many:)
      self
    end

    def declare(name, **opts)
      check_name!(name)
      check_type!(name, opts[:type], OPTION_TYPES)
      unknown = opts.keys - OPTION_SETTINGS
      raise ArgumentError, "Unknown settings for option :#{name}: #{unknown.join(', ')}" if unknown.any?
      raise ArgumentError, "Already an argument: :#{name}" if @positionals.key?(name)

      @declarations[name] = opts
      self
    end

    alias_method :option, :declare

    def parsed
      @parsed ||= Parsed.new(@declarations, @positionals, @argv)
    end

    def positional
      parsed.positional
    end

    def method_missing(name, *args)
      return parsed.options[name] if @declarations.key?(name)
      return parsed.arguments[name] if @positionals.key?(name)

      super
    end

    def respond_to_missing?(name, include_private = false)
      @declarations.key?(name) || @positionals.key?(name) || super
    end

    def help_text
      String.new.tap do |s|
        s << "Usage: bin/ops #{usage}\n" if usage
        s << "\n#{description}\n" if description
        s << "\nArguments:\n#{@positionals.help_lines.join}" unless @positionals.empty?
        # The option lines only: OptionParser#help would add its own "Usage: <program> [options]"
        # banner under ours.
        s << "\nOptions:\n#{option_parser.summarize.join}" unless declarations.empty?
      end
    end

    private

    def check_name!(name)
      raise ArgumentError, "Reserved name: :#{name}" if RESERVED_NAMES.include?(name)
    end

    def check_type!(name, type, known)
      return if known.include?(type)

      raise ArgumentError, "Unknown type for :#{name}: #{type.inspect} (known: #{known.compact.map(&:inspect).join(', ')})"
    end

    def option_parser
      OptionParserBuilder.build(declarations)
    end

    class Parsed
      def initialize(declarations, positionals, argv)
        @declarations = declarations
        @positionals = positionals
        @argv = argv
      end

      def options
        parse[:options]
      end

      def arguments
        parse[:arguments]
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
        { options: options, positional: positional, arguments: @positionals.bind(positional) }
      rescue OptionParser::ParseError => e
        raise UsageError, e.message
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
        opts.on(*args) { |value| on_match&.call(name, Coercion.call(value, opt_def[:type], flag_strings.last[/\A[^=]+/])) }
      end

      def flags_for(name, opt_def)
        long_name = name.to_s.gsub("_", "-")
        long = case opt_def[:type]
        when :boolean then "--[no-]#{long_name}"
        else "--#{long_name}=VALUE"
        end
        [*Array(opt_def[:aliases]), long]
      end
    end
  end
end
