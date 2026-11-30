# frozen_string_literal: true

RSpec.describe Ops::TaskOptions do
  let(:task_options) { described_class.new }

  describe "#declare" do
    it "stores the declaration" do
      task_options.declare(:dry_run, type: :boolean, default: false)
      expect(task_options.declarations).to eq(dry_run: { type: :boolean, default: false })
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
