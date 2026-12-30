# frozen_string_literal: true

RSpec.describe Ops::TaskOptions do
  let(:task_options) { described_class.new }

  describe "#declare" do
    it "stores the declaration" do
      task_options.declare(:dry_run, type: :boolean, default: false)
      expect(task_options.declarations).to eq(dry_run: { type: :boolean, default: false })
    end

    it "refuses a setting or type it doesn't know, naming it" do
      expect { task_options.declare(:clean, defualt: true) }
        .to raise_error(ArgumentError, "Unknown settings for option :clean: defualt")
      expect { task_options.declare(:clean, type: :bolean) }
        .to raise_error(ArgumentError, "Unknown type for :clean: :bolean (known: :string, :numeric, :boolean)")
      expect { task_options.argument(:count, type: :boolean) }.to raise_error(ArgumentError, /Unknown type for :count/)
    end

    it "returns self for chaining" do
      expect(task_options.declare(:foo)).to be(task_options)
    end
  end

  describe "#parsed" do
    let(:task_options) { described_class.new(argv) }

    before do
      task_options.declare(:dry_run, type: :boolean, default: false)
      task_options.declare(:namespace, type: :string, default: nil, aliases: ["-n"])
    end

    subject(:parsed) { task_options.parsed }

    context "with no flags" do
      let(:argv) { ["demo"] }

      it "uses declared defaults" do
        expect(parsed.options).to eq(dry_run: false, namespace: nil)
      end

      it "exposes the positional args" do
        expect(parsed.positional).to eq(["demo"])
      end
    end

    context "with a long-form boolean flag" do
      let(:argv) { ["demo", "--dry-run"] }

      it { expect(parsed.options[:dry_run]).to be true }
      it { expect(parsed.positional).to eq(["demo"]) }
    end

    context "with a long-form string flag" do
      let(:argv) { ["demo", "--namespace=staging"] }

      it { expect(parsed.options[:namespace]).to eq("staging") }
    end

    context "with a short alias" do
      let(:argv) { ["demo", "-n", "prod"] }

      it { expect(parsed.options[:namespace]).to eq("prod") }
    end

    context "with multiple positional args" do
      let(:argv) { ["one", "two", "--dry-run"] }

      it { expect(parsed.positional).to eq(["one", "two"]) }
      it { expect(parsed.options[:dry_run]).to be true }
    end

    context "memoization" do
      let(:argv) { ["demo"] }

      it "computes options and positional once" do
        expect(parsed.options).to equal(parsed.options)
        expect(parsed.positional).to equal(parsed.positional)
      end
    end
  end

  describe "#help_text" do
    before do
      task_options.usage = "deploy NAME"
      task_options.description = "deploy a tenant"
      task_options.declare(:dry_run, type: :boolean, default: false, desc: "skip actual deploy")
    end

    subject(:help) { task_options.help_text }

    it { is_expected.to include("deploy NAME") }
    it { is_expected.to include("deploy a tenant") }
    it { is_expected.to match(/--\[no-\]dry-run/) }
    it { is_expected.to include("skip actual deploy") }

    it "has one usage line, ours" do
      expect(help.lines.grep(/Usage:/)).to eq(["Usage: bin/ops deploy NAME\n"])
    end
  end

  describe "#option" do
    it "is an alias for #declare so subclasses can read as opts.option :foo, …" do
      task_options.option(:dry_run, type: :boolean, default: false)
      expect(task_options.declarations).to eq(dry_run: { type: :boolean, default: false })
    end
  end

  describe "method_missing access for declared options" do
    let(:task_options) { described_class.new(["demo", "--dry-run"]) }

    before do
      task_options.option(:dry_run, type: :boolean, default: false)
    end

    it "returns the parsed option value when the name is declared" do
      expect(task_options.dry_run).to be true
    end

    it "responds_to? a declared option name" do
      expect(task_options.respond_to?(:dry_run)).to be true
    end

    it "raises NoMethodError for an undeclared name" do
      expect { task_options.never_declared }.to raise_error(NoMethodError)
    end

    it "does not claim to respond_to? an undeclared name" do
      expect(task_options.respond_to?(:never_declared)).to be false
    end
  end

  describe "#positional" do
    let(:task_options) { described_class.new(["one", "two", "--dry-run"]) }

    before do
      task_options.option(:dry_run, type: :boolean, default: false)
    end

    it "delegates to parsed.positional" do
      expect(task_options.positional).to eq(["one", "two"])
    end
  end

  describe "#argument" do
    def options_for(*argv, command: "seal")
      described_class.new(argv, command: command).tap { |o| yield o }
    end

    def seal(*argv)
      options_for(*argv) do |o|
        o.argument :tenant, desc: "Tenant name"
        o.argument :key, many: true, desc: "Key names"
        o.option :dry_run, type: :boolean, default: false
      end
    end

    it "makes each argument a method, leaving flags out" do
      opts = seal("demo", "--dry-run", "A", "B")
      expect([opts.tenant, opts.key, opts.dry_run]).to eq(["demo", ["A", "B"], true])
      expect(opts.positional).to eq(["demo", "A", "B"])
      expect(opts.respond_to?(:tenant)).to be true
    end

    it "refuses a missing or blank required argument, by name" do
      expect { seal.parsed.options }.to raise_error(Ops::UsageError, "TENANT is required")
      expect { seal("").parsed.options }.to raise_error(Ops::UsageError, "TENANT is required")
      expect { seal("demo").parsed.options }.to raise_error(Ops::UsageError, "KEY is required")
    end

    it "refuses extra arguments once any is declared" do
      opts = options_for("demo", "oops") { |o| o.argument :tenant }
      expect { opts.tenant }.to raise_error(Ops::UsageError, "unexpected argument: oops")
    end

    it "accepts any arguments when none is declared" do
      expect(options_for("a", "b") { nil }.positional).to eq(["a", "b"])
    end

    it "falls back to the default, nil or an empty list when left out" do
      opts = options_for do |o|
        o.argument :tag, default: "latest"
        o.argument :region, optional: true
        o.argument :key, optional: true, many: true
      end
      expect([opts.tag, opts.region, opts.key]).to eq(["latest", nil, []])
    end

    it "converts numeric arguments and options, naming the one that isn't a number" do
      declare = lambda do |o|
        o.argument :count, type: :numeric
        o.option :wait_for, type: :numeric
      end
      good = options_for("3", "--wait-for=5", &declare)
      expect([good.count, good.wait_for]).to eq([3, 5])
      expect { options_for("x", &declare).count }
        .to raise_error(Ops::UsageError, 'COUNT must be a whole number, not "x"')
      expect { options_for("3", "--wait-for=x", &declare).count }
        .to raise_error(Ops::UsageError, '--wait-for must be a whole number, not "x"')
    end

    it "raises for declarations that can't work" do
      after_optional = -> (o) { o.argument(:a, optional: true).argument(:b) }
      after_many = -> (o) { o.argument(:a, many: true).argument(:b) }
      twice = -> (o) { o.argument(:a).argument(:a) }
      option_too = -> (o) { o.argument(:a).option(:a) }
      argument_too = -> (o) { o.option(:a).argument(:a) }
      reserved = -> (o) { o.argument(:usage) }
      [after_optional, after_many, twice, option_too, argument_too, reserved].each do |declare|
        expect { options_for(&declare) }.to raise_error(ArgumentError)
      end
    end

    it "builds the usage line, and lists the arguments in help" do
      expect(seal.usage).to eq("seal TENANT KEY [KEY...] [options]")
      expect(seal.help_text).to include("Arguments:\n  TENANT  Tenant name\n  KEY     Key names\n")
    end

    it "shows optional arguments in brackets" do
      opts = options_for do |o|
        o.argument :tag, default: "latest"
        o.argument :key, optional: true, many: true
      end
      expect(opts.usage).to eq("seal [TAG] [KEY [KEY...]]")
    end

    it "keeps a usage line written by hand" do
      opts = seal
      opts.usage = "seal IT"
      expect(opts.usage).to eq("seal IT")
    end
  end

  describe "reserved option names" do
    Ops::TaskOptions::RESERVED_NAMES.each do |reserved|
      it "raises when declaring an option named :#{reserved}" do
        expect { task_options.option(reserved, type: :string) }
          .to raise_error(ArgumentError, /reserved/i)
      end
    end

    it "covers every collidable public instance method on TaskOptions" do
      # Catches drift: if we add a new public method to TaskOptions later and
      # forget to add it to RESERVED_NAMES, a subclass could declare an option
      # by that name and silently shadow the method.
      collidable = described_class.instance_methods(false).reject do |name|
        name.end_with?("=") || %i[method_missing respond_to_missing?].include?(name)
      end
      expect(described_class::RESERVED_NAMES).to include(*collidable)
    end
  end
end
