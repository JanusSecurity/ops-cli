# frozen_string_literal: true

RSpec.describe Ops::TaskResult do
  describe ".successful" do
    subject(:result) { described_class.successful("payload") }

    it { is_expected.to be_successful }
    it { is_expected.not_to be_skipped }
    it { is_expected.not_to be_failed }

    it "exposes the value" do
      expect(result.value).to eq("payload")
    end

    it "has no error" do
      expect(result.error).to be_nil
    end

    it "is frozen" do
      expect(result).to be_frozen
    end

    context "with no value" do
      subject(:result) { described_class.successful }

      it { is_expected.to be_successful }

      it "has a nil value" do
        expect(result.value).to be_nil
      end
    end
  end

  describe ".skipped" do
    subject(:result) { described_class.skipped }

    it { is_expected.to be_skipped }
    it { is_expected.not_to be_successful }
    it { is_expected.not_to be_failed }

    it "has no value" do
      expect(result.value).to be_nil
    end

    it "has no error" do
      expect(result.error).to be_nil
    end

    it "is frozen" do
      expect(result).to be_frozen
    end
  end

  describe ".failed" do
    let(:boom) { StandardError.new("kaboom") }
    subject(:result) { described_class.failed(boom) }

    it { is_expected.to be_failed }
    it { is_expected.not_to be_successful }
    it { is_expected.not_to be_skipped }

    it "exposes the error" do
      expect(result.error).to eq(boom)
    end

    it "has no value" do
      expect(result.value).to be_nil
    end

    it "is frozen" do
      expect(result).to be_frozen
    end
  end
end
